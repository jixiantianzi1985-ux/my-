## player.gd
## 横版角色控制器：A/D 或 ←/→ 移动，空格跳跃，重力下落，与瓦片地图碰撞。
## 鼠标滚轮切换武器（上滚=上一把，下滚=下一把，滚到两端就停住不循环）。
## 所有手感参数都在检查器里可调（点 Player 节点，右侧直接改，不用动代码）。

extends CharacterBody2D

## 移动速度（像素/秒）
@export var move_speed := 300.0
## 跳跃力度（越大跳得越高）
@export var jump_velocity := 620.0
## 重力倍率（>1 下落更快更干脆，<1 更飘）
@export var gravity_scale := 1.6

@onready var sprite = $SpineSprite

var gravity: float = ProjectSettings.get_setting("physics/2d/default_gravity")


func _physics_process(delta: float) -> void:
	# 武器切换：滚轮上=上一把，滚轮下=下一把（皮肤逻辑在 zhujue1_skin.gd 里）
	if Input.is_action_just_pressed("switch_weapon_up"):
		sprite.switch_weapon(-1)
	elif Input.is_action_just_pressed("switch_weapon_down"):
		sprite.switch_weapon(1)

	# 重力：不在地面就持续加速下落
	if not is_on_floor():
		velocity.y += gravity * gravity_scale * delta

	# 跳跃：只有在地面才能起跳（ui_accept 默认绑定 空格/回车）
	if Input.is_action_just_pressed("ui_accept") and is_on_floor():
		velocity.y = -jump_velocity

	# 左右移动（ui_left/ui_right 默认绑定 A/D 和方向键）
	var dir := Input.get_axis("ui_left", "ui_right")
	velocity.x = dir * move_speed

	# 朝向翻转：角色原图面朝左，向右移动时水平镜像
	if dir != 0:
		sprite.scale.x = -dir

	move_and_slide()
