extends "res://scripts/street_room.gd"
## 横向共用地板，纵向通过两座折返楼梯连接。房间坐标和楼梯落点从同一组尺寸计算。

const Module := preload("res://scripts/indoor_module.gd")
const LANDING_REACH := 288.0
const FLOOR_EDGE := 96.0
## 普通房间净宽。每层左右两翼各一间，其余房间在两座楼梯之间。
@export_range(1024, 4096, 64) var room_width := 2048
## 相邻两层行走面之间的高度。
@export_range(704, 1536, 64) var floor_height := 1024
## 楼梯间单独占宽，不计入可布置房间的数量。
@export_range(1024, 2304, 64) var stair_width := 1536
## 地上层数，首层从 1 开始。
@export_range(1, 8) var storeys := 4
## 每层的可用房间数，包括首层入口所在的房间。
@export_range(3, 8) var rooms_per_floor := 4
## 一段楼梯的行走速度，单位为世界像素每秒。
@export_range(300, 1500, 10) var climb_speed := 780.0

var overview := false
var climbing := false
var rooms: Array[Node2D] = []
var _floors: Array[Node2D] = []
var _player: CharacterBody2D
var _level := 0
var _shaft := -1
var _ascending := 0
var _approaching := false
var _full_width: float
var _overview_zoom := 1.0
var _walk_zoom := 1.0
var _pin: Polygon2D


func build(_kind: String, _layout_seed: int, _panel: Texture2D) -> void:
	_player = get_tree().get_first_node_in_group("player")
	_full_width = room_width * rooms_per_floor + 2 * stair_width
	var backdrop := Polygon2D.new()
	var bounds := Rect2(-8192, -storeys * floor_height - 4096, _full_width + 16384, storeys * floor_height + 8192)
	backdrop.polygon = PackedVector2Array([bounds.position, Vector2(bounds.end.x, bounds.position.y),
			bounds.end, Vector2(bounds.position.x, bounds.end.y)])
	backdrop.color = Color("#101623")
	backdrop.z_index = -14
	add_child(backdrop)
	for level in storeys:
		_build_level(level)
	var height := float(storeys * floor_height)
	_boundary(Vector2(-48, -height / 2), Vector2(128, height))
	_boundary(Vector2(_full_width + 48, -height / 2), Vector2(128, height))
	_boundary(Vector2(_full_width / 2, -height + FLOOR_EDGE - 32), Vector2(_full_width, 64))
	_pin = Polygon2D.new()
	_pin.polygon = PackedVector2Array([Vector2(-12, -14), Vector2(12, -14), Vector2(0, 0)])
	_pin.color = Color("#ffca66")
	_pin.z_index = 4
	_pin.hide()
	add_child(_pin)
	camera = Camera2D.new()
	add_child(camera)
	get_viewport().size_changed.connect(_fit)
	_fit()
	camera.zoom = Vector2.ONE * _walk_zoom
	camera.position = _focus(spawn_point)
	camera.make_current()
	camera.force_update_scroll()


func _build_level(level: int) -> void:
	var row := Node2D.new()
	row.name = "Floor%d" % (level + 1)
	row.position.y = -level * floor_height
	add_child(row)
	_floors.append(row)
	# 横向可直接走通，碰撞只做整层地板与整栋楼的外墙。
	_boundary(Vector2(_full_width * 0.5, row.position.y + 32), Vector2(_full_width, 64))
	var x := 0.0
	for col in rooms_per_floor:
		if col == 1 or col == rooms_per_floor - 1:
			var side := 0 if col == 1 else 1
			var bay := _module(row, x, stair_width, "Stairs%d" % (side + 1))
			bay.draw_bay(level, side)
			if level + 1 < storeys:
				var a := landing(side, level)
				var b := landing(side, level + 1)
				bay.connect_floors(a.x - x, b.x - x)
			x += stair_width
		var number := (level + 1) * 100 + col + 1
		var room := _module(row, x, room_width, "Room%d" % number)
		var entrance := col == 1 and level == 0
		room.draw_room(number, entrance)
		rooms.append(room)
		if entrance:
			exit_point = Vector2(x + room_width / 2.0, -80)
			spawn_point = Vector2(exit_point.x, -2)
		x += room_width


func _module(row: Node2D, x: float, width: int, id: String) -> Module:
	var part := Module.new()
	part.name = id
	part.position.x = x
	part.size = Vector2(width, floor_height)
	part.floor_edge = FLOOR_EDGE
	row.add_child(part)
	return part


