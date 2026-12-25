extends Node2D
## 复用当前玩家与武器。室外留在原位，室内独立取景，门口切回时不跨越整张地图。
const Room := preload("res://scripts/street_room.gd")
const MultiFloor := preload("res://scripts/multifloor_room.gd")
const HOSPITAL := preload("res://scenes/hospital.tscn")
const Blocks := preload("res://scripts/city_blocks.gd")
const REACH := 284.0

## 室内预览场景专用。开局自动从医院正门进入，主场景保持关闭。
@export var preview_hospital := false

@onready var blocks: Blocks = $"../CityBlocks"
@onready var player := $"../Player"
@onready var shelter := $"../StartStreet/Shelter"
@onready var lighting := $"../StreetLighting"
@onready var follow := $"../PhantomCamera2D"
@onready var street_camera := $"../Camera2D"
@onready var parallax := $"../CityParallax"
var indoors: bool:
	get: return is_instance_valid(_room)
var _room: Room
var _current: Blocks.Entrance
var _outside := Marker2D.new()
var _paused := {}
var _prompt := Label.new()
var _info := Label.new()
var _ui := CanvasLayer.new()
var _click_point := Vector2.ZERO
var _installed_until := 0


func _ready() -> void:
	add_child(_outside)
	_ui.layer = 4
	add_child(_ui)
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei", "SimHei"])
	for label in [_prompt, _info]:
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.add_theme_font_override("font", font)
		label.add_theme_font_size_override("font_size", 24)
		label.add_theme_color_override("font_color", Color("#ffe4ac"))
		var box := StyleBoxFlat.new()
		box.bg_color = Color("#0d1727ec")
		box.border_color = Color("#af956c")
		box.set_border_width_all(2)
		box.set_corner_radius_all(9)
		box.set_content_margin_all(10)
		box.content_margin_left = 18
		box.content_margin_right = 18
		label.add_theme_stylebox_override("normal", box)
		_ui.add_child(label)
		label.hide()
	$"../MapGenerator".road_built.connect(_on_road_built)
	if preview_hospital:
		_preview.call_deferred()


func _preview() -> void:
	for door in blocks.doors:
		if door.kind == "医院":
			player.global_position = door.threshold() + Vector2(0, 90)
			follow.teleport_position()
			_enter(door)
			return


func _on_road_built(_width: float, _spawn: float, _height: Callable) -> void:
	if indoors:
		_leave(false)
	follow.teleport_position()


func _near_home() -> bool:
	return not indoors and shelter.is_visible_in_tree() and absf(player.global_position.x - shelter.global_position.x) <= 1248.0


func _near_door() -> Blocks.Entrance:
	for door in blocks.doors:
		var distance: Vector2 = player.global_position - door.threshold()
		if absf(distance.x) <= REACH and absf(distance.y - 92.0) < 105.0:
			return door
	return null


func _at_loot() -> bool:
	return is_instance_valid(_room.loot) and _room.loot.visible and absf(player.global_position.x - _room.loot.global_position.x) < REACH


func _at_exit() -> bool:
	var offset: Vector2 = _room.to_local(player.global_position) - _room.exit_point
	return absf(offset.x) < REACH and absf(offset.y) < 160.0


func move_on_stairs(delta: float) -> int:
	if _room is MultiFloor:
		return _room.step_stairs(delta)
	return 0


