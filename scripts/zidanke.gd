extends RigidBody2D
## 弹壳（2026-12-22 用户要求）：真实物理抛壳——从枪身弹匣骨骼(danjia)位置抛出，
## 带随机初速度和旋转，落在地面(世界层)上弹跳，1.5秒后淡出消失。
## 由 player.gd _eject_shell() 实例化并调 setup()；碰撞层16(第5层)、mask=1(只撞世界)。

var _life := 1.5  # 存在总时长（秒），最后0.3秒用于淡出

@onready var sprite_2d: Sprite2D = $Sprite2D


## 设置贴图和抛出初速度。face=角色朝向(+1右/-1左)，弹壳向角色身后斜上方抛出
func setup(tex: Texture2D, face: float, life: float, speed_x: float, speed_y: float) -> void:
	sprite_2d.texture = tex
	_life = life
	# ±20% 随机，每颗弹壳轨迹不同
	linear_velocity = Vector2(-face * speed_x * randf_range(0.8, 1.2), -speed_y * randf_range(0.8, 1.2))
	angular_velocity = randf_range(-15.0, 15.0)
	rotation = randf() * TAU


func _ready() -> void:
	_despawn()


func _despawn() -> void:
	await get_tree().create_timer(maxf(_life - 0.3, 0.0)).timeout
	if not is_inside_tree():
		return
	# 最后0.3秒淡出消失，不突兀
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.3)
	tw.tween_callback(queue_free)
