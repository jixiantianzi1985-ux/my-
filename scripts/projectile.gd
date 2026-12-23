## projectile.gd —— 投掷物（抛物线，贴图=touzhi01 标枪）。
## 出手后只受重力飞行，枪尖跟随飞行方向旋转（图片枪尖朝左=-x，所以 angle()+PI）；
## 销毁逻辑：命中世界消失 + 超时消失。伤害判定等战斗闭环时接入。
## ⚠️ 贴墙投掷修复（2026-12-06 用户反馈"靠着墙时子弹直接销毁"）：
## 出生点=手部 point1 骨骼，贴墙时可能伸进墙体→一出生就命中销毁。
## 所以出生时先关闭碰撞，检测是否卡墙：卡墙就往飞行反方向（朝人物）逐步退出来，再开碰撞。
extends Area2D

const Fx = preload("res://scripts/fx.gd")  # 特效触发口（命中火花/打墙火星，2026-12-17）

var velocity := Vector2.ZERO
var grav: float = ProjectSettings.get_setting("physics/2d/default_gravity")
var _ignore: PhysicsBody2D = null
var _life := 5.0  # 超时消失（秒）——销毁逻辑之一
var weapon_id := "touzhi"
var damage := 30

func setup(pos: Vector2, vel: Vector2, ignore: PhysicsBody2D, wid: String = "touzhi", dmg: int = 30) -> void:
	global_position = pos
	velocity = vel
	_ignore = ignore
	weapon_id = wid
	damage = dmg
	rotation = vel.angle() + PI  # 出手瞬间枪尖即朝向飞行方向

func _ready() -> void:
	body_entered.connect(_on_body_entered)
	monitoring = false  # 先关碰撞，位置修正完再开（防出生卡墙瞬间销毁）
	call_deferred("_fix_spawn")  # deferred=物理帧结束后执行，此时物理空间未锁定才能查询

## 出生位置修正：如果和墙体重叠（贴墙投掷时手部骨骼伸进墙里），
## 朝投掷者（人物）方向每次退 4 像素，直到不再重叠（最多退 48 像素）。
## ⚠️ 回退方向必须朝投掷者，不能朝飞行反方向——向斜上方扔时反方向指向地下，越退越深（实测翻车）
func _fix_spawn() -> void:
	var space := get_world_2d().direct_space_state
	var shape: Shape2D = $CollisionShape2D.shape
	var back := Vector2.ZERO
	if _ignore != null:
		var to_thrower: Vector2 = _ignore.global_position - global_position
		if to_thrower.length() > 1.0:
			back = to_thrower.normalized()  # 朝人物退=退出身前的墙
	for i in 12:
		var q := PhysicsShapeQueryParameters2D.new()
		q.shape = shape
		q.transform = Transform2D(0.0, global_position)
		q.collision_mask = collision_mask
		if _ignore != null:
			q.exclude = [_ignore.get_rid()]
		if space.intersect_shape(q, 1).is_empty():
			break  # 不卡墙了
		global_position += back * 4.0
	monitoring = true  # 位置OK，开启碰撞检测

func _physics_process(delta: float) -> void:
	velocity.y += grav * delta
	global_position += velocity * delta
	rotation = velocity.angle() + PI  # 飞行中枪尖持续跟随抛物线方向
	_life -= delta
	if _life <= 0.0:
		queue_free()  # 销毁：超时消失

func _on_body_entered(body: Node) -> void:
	if body == _ignore or body.is_in_group("player"):
		return  # 出手瞬间和玩家重叠，忽略自己
	if body.is_in_group("jump_platform"):
		return  # 单向平台不挡投掷物，直接穿过（2026-12-24 用户定，和子弹一致）
	if body.is_in_group("monster"):
		# 命中怪物：击退方向参考=投掷者位置（2026-12-14 战斗闭环）
		var src_x: float = _ignore.global_position.x if _ignore != null else global_position.x
		body.take_hit(weapon_id, damage, src_x)
		Fx.play(get_parent(), "hit_spark", global_position, velocity.normalized())  # 命中火花：朝飞行方向喷（2026-12-17）
	else:
		# 打墙：火星朝投掷物飞来方向溅（反方向）
		Fx.play(get_parent(), "wall_spark", global_position, -velocity.normalized())
	queue_free()  # 销毁：命中消失
