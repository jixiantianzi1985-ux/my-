extends Camera2D
## 震屏（2026-12-20）：战斗命中时由怪物 take_hit 调 shake(强度)。
## 抖动画在 Camera2D.offset 上：PhantomCamera 每帧只写 transform（位置/旋转），不碰 offset，两者叠加互不冲突。

## 朝向一侧多看多少世界像素。设为 0 时居中跟随。
@export_range(0.0, 640.0, 16.0) var look_distance := 384.0
## 转身时视野移向另一边的缓动时间常数。走路和跳跃的阻尼在 PhantomCamera2D 上调。
@export_range(0.01, 0.6, 0.01) var turn_time := 0.16
## 抖动衰减速度，越大停得越快。
@export var shake_decay := 6.0
## 抖动强度上限（像素）。
@export var shake_max := 30.0

@onready var follow := get_node_or_null("../PhantomCamera2D") as PhantomCamera2D
@onready var actor := get_node_or_null("../Player")

var _shake_left := 0.0  # 当前剩余抖动强度（像素）


func _ready() -> void:
	# 地图已把玩家放到出生点。第一帧先对齐，避免过场接入时闪过地图左端。
	if follow and not follow.tween_on_load and follow.follow_target:
		global_position = follow.follow_target.global_position + follow.follow_offset
		force_update_scroll()
		follow.ready.connect(follow.teleport_position, CONNECT_ONE_SHOT)


func _physics_process(delta: float) -> void:
	# 直接读角色朝向，站立转身和倒退瞄准时也能看见目标。过场切走跟随对象后让出控制。
	if not is_current() or not follow or not actor or follow.follow_target != actor:
		return
	var target_x: float = actor.face * look_distance
	follow.follow_offset.x = lerpf(follow.follow_offset.x, target_x, 1.0 - exp(-delta / turn_time))


## 触发/叠加震屏：取较大值，可重复调用
func shake(strength: float) -> void:
	_shake_left = clampf(maxf(_shake_left, strength), 0.0, shake_max)


func _process(delta: float) -> void:
	if _shake_left <= 0.05:
		if offset != Vector2.ZERO:
			offset = Vector2.ZERO
		_shake_left = 0.0
		return
	offset = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * _shake_left
	_shake_left *= exp(-shake_decay * delta)  # 指数衰减：先猛后柔
