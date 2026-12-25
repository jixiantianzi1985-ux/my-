extends Node2D
## 模块以行走面左端作原点，顶底对齐楼板。只绘制建筑本身，房间内容以后可挂在本节点下。
const SHELLS := preload("res://图片文件/场景/废城街区/room_shells.png")
const BLOCKS := preload("res://图片文件/场景/废城街区/blocks.png")
const SHADOW := Color("#111828")
const METAL := Color("#344050")
const GLASS := [
	Rect2(464, 123, 129, 133), Rect2(624, 124, 105, 128), Rect2(1352, 602, 153, 160)
]
var size: Vector2
var floor_edge: float
var _room_no := 0
var _entrance := false
var _level: int
var _side: int
var _flight := Vector2.ZERO
var _rng := RandomNumberGenerator.new()


func draw_room(number: int, entrance: bool) -> void:
	_room_no = number
	_entrance = entrance
	z_index = -10
	queue_redraw()


func draw_bay(level: int, side: int) -> void:
	_side = side
	_level = level
	z_index = -10
	queue_redraw()


func connect_floors(from_x: float, to_x: float) -> void:
	_flight = Vector2(from_x, to_x)
	# 楼梯延伸到上层栏杆，单独绘制以免被下一层底图盖住。
	var steps := Node2D.new()
	steps.name = "Flight"
	steps.z_index = 4
	steps.draw.connect(_draw_steps.bind(steps))
	add_child(steps)


func _draw() -> void:
	var bay := _room_no == 0
	var w := 1536 if bay else 2048
	_rng.seed = _room_no + 113 * _level + _side * 7
	draw_set_transform(Vector2(0, floor_edge - size.y), 0, size / Vector2(w, 1024))
	_wall(w, bay)
	if bay:
		_window(768, 426, 470, _level % 2)
		_plaque(286 if _side == 0 else 1250, 345, "%dF" % (_level + 1), 72, true)
	else:
		for i in 3:
			if _entrance and i == 1:
				_door()
			else:
				_window(488 + i * 536, 310, 622, (_room_no + i) % 3)
		_plaque(184, 462, str(_room_no), 50, false)
		if not _entrance:
			_cross(1854, 437, 0.74)
	for edge in [0, w - 94]:
		_pillar(edge)
	# 梁和楼板的所有模块共用同一横截面，不在过道立阻挡角色的碰撞体。
	_patch(Rect2(4, 474, 823, 70), Rect2(0, 0, w, 118), Color("#8894a7"))
	_patch(Rect2(4, 398, 824, 60), Rect2(0, 830, w, 154), Color("#b9c5d6"))
	_patch(Rect2(4, 474, 823, 24), Rect2(0, 982, w, 42), Color("#79879f"))
	draw_rect(Rect2(0, 824, w, 8), SHADOW)
	draw_rect(Rect2(0, 1015, w, 9), Color("#0a101a"))
	if not bay:
		for i in 3:
			if _entrance and i == 1:
				continue
			var x := 488.0 + i * 536
			for pane in 3:
				var a := x - 144 + pane * 97
				var glow := Color(0.58, 0.77, 1.0, 0.105)
				var edge := Color(glow, 0.005)
				draw_polygon(PackedVector2Array([Vector2(a, 834), Vector2(a + 88, 834),
						Vector2(a + 202, 980), Vector2(a + 80, 980)]),
						PackedColorArray([glow, glow, edge, edge]))


func _patch(cut: Rect2, rect: Rect2, tint := Color.WHITE) -> void:
	draw_texture_rect_region(SHELLS, rect, cut, tint)