func _process(_delta: float) -> void:
	_prompt.hide()
	_info.hide()
	var home := _near_home()
	var slot: int = shelter.preview(home)
	if indoors:
		if _room is MultiFloor:
			_status(_current.kind + "    " + _room.location_text() + "    Tab " +
					("返回近景" if _room.overview else "全楼") + "    Esc 返回街道")
			if _room.overview or _room.climbing or not player.is_on_floor():
				return
			if _at_exit():
				_hint("F   返回街道", _room.to_global(_room.exit_point) - Vector2(0, 350))
			else:
				var hint: String = _room.stair_hint()
				if hint:
					_hint(hint, player.global_position - Vector2(0, 340))
			return
		var detail := "    Esc  返回街道"
		if is_instance_valid(_room.loot) and _room.loot.visible:
			detail = "    右侧有太阳能板" + detail
		elif shelter.carried:
			detail = "    随身太阳能板 × %d" % shelter.carried + detail
		_status(_current.kind + detail)
		if player.is_on_floor():
			if _at_exit():
				_hint("F   返回街道", _room.to_global(_room.exit_point) - Vector2(0, 350))
			elif _at_loot():
				_hint("F   拾取太阳能板", _room.loot.global_position - Vector2(0, 208))
		return
	var installed := Time.get_ticks_msec() < _installed_until
	if home and (installed or shelter.carried > 0 or absf(player.global_position.x - shelter.global_position.x) < 768):
		var text := "避难所    供电上限  %d" % shelter.capacity
		if installed:
			text += "    已安装  +%d" % shelter.capacity_per_panel
		if shelter.carried > 0:
			text += "    太阳能板 × %d    点击屋顶或花园空位安装" % shelter.carried
		_status(text)
	if not player.is_on_floor() or player.state != player.State.NORMAL:
		return
	var entry := _near_door()
	if entry and slot < 0:
		_hint("F   进入" + entry.kind, entry.threshold() - Vector2(0, 372))


func _hint(text: String, at: Vector2) -> void:
	_prompt.text = text
	_prompt.reset_size()
	_prompt.position = (get_canvas_transform() * at - _prompt.size * 0.5).round()
	_prompt.show()


func _status(text: String) -> void:
	_info.text = text
	_info.reset_size()
	_info.position = Vector2(get_viewport_rect().size.x - _info.size.x - 32, 28)
	_info.show()


func _input(event: InputEvent) -> void:
	# 记录按下瞬间的位置，防止镜头缓动期间按下和物理帧处理时指向不同物件。
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_click_point = get_canvas_transform().affine_inverse() * event.position


func _over_door(at: Vector2) -> bool:
	return (_prompt.visible and _prompt.get_global_rect().has_point(get_canvas_transform() * _click_point)) \
			or Rect2(at - Vector2(138, 350), Vector2(276, 408)).has_point(_click_point)


## 在玩家状态机处理钓鱼、普通射击、自动射击与拖拽之前调用。
func interact(use: bool, click: bool, cancel: bool) -> bool:
	if not use and not click and not cancel:
		return false
	if indoors:
		if cancel or (_at_exit() and (use or (click and _over_door(_room.to_global(_room.exit_point))))):
			_leave()
			return true
		if _at_loot() and (use or (click and _over_door(_room.loot.global_position))):
			shelter.collect(_current.layout_seed)
			_room.loot.hide()
			return true
		return false
	if click and _near_home():
		var slot: int = shelter.slot_at(_click_point)
		if slot >= 0:
			shelter.install(slot)
			_installed_until = Time.get_ticks_msec() + 2000
			return true
	var entry := _near_door()
	if entry and (use or (click and _over_door(entry.threshold()))):
		_enter(entry)
		return true
	return false


func _enter(door: Blocks.Entrance) -> void:
	_current = door
	_outside.global_position = player.global_position
	follow.follow_target = _outside
	for enemy in get_tree().get_nodes_in_group("monster"):
		_paused[enemy] = enemy.process_mode
		enemy.process_mode = PROCESS_MODE_DISABLED
	parallax.hide()
	lighting.set_indoors(true)
	_room = HOSPITAL.instantiate() if door.kind == "医院" else Room.new()
	_room.position = Vector2(0, -8192)
	add_child(_room)
	var panel: Texture2D
	if door.kind != "避难所" and not _room is MultiFloor and shelter.is_visible_in_tree():
		panel = shelter.salvage_for(door.layout_seed)
	_room.build(door.kind, door.layout_seed, panel)
	_move(_room.to_global(_room.spawn_point))


func _leave(restore_position := true) -> void:
	if restore_position:
		_move(_outside.global_position)
	for enemy in _paused:
		if is_instance_valid(enemy):
			enemy.process_mode = _paused[enemy]
	_paused.clear()
	lighting.set_indoors(false)
	parallax.show()
	follow.follow_target = player
	follow.teleport_position()
	street_camera.make_current()
	street_camera.force_update_scroll()
	_room.queue_free()
	_room = null
	_current = null


func _move(foot: Vector2) -> void:
	player.velocity = Vector2.ZERO
	player.global_position = foot
	player.reset_physics_interpolation()
