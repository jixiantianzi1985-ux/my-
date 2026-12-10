## player.gd
## 横版角色控制器 + 手枪（duanqiang）动作状态机。
## 手感参数全部 @export 暴露在检查器（点 Player 节点，右侧直接改，不用动代码）。
##
## 规则（用户定）：
## - 朝向跟鼠标：鼠标在人物左=朝左，右=朝右；瞄准骨骼 miaozhun 转向鼠标
## - 待机：下半身动画按武器表 idle 字段（默认 gongyong/idledown；投掷=touzhi/idle）+ 武器 attack 融合
## - 朝鼠标方向移动（前进）：下半身按武器表 move 字段（默认 gongyong/rundown；投掷=gongyong/run）+ 武器 attack，速度 forward_speed
## - 背对鼠标方向移动（后退）：下半身按武器表 move_back 字段（默认 gongyong/retrogression，
##   投掷武器也只覆盖前进→后退仍是 retrogression）+ 武器 attack，速度 backward_speed
## - 跳跃：jumpup（蓄力，蓄力期间保持当前移动速度）→ 播完才真正起跳 → jumping（滞空停最后一帧，
##   空中不做任何融合，只有移动物理）→ 落地按滞空时间接 jumpdonwn1(<land_anim_threshold)/jumpdonwn2(>=land_anim_threshold) → 回正常状态
## - 左键开火：动画名按武器 WEAPONS 映射，叠加在 2 号轨道（仅待机/移动，缓动0）；
##   冲锋枪（auto=true）长按连发——按住不放，上一发播完自动补下一发；其他武器单击单发
## - 投掷武器（throw=true）：按住左键拖拽，圆心=手部 point1 骨骼实时位置（跟随人物移动；半径 throw_drag_radius，鼠标只能在圆内活动），
##   miaozhun 骨骼跟随鼠标，朝向=鼠标方向，投掷方向=拖拽方向——三者统一（2026-12-06 用户定，不再是反向弹射）；
##   显示抛物线弹道预览；松开左键才播放 touzhi/fire（轨道机制和其他武器完全一样）并生成抛物线投掷物——拖得越远初速度越大、飞得越远
## - 右键踢腿：gongyong/kick + duanqiang/attack 融合
## - Shift 翻滚：roll，方向=移动方向（非鼠标）；不可打断播完才结束（播完若在空中自动接 jumping）
## - CapsLock 奔跑：runfast，单击触发（不用长按），方向=移动方向；松开方向键即停；离地转 jumping；翻滚/跳跃/开火可打断
## - S 下蹲（按住）：gongyong/down 循环 + 武器 attack 融合；不能移动/跳跃/翻滚/奔跑，但可以开枪（规则同正常状态）；松开S起身
## - 近战武器（jinzhan，2026-12-07 用户定规则）：
##   朝向=移动方向（不看鼠标，没动就保持上次方向）；待机=jinzhan/idle直接播放（不融合上半身）；
##   移动=jinzhan/run直接播放（快速奔跑=jinzhan/runfast）；翻滚/跳跃逻辑不变（动画组自动=jinzhan前缀）；
##   左键攻击（2026-12-08 新规则，不再融合）：点击=整体播放jinzhan/fire1（0号轨道缓动0，ATTACK状态：移动键无效、朝向锁定）；
##   连击窗口combo_window=0.5s内再点=立即切fire2、再点=fire3（立即替换，无队列）；**连击最小间隔0.25s：点击后0.25秒内无法再连击（COMBO_MIN_INTERVAL写死，2026-12-08用户定）**；fire3后点击忽略直到动画播完回正常；窗口超时再点=重新fire1；
##   每段动画事件帧start→end之间匀速前冲（无缓动），距离=melee_lunge_1/2/3（@export可调）；
##   前冲速度=距离÷(start→end时长)，时长用实测缓存（每局首次播放用估值0.15s，之后自动校准；fire1目前没配end事件→位移到动画结束）；
##   攻击中不换武器；走出平台边缘取消攻击转jumping；
##   长按右键=蓄力：原地不动，jinzhan/attack播一次→接jinzhan/attack1循环（不再融合）；松开右键播放jinzhan/attack2，播完回正常（2026-12-09 用户改）
## - F 钓鱼（鱼竿专用，不在滚轮里）：按F自动切鱼竿+抛竿(fishing_begin→fishing_loop循环等鱼)；
##   鱼上钩后长按左键拉杆(deadlock_begin→deadlock_loop1鼠标在左/loop2鼠标在右)；
##   鱼产生随机左右力(平滑变动)，玩家按住左键移动鼠标产生反向力抵消（鼠标距离=力大小），
##   合力失衡超阈值持续一段时间=鱼逃跑(回fish_idle)，保持平衡则鱼体力耗尽→deadlock_end→fish_idle；
##   fish_idle时按F重新抛竿；钓鱼中按F/跳跃/翻滚/滚轮=收竿切回之前的武器；钓鱼时不能移动

extends CharacterBody2D