func _wall(w: int, bay: bool) -> void:
	# 基层用旧灰泥纹理，变色和裂纹按房号固定，不反复平铺同一块破损。
	draw_rect(Rect2(0, 80, w, 750), Color("#364053") if bay else Color("#657181"))
	var plaster := Color(0.76, 0.82, 0.88, 0.5)
	for i in 4:
		var cut := Rect2(864, 571, 150, 69) if i % 2 else Rect2(1534, 574, 107, 74)
		_patch(cut, Rect2(i * w * 0.25, 103, w * 0.25, 433), plaster)
	var tile := Color("#364b55") if bay else Color("#507079")
	for i in range(0, w, 64):
		for j in 5:
			var p := Vector2(i, 510 + 64 * j)
			var base := tile * _rng.randf_range(0.89, 1.06)
			base.a = 1.0
			var missing := _rng.randf() < 0.035
			draw_rect(Rect2(p, Vector2(64, 64)), Color("#233039"))
			if not missing:
				draw_rect(Rect2(p + Vector2(2, 2), Vector2(60, 60)), base)
				draw_line(p + Vector2(4, 4), p + Vector2(60, 4), base.lightened(0.09), 3)
			var cut := Rect2(1490, 755 + 19 * _rng.randi_range(0, 3), 17, 18)
			_patch(cut, Rect2(p, Vector2(64, 64)), Color(1, 1, 1, 0.14))
			if _rng.randf() < 0.09:
				draw_polyline(PackedVector2Array([p, p + Vector2(14, 28), p + Vector2(25, 25),
						p + Vector2(_rng.randi_range(26, 60), 64)]), Color("#25323b"), 2, true)
	# 贴墙的防撞扶手、踢脚板与梁下阴影。
	for y in [506, 670, 809]:
		draw_rect(Rect2(0, y, w, 22), SHADOW)
		draw_rect(Rect2(0, y + 2, w, 13), METAL if bay else Color("#3f5359"))
		draw_rect(Rect2(0, y + 2, w, 3), Color("#839198"))
	for i in 10:
		draw_rect(Rect2(0, 110 + i * 10, w, 10), Color(0.03, 0.05, 0.1, 0.49 - 0.048 * i))


func _pillar(x: float) -> void:
	draw_rect(Rect2(x, 80, 94, 754), SHADOW)
	_patch(Rect2(1062, 158, 40, 142), Rect2(x + 4, 90, 86, 741), Color("#a3adb8"))
	_patch(Rect2(1054, 304, 54, 86), Rect2(x + 1, 630, 92, 200), Color("#a5a8b0"))
	_patch(Rect2(1037, 69, 81, 86), Rect2(x - 7, 93, 108, 99), Color("#a0abbf"))


func _window(x: float, w: float, bottom: float, style: int) -> void:
	var r := w * 0.5
	var center := Vector2(x, 210 + r * 0.62)
	var arch := PackedVector2Array([Vector2(x - r, bottom)])
	for j in 33:
		var a := PI + PI * j / 32
		arch.append(center + Vector2(r * cos(a), r * 0.70 * sin(a)))
	arch.append(Vector2(x + r, bottom))
	var glass: Rect2 = GLASS[style]
	var uv := PackedVector2Array()
	for pt in arch:
		var f := (pt - Vector2(x - r, center.y - r * 0.70)) / Vector2(w, bottom - center.y + r * 0.70)
		uv.append((glass.position + glass.size * f) / SHELLS.get_size())
	draw_polyline(arch, SHADOW, 66, true)
	draw_polyline(arch, Color("#7a838c"), 54, true)
	draw_polyline(arch, Color("#444955"), 36, true)
	draw_polygon(arch, PackedColorArray([Color("#ccd8ec")]), uv, SHELLS)
	draw_polyline(arch, Color("#171e2d"), 14, true)
	draw_line(Vector2(x - r, center.y), Vector2(x + r, center.y), SHADOW, 8)
	draw_line(Vector2(x, center.y - r * 0.70), Vector2(x, bottom), SHADOW, 7)
	for j in 9:
		var a := PI + PI * j / 8
		var v := Vector2(cos(a), sin(a) * 0.7)
		draw_line(center + v * (r + 10), center + v * (r + 41), SHADOW, 4)
	_patch(Rect2(446, 258, 157, 14), Rect2(x - r - 46, bottom - 3, w + 92, 37))


func _cross(x: float, y: float, factor: float) -> void:
	var radius := 95 * factor
	draw_circle(Vector2(x, y), radius + 4, Color("#252f3a"))
	draw_circle(Vector2(x, y), radius, Color("#bbb6a6"))
	draw_arc(Vector2(x, y), radius - 9, 0, TAU, 48, Color("#655f57"), 3, true)
	for v in [Vector2(0.42, 1.35), Vector2(1.35, 0.42)]:
		draw_rect(Rect2(Vector2(x,y) - v * radius / 2, v * radius), Color("#893d3b"))


