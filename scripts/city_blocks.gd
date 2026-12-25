extends Node2D
## 贴近主路的三层街景。建筑和门共用坐标，背墙不占用平台、房屋或路边道具的空间。

const BLOCKS := preload("res://图片文件/场景/废城街区/blocks.png")
const SHOPS := preload("res://图片文件/场景/废城街区/ruins.png")
const YARD := preload("res://图片文件/场景/废城街区/courtyard.png")
const STEP := 64
const CURB := 92
# 图集按原画裁切，世界尺寸和摆放步长都用 64 的倍数。
const PIECES := [
	Rect2(10, 40, 587, 445), Rect2(598, 98, 601, 387), Rect2(1204, 235, 570, 250),
	Rect2(10, 532, 360, 330), Rect2(370, 655, 525, 208),
	Rect2(927, 542, 300, 320), Rect2(1236, 590, 511, 273)
]
const FACADES := {
	"医院": Rect2(10, 10, 840, 860), "工厂": Rect2(885, 10, 889, 860),
	"商铺": Rect2(855, 3, 918, 869), "旅馆": Rect2(5, 0, 846, 872)
}
# 门中心相对底边中点的偏移，使用原图像素，随建筑缩放。
const DOOR_X := {"避难所": 0, "旅馆": 155, "工坊": 215, "医院": 8, "工厂": 9, "商铺": 0}

class Entrance:
	var building: Sprite2D
	var kind: String
	var layout_seed: int

	func threshold() -> Vector2:
		return building.to_global(Vector2(DOOR_X[kind], 0))

var doors: Array[Entrance] = []
var _rng := RandomNumberGenerator.new()
var _surface: Callable
var _seed: int
@onready var start: Node2D = $"../StartStreet"


func build(map_seed: int, width: int, surface: Callable, street: Vector2i,
		flats: Array[Vector2i], chance: float) -> Array[Vector2]:
	for layer in get_children():
		for piece in layer.get_children():
			piece.free()
	doors.clear()
	_seed = map_seed
	_surface = surface
	_rng.seed = map_seed ^ 8137
	var spawn := (street.x + street.y) * 0.5
	if street.y > 0:
		_register(start.get_node("Shelter"), "避难所")
		_register(start.get_node("Workshop"), "工坊")
		_register(start.get_node("Hotel"), "旅馆")
		_register(start.get_node("Hospital"), "医院")
	var occupied: Array[Vector2] = []
	if chance > 0.0:
		# 取左右各自最长的平路安放地标，长直路切成街段，避免整张图只放一栋。
		for side in [-1, 1]:
			var runs: Array[Vector2i] = []
			var best := -1
			for flat in flats:
				if (flat.x < spawn) != (side < 0):
					continue
				var x := flat.x
				while flat.y - x >= 1024:
					var end := mini(x + 5120, flat.y)
					runs.append(Vector2i(x, end))
					if best < 0 or end - x > runs[best].y - runs[best].x:
						best = runs.size() - 1
					x = end
			for i in runs.size():
				var run := runs[i]
				var large := i == best and run.y - run.x >= 2048
				if not large and _rng.randf() >= chance:
					continue
				var kind := "商铺" if _rng.randf() < 0.65 else "旅馆"
				if large:
					kind = "医院" if side < 0 else "工厂"
				occupied.append(_building(run, kind, large))
	_backdrop(width, spawn)
	var lighting := get_node("../StreetLighting")
	if lighting.is_node_ready():
		lighting.light_markers($StreetProps)
	return occupied


func _register(facade: Sprite2D, kind: String) -> void:
	var entry := Entrance.new()
	entry.building = facade
	entry.kind = kind
	entry.layout_seed = _seed ^ int(facade.position.x) ^ kind.hash()
	doors.append(entry)