## 前进速度（朝鼠标方向移动，像素/秒）
@export var forward_speed := 450.0
## 后退速度（背对鼠标方向移动，像素/秒）
@export var backward_speed := 300.0
## 空中前进速度（像素/秒）：跳跃滞空时朝鼠标方向的水平速度，直接决定跳跃水平距离（距离≈滞空时间×此值）
@export var air_forward_speed := 600.0
## 空中后退速度（像素/秒）：滞空时背对鼠标方向的水平速度
@export var air_backward_speed := 400.0
## 跳跃力度（越大跳得越高）
@export var jump_velocity := 1100.0
## 重力倍率（>1 下落更快更干脆，<1 更飘）
@export var gravity_scale := 2.0
## 下落加重倍率（只在下落阶段额外生效，1=不加重；>1 落得更快，跳跃上升段不受影响）
@export var fall_multiplier := 2.8
## 落地动画判定时间（秒）：滞空时间小于它用 jumpdonwn1，大于等于用 jumpdonwn2
@export var land_anim_threshold := 1.0
## 翻滚速度（像素/秒）
@export var roll_speed := 900.0
## 快速奔跑速度（像素/秒）
@export var fast_speed := 700.0
## 奔跑换方向宽限（秒）：方向键全松开的时长超过它才退出奔跑；换方向那几帧的空档不会打断奔跑
@export var runfast_dir_grace := 0.15
## 贴地吸附距离（像素）：默认只有 1px，高速移动滚过瓦片凹凸会被颠飞打断动作；调大后小凹凸贴着走，真悬崖照样掉
@export var floor_snap := 16.0
## 投掷拖拽半径（像素）：按下左键后以此为圆心，鼠标只能拖这么远（拉满=最大力道）
@export var throw_drag_radius := 200.0
## 投掷最大初速度（像素/秒）：拖满半径时的出手速度，直接决定最远投掷距离
@export var throw_max_speed := 1400.0
## 投掷最小力道比例（0~1）：几乎没拖也按这个比例抛出，避免原地掉脚下
@export var throw_min_power := 0.25
## 投掷后朝向锁定秒数：出手后保持投掷朝向这么久再恢复跟随鼠标，
## 防止松手瞬间跟随鼠标翻转——看着像向后扔（用户反馈 2026-12-06）
@export var throw_face_hold := 0.5
## 投掷瞄准水平禁区（像素）：拖拽时瞄准骨骼的水平位置不进入人物中心 ±该值范围，
## 越界钳到投掷方向一侧的边缘——和瞄准的 aim_dead_zone 同理，防止 IK 穿帮（用户要求 2026-12-06）
@export var throw_aim_dead_zone := 140.0
## 投掷后瞄准骨骼保持秒数：出手后保持出手瞬间的瞄准姿势这么久再恢复跟随鼠标（用户要求 2026-12-06）
@export var throw_aim_hold := 0.5
## 开火CD（秒）：每把武器的最小开火间隔，点 Player 节点在右侧逐把调
## 冲锋枪长按连发也受它限制（射速上限）；近战/鱼竿没有开火动画，预留备用
@export var cd_jinzhan := 0.4
@export var cd_jiqiang := 0.1
@export var cd_juji := 1.0
@export var cd_laifu := 0.5
@export var cd_shouqiang := 0.25
@export var cd_touzhi := 0.8
@export var cd_yugan := 0.5
## ============ 钓鱼参数（都可在检查器调）============
## 抛竿后鱼上钩的最短/最长等待（秒，随机）——以后接提示小特效
@export var fish_bite_min := 2.0
@export var fish_bite_max := 5.0
## 鱼的力：换方向的平均间隔（秒，实际±50%随机）
@export var fish_force_interval := 1.2
## 鱼的最大力（0~1，1=需要鼠标拉满才能抵消）
@export var fish_force_max := 0.8
## 鱼的力平滑速度（越大鱼的变向越突然，越小越平滑）
@export var fish_force_smooth := 2.0
## 鼠标拉满距离（像素）：鼠标离人物这么远时玩家的拉力最大
@export var player_force_range := 300.0
## 失衡阈值：合力（鱼的力+玩家的力）绝对值超过它开始累计逃跑
@export var fish_escape_threshold := 0.4
## 逃跑时间（秒）：持续失衡这么久鱼逃跑
@export var fish_escape_time := 1.5
## 鱼体力消耗速度（/秒）：保持平衡时鱼的体力持续下降，降到0钓上来
@export var fish_stamina_drain := 0.25
## ============ 近战参数 ============
## 近战连击窗口（秒）：点击后这么久内再点击升级下一段（fire1→fire2→fire3），超时重新从fire1开始
@export var combo_window := 0.5
## 三段连击的前冲位移距离（像素）：动画事件帧 start→end 之间匀速移动这段距离（无缓动），点 Player 在右侧调
@export var melee_lunge_1 := 60.0
@export var melee_lunge_2 := 60.0
@export var melee_lunge_3 := 80.0
## 近战连击最小间隔（秒）：fire1/fire2 点击后这么久内无法再连击（2026-12-08 用户定，写死不调）
const COMBO_MIN_INTERVAL := 0.25
## 长枪（冲锋枪/狙击枪/来福枪）开火动画播完→回到持枪动作的过渡时间（秒，0=瞬间切换）
@export var gun_fire_end_mix := 0.12
## 打印状态切换日志（调试时打开，平时关掉）
@export var debug_log := true

enum State { NORMAL, JUMP_UP, JUMPING, LAND, ROLL, RUNFAST, KICK, CROUCH, FISHING, CHARGE, ATTACK }

## 钓鱼子阶段：抛竿→等鱼→拉杆起手→拉扯→收鱼→鱼护待机
enum FishPhase { CAST, WAIT, PULL_BEGIN, PULL, CATCH, IDLE }

@onready var sprite = $SpineSprite
## 刀光 Spine 节点（daoguang01）：近战 fire1/2/3 对应播放 attack1/2/3，跟随人物（Player 子节点）
@onready var daoguang = get_node_or_null("DaoguangSprite")

## 投掷物场景（占位弹道，战斗闭环时扩展伤害）
const PROJECTILE_SCENE := preload("res://scenes/projectile.tscn")

## 钓鱼辅助UI脚本（力度条+上钩提示）
const FISHING_UI_SCRIPT := preload("res://scripts/fishing_ui.gd")

var gravity: float = ProjectSettings.get_setting("physics/2d/default_gravity")

var state: State = State.NORMAL
var face := 1                  # 朝向：1=右 -1=左（正常状态下跟鼠标；拖拽投掷时=投掷方向）
var roll_dir := 1              # 翻滚方向（进入翻滚时锁定）
var air_time := 0.0            # 滞空时间（决定落地用哪个动画）
var _runfast_no_dir := 0.0     # 奔跑中方向键全松开的累计时长（超过宽限才退出奔跑）
var _base_anim := ""           # 0 号轨道当前动画（避免每帧重播）
var _upper_anim := ""          # 1 号轨道当前动画
var _fire_playing := false     # 开火动画正在播放中（连发武器用它判断何时补下一发）
var _dragging := false         # 投掷拖拽中（按住左键）
var _throw_line: Line2D = null    # 弹道预览虚线（拖拽中显示）
var _throw_face := 1              # 出手瞬间锁定的朝向（投掷后保持一段时间）
var _throw_face_hold_left := 0.0  # 投掷后朝向锁定的剩余时间
var _hold_aim_target := Vector2.ZERO  # 出手瞬间的瞄准目标（保持期间用）
var _throw_aim_hold_left := 0.0   # 投掷后瞄准骨骼保持的剩余时间
var _fire_cd_left := 0.0          # 开火CD剩余时间（每把武器独立，见 cd_xxx 参数）
var _track2_anim := ""            # 2号轨道最后播放的动画名（防止被打断的旧动画的完成事件误清新动画）
# ============ 钓鱼状态变量 ============
var _fish_phase: FishPhase = FishPhase.IDLE  # 钓鱼子阶段
var _prev_weapon := 0             # 钓鱼前拿的武器（收竿时切回去）
var _fish_bite_timer := 0.0       # 鱼上钩倒计时
var _fish_bitten := false         # 鱼已上钩（等待玩家长按左键拉杆）
var _fish_force := 0.0            # 鱼当前的力（-1=左 ~ 1=右，平滑变动）
var _fish_force_target := 0.0     # 鱼的力的目标值（随机，定时换）
var _fish_force_timer := 0.0      # 鱼换力倒计时
var _fish_stamina := 1.0          # 鱼的体力（0=钓上来）
var _fish_imbalance := 0.0        # 失衡累计时间（超过 fish_escape_time 鱼逃跑）
var _fish_ui: Control = null      # 钓鱼辅助UI（力度条+上钩提示，进钓鱼才创建）
# ============ 近战连击/蓄力状态变量 ============
var _combo_stage := 0             # 连击到第几级（0=未连击，1~3=fire1~fire3）
var _combo_window := 0.0          # 连击窗口剩余时间（超时未点击，连击重置）
var _combo_since_swing := 999.0   # 距本段连击开播的时间（连击最小间隔判定用）
var _lunge_active := false        # 前冲位移中（动画事件帧 start→end 之间）
var _lunge_speed := 0.0           # 前冲速度（像素/秒）=位移距离÷start到end时长
var _lunge_start_time := 0.0      # start 事件触发时的轨道时间（测时长用）
var _lunge_dur_cache := {}        # 各连击动画 start→end 实测时长缓存（第一次播放后启用实测值）
var _crouch_attacking := false    # 近战下蹲攻击播放中（播完前点击无效）


func _ready() -> void:
	floor_snap_length = floor_snap  # 贴地吸附：防高速滚过瓦片凹凸被颠飞（默认仅 1px）
	_register_input_actions()
	sprite.animation_completed.connect(_on_anim_completed)
	sprite.animation_event.connect(_on_spine_event)  # 近战前冲的事件帧（start/end）
	if daoguang != null:
		daoguang.animation_completed.connect(_on_daoguang_completed)


