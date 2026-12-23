## bullet.gd —— 枪械子弹（直线弹道，2026-12-14 战斗闭环）
## 出生=枪口 point_attack 骨骼位置，方向=骨骼朝向；命中怪物→take_hit；命中世界/超时→销毁
extends Area2D

const Fx = preload("res://scripts/fx.gd")  # 特效触发口（命中火花/打墙火星，2026-12-17）

var velocity := Vector2.ZERO
var weapon_id := ""
var damage := 10
var source_x := 0.0        # 射击者的世界x坐标（怪物击退方向用）
var _ignore: PhysicsBody2D = null
var _life := 2.0           # 超时销毁（秒）

func setup(pos: Vector2, angle: float, speed: float, wid: String, dmg: int, src_x: float, ignore: PhysicsBody2D) -> void:
	global_position = pos
	velocity = Vector2.RIGHT.rotated(angle) * speed
	rotation = angle
	weapon_id = wid
	damage = dmg
	source_x = src_x
	_ignore = ignore

func _ready() -> void:
	body_entered.connect(_on_body_entered)

func _physics_process(delta: float) -> void:
	global_position += velocity * delta
	_life -= delta
	if _life <= 0.0:
		queue_free()

func _on_body_entered(body: Node) -> void:
	if body == _ignore or body.is_in_group("player"):
		return  # 忽略射手自己
	if body.is_in_group("jump_platform"):
		return  # 单向平台不挡子弹，直接穿过（2026-12-24 用户定）
	if body.is_in_group("monster"):
		body.take_hit(weapon_id, damage, source_x)
		Fx.play(get_parent(), "hit_spark", global_position, velocity.normalized())  # 命中火花：朝子弹飞行方向喷（2026-12-17）
	else:
		# 打墙：火星朝子弹飞来方向溅（反方向）
		Fx.play(get_parent(), "wall_spark", global_position, -velocity.normalized())
	queue_free()  # 命中任何东西都销毁
