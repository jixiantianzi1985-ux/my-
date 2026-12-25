extends Sprite2D
## 太阳能板和发电容量属于避难所。路灯自带独立电源，不从这里扣电。
signal capacity_changed(capacity: int)

## 每块太阳能板增加的额定供电容量，供以后地下房间分配电力。
@export_range(1, 100) var capacity_per_panel := 1

const SOLAR := preload("res://图片文件/场景/废城街区/solar.png")
const ROOF := Rect2(60, 186, 654, 256)
const RACK := Rect2(810, 117, 681, 370)
const SLOTS := [
	Vector2(-390, -805), Vector2(-130, -805), Vector2(130, -805),
	Vector2(390, -805), Vector2(-1152, -192), Vector2(1152, -192)
]
var carried := 0
var capacity: int:
	get: return _installed.size() * capacity_per_panel
var _installed: Array[int] = []
var _collectibles := {}
var _previews: Array[Sprite2D] = []


func _ready() -> void:
	for i in SLOTS.size():
		var sprite := Sprite2D.new()
		sprite.texture = _texture(ROOF if i < 4 else RACK)
		sprite.position = SLOTS[i]
		var size := Vector2(250, 142) if i < 4 else Vector2(448, 246)
		sprite.scale = size / sprite.texture.get_size()
		sprite.visible = false
		add_child(sprite)
		_previews.append(sprite)
	_mount(0)
	_mount(1)


func _texture(rect: Rect2) -> AtlasTexture:
	var panel := AtlasTexture.new()
	panel.atlas = SOLAR
	panel.region = rect
	panel.filter_clip = true
	return panel


func salvage_for(building_key: int) -> Texture2D:
	if _collectibles.has(building_key) or _installed.size() + carried >= SLOTS.size():
		return null
	return _texture(ROOF)


func collect(building_key: int) -> void:
	if not _collectibles.has(building_key):
		_collectibles[building_key] = true
		carried += 1


func _mount(index: int) -> void:
	_installed.append(index)
	_previews[index].visible = true
	_previews[index].self_modulate = Color.WHITE
	capacity_changed.emit(capacity)


func install(index: int) -> void:
	if carried > 0 and index >= 0 and index < SLOTS.size() and not _installed.has(index):
		carried -= 1
		_mount(index)


func slot_at(world_point: Vector2) -> int:
	if carried > 0:
		for i in SLOTS.size():
			var sprite := _previews[i]
			if not _installed.has(i) and sprite.get_rect().has_point(sprite.to_local(world_point)):
				return i
	return -1


## 只有带回太阳能板，靠近家时才显示安装预览。
func preview(nearby: bool) -> int:
	var hovered := slot_at(get_global_mouse_position()) if nearby else -1
	for i in SLOTS.size():
		if i in _installed:
			continue
		var sprite := _previews[i]
		sprite.visible = nearby and carried > 0
		if sprite.visible:
			sprite.self_modulate = Color(1.4, 1.7, 2.0, 0.9 if hovered == i else 0.46)
	return hovered