## 注册额外输入动作（开火=左键 / 踢腿=右键 / 翻滚=Shift / 奔跑=CapsLock）
## 用代码注册而不用输入映射表，避免键位码写错；以后要做键位设置界面再挪过去
func _register_input_actions() -> void:
	_add_mouse_action("fire", MOUSE_BUTTON_LEFT)
	_add_mouse_action("kick", MOUSE_BUTTON_RIGHT)
	_add_key_action("roll", KEY_SHIFT)
	_add_key_action("runfast", KEY_CAPSLOCK)
	_add_key_action("crouch", KEY_S)  # 下蹲=S（按住下蹲，松开起身）
	_add_key_action("fish", KEY_F)    # 钓鱼=F（自动切鱼竿/收竿）
	_add_move_action("move_left", [KEY_A, KEY_LEFT])
	_add_move_action("move_right", [KEY_D, KEY_RIGHT])


func _add_mouse_action(action: String, button: MouseButton) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)


func _add_key_action(action: String, keycode: Key) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventKey.new()
	ev.keycode = keycode
	InputMap.action_add_event(action, ev)


## 注册移动动作：move_left=A+左箭头，move_right=D+右箭头
## （引擎内置的 ui_left/ui_right 只绑了方向键，所以之前 A/D 没反应）
func _add_move_action(action: String, keycodes: Array[Key]) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for k in keycodes:
		var ev := InputEventKey.new()
		ev.keycode = k
		InputMap.action_add_event(action, ev)


func _physics_process(delta: float) -> void:
	# 武器切换：滚轮上=上一把，滚轮下=下一把（钓鱼中滚轮=收竿退出）
	if Input.is_action_just_pressed("switch_weapon_up") or Input.is_action_just_pressed("switch_weapon_down"):
		if state == State.FISHING:
			_exit_fishing()
		elif not [State.ATTACK, State.ROLL, State.RUNFAST, State.JUMP_UP, State.JUMPING, State.LAND].has(state):  # 挥击/翻滚/奔跑/跳跃全程不换武器（2026-12-09）
			sprite.switch_weapon(-1 if Input.is_action_just_pressed("switch_weapon_up") else 1)
			_refresh_upper_on_switch()
			_cancel_drag()  # 换武器时取消正在进行的拖拽投掷

	# 钓鱼键：F（不在钓鱼=开始钓鱼；鱼护待机=重新抛竿；钓鱼中=收竿）
	if Input.is_action_just_pressed("fish"):
		_on_fish_key()

	# 投掷拖拽（仅投掷武器）：按住左键开始拖拽，圆心=手部 point1 骨骼实时位置（跟随人物移动）；
	# 松开左键才投掷。跳跃/翻滚/奔跑等离开正常状态时取消拖拽
	# 拖拽开始也受开火CD限制：CD 没走完按左键不进入拖拽（防止疯狂连扔）
	# ⚠️ 用 is_action_pressed 而不是 just_pressed：拖拽中掉落/落地后左键还按着，
	# 回到正常状态时自动恢复瞄准拖拽（2026-12-06 用户反馈：掉下台阶起身后瞄准没了）
	if not _dragging and Input.is_action_pressed("fire") and sprite.current_is_throw() and (state == State.NORMAL or state == State.CROUCH) and _fire_cd_left <= 0.0:
		_dragging = true
	if _dragging and state != State.NORMAL and state != State.CROUCH:
		_cancel_drag()
	if _dragging and Input.is_action_just_released("fire"):
		_throw_release()

	var dir := Input.get_axis("move_left", "move_right")

	# 投掷后朝向锁定计时：倒计时结束后恢复跟随鼠标
	if _throw_face_hold_left > 0.0:
		_throw_face_hold_left -= delta
	# 投掷后瞄准保持计时：倒计时结束后恢复跟随鼠标
	if _throw_aim_hold_left > 0.0:
		_throw_aim_hold_left -= delta
	# 开火CD倒计时
	if _fire_cd_left > 0.0:
		_fire_cd_left -= delta
	# 近战连击窗口倒计时（只负责关窗；攻击中的动画播完照常回正常，段数在结束/取消时重置）
	_combo_since_swing += delta
	if _combo_window > 0.0:
		_combo_window -= delta

	# 朝向跟鼠标（翻滚/奔跑期间除外，那两种状态用移动方向；钓鱼期间朝向锁定——
	# 鱼塘只有一个方向，不需要翻转，2026-12-06 用户定）；
	# 拖拽投掷期间朝向=鼠标方向（和其他武器同一逻辑，2026-12-06 用户定）；
	# 出手后锁定朝向 throw_face_hold 秒，防止松手瞬间跟随鼠标翻转（看着像向后扔）
	if state != State.ROLL and state != State.RUNFAST and state != State.FISHING and state != State.ATTACK:
		if _dragging:
			# 拖拽期间朝向=鼠标方向（和其他武器同一逻辑：鼠标在左朝左、在右朝右）
			var drag_mx: float = get_global_mouse_position().x - global_position.x
			if absf(drag_mx) > 2.0:
				face = 1 if drag_mx > 0 else -1
			# 鼠标正好压在中线上：保持当前朝向不变
		elif sprite.current_weapon_id() == "jinzhan":
			# 近战武器：朝向=移动方向，不看鼠标；没动就保持上次方向（2026-12-07 用户定）
			if dir != 0:
				face = int(sign(dir))
		elif _throw_face_hold_left > 0.0:
			face = _throw_face  # 出手后短暂保持投掷朝向
		else:
			var mouse_x := get_global_mouse_position().x
			if absf(mouse_x - global_position.x) > 2.0:
				face = 1 if mouse_x > global_position.x else -1

	# 重力：不在地面就持续加速下落；下落阶段再加重，让下落更干脆
	if not is_on_floor():
		velocity.y += gravity * gravity_scale * delta
		if velocity.y > 0:
			velocity.y += gravity * gravity_scale * (fall_multiplier - 1.0) * delta

	match state:
		State.NORMAL:
			_state_normal(dir)
		State.JUMP_UP:
			pass  # 起跳蓄力期间保持当前移动速度（惯性），不做任何干预
		State.JUMPING:
			_state_jumping(dir, delta)
		State.LAND:
			velocity.x = 0.0  # 落地缓冲时站住
		State.ROLL:
			_state_roll(delta)
		State.RUNFAST:
			_state_runfast(dir, delta)
		State.KICK:
			velocity.x = 0.0
			if not is_on_floor():
				_enter_jumping()
		State.CROUCH:
			_state_crouch()
		State.FISHING:
			_state_fishing(delta)
		State.CHARGE:
			_state_charge()
		State.ATTACK:
			_state_attack()

	move_and_slide()

	# 朝向翻转：角色原图面朝左，朝右时水平镜像
	match state:
		State.ROLL:
			sprite.scale.x = -roll_dir
		State.RUNFAST:
			sprite.scale.x = -int(sign(dir)) if dir != 0 else -face
		_:
			sprite.scale.x = -face

	# 瞄准骨骼转鼠标（仅上身持枪瞄准激活的状态；缓动在 sprite 脚本里做）
	# 拖拽投掷期间：骨骼目标=【统一锚点（X=人物中心，Y=point1高度）+投掷向量】（2026-12-06 用户定）。
	# X 必须归零到人物中心——从手部 point1 算时，手被动画甩到身后骨骼就跟着落在身后，
	# 投掷向量的水平分量和朝向打架（"朝正面却向后扔"/"又能朝后扔"）。
	# Y 用 point1 实时高度——按下左键时骨骼垂直位置与手部统一，再随鼠标拖拽偏移。
	# 只有弹道预览线和投掷物出手点完全跟随 point1。
	# 骨骼水平位置保持在投掷方向一侧、不进入人物中心 ±throw_aim_dead_zone（防 IK 穿帮）；
	# 出手后保持瞄准姿势 throw_aim_hold 秒再恢复跟随鼠标（2026-12-06 用户要求）
	if (state == State.NORMAL or state == State.KICK or state == State.CROUCH) and sprite.current_weapon_id() != "jinzhan":
		# 近战武器不需要瞄准骨骼（朝向=移动方向，不看鼠标，2026-12-07 用户定）
		if _dragging:
			sprite.set_aim_target(_drag_aim_target())
			_update_throw_preview()
		elif _throw_aim_hold_left > 0.0:
			sprite.set_aim_target(_hold_aim_target)  # 出手后保持瞄准姿势
		else:
			sprite.set_aim_target(get_global_mouse_position())
	else:
		sprite.disable_aim()