func _door() -> void:
	# 采用医院外立面的原拱门。入口中心与进出判定共用房间中线。
	var contour := PackedVector2Array([Vector2(338, 686), Vector2(438, 626),
			Vector2(538, 686), Vector2(532, 699), Vector2(530, 864),
			Vector2(346, 864), Vector2(346, 699), Vector2(338, 686)])
	var poly := PackedVector2Array()
	var uv := PackedVector2Array()
	for point in contour:
		poly.append(Vector2(1024, 830) + (point - Vector2(438, 864)) * 2.55)
		uv.append(point / BLOCKS.get_size())
	draw_polyline(poly, SHADOW, 12, true)
	poly.resize(poly.size() - 1)
	uv.resize(uv.size() - 1)
	draw_polygon(poly, PackedColorArray([Color("#aeb5c1")]), uv, BLOCKS)


func _plaque(x: float, y: float, text: String, font_size: int, stairs: bool) -> void:
	var p := Rect2(x - 91, y - 49, 182, 98)
	draw_rect(p.grow(6), SHADOW)
	draw_rect(p, Color("#845e3e") if stairs else Color("#20444a"))
	draw_rect(p.grow(-5), Color("#c7b797"), false, 3)
	for offset in [-78, 78]:
		draw_circle(Vector2(x + offset, y), 5, SHADOW)
		draw_circle(Vector2(x + offset, y - 1), 3, Color("#adac9c"))
	draw_string(ThemeDB.fallback_font, Vector2(x - 84, y + font_size * 0.36), text,
			HORIZONTAL_ALIGNMENT_CENTER, 168, font_size, Color("#f1ebd4"))


func _draw_steps(steps: Node2D) -> void:
	# 每 32 像素层高对应一级踏步。端点取自角色的同一条楼梯路径。
	var a := Vector2(_flight.x, 0)
	var b := Vector2(_flight.y, -size.y)
	var count := roundi(size.y / 32)
	var stride := (b - a) / count
	var dx := signf(stride.x)
	var rail := Vector2(0, -160)
	var beam := Vector2(0, 29)
	steps.draw_line(a + beam, b + beam, SHADOW, 58, true)
	steps.draw_line(a + beam, b + beam, Color("#475464"), 47, true)
	steps.draw_line(a + beam, b + beam, Color("#232c3a"), 32, true)
	for i in count:
		var pos := a + stride * i
		var left := minf(pos.x, pos.x + stride.x)
		var step := Rect2(left - 5, pos.y - 7, absf(stride.x) + 10, 34)
		steps.draw_rect(step, SHADOW)
		steps.draw_texture_rect_region(SHELLS, step.grow(-3), Rect2(460 + (i % 3) * 45, 472, 42, 20))
		steps.draw_line(Vector2(left - 4, pos.y - 6), Vector2(left + absf(stride.x) + 4, pos.y - 6),
				Color("#b5b9bc"), 4)
		if i % 4 == 0:
			var screw := pos + beam
			steps.draw_circle(screw, 8, SHADOW)
			steps.draw_circle(screw - Vector2(1, 2), 5, Color("#909ba3"))
	for i in range(0, count + 1, 2):
		var pos := a + stride * i
		var thickness := 18 if i % 8 == 0 else 9
		steps.draw_line(pos, pos + rail, SHADOW, thickness)
		steps.draw_line(pos + Vector2(1, 0), pos + rail + Vector2(1, 0), Color("#646575"), thickness * 0.36)
		if i % 8 == 0:
			steps.draw_rect(Rect2(pos + Vector2(-14, -26), Vector2(28, 27)), Color("#252d36"))
			steps.draw_circle(pos + rail, 16, SHADOW)
			steps.draw_circle(pos + rail, 11, Color("#896f59"))
	var bar := Vector2(dx * 14, -11)
	steps.draw_line(a + rail - bar, b + rail + bar, SHADOW, 22, true)
	steps.draw_line(a + rail - bar, b + rail + bar, Color("#836856"), 13, true)
	steps.draw_line(a + rail - bar + Vector2(0, -5), b + rail + bar + Vector2(0, -5),
			Color("#c09b75"), 3, true)
	for end in [a, b]:
		steps.draw_rect(Rect2(end - Vector2(87, 1), Vector2(174, 22)), SHADOW)
		for i in 6:
			steps.draw_rect(Rect2(end + Vector2(i * 28 - 84, 3), Vector2(16, 10)), Color("#c99e57"))
