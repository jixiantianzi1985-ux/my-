extends Node2D
## 天幕横向循环，前景按道路高差布置，随镜头在两个方向产生视差。

## 仅淡化遮住玩家的近景部分，保持移动和瞄准时的视野。
@export var player: Node2D
## 透明图集横排六个独立的断柱、管道及路牌。
@export var upright_sheet: Texture2D

# 每组内的相对横坐标、向上延伸的高度和图集序号。超过 300 的物件放在近处。
const GROUP_WIDTH := 5400.0
const PROPS := [
	Vector3i(-2330, 170, 5), Vector3i(-1670, 48, 0),
	Vector3i(-895, 560, 4), Vector3i(-420, 25, 2),
	Vector3i(785, 270, 1), Vector3i(1410, 485, 3),
	Vector3i(2080, 104, 2),
]

@onready var clouds: Sprite2D = $Sky/Clouds
@onready var horizon: Sprite2D = $DistantCity/Horizon
@onready var towers: Sprite2D = $DistantCity/RuinedTowers
@onready var bridge: Sprite2D = $Midground/Viaduct
@onready var foreground: Parallax2D = $Foreground
@onready var near_layer: Parallax2D = $NearForeground

var _posts: Array[Sprite2D] = []
var _last_size := Vector3.ZERO


func place_foreground(width: float, spawn_x: float, height_at: Callable) -> void:
	for post in _posts:
		post.free()
	_posts.clear()
	if not upright_sheet:
		return
	# 只在生成地图时采样一次路面。跳跃时柱子保持原位，由镜头驱动滚动。
	for group in range(floori(-spawn_x / GROUP_WIDTH), ceili((width - spawn_x) / GROUP_WIDTH) + 1):
		for prop: Vector3i in PROPS:
			var x := spawn_x + group * GROUP_WIDTH + prop.x
			# 只调整出生组，给别墅正门和花园安装位让出视线。
			if group == 0 and prop.x == -895:
				x = spawn_x - 2112
			if x < 0.0 or x > width:
				continue
			var close := prop.y > 300
			var layer := near_layer if close else foreground
			var anchor := Vector2(x, height_at.call(x))
			var post := Sprite2D.new()
			post.texture = upright_sheet
			post.hframes = 6
			post.frame = posmod(prop.z + group, post.hframes)
			post.flip_h = group % 2 != 0
			post.offset.y = upright_sheet.get_height() * 0.5
			post.scale = Vector2(1.12, 1.36) if close else Vector2(0.84, 1.0)
			post.position = anchor * layer.scroll_scale - Vector2(0, prop.y)
			post.use_parent_material = true
			layer.add_child(post)
			_posts.append(post)


func _process(_delta: float) -> void:
	if player:
		# 玩家原点在脚下。两个材质各更新一次，片元按与角色的距离决定透明度。
		var focus := player.global_position - Vector2(0, 116)
		foreground.material.set_shader_parameter("focus", focus)
		near_layer.material.set_shader_parameter("focus", focus)

	var camera := get_viewport().get_camera_2d()
	if camera == null:
		return
	var viewport_size := get_viewport_rect().size
	var height := viewport_size.y
	var view_height := height / camera.zoom.y
	var sizes := Vector3(viewport_size.x, height, view_height)
	if sizes == _last_size:
		return
	_last_size = sizes
	# 以镜头中心为前景视差的基准，避免改变窗口宽高时挪动整排柱子。
	for layer: Parallax2D in [foreground, near_layer]:
		layer.scroll_offset = (Vector2.ONE - layer.scroll_scale) * viewport_size * 0.5

	# scroll_scale.y 为零时，视差层保留了相机绕视口中心缩放产生的偏移。
	var top := (height - view_height) * 0.5
	clouds.position.y = top - 4.0
	clouds.scale.y = (view_height + 8.0) / clouds.texture.get_height()
	horizon.position.y = top + view_height * 0.38
	horizon.scale.y = view_height * 0.64 / horizon.texture.get_height()
	towers.position.y = top + view_height * 0.025
	towers.scale.y = view_height / towers.texture.get_height()
	bridge.position.y = top + view_height * 0.31
	bridge.scale.y = view_height * 0.72 / bridge.texture.get_height()