## ============ 各状态逻辑 ============

func _state_normal(dir: float) -> void:
	velocity.x = _normal_move(dir)

	if Input.is_action_pressed("crouch") and is_on_floor():
		_enter_crouch()
	elif Input.is_action_just_pressed("ui_accept") and is_on_floor():
		_enter_jumpup()
	elif Input.is_action_just_pressed("roll") and is_on_floor():
		_enter_roll(dir)
	elif Input.is_action_just_pressed("runfast") and dir != 0 and is_on_floor():
		_enter_runfast()
	elif Input.is_action_just_pressed("kick") and is_on_floor():
		# 近战武器右键=蓄力攻击，其他武器=踢腿（2026-12-07 用户定）
		if sprite.current_weapon_id() == "jinzhan":
			_enter_charge()
		else:
			_enter_kick()
	elif not is_on_floor():
		_enter_jumping()  # 走出平台边缘自然下落

	# 开火：只在待机/移动时融合，其他动作不融合
	# 近战武器：左键=连击（整体播放 fire1→fire2→fire3，不再融合，2026-12-08 新规则），不走开火CD
	# 连发武器（冲锋枪）：长按左键，上一发动画播完立刻补下一发（_fire_playing 防每帧重播）
	# 投掷武器：走拖拽流程（按住拖拽、松开投掷），不走这里的普通开火
	# 单发武器（其他）：单击一次打一发
	# 所有武器都受开火CD限制（每把独立，cd_xxx 参数可调）
	var want_fire := false
	if sprite.current_weapon_id() == "jinzhan":
		if Input.is_action_just_pressed("fire"):
			_melee_click()
	elif _fire_cd_left <= 0.0:
		if sprite.current_fire_auto():
			want_fire = Input.is_action_pressed("fire") and not _fire_playing
		elif sprite.current_is_throw():
			want_fire = false
		else:
			want_fire = Input.is_action_just_pressed("fire")
	if want_fire and state == State.NORMAL:
		_fire()


## 正常状态的移动：返回水平速度，并同步下半身+上半身动画
## 下半身按武器表读取（投掷武器= touzhi/idle、gongyong/run；近战= jinzhan/idle、jinzhan/run）
## 上半身：待机/后退=attack，向前跑=attack2（长枪组和手枪组有，2026-12-07 新增；没有的武器回落attack）
## 近战武器：待机/移动都"直接播放"，不融合上半身（2026-12-07 用户定）
func _normal_move(dir: float) -> float:
	if dir == 0:
		_set_base(sprite.current_idle_anim(), true)
		if sprite.current_weapon_id() == "jinzhan":
			if _upper_anim != "":
				_clear_upper()
		else:
			_set_upper(sprite.current_attack_anim(), true)
		return 0.0
	var forward = (dir * face) > 0  # 移动方向与鼠标朝向一致=前进，相反=后退
	_set_base(sprite.current_move_anim(forward), true)
	if sprite.current_weapon_id() == "jinzhan":
		if _upper_anim != "":
			_clear_upper()
	else:
		_set_upper(sprite.current_attack_anim_move(forward), true)
	return dir * (forward_speed if forward else backward_speed)


func _state_jumping(dir: float, delta: float) -> void:
	air_time += delta
	# 空中保持移动，用空中速度（可调跳跃距离）；动画只有 jumping，不做任何融合
	if dir != 0:
		var forward = (dir * face) > 0
		velocity.x = dir * (air_forward_speed if forward else air_backward_speed)
	else:
		velocity.x = 0.0
	# 近战专属：空中点击左键=跳跃攻击（融合 jumping_attack，播一次）
	if Input.is_action_just_pressed("fire") and sprite.current_anim_group() == "jinzhan" \
			and _base_anim != "jinzhan/jumping_attack":
		_set_base("jumping_attack", false)
	# 起跳瞬间地板检测有延迟，加 0.15 秒宽限，防止刚离地就误判落地
	if is_on_floor() and air_time > 0.15:
		_enter_land()


func _state_roll(delta: float) -> void:
	velocity.x = roll_dir * roll_speed
	# 翻滚不可打断，播完才结束。实测：高速滚过瓦片凹凸会真实离地 0.2s+（被颠飞），
	# 离地检测无法区分"颠簸"和"悬崖"（2026-12-05 自动测试 30 次验证），
	# 所以翻滚期间不做离地切换；播完时若在空中由完成信号转 jumping。
	# 翻滚期间在空中的时间也累计滞空时间——播完转 jumping 后，
	# 落地动画按总滞空时间选择（含翻滚期间的空中时间）
	if not is_on_floor():
		air_time += delta


func _state_runfast(dir: float, delta: float) -> void:
	velocity.x = dir * fast_speed if dir != 0 else 0.0

	# 跳跃 / 翻滚 / 开火 都能打断奔跑
	if Input.is_action_just_pressed("ui_accept") and is_on_floor():
		_enter_jumpup()
		return
	if Input.is_action_just_pressed("roll") and is_on_floor():
		_enter_roll(dir)
		return
	if Input.is_action_just_pressed("fire") and _fire_cd_left <= 0.0:
		_enter_normal()
		_fire()
		return
	# 换方向时 A/D 切换间隙会有几帧 dir==0，加宽限不打断奔跑；
	# 只有方向键全松开超过宽限（真的停下来了）才回正常状态
	if dir == 0:
		_runfast_no_dir += delta
		if _runfast_no_dir >= runfast_dir_grace:
			_enter_normal()
			return
	else:
		_runfast_no_dir = 0.0
	if not is_on_floor():
		_enter_jumping()


## ============ 状态进入 ============

func _enter_normal() -> void:
	state = State.NORMAL
	# 近战武器待机直接播放，不融合上半身（2026-12-07 用户定）
	if sprite.current_weapon_id() == "jinzhan":
		if _upper_anim != "":
			_clear_upper()
	else:
		_set_upper(sprite.current_attack_anim(), true)
	_log("状态: NORMAL")


## 换武器后刷新上半身动画：正常/下蹲状态下立即换到新武器的攻击动画（近战则清空）
func _refresh_upper_on_switch() -> void:
	if state == State.NORMAL or state == State.CROUCH:
		if sprite.current_weapon_id() == "jinzhan":
			if _upper_anim != "":
				_clear_upper()
		else:
			_set_upper(sprite.current_attack_anim(), true)


func _enter_jumpup() -> void:
	state = State.JUMP_UP
	air_time = 0.0
	_clear_upper()
	_set_base("jumpup", false)
	_log("状态: JUMP_UP")


