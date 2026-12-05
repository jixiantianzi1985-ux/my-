## player.gd
## 横版角色控制器 + 手枪（duanqiang）动作状态机。
## 手感参数全部 @export 暴露在检查器（点 Player 节点，右侧直接改，不用动代码）。
##
## 规则（用户定）：
## - 朝向跟鼠标：鼠标在人物左=朝左，右=朝右；瞄准骨骼 miaozhun 转向鼠标
## - 待机：gongyong/idledown + duanqiang/attack 融合
## - 朝鼠标方向移动（前进）：gongyong/rundown + duanqiang/attack，速度 forward_speed
## - 背对鼠标方向移动（后退）：gongyong/retrogression + duanqiang/attack，速度 backward_speed
## - 跳跃：jumpup（蓄力，蓄力期间保持当前移动速度）→ 播完才真正起跳 → jumping（滞空停最后一帧，
##   空中不做任何融合，只有移动物理）→ 落地按滞空时间接 jumpdonwn1(<land_anim_threshold)/jumpdonwn2(>=land_anim_threshold) → 回正常状态
## - 左键开火：动画名按武器 WEAPONS 映射，叠加在 2 号轨道（仅待机/移动，缓动0）；
##   冲锋枪（auto=true）长按连发——按住不放，上一发播完自动补下一发；其他武器单击单发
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
## 打印状态切换日志（调试时打开，平时关掉）
@export var debug_log := true

enum State { NORMAL, JUMP_UP, JUMPING, LAND, ROLL, RUNFAST, KICK }

@onready var sprite = $SpineSprite

var gravity: float = ProjectSettings.get_setting("physics/2d/default_gravity")

var state: State = State.NORMAL
var face := 1                  # 朝向：1=右 -1=左（正常状态下跟鼠标）
var roll_dir := 1              # 翻滚方向（进入翻滚时锁定）
var air_time := 0.0            # 滞空时间（决定落地用哪个动画）
var _runfast_no_dir := 0.0     # 奔跑中方向键全松开的累计时长（超过宽限才退出奔跑）
var _base_anim := ""           # 0 号轨道当前动画（避免每帧重播）
var _upper_anim := ""          # 1 号轨道当前动画
var _fire_playing := false     # 开火动画正在播放中（连发武器用它判断何时补下一发）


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
	elif Input.is_action_just_pressed("switch_weapon_down"):
		sprite.switch_weapon(1)
		_refresh_upper_on_switch()

	var dir := Input.get_axis("move_left", "move_right")

	# 朝向跟鼠标（翻滚/奔跑期间除外，那两种状态用移动方向）
	if state != State.ROLL and state != State.RUNFAST:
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
	if state == State.NORMAL or state == State.KICK:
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
	# 单发武器（其他）：单击一次打一发
	var want_fire: bool
	if sprite.current_fire_auto():
		want_fire = Input.is_action_pressed("fire") and not _fire_playing
	else:
		want_fire = Input.is_action_just_pressed("fire")
	if want_fire and state == State.NORMAL:
		_fire()


## 正常状态的移动：返回水平速度，并同步下半身动画
func _normal_move(dir: float) -> float:
	if dir == 0:
		_set_base("gongyong/idledown", true)
		return 0.0
	var forward = (dir * face) > 0  # 移动方向与鼠标朝向一致=前进，相反=后退
	_set_base("gongyong/rundown" if forward else "gongyong/retrogression", true)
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
	if Input.is_action_just_pressed("fire"):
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
	_log("开火! (%s)" % anim)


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
