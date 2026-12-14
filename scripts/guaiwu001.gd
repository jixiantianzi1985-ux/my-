extends CharacterBody2D

## guaiwu001 怪物状态机（2026-12-14）
## 状态：待机 IDLE / 巡逻移动 MOVE / 攻击 ATTACK / 受击 HIT / 死亡 DEAD
## 行为：平时 待机↔巡逻 交替；玩家在 notice_range 内时朝玩家走；水平距离 <= attack_range 时攻击
## 受击接口 take_hit(weapon_id, damage, source_x)：
##   近战三连击(jinzhan)→hit1  踢腿(kick)/来福枪(laifu)→hit2  狙击枪(juji)→hit3
##   手枪(shouqiang)/机枪(jiqiang)→只闪白不打断动作
## Spine 注意：必须 set_update_mode(Manual) + 每帧 update_skeleton，否则和引擎自动推进叠加=2倍速

@export var move_speed := 80.0         # 移动速度（像素/秒）
@export var max_hp := 100              # 生命值
@export var idle_wait_min := 1.5       # 待机最短秒数
@export var idle_wait_max := 3.5       # 待机最长秒数
@export var move_time_min := 1.0       # 单次巡逻最短秒数
@export var move_time_max := 3.0       # 单次巡逻最长秒数
@export var notice_range := 320.0      # 发现玩家的水平距离（发现后朝玩家走）
@export var attack_range := 90.0       # 攻击触发的水平距离
@export var attack_cd := 1.5           # 攻击冷却秒数
@export var attack_damage := 10        # 攻击伤害（2026-12-14 玩家受伤系统）
@export var attack_hit_time := 0.3     # 攻击动画播到第几秒时判定命中（出手时机）
@export var attack_hit_range := 120.0  # 命中判定的水平距离（必须比 attack_range 大，玩家可能后退）
@export var attack_hit_height := 100.0 # 命中判定的垂直容差
@export var knockback_jinzhan := 150.0 # 被近战命中的击退速度（像素/秒，hit1 前 kb_frames_hit1 帧内匀速位移）
@export var knockback_kick := 200.0    # 被踢腿命中的击退速度（hit2 前 kb_frames_hit2 帧内）
@export var knockback_laifu := 260.0   # 被来福枪命中的击退速度（hit2 前 kb_frames_hit2 帧内）
@export var knockback_juji := 400.0    # 被狙击枪命中的击退速度（hit3 前 kb_frames_hit3 帧内）
@export var kb_frames_hit1 := 10.0     # hit1 击退位移的帧数范围（0~N帧，30帧/秒，2026-12-14 用户定）
@export var kb_frames_hit2 := 10.0     # hit2 击退位移的帧数范围（来福枪/踢腿共用）
@export var kb_frames_hit3 := 15.0     # hit3 击退位移的帧数范围（狙击枪）
@export var knockback_dead := 200.0    # 死亡击飞初速度（死亡保持摩擦减速模式）
@export var knockback_friction := 800.0 # 死亡击飞摩擦（每秒减速多少，越大停得越快）
@export var gravity_scale := 1.0
@export var sprite_faces_left := true  # spine 原图是否面朝左（和主角同规则）
@export var debug_log := true

enum State { IDLE, MOVE, ATTACK, HIT, DEAD }
const HIT_ANIMS := ["hit1", "hit2", "hit3"]

var _state: int = State.IDLE
var _dir := -1                # 朝向/移动方向：-1=左 1=右
var _hp := 0
var _wait_left := 0.0         # 当前状态剩余秒数（待机等待/巡逻时长）
var _attack_cd_left := 0.0
var _attack_hit_done := false  # 本次攻击是否已判定过命中（每次 _enter_attack 重置）
var _flash_left := 0.0        # 闪白剩余秒数
var _player: Node2D = null
## 击退位移（2026-12-14 用户定）：受击动画前 N 帧内匀速位移，过了窗口立刻停
var _kb_dir := 0.0            # 击退方向（-1左/1右）
var _kb_speed := 0.0          # 击退速度（像素/秒，窗口内匀速）
var _kb_window := 0.0         # 击退窗口（秒）=帧数÷30
const SPINE_FPS := 30.0       # Spine 动画帧率（帧数↔秒换算用）

@onready var sprite: SpineSprite = $SpineSprite


func _ready() -> void:
	_hp = max_hp
	# ⚠️ 必须设 Manual：否则引擎自动推进 + 脚本 update_skeleton 双重推进，动画 2 倍速播放
	# （2026-12-14 诊断实锤：击退窗口内轨道时间每物理帧走 1/30 秒=2倍速）
	sprite.set_update_mode(SpineConstant.UpdateMode_Manual)
	add_to_group("monster")
	if not sprite.animation_completed.is_connected(_on_anim_completed):
		sprite.animation_completed.connect(_on_anim_completed)
	_player = get_tree().get_first_node_in_group("player")
	_enter_idle()
	_log("怪物就位 hp=%d" % _hp)