## 进入滞空：默认从这一刻重新计滞空时间；
## keep_air_time=true 时保留已累计的滞空时间（翻滚跌落用——翻滚期间在空中的时间也算）
func _enter_jumping(keep_air_time := false) -> void:
	state = State.JUMPING
	if not keep_air_time:
		air_time = 0.0  # 滞空计时从真正离地这一刻开始
	_clear_upper()
	_set_base("jumping", false)  # 播一次后停在最后一帧
	_log("状态: JUMPING")


func _enter_land() -> void:
	state = State.LAND
	# 滞空时间 <land_anim_threshold 用 jumpdonwn1，否则用 jumpdonwn2
	# jumping→落地动画瞬间切换（缓动=0，不做融合），落地更干脆
	_set_base("jumpdonwn1" if air_time < land_anim_threshold else "jumpdonwn2", false, 0.0)
	_log("状态: LAND (滞空 %.2fs)" % air_time)


func _enter_roll(dir: float) -> void:
	state = State.ROLL
	air_time = 0.0  # 清零旧值：翻滚期间的空中时间从这里开始重新累计
	# 翻滚方向=当前移动方向；站着没动就用朝向
	roll_dir = int(sign(dir)) if dir != 0 else face
	_clear_upper()
	_set_base("roll", false)
	_log("状态: ROLL (方向 %d)" % roll_dir)


func _enter_runfast() -> void:
	state = State.RUNFAST
	_runfast_no_dir = 0.0  # 换方向宽限从 0 重新计
	_clear_upper()
	_set_base("runfast", true)
	_log("状态: RUNFAST")


func _enter_kick() -> void:
	state = State.KICK
	# 踢腿=下半身 kick + 上身 attack 融合（attack 持续循环，不动）
	_set_base("gongyong/kick", false)
	# 前进中踢腿：上半身统一回站立持枪 attack（不保留跑动持枪 attack2；
	# 站立/后退踢时上半身本就是 attack，等效不变。2026-12-09 用户定，其他不变）
	_set_upper(sprite.current_attack_anim(), true)
	_log("状态: KICK")


## 进入下蹲：下半身 gongyong/down 循环 + 上身武器 attack 融合
## 近战武器=直接播放 jinzhan/down（不融合，2026-12-08 用户定）
## 下蹲时不能移动/跳跃/翻滚/奔跑，但可以开枪（用户定 2026-12-06）
func _enter_crouch() -> void:
	state = State.CROUCH
	_crouch_attacking = false  # 每次进下蹲重置（防上次攻击被打断后锁死）
	if sprite.current_weapon_id() == "jinzhan":
		_set_base("jinzhan/down", true)
	else:
		_set_base("gongyong/down", true)
		_set_upper(sprite.current_attack_anim(), true)
	_log("状态: CROUCH")


## 下蹲状态：站住不动；松开S起身；走出平台边缘转下落；开火逻辑和正常状态一样
## 近战例外：左键=直接播放 jinzhan/down_attack 一次，播完回下蹲姿势（2026-12-08 用户定）
func _state_crouch() -> void:
	velocity.x = 0.0  # 下蹲不能移动

	if not Input.is_action_pressed("crouch"):
		_enter_normal()  # 松开S起身
		return
	if not is_on_floor():
		_enter_jumping()  # 下蹲时平台塌了等情况
		return

	# 近战下蹲攻击：直接播放 down_attack（不走连击/不走开火CD；播完前点击无效，2026-12-09 用户定）
	if sprite.current_weapon_id() == "jinzhan":
		if Input.is_action_just_pressed("fire") and not _crouch_attacking:
			_crouch_melee_attack()
		return

	# 开火：和正常状态完全同一套规则（连发/单发/CD/投掷拖拽）
	var want_fire := false
	if _fire_cd_left <= 0.0:
		if sprite.current_fire_auto():
			want_fire = Input.is_action_pressed("fire") and not _fire_playing
		elif sprite.current_is_throw():
			want_fire = false
		else:
			want_fire = Input.is_action_just_pressed("fire")
	if want_fire:
		_fire()


## 近战下蹲攻击：整体播放 jinzhan/down_attack（0号轨道，播完由完成事件回 jinzhan/down）
func _crouch_melee_attack() -> void:
	if not sprite.has_animation("jinzhan/down_attack"):
		_log("近战下蹲攻击动画不存在: jinzhan/down_attack（需要在 Spine 里导出）")
		return
	_base_anim = "jinzhan/down_attack"
	_crouch_attacking = true
	sprite.play_track("jinzhan/down_attack", false, 0, 0.0)
	_log("近战: 下蹲攻击")


func _fire() -> void:
	# 开火叠加在 2 号轨道，缓动为 0（瞬间切入），不影响 base/upper
	# 动画名按武器映射（机枪=fire1，来福枪/狙击=fire2，手枪=duanqiang/fire，见 WEAPONS 表）
	var anim: String = sprite.current_fire_anim()
	if anim == "":
		return  # 该武器没有开火动画（近战/鱼竿等）
	if not sprite.has_animation(anim):
		_log("开火动画不存在: %s（需要在 Spine 里导出）" % anim)
		return
	sprite.play_track(anim, false, 2, 0.0)
	_track2_anim = anim  # 记录2号轨道当前动画
	_fire_playing = true  # 标记开火动画播放中；播完回调里清零（连发武器靠它补下一发）
	_fire_cd_left = _weapon_cd()  # 开火成功才重置CD；CD期间无法再次开火
	_log("开火! (%s)" % anim)


## 当前武器的开火CD（秒）：读 cd_xxx 参数，每把独立可调
func _weapon_cd() -> float:
	match sprite.current_weapon_id():
		"jinzhan":
			return cd_jinzhan
		"jiqiang":
			return cd_jiqiang
		"juji":
			return cd_juji
		"laifu":
			return cd_laifu
		"shouqiang":
			return cd_shouqiang
		"touzhi":
			return cd_touzhi
		"yugan":
			return cd_yugan
	return 0.3  # 兜底默认值（新武器忘了配时用）


## ============ 近战：连击（2026-12-08 新规则）+ 蓄力 ============
## 左键点击=整体播放 jinzhan/fire1（0号轨道，不再融合）；窗口（combo_window=0.5s）内
## 再点=立即切 fire2，再点=fire3；fire3 之后的点击忽略，直到动画播放结束回正常。
## 每段动画的事件帧 start→end 之间匀速前冲（无缓动），距离=melee_lunge_1/2/3（可调）。

## 近战左键点击（正常状态=起第一击；攻击中=窗口内升段 / 窗口外重新 fire1）
func _melee_click() -> void:
	if state == State.ATTACK:
		if _combo_stage >= 3 and _combo_window > 0.0:
			return  # 第三击必须播完，期间点击忽略（用户定：直到动画播放结束）
		if _combo_window > 0.0:
			if _combo_since_swing < COMBO_MIN_INTERVAL:
				return  # 连击最小间隔：点击后0.25秒内无法再连击（2026-12-08 用户定）
			_start_melee_swing(_combo_stage + 1)
		else:
			_start_melee_swing(1)  # 窗口已过=重新从第一击开始
	else:
		_start_melee_swing(1)


## 播放一段连击：整体动画（0号轨道，缓动0=无融合过渡），重置前冲状态
func _start_melee_swing(stage: int) -> void:
	var anim := "jinzhan/fire%d" % stage
	if not sprite.has_animation(anim):
		_log("近战动画不存在: %s（需要在 Spine 里导出）" % anim)
		return
	state = State.ATTACK
	_combo_stage = stage
	_combo_window = combo_window
	_combo_since_swing = 0.0
	_lunge_active = false
	_lunge_speed = 0.0
	if _upper_anim != "":
		_clear_upper()
	_base_anim = anim
	sprite.play_track(anim, false, 0, 0.0)  # 不用 _set_base——同一动画也要能强制重播（窗口外重新 fire1）
	_play_daoguang(stage)
	_log("近战: fire%d" % stage)


