## player.gd
## 横版角色控制器 + 手枪（duanqiang）动作状态机。
## 手感参数全部 @export 暴露在检查器（点 Player 节点，右侧直接改，不用动代码）。
##
## 规则（用户定）：
## - 朝向跟鼠标：鼠标在人物左=朝左，右=朝右；瞄准骨骼 miaozhun 转向鼠标
## - 待机：gongyong/idledown + duanqiang/attack 融合
## - 朝鼠标方向移动（前进）：gongyong/rundown + duanqiang/attack，速度 forward_speed
## - 背对鼠标方向移动（后退）：gongyong/retrogression + duanqiang/attack，速度 backward_speed
## - 跳跃：duanqiang/jumpup（蓄力）→ 播完才真正起跳 → duanqiang/jumping（滞空停最后一帧，
##   空中不做任何融合，只有移动物理）→ 落地按滞空时间接 jumpdonwn1(<1s)/jumpdonwn2(>=1s) → 回正常状态
## - 左键开火：duanqiang/fire 叠加（仅待机/移动，缓动0）
## - 右键踢腿：gongyong/kick + duanqiang/attack 融合
## - Shift 翻滚：duanqiang/roll，方向=移动方向（非鼠标）；离地则转 jumping 逻辑
## - CapsLock 奔跑：duanqiang/runfast，方向=移动方向；离地转 jumping；翻滚/跳跃/开火可打断

extends CharacterBody2D

## 前进速度（朝鼠标方向移动，像素/秒）
@export var forward_speed := 400.0
## 后退速度（背对鼠标方向移动，像素/秒）
@export var backward_speed := 250.0
## 跳跃力度（越大跳得越高）
@export var jump_velocity := 800.0
## 重力倍率（>1 下落更快更干脆，<1 更飘）
@export var gravity_scale := 1.6
## 下落加重倍率（只在下落阶段额外生效，1=不加重；>1 落得更快，跳跃上升段不受影响）
@export var fall_multiplier := 1.8
## 翻滚速度（像素/秒）
@export var roll_speed := 600.0
## 快速奔跑速度（像素/秒）
@export var fast_speed := 600.0
## 打印状态切换日志（调试时打开，平时关掉）
@export var debug_log := true

enum State { NORMAL, JUMP_UP, JUMPING, LAND, ROLL, RUNFAST, KICK }

@onready var sprite = $SpineSprite

var gravity: float = ProjectSettings.get_setting("physics/2d/default_gravity")

var state: State = State.NORMAL
var face := 1                  # 朝向：1=右 -1=左（正常状态下跟鼠标）
var roll_dir := 1              # 翻滚方向（进入翻滚时锁定）
var air_time := 0.0            # 滞空时间（决定落地用哪个动画）
var _base_anim := ""           # 0 号轨道当前动画（避免每帧重播）
var _upper_anim := ""          # 1 号轨道当前动画


func _ready() -> void:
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
	elif Input.is_action_just_pressed("switch_weapon_down"):
		sprite.switch_weapon(1)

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
			velocity.x = 0.0  # 起跳蓄力时站住
		State.JUMPING:
			_state_jumping(dir, delta)
		State.LAND:
			velocity.x = 0.0  # 落地缓冲时站住
		State.ROLL:
			_state_roll()
		State.RUNFAST:
			_state_runfast(dir)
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
	elif Input.is_action_pressed("runfast") and dir != 0 and is_on_floor():
		_enter_runfast()
	elif Input.is_action_just_pressed("kick") and is_on_floor():
		_enter_kick()
	elif not is_on_floor():
		_enter_jumping()  # 走出平台边缘自然下落

	# 开火：只在待机/移动时融合，其他动作不融合
	if Input.is_action_just_pressed("fire") and state == State.NORMAL:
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
	# 空中保持移动，但动画只有 jumping，不做任何融合（跑步/攻击都不叠加）
	if dir != 0:
		var forward = (dir * face) > 0
		velocity.x = dir * (forward_speed if forward else backward_speed)
	else:
		velocity.x = 0.0
	# 起跳瞬间地板检测有延迟，加 0.15 秒宽限，防止刚离地就误判落地
	if is_on_floor() and air_time > 0.15:
		_enter_land()


func _state_roll() -> void:
	velocity.x = roll_dir * roll_speed
	if not is_on_floor():
		_enter_jumping()


func _state_runfast(dir: float) -> void:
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
	# 松开 CapsLock 或停止移动，回到正常状态
	if dir == 0 or not Input.is_action_pressed("runfast"):
		_enter_normal()
		return
	if not is_on_floor():
		_enter_jumping()


## ============ 状态进入 ============

func _enter_normal() -> void:
	state = State.NORMAL
	_set_upper("attack", true)
	_log("状态: NORMAL")


func _enter_jumpup() -> void:
	state = State.JUMP_UP
	air_time = 0.0
	_clear_upper()
	_set_base("jumpup", false)
	_log("状态: JUMP_UP")


func _enter_jumping() -> void:
	state = State.JUMPING
	air_time = 0.0  # 滞空计时从真正离地这一刻开始
	_clear_upper()
	_set_base("jumping", false)  # 播一次后停在最后一帧
	_log("状态: JUMPING")


func _enter_land() -> void:
	state = State.LAND
	# 滞空时间 <1s 用 jumpdonwn1，>=1s 用 jumpdonwn2
	_set_base("jumpdonwn1" if air_time < 1.0 else "jumpdonwn2", false)
	_log("状态: LAND (滞空 %.2fs)" % air_time)


func _enter_roll(dir: float) -> void:
	state = State.ROLL
	# 翻滚方向=当前移动方向；站着没动就用朝向
	roll_dir = int(sign(dir)) if dir != 0 else face
	_clear_upper()
	_set_base("roll", false)
	_log("状态: ROLL (方向 %d)" % roll_dir)


func _enter_runfast() -> void:
	state = State.RUNFAST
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
	var anim = sprite.current_anim_group() + "/fire"
	if sprite.has_animation(anim):
		sprite.play_track(anim, false, 2, 0.0)
		_log("开火!")


## ============ 轨道工具 ============

## 0 号轨道（下半身/全身），动画名自动补当前武器组前缀
func _set_base(anim: String, loop: bool) -> void:
	if not anim.contains("/"):
		anim = sprite.current_anim_group() + "/" + anim
	if _base_anim == anim:
		return
	_base_anim = anim
	if sprite.has_animation(anim):
		sprite.play_track(anim, loop, 0)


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
func _on_anim_completed(_sprite, _anim_state, entry) -> void:
	var track: int = entry.get_track_index()
	if track == 0:
		match state:
			State.JUMP_UP:
				# 蓄力动画播完，这一刻才真正起跳
				velocity.y = -jump_velocity
				_enter_jumping()
			State.LAND, State.KICK, State.ROLL:
				_enter_normal()
	elif track == 2:
		# 开火叠加层播完就清掉，避免残留最后一帧
		sprite.clear_track(2, 0.1)


func _log(msg: String) -> void:
	if debug_log:
		print(msg)
