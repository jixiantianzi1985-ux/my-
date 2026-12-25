extends Camera2D
## 震屏（2026-12-20）：战斗命中时由怪物 take_hit 调 shake(强度)。
## 抖动画在 Camera2D.offset 上：PhantomCamera 每帧只写 transform（位置/旋转），不碰 offset，两者叠加互不冲突。

@export var shake_decay := 6.0  ## 抖动衰减速度（越大停得越快；强度按指数曲线衰减）
@export var shake_max := 30.0   ## 抖动强度上限（像素），防多怪同时命中叠到飞天

var _shake_left := 0.0  # 当前剩余抖动强度（像素）


func _ready() -> void:
	# 地图已把玩家放到出生点。第一帧先对齐，避免过场接入时闪过地图左端。
	var follow := get_node_or_null("../PhantomCamera2D") as PhantomCamera2D
	if follow and not follow.tween_on_load and follow.follow_target:
		global_position = follow.follow_target.global_position + follow.follow_offset
		force_update_scroll()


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