## 刀光（daoguang01）：近战第 N 段挥击时播放 attackN，动作间零缓动（2026-12-11 用户方案）
## 节点是 Player 子节点→自动跟随人物；朝向镜像跟主精灵一致
func _play_daoguang(stage: int) -> void:
	if daoguang == null:
		return
	var danim := "attack%d" % stage
	var found := false
	for a in daoguang.get_skeleton().get_data().get_animations():
		if a.get_name() == danim:
			found = true
			break
	if not found:
		_log("刀光动画不存在: %s" % danim)
		return
	daoguang.scale.x = sprite.scale.x  # 朝向镜像跟人物一致
	var entry = daoguang.get_animation_state().set_animation(danim, false, 0)
	if entry:
		entry.set_mix_duration(0.0)  # 动作之间不要缓动


## 刀光动画播完→清成空动画（不残留在最后一帧）
## ⚠️ 只认 attack 开头动画的完成事件——<empty> 占位动画每帧都发完成事件，不理会（防死循环刷屏）
func _on_daoguang_completed(_sp, _anim_state, entry) -> void:
	if daoguang == null:
		return
	var anim := ""
	if entry != null and entry.has_method("get_animation"):
		var a = entry.get_animation()
		if a != null:
			anim = a.get_name()
	if anim.begins_with("attack"):
		daoguang.get_animation_state().set_empty_animation(0, 0.0)


## 攻击状态：移动键无效；前冲期间恒速位移（无缓动），其余时间站住；走出平台边缘转下落
func _state_attack() -> void:
	velocity.x = face * _lunge_speed if _lunge_active else 0.0
	if Input.is_action_just_pressed("fire"):
		_melee_click()
	if state == State.ATTACK and not is_on_floor():
		_lunge_active = false
		_combo_stage = 0
		_combo_window = 0.0
		_enter_jumping()


## Spine 动画事件帧：近战连击的 start（开始前冲）/ end（停止前冲）
func _on_spine_event(_sp, _as, entry, event) -> void:
	if state != State.ATTACK or event == null:
		return
	if entry.get_track_index() != 0:
		return
	if not event.has_method("get_data") or event.get_data() == null:
		return
	var ev_name: String = event.get_data().get_event_name()
	var anim := "jinzhan/fire%d" % _combo_stage
	if ev_name == "start":
		_lunge_active = true
		_lunge_start_time = entry.get_track_time()
		_lunge_speed = _lunge_distance(_combo_stage) / _lunge_duration(anim)
		_log("前冲开始: %s 速度=%.1f 时长=%.3f 轨道时间=%.3f" % [anim, _lunge_speed, _lunge_duration(anim), _lunge_start_time])
	elif ev_name == "end" and _lunge_active:
		_lunge_active = false
		_lunge_dur_cache[anim] = entry.get_track_time() - _lunge_start_time  # 记下实测时长，下次前冲速度就准了
		_log("前冲结束: %s 实测时长=%.3f 轨道时间=%.3f" % [anim, _lunge_dur_cache[anim], entry.get_track_time()])


## 该段连击的前冲距离（像素）
func _lunge_distance(stage: int) -> float:
	match stage:
		1:
			return melee_lunge_1
		2:
			return melee_lunge_2
		3:
			return melee_lunge_3
	return 0.0


## 前冲时长：优先用上次播放的实测值（start→end 真实间隔）；第一次播放没实测过用估值，
## 播过一次就自动校准（改动画后同理，从第二次播放起恢复精确）
func _lunge_duration(anim: String) -> float:
	if _lunge_dur_cache.has(anim):
		return maxf(0.03, _lunge_dur_cache[anim])
	return 0.15


## 进入蓄力（近战右键长按）：原地不动，jinzhan/attack 播一次，播完接 jinzhan/attack1 循环
## （2026-12-09 用户改：不再融合 attack+attack1，attack1 由完成事件接续）
func _enter_charge() -> void:
	state = State.CHARGE
	_set_base("jinzhan/attack", false)
	_log("状态: CHARGE (蓄力)")


## 蓄力中：站住不动；松开右键=释放蓄力攻击（jinzhan/attack2 播一次，播完回正常）
func _state_charge() -> void:
	velocity.x = 0.0
	if not is_on_floor():
		_enter_jumping()  # 蓄力时脚下塌了
		return
	if not Input.is_action_pressed("kick"):
		if _base_anim == "jinzhan/attack":
			# 起手（第一阶段）没播完就松开=取消蓄力，直接回上一个状态，不放 attack2（2026-12-09 用户改）
			_log("蓄力取消: 起手阶段松开")
			_enter_normal()
			return
		if _base_anim == "jinzhan/attack2":
			return  # 已切到 attack2，等完成事件回正常（防每帧重复触发刷屏）
		if not sprite.has_animation("jinzhan/attack2"):
			# attack2 还没在 Spine 里导出：提示并直接回正常，避免卡死在蓄力状态
			_log("警告: jinzhan/attack2 动画不存在，蓄力直接结束（请在 Spine 导出该动画）")
			_enter_normal()
			return
		_set_base("jinzhan/attack2", false, 0.0)  # 瞬间切换，不和起手动画平滑过渡
		_log("蓄力释放: attack2")


## ============ 钓鱼（F键，鱼竿专用） ============

## F键入口：三种情况——没在钓鱼=开始钓鱼；鱼护待机=重新抛竿；钓鱼中=收竿
func _on_fish_key() -> void:
	if state == State.FISHING:
		if _fish_phase == FishPhase.IDLE:
			_fish_cast()
		else:
			_exit_fishing()
	elif state == State.NORMAL and is_on_floor():
		_enter_fishing()


## 开始钓鱼：记住当前武器，切鱼竿，抛竿；显示钓鱼辅助UI
func _enter_fishing() -> void:
	_prev_weapon = sprite.current_weapon
	sprite.switch_weapon_to(6)  # 鱼竿
	_cancel_drag()
	state = State.FISHING
	if _fish_ui == null:
		var layer := CanvasLayer.new()
		layer.layer = 10
		add_child(layer)
		_fish_ui = FISHING_UI_SCRIPT.new()
		layer.add_child(_fish_ui)
	_fish_ui.visible = true
	_fish_ui.threshold = fish_escape_threshold
	_fish_cast()
	_log("状态: FISHING (开始钓鱼)")


## 抛竿：fishing_begin 播一次，完成后（动画回调里）接 fishing_loop 循环等鱼
func _fish_cast() -> void:
	_fish_phase = FishPhase.CAST
	_fish_bitten = false
	_clear_upper()
	_set_base("diaoyu/fishing_begin", false)
	_log("钓鱼: 抛竿")


## 收竿退出：切回钓鱼前的武器，回正常状态；隐藏钓鱼UI
func _exit_fishing() -> void:
	sprite.switch_weapon_to(_prev_weapon)
	_fish_phase = FishPhase.IDLE
	if _fish_ui != null:
		_fish_ui.visible = false
	_enter_normal()
	_log("钓鱼: 收竿")