## Spine 手动驱动 + 闪白计时
func _process(delta: float) -> void:
	sprite.update_skeleton(delta)
	if _flash_left > 0.0:
		_flash_left -= delta
		sprite.modulate = Color(4, 4, 4, 1) if _flash_left > 0.0 else Color.WHITE


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y += ProjectSettings.get_setting("physics/2d/default_gravity", 980) * gravity_scale * delta
	if _attack_cd_left > 0.0:
		_attack_cd_left -= delta

	match _state:
		State.IDLE:
			velocity.x = 0.0
			_wait_left -= delta
			if _try_attack_player():
				pass
			elif _player_in_sight():
				# 发现玩家：朝玩家方向走
				_dir = signf(_player.global_position.x - global_position.x)
				if _dir == 0.0:
					_dir = 1.0
				_enter_move()
			elif _wait_left <= 0.0:
				_dir = -1.0 if randf() < 0.5 else 1.0
				_enter_move()
		State.MOVE:
			velocity.x = _dir * move_speed
			_wait_left -= delta
			if _try_attack_player():
				pass
			elif is_on_wall():
				_dir = -_dir
				_apply_facing()
			elif _wait_left <= 0.0 and not _player_in_sight():
				_enter_idle()
			elif _player_in_sight():
				# 追玩家时持续刷新巡逻时长，不触发随机停下
				_dir = signf(_player.global_position.x - global_position.x)
				if _dir == 0.0:
					_dir = 1.0
				_apply_facing()
		State.ATTACK:
			velocity.x = 0.0
			# 攻击动画播到 attack_hit_time 秒时判定一次命中（2026-12-14 玩家受伤系统）
			if not _attack_hit_done:
				var entry = sprite.get_animation_state().get_track(0)
				var t: float = entry.get_track_time() if entry != null else 0.0
				if t >= attack_hit_time:
					_attack_hit_done = true
					_try_hit_player()
		State.HIT:
			# 受击击退：动画前 N 帧内匀速位移，过窗口立刻停（2026-12-14 用户定）
			if _kb_speed > 0.0:
				var entry = sprite.get_animation_state().get_track(0)
				var t: float = entry.get_track_time() if entry != null else 999.0
				velocity.x = _kb_dir * _kb_speed if t <= _kb_window else 0.0
			else:
				velocity.x = 0.0
		State.DEAD:
			# 死亡击飞：摩擦衰减到停
			velocity.x = move_toward(velocity.x, 0.0, knockback_friction * delta)

	move_and_slide()


## ============ 对外接口 ============

## 受击入口（战斗系统调用）：weapon_id=武器代号（jinzhan/laifu/juji/shouqiang/jiqiang/touzhi 等）
## source_x=攻击者的世界x坐标（算击退方向用；不传则用玩家位置）
func take_hit(weapon_id: String, damage: int = 10, source_x: Variant = null) -> void:
	if _state == State.DEAD:
		return
	_hp -= damage
	_flash_left = 0.12  # 所有命中都闪白
	# 击退方向=远离攻击者；攻击者和自己同x时朝背后飞
	var sx: float = global_position.x
	if source_x != null:
		sx = float(source_x)
	elif _player != null:
		sx = _player.global_position.x
	var push_dir := signf(global_position.x - sx)
	if push_dir == 0.0:
		push_dir = -float(_dir)
	# 面向攻击者（2026-12-14 用户要求：被打时必然面向玩家）
	_dir = -int(push_dir)
	_apply_facing()
	_log("受击 weapon=%s damage=%d hp=%d" % [weapon_id, damage, _hp])
	if _hp <= 0:
		velocity.x = push_dir * knockback_dead  # 死亡击飞（2026-12-14）
		_enter_dead()
		return
	match weapon_id:
		"jinzhan":
			_set_knockback(push_dir, knockback_jinzhan, kb_frames_hit1)  # hit1 前10帧位移
			_enter_hit("hit1")
		"kick":
			_set_knockback(push_dir, knockback_kick, kb_frames_hit2)     # hit2 前10帧位移
			_enter_hit("hit2")
		"laifu":
			_set_knockback(push_dir, knockback_laifu, kb_frames_hit2)    # hit2 前10帧位移
			_enter_hit("hit2")
		"juji":
			_set_knockback(push_dir, knockback_juji, kb_frames_hit3)     # hit3 前15帧位移
			_enter_hit("hit3")
		"shouqiang", "jiqiang":
			pass  # 只闪白，不打断当前动作
		_:
			_set_knockback(push_dir, knockback_jinzhan, kb_frames_hit1)
			_enter_hit("hit1")


