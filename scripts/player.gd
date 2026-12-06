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
## 打印状态切换日志（调试时打开，平时关掉）
@export var debug_log := true

enum State { NORMAL, JUMP_UP, JUMPING, LAND, ROLL, RUNFAST, KICK }

@onready var sprite = $SpineSprite

## 投掷物场景（占位弹道，战斗闭环时扩展伤害）
const PROJECTILE_SCENE := preload("res://scenes/projectile.tscn")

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


func _ready() -> void:
	floor_snap_length = floor_snap  # 贴地吸附：防高速滚过瓦片凹凸被颠飞（默认仅 1px）
	_register_input_actions()
	sprite.animation_completed.connect(_on_anim_completed)


## 注册额外输入动作（开火=左键 / 踢腿=右键 / 翻滚=Shift / 奔跑=CapsLock）
## 用代码注册而不用输入映射表，避免键位码写错；以后要做键位设置界面再挪过去
func _register_input_actions() -> void:
	_add_mouse_action("fire", MOUSE_BUTTON_LEFT)
	_add_mouse_action("kick", MOUSE_BUTTON_RIGHT)
	_add_key_action("roll", KEY_SHIFT)
	_add_key_action("runfast", KEY_CAPSLOCK)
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
	# 武器切换：滚轮上=上一把，滚轮下=下一把
	if Input.is_action_just_pressed("switch_weapon_up"):
		sprite.switch_weapon(-1)
		_refresh_upper_on_switch()
		_cancel_drag()  # 换武器时取消正在进行的拖拽投掷
	elif Input.is_action_just_pressed("switch_weapon_down"):
		sprite.switch_weapon(1)
		_refresh_upper_on_switch()
		_cancel_drag()

	# 投掷拖拽（仅投掷武器）：按住左键开始拖拽，圆心=手部 point1 骨骼实时位置（跟随人物移动）；
	# 松开左键才投掷。跳跃/翻滚/奔跑等离开正常状态时取消拖拽
	# 拖拽开始也受开火CD限制：CD 没走完按左键不进入拖拽（防止疯狂连扔）
	# ⚠️ 用 is_action_pressed 而不是 just_pressed：拖拽中掉落/落地后左键还按着，
	# 回到正常状态时自动恢复瞄准拖拽（2026-12-06 用户反馈：掉下台阶起身后瞄准没了）
	if not _dragging and Input.is_action_pressed("fire") and sprite.current_is_throw() and state == State.NORMAL and _fire_cd_left <= 0.0:
		_dragging = true
	if _dragging and state != State.NORMAL:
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

	# 朝向跟鼠标（翻滚/奔跑期间除外，那两种状态用移动方向）；
	# 拖拽投掷期间朝向=鼠标方向（和其他武器同一逻辑，2026-12-06 用户定）；
	# 出手后锁定朝向 throw_face_hold 秒，防止松手瞬间跟随鼠标翻转（看着像向后扔）
	if state != State.ROLL and state != State.RUNFAST:
		if _dragging:
			# 拖拽期间朝向=鼠标方向（和其他武器同一逻辑：鼠标在左朝左、在右朝右）
			var drag_mx: float = get_global_mouse_position().x - global_position.x
			if absf(drag_mx) > 2.0:
				face = 1 if drag_mx > 0 else -1
			# 鼠标正好压在中线上：保持当前朝向不变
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
	if state == State.NORMAL or state == State.KICK:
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

	if Input.is_action_just_pressed("ui_accept") and is_on_floor():
		_enter_jumpup()
	elif Input.is_action_just_pressed("roll") and is_on_floor():
		_enter_roll(dir)
	elif Input.is_action_just_pressed("runfast") and dir != 0 and is_on_floor():
		_enter_runfast()
	elif Input.is_action_just_pressed("kick") and is_on_floor():
		_enter_kick()
	elif not is_on_floor():
		_enter_jumping()  # 走出平台边缘自然下落

	# 开火：只在待机/移动时融合，其他动作不融合
	# 连发武器（冲锋枪）：长按左键，上一发动画播完立刻补下一发（_fire_playing 防每帧重播）
	# 投掷武器：走拖拽流程（按住拖拽、松开投掷），不走这里的普通开火
	# 单发武器（其他）：单击一次打一发
	# 所有武器都受开火CD限制（每把独立，cd_xxx 参数可调）
	var want_fire := false
	if _fire_cd_left <= 0.0:
		if sprite.current_fire_auto():
			want_fire = Input.is_action_pressed("fire") and not _fire_playing
		elif sprite.current_is_throw():
			want_fire = false
		else:
			want_fire = Input.is_action_just_pressed("fire")
	if want_fire and state == State.NORMAL:
		_fire()


## 正常状态的移动：返回水平速度，并同步下半身动画
## 待机/移动动画按武器表读取（投掷武器= touzhi/idle、gongyong/run，其余默认 gongyong 系列）
func _normal_move(dir: float) -> float:
	if dir == 0:
		_set_base(sprite.current_idle_anim(), true)
		return 0.0
	var forward = (dir * face) > 0  # 移动方向与鼠标朝向一致=前进，相反=后退
	_set_base(sprite.current_move_anim(forward), true)
	return dir * (forward_speed if forward else backward_speed)


func _state_jumping(dir: float, delta: float) -> void:
	air_time += delta
	# 空中保持移动，用空中速度（可调跳跃距离）；动画只有 jumping，不做任何融合
	if dir != 0:
		var forward = (dir * face) > 0
		velocity.x = dir * (air_forward_speed if forward else air_backward_speed)
	else:
		velocity.x = 0.0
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
	_set_upper(sprite.current_attack_anim(), true)
	_log("状态: NORMAL")


## 换武器后刷新上半身动画：正常状态下立即换到新武器的攻击动画
func _refresh_upper_on_switch() -> void:
	if state == State.NORMAL:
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
	_log("状态: KICK")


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
			State.KICK:
				if anim == "gongyong/kick":
					_enter_normal()
			State.ROLL:
				# 只认 roll 自己的完成事件：在地上回正常状态；被颠飞在空中则接 jumping
				# keep_air_time=true：保留翻滚期间累计的滞空时间，落地动画按总滞空选择
				if anim.ends_with("/roll"):
					if is_on_floor():
						_enter_normal()
					else:
						_enter_jumping(true)
	elif track == 2:
		# 开火叠加层播完：清零播放标记（连发武器下一帧自动补下一发），并清掉轨道避免残留最后一帧
		# ⚠️ 只处理真实开火动画：clear_track 会播一个名为 <empty> 的占位动画，
		# 它的完成事件会再次触发这里——不拦住就变成"清空→完成→再清空"的无限循环（2026-12-05 自动测试实锤）
		var fire_anim := ""
		if entry.has_method("get_animation"):
			var fa = entry.get_animation()
			if fa != null:
				fire_anim = fa.get_name()
		if fire_anim != "<empty>":
			_fire_playing = false
			sprite.clear_track(2, 0.1)


func _log(msg: String) -> void:
	if debug_log:
		print(msg)