## 钓鱼状态主逻辑：站住不动，按子阶段走
func _state_fishing(delta: float) -> void:
	velocity.x = 0.0  # 钓鱼时不能移动

	# 跳跃/翻滚=收竿退出
	if Input.is_action_just_pressed("ui_accept") or Input.is_action_just_pressed("roll"):
		_exit_fishing()
		return
	if not is_on_floor():
		_exit_fishing()  # 脚下塌了直接收竿
		return

	match _fish_phase:
		FishPhase.WAIT:
			_fish_ui.bitten = _fish_bitten  # 上钩闪烁提示
			_fish_ui.pulling = false
			# 等鱼上钩（随机时间；上钩提示小特效以后做）
			if not _fish_bitten:
				_fish_bite_timer -= delta
				if _fish_bite_timer <= 0.0:
					_fish_bitten = true
					_log("钓鱼: 鱼上钩了! 长按左键拉杆")
			# 鱼上钩后：长按左键开始拉扯
			elif Input.is_action_pressed("fire"):
				_fish_phase = FishPhase.PULL_BEGIN
				_fish_stamina = 1.0
				_fish_imbalance = 0.0
				_fish_force = 0.0
				_fish_force_target = 0.0
				_fish_force_timer = 0.0
				_set_base("diaoyu/fishing_deadlock_begin", false)
				_log("钓鱼: 拉杆!")
		FishPhase.PULL:
			_fish_ui.bitten = false
			_fish_ui.pulling = true
			_update_fish_struggle(delta)


## 拉扯阶段：鱼的随机力 vs 玩家的鼠标反向力
func _update_fish_struggle(delta: float) -> void:
	# 鱼的力：定时随机换方向和大小，平滑逼近目标（两个力都平滑变动）
	_fish_force_timer -= delta
	if _fish_force_timer <= 0.0:
		_fish_force_timer = fish_force_interval * randf_range(0.5, 1.5)
		_fish_force_target = randf_range(-1.0, 1.0) * fish_force_max
	_fish_force = lerpf(_fish_force, _fish_force_target, minf(1.0, fish_force_smooth * delta))

	# 玩家的力：按住左键，鼠标所在侧=拉力方向，鼠标距离=力大小（松开左键=不发力）
	var player_force := 0.0
	var mouse_dx: float = get_global_mouse_position().x - global_position.x
	if Input.is_action_pressed("fire"):
		player_force = clampf(mouse_dx / player_force_range, -1.0, 1.0)

	# 拉扯动画：鼠标在人物前方=loop1，后方=loop2（2026-12-06 用户定：按朝向的前后算，不按屏幕左右；
	# 中线附近保持当前，防来回切）
	if absf(mouse_dx) > 20.0:
		var want := "diaoyu/fishing_deadlock_loop1" if mouse_dx * face > 0 else "diaoyu/fishing_deadlock_loop2"
		if _base_anim != want:
			_set_base(want, true)

	# 合力：玩家要拉鱼的反方向才能抵消。失衡超阈值开始累计逃跑；保持平衡则消耗鱼体力
	var balance: float = _fish_force + player_force
	_fish_ui.balance = balance  # 力度条圆球位置
	_fish_ui.stamina = _fish_stamina  # 鱼体力数字
	if absf(balance) > fish_escape_threshold:
		_fish_imbalance += delta
		if _fish_imbalance >= fish_escape_time:
			_fish_escape()
	else:
		_fish_imbalance = maxf(0.0, _fish_imbalance - delta * 2.0)  # 恢复比累计快一点
		_fish_stamina -= fish_stamina_drain * delta
		if _fish_stamina <= 0.0:
			_fish_caught()


## 鱼钓上来了：播 deadlock_end（拉鱼），完成后（回调里）接 fish_idle 等待再抛
func _fish_caught() -> void:
	_fish_phase = FishPhase.CATCH
	_fish_bitten = false
	_set_base("diaoyu/fishing_deadlock_end", false)
	_log("钓鱼: 钓上来了!")


## 鱼逃跑：回 fish_idle，需要重新抛竿（逃跑表现/提示以后做）
func _fish_escape() -> void:
	_fish_phase = FishPhase.IDLE
	_fish_bitten = false
	_set_base("diaoyu/fish_idle", true)
	_log("钓鱼: 鱼跑了…按F重新抛竿")


## ============ 投掷拖拽（愤怒的小鸟式） ============

## 投掷的统一锚点：X=人物中心、Y=手部 point1 实时高度（2026-12-06 终版）。
## X 必须归零到人物中心——用 point1 时手一旦被动画甩到身后，
## 投掷向量的水平分量就带着身后偏移，和朝向相反（"又能朝后扔"）；
## Y 用 point1 高度——按下左键时与手部垂直统一
func _aim_origin() -> Vector2:
	return Vector2(global_position.x, _throw_origin().y)


## 拖拽向量 = 当前鼠标 - 统一锚点，长度钳在半径内。
## ⚠️ 投掷方向=拖拽方向（往哪拖往哪扔，2026-12-06 用户定，不再是愤怒的小鸟反向弹射）：
## 朝向=鼠标方向、瞄准骨骼=鼠标位置、弹道=拖拽方向，三者完全统一
func _drag_vector() -> Vector2:
	var d: Vector2 = get_global_mouse_position() - _aim_origin()
	if d.length() > throw_drag_radius:
		d = d.normalized() * throw_drag_radius
	return d


## 拖拽中的瞄准目标：直接跟随鼠标（2026-12-06 用户要求试试不反向——原来指向拖拽反方向=投掷方向）
## 水平位置不进入人物中心 ±throw_aim_dead_zone（按鼠标所在侧钳制，防 IK 穿帮；不再强制钳到投掷方向侧）
func _drag_aim_target() -> Vector2:
	var target: Vector2 = get_global_mouse_position()
	var dx: float = target.x - global_position.x
	if absf(dx) < throw_aim_dead_zone:
		var side := signf(dx) if dx != 0.0 else float(face)
		target.x = global_position.x + side * throw_aim_dead_zone
	return target


## 当前拖拽对应的投掷初速度：方向=拖拽反方向，力度=拖拽距离/半径（拖得越远飞得越远）
func _throw_velocity() -> Vector2:
	var v := _drag_vector()
	var dir: Vector2 = v.normalized() if v.length() >= 1.0 else Vector2(face, 0)
	var power: float = clampf(v.length() / throw_drag_radius, throw_min_power, 1.0)
	return dir * throw_max_speed * power


## 松开左键：结束拖拽，播放投掷动画（和其他武器共用 _fire 轨道机制），并生成抛物线弹道
func _throw_release() -> void:
	_dragging = false
	_clear_throw_preview()
	var vel := _throw_velocity()
	_fire()  # 投掷动画（2 号轨道、缓动0，和其他武器一样）
	_spawn_projectile(vel)
	# 锁定出手瞬间的朝向，保持 throw_face_hold 秒再恢复跟随鼠标（防止看着像向后扔）
	_throw_face = face
	_throw_face_hold_left = throw_face_hold
	# 记录出手瞬间的瞄准目标（含钳制），保持 throw_aim_hold 秒再恢复跟随鼠标
	_hold_aim_target = _drag_aim_target()
	_throw_aim_hold_left = throw_aim_hold
	_log("投掷! 初速度 %.0f" % vel.length())


## 取消拖拽（换武器/跳跃/翻滚等打断），不投掷
func _cancel_drag() -> void:
	_dragging = false
	_clear_throw_preview()


func _clear_throw_preview() -> void:
	if _throw_line != null:
		_throw_line.queue_free()
		_throw_line = null