## 设置击退位移窗口：方向×速度，在受击动画前 frames 帧内生效（HIT 状态物理帧里读取）
func _set_knockback(dir: float, speed: float, frames: float) -> void:
	_kb_dir = dir
	_kb_speed = speed
	_kb_window = frames / SPINE_FPS


func is_dead() -> bool:
	return _state == State.DEAD


## 当前 0 号轨道在播的动画名（调试/测试用）
func _base_anim() -> String:
	var entry = sprite.get_animation_state().get_track(0)
	if entry == null:
		return ""
	return entry.get_animation().get_name()


## ============ 内部状态 ============

func _enter_idle() -> void:
	_state = State.IDLE
	_wait_left = randf_range(idle_wait_min, idle_wait_max)
	velocity.x = 0.0
	_play("idle", true)
	_apply_facing()


func _enter_move() -> void:
	_state = State.MOVE
	_wait_left = randf_range(move_time_min, move_time_max)
	_play("move", true)
	_apply_facing()


func _enter_attack() -> void:
	_state = State.ATTACK
	_attack_cd_left = attack_cd
	_attack_hit_done = false  # 本次攻击还没判定命中
	velocity.x = 0.0
	_play("attack", false)
	_apply_facing()
	_log("攻击!")


## 攻击命中判定（动画播到 attack_hit_time 时调用）：只打身前那一侧的玩家
## 玩家翻滚无敌/受击后无敌时 take_damage 自动免疫（2026-12-14）
func _try_hit_player() -> void:
	if _player == null or not _player.has_method("take_damage"):
		return
	if _player.has_method("is_dead") and _player.is_dead():
		return
	var dx: float = _player.global_position.x - global_position.x
	if absf(dx) > 5.0 and signf(dx) != _dir:
		return  # 玩家在身后，打不到
	if absf(dx) <= attack_hit_range and absf(_player.global_position.y - global_position.y) <= attack_hit_height:
		_log("命中玩家! damage=%d" % attack_damage)
		_player.take_damage(attack_damage, global_position.x)


func _enter_hit(anim: String) -> void:
	_state = State.HIT
	# velocity.x 不用管：HIT 状态物理帧里按击退窗口（_set_knockback 设置的参数）每帧计算
	_play(anim, false)


func _enter_dead() -> void:
	_state = State.DEAD
	# 不清 velocity.x：死亡击飞速度由 take_hit 设置，DEAD 状态物理帧里按摩擦衰减（2026-12-14 修复击飞被清零）
	_play("dead", false)
	_log("死亡")


## 玩家在攻击距离内且冷却好 → 转身攻击，返回是否进入了攻击
func _try_attack_player() -> bool:
	if _player == null or _attack_cd_left > 0.0:
		return false
	if _player.has_method("is_dead") and _player.is_dead():
		return false  # 玩家已死，不攻击
	var dx: float = _player.global_position.x - global_position.x
	var dy: float = absf(_player.global_position.y - global_position.y)
	if absf(dx) <= attack_range and dy <= 80.0:
		_dir = signf(dx)
		if _dir == 0.0:
			_dir = 1.0
		_enter_attack()
		return true
	return false


func _player_in_sight() -> bool:
	if _player == null:
		return false
	var dx: float = absf(_player.global_position.x - global_position.x)
	var dy: float = absf(_player.global_position.y - global_position.y)
	return dx <= notice_range and dy <= 120.0


func _play(anim: String, loop: bool) -> void:
	if sprite.get_skeleton().get_data().find_animation(anim) == null:
		push_warning("guaiwu001 缺少动画: " + anim)
		return
	sprite.get_animation_state().set_animation(anim, loop, 0)


## 朝向镜像（和主角同一规则：原图朝左时，向右走 scale.x 取负）
func _apply_facing() -> void:
	var sx: float = absf(sprite.scale.x)
	if sx < 0.001:
		sx = 1.0
	var face_right := _dir > 0.0
	if sprite_faces_left:
		sprite.scale.x = -sx if face_right else sx
	else:
		sprite.scale.x = sx if face_right else -sx


## 动画播完回调：只认当前状态对应的动画（spine-godot 会给被替换的旧动画也发完成事件）
func _on_anim_completed(_sp: SpineSprite, _state_obj, entry) -> void:
	var anim: String = entry.get_animation().get_name()
	if _state == State.ATTACK and anim == "attack":
		_enter_idle()
	elif _state == State.HIT and anim in HIT_ANIMS:
		_enter_idle()


func _log(msg: String) -> void:
	if debug_log:
		print("[Guaiwu001] %s" % msg)
