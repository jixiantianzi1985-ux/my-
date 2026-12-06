## projectile.gd —— 投掷物占位（愤怒的小鸟式抛物线）。
## 出手后只受重力飞行；命中世界或超时消失。伤害判定等战斗闭环时接入。
extends Area2D

var velocity := Vector2.ZERO
var grav: float = ProjectSettings.get_setting("physics/2d/default_gravity")
var _ignore: PhysicsBody2D = null
var _life := 5.0  # 超时消失（秒）

func setup(pos: Vector2, vel: Vector2, ignore: PhysicsBody2D) -> void:
	global_position = pos
	velocity = vel
	_ignore = ignore

func _ready() -> void:
	body_entered.connect(_on_body_entered)

func _physics_process(delta: float) -> void:
	velocity.y += grav * delta
	global_position += velocity * delta
	_life -= delta
	if _life <= 0.0:
		queue_free()

func _on_body_entered(body: Node) -> void:
	if body == _ignore:
		return  # 出手瞬间和玩家重叠，忽略自己
	# TODO: 命中伤害/掉落物，战斗闭环时接入
	queue_free()