## 左右楼梯镜像，同一平台兼作上一段的终点和下一段的起点。
func landing(side: int, level: int) -> Vector2:
	var x := room_width + (stair_width - 128 if level % 2 == 0 else 128)
	return Vector2(x if side == 0 else _full_width - x, -floor_height * level)


func _near_landing() -> int:
	var pos := to_local(_player.global_position)
	for side in 2:
		var d := pos - landing(side, _level)
		if absf(d.x) <= LANDING_REACH and absf(d.y) < 24:
			return side
	return -1


func stair_hint() -> String:
	if _near_landing() < 0 or storeys < 2:
		return ""
	var parts := PackedStringArray()
	if _level + 1 < storeys:
		parts.append("↑ / W 上楼")
	if _level > 0:
		parts.append("↓ / S 下楼")
	return "     ".join(parts)


## 按一次走一段，途中可反向。返回角色应朝向哪边，0 表示交回普通移动。
func step_stairs(delta: float) -> int:
	var direction := int(Input.is_action_just_pressed("stairs_up")) - int(Input.is_action_just_pressed("stairs_down"))
	if not climbing:
		if direction == 0 or _level + direction < 0 or _level + direction >= storeys:
			return 0
		_shaft = _near_landing()
		if _shaft < 0 or not _player.is_on_floor():
			return 0
		climbing = true
		_approaching = true
		_ascending = direction
	elif direction != 0 and direction != _ascending:
		if not _approaching:
			_level += _ascending
			_ascending = direction
		elif _level + direction >= 0 and _level + direction < storeys:
			_ascending = direction

	var pos := to_local(_player.global_position)
	var step := climb_speed * delta
	var landing_start := landing(_shaft, _level)
	var goal := landing(_shaft, _level + _ascending)
	if _approaching and absf(pos.x - landing_start.x) > step:
		var approach_dir := int(signf(landing_start.x - pos.x))
		pos.x = move_toward(pos.x, landing_start.x, step)
		_player.global_position = to_global(pos)
		return approach_dir
	if _approaching:
		pos = landing_start
		_approaching = false
	pos = pos.move_toward(goal, step)
	if pos.is_equal_approx(goal):
		_level += _ascending
		climbing = false
		pos.y -= 1.5
	_player.global_position = to_global(pos)
	return int(signf(goal.x - landing_start.x))


func location_text() -> String:
	if climbing:
		return "%dF  →  %dF" % [_level + 1, _level + 1 + _ascending]
	var x := to_local(_player.global_position).x
	for col in rooms_per_floor:
		var room := rooms[_level * rooms_per_floor + col]
		if x >= room.position.x and x < room.position.x + room_width:
			return "%dF   %d 室" % [_level + 1, (_level + 1) * 100 + col + 1]
	return "%dF   %s楼梯" % [_level + 1, "西" if x < _full_width / 2 else "东"]


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.keycode == KEY_TAB and event.pressed and not event.echo:
		overview = not overview
		get_viewport().set_input_as_handled()


func _fit() -> void:
	var view := get_viewport_rect().size
	_walk_zoom = minf(view.x / (room_width + 384.0), view.y / (floor_height + 224.0))
	_overview_zoom = minf(view.x / (_full_width + 384), view.y / (storeys * floor_height + 640.0))


func _focus(pos: Vector2) -> Vector2:
	var half := minf(_full_width / 2, get_viewport_rect().size.x / (_walk_zoom * 2) - 32)
	var y := pos.y if climbing else float(-_level * floor_height)
	return Vector2(clampf(pos.x, half, _full_width - half), y - floor_height / 2.0 + FLOOR_EDGE)


func _process(delta: float) -> void:
	if not camera or not is_instance_valid(_player):
		return
	var foot := to_local(_player.global_position)
	var target := _focus(foot)
	if overview:
		target = Vector2(_full_width / 2, -storeys * floor_height / 2.0 + FLOOR_EDGE)
	var blend := 1.0 - exp(-delta * 10)
	camera.zoom = camera.zoom.lerp(Vector2.ONE * (_overview_zoom if overview else _walk_zoom), blend)
	camera.position = camera.position.lerp(target, blend)
	_pin.visible = overview
	_pin.position = foot - Vector2(0, 270)
	_pin.scale = Vector2.ONE / camera.zoom
	for i in storeys:
		var distance := absf(i + foot.y / floor_height) if climbing else float(absi(_level - i))
		var value := 1.0 if overview else lerpf(1.0, 0.40, smoothstep(0.5, 1.0, distance))
		_floors[i].modulate = _floors[i].modulate.lerp(Color(value, value, value), blend)