func _building(span: Vector2i, kind: String, large: bool) -> Vector2:
	var w := _rng.randi_range(31, 39) if large else _rng.randi_range(15, 20)
	w = mini(w, floori(float(span.y - span.x) / STEP))
	var left := span.x + _rng.randi_range(0, floori(float(span.y - span.x) / STEP) - w) * STEP
	var x := left + w * STEP * 0.5
	var h := roundi(w * (0.90 if kind == "工厂" else 1.0))
	var sprite := _piece($Buildings, BLOCKS if large else SHOPS, FACADES[kind],
			Vector2(x, _surface.call(x) - CURB), w, h)
	_register(sprite, kind)
	# 灯杆贴近建筑侧边，门前始终留给玩家。只复制图像和灯头，避免重复复制运行时的光源。
	var model: Sprite2D = start.get_node("ArchLamp" if _rng.randf() < 0.5 else "Lamp")
	var lamp := Sprite2D.new()
	lamp.texture = model.texture
	lamp.offset = model.offset
	lamp.scale = model.scale
	lamp.position = Vector2(left + (w - 2 if kind == "旅馆" else 2) * STEP, sprite.position.y)
	$StreetProps.add_child(lamp)
	var bulb := Marker2D.new()
	bulb.position = model.get_node("Bulb").position
	bulb.add_to_group("street_light")
	lamp.add_child(bulb)
	return Vector2(left, left + w * STEP)


func _backdrop(width: int, spawn: float) -> void:
	# 实心墙脚互相搭接两格。按坡段最低处埋底，坡度大时向上补足墙身。
	var x := -STEP
	var previous := -1
	while x < width:
		var cells := _rng.randi_range(11, 23)
		var end := x + cells * STEP
		var cx := (x + end) * 0.5
		var low: float = _surface.call(x)
		var high := low
		for sample in range(x, end + 1, STEP):
			var y: float = _surface.call(sample)
			low = maxf(low, y)
			high = minf(high, y)
		var kind := _rng.randi_range(0, 2)
		if kind == previous:
			kind = (kind + 1) % 3
		# 公交车一带保留透景窗口。
		if spawn > 0 and end > spawn - 300 and x < spawn + 1300:
			kind = 2
		var height := _rng.randi_range(8, 15) if kind != 2 else _rng.randi_range(5, 7)
		height += ceili((low - high) / STEP)
		var wall := _piece($RearWalls, YARD, PIECES[kind], Vector2(cx, low - STEP), cells, height)
		wall.flip_h = _rng.randf() < 0.5
		previous = kind
		x = end - 2 * STEP
	# 庭院按组放树和花坛，用大小与留白打破等距排列。
	x = STEP * 4
	while x < width:
		if spawn > 0 and absf(x - spawn) < 1600:
			x = int(spawn) + 1664
			continue
		var tree := _rng.randf() < 0.6
		_plant(x, (3 if _rng.randf() < 0.6 else 5) if tree else (4 if _rng.randf() < 0.5 else 6),
				_rng.randi_range(5, 10))
		if tree and _rng.randf() < 0.65:
			_plant(x + STEP * 5, 4 if _rng.randf() < 0.5 else 6, _rng.randi_range(5, 9))
		x += STEP * _rng.randi_range(11, 24)
	if spawn > 0:
		_plant(spawn + 64, 3, 8)
		_plant(spawn - 64, 4, 6)
		_plant(spawn + 1344, 5, 9)
		_plant(spawn + 3456, 6, 7)


func _plant(x: float, kind: int, w: int) -> void:
	var rect: Rect2 = PIECES[kind]
	var h := roundi(w * rect.size.y / rect.size.x)
	# 花坛、树根都在背墙前，斜坡最低端也要埋入路缘。
	var half_base := w * STEP * (0.49 if kind == 4 or kind == 6 else 0.25)
	var base := maxf(_surface.call(x - half_base), _surface.call(x + half_base))
	var plant := _piece($Courtyards, YARD, rect, Vector2(x, base - 84), w, h)
	plant.flip_h = _rng.randf() < 0.5


func _piece(layer: Node2D, atlas: Texture2D, rect: Rect2, foot: Vector2, w: int, h: int) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture = atlas
	sprite.region_enabled = true
	sprite.region_rect = rect
	sprite.region_filter_clip_enabled = true
	sprite.offset.y = -rect.size.y * 0.5
	sprite.scale = Vector2(w, h) * STEP / rect.size
	sprite.position = foot
	layer.add_child(sprite)
	return sprite
