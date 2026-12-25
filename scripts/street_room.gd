extends Node2D
## 房间原点在地板行走线左端。背景、家具与拾取点跟随同一个房间种子。
const SHELLS := preload("res://图片文件/场景/废城街区/room_shells.png")
const FURNITURE := preload("res://图片文件/场景/废城街区/furnishings.png")
const W := 1792
const H := 1008
const EXIT := Vector2(218, -80)
const STYLES := {"避难所": 0, "商铺": 0, "旅馆": 1, "工坊": 2, "工厂": 2, "医院": 3}
const BACKGROUNDS := [
	Rect2(2, 2, 830, 466), Rect2(838, 2, 831, 466),
	Rect2(2, 473, 830, 466), Rect2(838, 473, 831, 466)
]
# 每款室内道具的原画裁切与显示宽度。工位上亮着灯的工具台不使用。
const ITEMS := {
	"工具箱": [Rect2(490, 107, 358, 307), 192],
	"货箱": [Rect2(879, 105, 426, 307), 256],
	"病床": [Rect2(1328, 96, 437, 313), 320],
	"储物柜": [Rect2(88, 449, 270, 429), 192],
	"沙发": [Rect2(430, 576, 464, 270), 320],
	"书架": [Rect2(956, 460, 312, 415), 256],
	"药柜": [Rect2(1409, 450, 291, 430), 192]
}
const LAYOUTS := {
	"避难所": ["储物柜", "货箱"], "商铺": ["书架", "货箱"],
	"旅馆": ["沙发", "书架"], "工坊": ["工具箱", "储物柜"],
	"工厂": ["储物柜", "货箱", "工具箱"], "医院": ["药柜", "病床"]
}
var spawn_point := Vector2(320, 0)
var exit_point := EXIT
var camera: Camera2D
var loot: Sprite2D
var _shadow := GradientTexture2D.new()


func build(kind: String, layout_seed: int, panel: Texture2D) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = layout_seed
	# 宽屏或窄屏留暗边，所有窗口比例都看得到门和拾取物。
	var backdrop := Polygon2D.new()
	backdrop.polygon = PackedVector2Array([Vector2(-8192, -4096), Vector2(8192, -4096),
			Vector2(8192, 3072), Vector2(-8192, 3072)])
	backdrop.color = Color("#0e121b")
	backdrop.z_index = -14
	add_child(backdrop)
	var background := _sprite(SHELLS, BACKGROUNDS[STYLES[kind]], Vector2(W, H), Vector2(W * 0.5, 96))
	background.z_index = -10
	_boundary(Vector2(W * 0.5, 64), Vector2(W + 256, 128))
	_boundary(Vector2(-48, -512), Vector2(128, 1024))
	_boundary(Vector2(W + 48, -512), Vector2(128, 1024))
	_boundary(Vector2(W * 0.5, -944), Vector2(W + 256, 128))
	_shadow.gradient = Gradient.new()
	_shadow.gradient.colors = PackedColorArray([Color(0, 0, 0, 0.82), Color.TRANSPARENT])
	_shadow.fill = GradientTexture2D.FILL_RADIAL
	_shadow.fill_from = Vector2(0.5, 0.5)
	_shadow.fill_to = Vector2(1, 0.5)
	var items: Array = LAYOUTS[kind].duplicate()
	if rng.randi_range(0, 1):
		items.reverse()
	var step := 960.0 / items.size()
	for i in items.size():
		var item: Array = ITEMS[items[i]]
		var cut: Rect2 = item[0]
		var w: int = item[1]
		var pos := Vector2(384 + step * (i + 0.5) + rng.randi_range(-24, 24), rng.randi_range(-48, -30))
		_contact(pos - Vector2(0, 5), w)
		var prop := _sprite(FURNITURE, cut, Vector2(w, w * cut.size.y / cut.size.x), pos)
		prop.flip_h = rng.randi_range(0, 1) == 1
		prop.self_modulate = Color("#c0c7d4")
	if panel:
		loot = Sprite2D.new()
		loot.texture = panel
		loot.scale = Vector2(206, 124) / panel.get_size()
		loot.position = Vector2(1544, -97)
		loot.rotation = -0.04
		loot.z_index = -2
		_contact(loot.position + Vector2(0, 58), 210)
		add_child(loot)
	camera = Camera2D.new()
	camera.position = Vector2(W * 0.5, 96 - H * 0.5)
	add_child(camera)
	get_viewport().size_changed.connect(_fit)
	_fit()
	camera.make_current()
	camera.force_update_scroll()


func _contact(foot: Vector2, width: float) -> void:
	var shade := Sprite2D.new()
	shade.texture = _shadow
	shade.position = foot
	shade.scale = Vector2(width * 1.55, 42) / _shadow.get_size()
	shade.z_index = -6
	add_child(shade)


func _fit() -> void:
	var size := get_viewport_rect().size
	camera.zoom = Vector2.ONE * minf(size.x / W, size.y / H)


func _sprite(tex: Texture2D, cut: Rect2, size: Vector2, foot: Vector2) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture = tex
	sprite.region_enabled = true
	sprite.region_rect = cut
	sprite.region_filter_clip_enabled = true
	sprite.scale = size / cut.size
	sprite.position = foot - Vector2(0, size.y * 0.5)
	sprite.z_index = -5
	add_child(sprite)
	return sprite


func _boundary(center: Vector2, dimensions: Vector2) -> void:
	var body := StaticBody2D.new()
	body.position = center
	body.collision_mask = 0
	var col := CollisionShape2D.new()
	col.shape = RectangleShape2D.new()
	col.shape.size = dimensions
	body.add_child(col)
	add_child(body)