## 拖拽中的弹道预览（愤怒的小鸟同款抛物线虚线）
func _update_throw_preview() -> void:
	if _throw_line == null:
		_throw_line = Line2D.new()
		_throw_line.width = 3.0
		_throw_line.default_color = Color(1.0, 1.0, 1.0, 0.7)
		get_parent().add_child(_throw_line)
		_throw_line.global_position = Vector2.ZERO
	var vel := _throw_velocity()
	var pos: Vector2 = _throw_origin()  # 出手点=手部 point1 骨骼实时位置
	var dt := 1.0 / 30.0
	var pts := PackedVector2Array()
	for i in 24:
		pts.append(pos)
		vel.y += gravity * dt  # 和投掷物用同一个重力，预览=真实弹道
		pos += vel * dt
	_throw_line.points = pts


## 投掷出手点：手部 point1 骨骼的实时全局位置（找不到骨骼时回退到胶囊中心）
func _throw_origin() -> Vector2:
	return sprite.bone_global_pos("point1", global_position + Vector2(0, -70))


func _spawn_projectile(vel: Vector2) -> void:
	var p = PROJECTILE_SCENE.instantiate()
	get_parent().add_child(p)
	p.setup(_throw_origin(), vel, self)


## ============ 轨道工具 ============

## 0 号轨道（下半身/全身），动画名自动补当前武器组前缀。
## mix >= 0 时覆盖融合缓动时长（0=瞬间切换，不融合）
func _set_base(anim: String, loop: bool, mix: float = -1.0) -> void:
	if not anim.contains("/"):
		anim = sprite.current_anim_group() + "/" + anim
	if _base_anim == anim:
		return
	_base_anim = anim
	if sprite.has_animation(anim):
		sprite.play_track(anim, loop, 0, mix)


## 1 号轨道（上半身持枪瞄准）
func _set_upper(anim: String, loop: bool) -> void:
	if not anim.contains("/"):
		anim = sprite.current_anim_group() + "/" + anim
	if _upper_anim == anim:
		return
	_upper_anim = anim
	if sprite.has_animation(anim):
		sprite.play_track(anim, loop, 1)


func _clear_upper() -> void:
	_upper_anim = ""
	sprite.clear_track(1, 0.15)


## 动画播完回调：驱动状态机流转
## ⚠️ spine-godot 的 animation_completed 对【循环动画】每次循环、以及【被替换淡出】的上一个动画都会发事件。
## 所以必须核对完成的是哪个动画，只认当前状态对应的那个——否则前一个动画（如 retrogression）
## 淡出时的完成事件会被误当成"翻滚播完"，把动作提前打断（2026-12-05 自动测试实锤的坑）
func _on_anim_completed(_sprite, _anim_state, entry) -> void:
	var track: int = entry.get_track_index()
	if track == 0:
		var anim := ""
		if entry.has_method("get_animation"):
			var a = entry.get_animation()
			if a != null:
				anim = a.get_name()
		match state:
			State.JUMP_UP:
				# 蓄力动画播完，这一刻才真正起跳
				if anim.ends_with("/jumpup"):
					velocity.y = -jump_velocity
					_enter_jumping()
			State.LAND:
				if anim.ends_with("/jumpdonwn1") or anim.ends_with("/jumpdonwn2"):
					_enter_normal()
			State.JUMPING:
				# 近战空中跳跃攻击播完且还在空中→回到 jumping 滞空姿势（停最后一帧）
				if anim == "jinzhan/jumping_attack" and not is_on_floor():
					_set_base("jumping", false)
			State.KICK:
				if anim == "gongyong/kick":
					_enter_normal()
			State.CROUCH:
				# 近战下蹲攻击播完回下蹲姿势（jinzhan/down 是循环动画，不发完成事件）
				if anim == "jinzhan/down_attack":
					_crouch_attacking = false
					_set_base("jinzhan/down", true)
			State.CHARGE:
				# attack 起手播完→接 attack1 循环蓄力；attack2 释放播完→回正常
				# （attack1 是循环动画，它的完成事件不匹配任何分支，安全）
				if anim == "jinzhan/attack":
					# 起手没播完就松开：attack2 已接管（瞬间切换），忽略它的完成事件
					if _base_anim != "jinzhan/attack2":
						_set_base("jinzhan/attack1", true)
				elif anim == "jinzhan/attack2":
					_enter_normal()
			State.ATTACK:
				# 只认当前段动画自己的完成事件（被连击升段替换掉的旧动画也发完成事件，不能理）
				if anim == "jinzhan/fire%d" % _combo_stage:
					# end 事件缺失的动画（当前 fire1 就没配）：位移持续到动画结束，
					# 按 start→动画结束 记实测时长，下次前冲速度就准了
					if _lunge_active:
						_lunge_active = false
						_lunge_dur_cache[anim] = entry.get_track_time() - _lunge_start_time
					_combo_stage = 0
					_combo_window = 0.0
					_enter_normal()
			State.ROLL:
				# 只认 roll 自己的完成事件：在地上回正常状态；被颠飞在空中则接 jumping
				# keep_air_time=true：保留翻滚期间累计的滞空时间，落地动画按总滞空选择
				if anim.ends_with("/roll"):
					if is_on_floor():
						_enter_normal()
					else:
						_enter_jumping(true)
			State.FISHING:
				# 钓鱼阶段流转：抛竿完→等鱼；拉杆起手完→拉扯循环；收鱼完→鱼护待机
				match _fish_phase:
					FishPhase.CAST:
						if anim == "diaoyu/fishing_begin":
							_fish_phase = FishPhase.WAIT
							_fish_bite_timer = randf_range(fish_bite_min, fish_bite_max)
							_set_base("diaoyu/fishing_loop", true)
							_log("钓鱼: 等待上钩…")
					FishPhase.PULL_BEGIN:
						if anim == "diaoyu/fishing_deadlock_begin":
							_fish_phase = FishPhase.PULL
							var mdx: float = get_global_mouse_position().x - global_position.x
							# 鼠标在人物前方=loop1，后方=loop2（按朝向算）
							_set_base("diaoyu/fishing_deadlock_loop1" if mdx * face > 0 else "diaoyu/fishing_deadlock_loop2", true)
					FishPhase.CATCH:
						if anim == "diaoyu/fishing_deadlock_end":
							_fish_phase = FishPhase.IDLE
							_set_base("diaoyu/fish_idle", true)
							_log("钓鱼: 收获入护，按F再抛一竿")
	elif track == 2:
		# 开火叠加层播完：清零播放标记（连发武器下一帧自动补下一发），并清掉轨道避免残留最后一帧
		# ⚠️ 只处理真实开火动画：clear_track 会播一个名为 <empty> 的占位动画，
		# 它的完成事件会再次触发这里——不拦住就变成"清空→完成→再清空"的无限循环（2026-12-05 自动测试实锤）
		# ⚠️ 还必须核对动画名（2026-12-07 三连击失效的根因）：被打断的旧动画（如三连击中
		# 被fire2替换的fire1）也会发完成事件，不核对就会把刚开播的新动画误清掉
		var fire_anim := ""
		if entry.has_method("get_animation"):
			var fa = entry.get_animation()
			if fa != null:
				fire_anim = fa.get_name()
		if fire_anim != "<empty>" and fire_anim == _track2_anim:
			_track2_anim = ""
			_fire_playing = false
			# 长枪（changqiang组）开火结束→持枪动作平滑过渡（2026-12-08 用户要求，gun_fire_end_mix 可调）；
			# 其他武器（近战三连击等）仍瞬间清空（无过渡，2026-12-07 用户要求）
			var end_mix := 0.0
			if sprite.current_anim_group() == "changqiang":
				end_mix = gun_fire_end_mix
			sprite.clear_track(2, end_mix)


func _log(msg: String) -> void:
	if debug_log:
		print(msg)
