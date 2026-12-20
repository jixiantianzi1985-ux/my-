extends Node2D
## 随机地图生成器（2026-12-20 多宽度坡版）
## 规则（用户定）：
## - 每列宽1024；路面随机漫步，平路与坡道交替；坡道每次升降恰好1级(256px)
## - 坡道宽度三种：1格陡坡/2格中坡/3格缓坡，随机权重=slope_w*_weight（用户定：缓坡最多陡坡最少）
## - 道路两端不控制高度；端头是平路时用端头块（左(0,0)右(2,0)，带60/100px空隙）
## - 表面以下填充到统一底线（实心地块），底行用(x,2)毛边底
## - 图集1上层对应生成：单独TileMapLayer(节点y=-128，无碰撞)，平路左右拼接+随机装饰；
##   坡道每格放两块：面层(顶面顺坡)+裙边(底面顺坡)，垂向叠放（同陡坡的旧逻辑）
## - 生成后自动合并碰撞（高度表直接生成理想折线+凸峰圆角）、放置角色/怪、设置相机边界

## 地图长度（列数，每列1024像素）
@export var map_columns := 40
## 路面高度范围（每级=一块瓦片高256像素）
@export var min_level := 0
@export var max_level := 4
## 最低路面再往下填几行土
@export var fill_rows_below := 2
## 每列保持平路的概率（越大越平缓；1-它=尝试起坡的概率）
@export var flat_chance := 0.5
## 坡道宽度权重：1格陡坡（一格内爬完256px，最陡）
@export var slope_w1_weight := 0.15
## 坡道宽度权重：2格中坡
@export var slope_w2_weight := 0.35
## 坡道宽度权重：3格缓坡（最平缓，用户要求最多）
@export var slope_w3_weight := 0.5
## 泥土填充里随机装饰块的出现概率
@export var ground_decor_chance := 0.2
## 随机种子：0=每次随机；固定数字=每次生成同一张图（调试用）
@export var map_seed := 0
## 运行时自动生成（关掉可以手画测试不被清掉）
@export var generate_on_ready := true
## 地面瓦片层节点路径
@export var ground_layer_path: NodePath = "../TileMapLayer"

const TW := 1024  ## 瓦片宽
const TH := 256   ## 瓦片高
const SRC_GROUND := 2  ## 图集2(daoluxia001)
const SRC_UPPER := 1   ## 图集1(daolushangceng001)

## 图集2坡道瓦片表（2026-12-20 按像素斜率解码）：宽度→从左到右各块
const RISE_TILES := {  # 升坡（左低右高）
	1: [Vector2i(0, 3)],
	2: [Vector2i(0, 4), Vector2i(1, 4)],
	3: [Vector2i(0, 8), Vector2i(1, 8), Vector2i(2, 8)],
}
const FALL_TILES := {  # 降坡（左高右低）
	1: [Vector2i(1, 3)],
	2: [Vector2i(0, 7), Vector2i(1, 7)],
	3: [Vector2i(0, 9), Vector2i(1, 9), Vector2i(2, 9)],
}
## 图集1上层瓦片表：面层=顶面顺坡（含厚度），裙边=顶平底面顺坡（垂在面层下）
const U_RISE_CRUST := {
	1: [Vector2i(0, 1)],
	2: [Vector2i(0, 3), Vector2i(1, 3)],
	3: [Vector2i(0, 7), Vector2i(1, 7), Vector2i(2, 7)],
}
const U_RISE_SKIRT := {
	1: [Vector2i(0, 2)],
	2: [Vector2i(0, 4), Vector2i(1, 4)],
	3: [Vector2i(0, 8), Vector2i(1, 8), Vector2i(2, 8)],
}
const U_FALL_CRUST := {
	1: [Vector2i(2, 1)],
	2: [Vector2i(1, 5), Vector2i(2, 5)],
	3: [Vector2i(0, 9), Vector2i(1, 9), Vector2i(2, 9)],
}
const U_FALL_SKIRT := {
	1: [Vector2i(2, 2)],
	2: [Vector2i(1, 6), Vector2i(2, 6)],
	3: [Vector2i(0, 10), Vector2i(1, 10), Vector2i(2, 10)],
}
## 图集2泥土填充的随机装饰池
const GROUND_DECOR := [
	Vector2i(2, 3), Vector2i(2, 4), Vector2i(2, 5), Vector2i(2, 6),
	Vector2i(0, 5), Vector2i(0, 6), Vector2i(1, 5), Vector2i(1, 6), Vector2i(1, 1),
]
## 图集1平路中段的随机装饰池（2026-12-20 新图集：平底整幅路面块）
const UPPER_DECOR := [
	Vector2i(1, 0), Vector2i(1, 1), Vector2i(1, 2), Vector2i(2, 3), Vector2i(0, 5),
]

var _rng := RandomNumberGenerator.new()
var _ground: TileMapLayer
var _upper: TileMapLayer
var _h: Array[float] = []   ## 列边界路面高度（世界像素y，数量=列数+1；y越小越高）
var _col_kind: Array = []   ## 每列内容：{"type":"flat","level":int} 或 {"type":"ramp","dir":±1,"w":1~3,"k":0~w-1,"level_lower":int}
var _base_row := 0          ## 填充底线所在网格行


func _ready() -> void:
	if generate_on_ready:
		generate()


## 生成整张地图（通关后重新开始时再调一次即可重新生成）
func generate() -> void:
	_ground = get_node(ground_layer_path) as TileMapLayer
	_rng.seed = map_seed if map_seed != 0 else randi()
	_base_row = max_level - min_level + fill_rows_below
	_setup_upper_layer()
	_gen_levels()
	_ground.clear()
	_upper.clear()
	_place_ground()
	_place_upper()
	_build_collision()
	_move_actors()
	_fit_camera()
	print("地图生成完成: %d列, 高度%d~%d, 种子%d" % [map_columns, min_level, max_level, _rng.seed])


## 上层装饰层：场景中已有的独立TileMapLayer（上移128px，无碰撞，2026-12-20 用户定）
func _setup_upper_layer() -> void:
	_upper = get_parent().get_node("UpperLayer") as TileMapLayer


## 路面随机漫步：平路/坡道交替。坡道一次升降恰好1级，宽度按权重随机（1/2/3格）
func _gen_levels() -> void:
	_h.resize(map_columns + 1)
	_col_kind.resize(map_columns)
	var bl: Array[float] = []  # 边界高度（单位=级，越大越高）
	bl.resize(map_columns + 1)
	var level := float((min_level + max_level) / 2)
	var c := 0
	bl[0] = level
	while c < map_columns:
		var remaining := map_columns - c
		var dir := 0
		if _rng.randf() >= flat_chance and remaining >= 2:
			var dirs: Array[int] = []
			if level < max_level:
				dirs.append(1)
			if level > min_level:
				dirs.append(-1)
			if dirs.size() > 0:
				dir = dirs[_rng.randi_range(0, dirs.size() - 1)]
		if dir != 0:
			var w := mini(_pick_width(), remaining)
			var level0 := level
			for k in range(w):
				_col_kind[c + k] = {
					"type": "ramp", "dir": dir, "w": w, "k": k,
					"level_lower": int(level0) if dir > 0 else int(level0) - 1,
				}
				bl[c + k + 1] = level0 + dir * float(k + 1) / w
			level = level0 + dir
			c += w
		else:
			_col_kind[c] = {"type": "flat", "level": int(level)}
			bl[c + 1] = level
			c += 1
	# 边界高度转成世界像素y（级越高y越小）
	for i in range(map_columns + 1):
		_h[i] = (max_level - bl[i]) * TH


## 按权重随机坡道宽度：1格/2格/3格
func _pick_width() -> int:
	var total := slope_w1_weight + slope_w2_weight + slope_w3_weight
	var r := _rng.randf() * total
	if r < slope_w1_weight:
		return 1
	if r < slope_w1_weight + slope_w2_weight:
		return 2
	return 3


## 该列表面瓦片所在网格行（坡道各块全在同一行= max_level-较低级-1，像素分析验证）
func _surface_row(c: int) -> int:
	var info: Dictionary = _col_kind[c]
	if info["type"] == "flat":
		return max_level - int(info["level"])
	return max_level - int(info["level_lower"]) - 1


## 世界坐标x处的路面高度（供放置角色/怪）：边界折线线性插值
func surface_y_at(x: float) -> float:
	var fx := clampf(x / TW, 0.0, float(map_columns))
	var c := clampi(int(fx), 0, map_columns - 1)
	return lerpf(_h[c], _h[c + 1], fx - c)


func _place_ground() -> void:
	for c in range(map_columns):
		var info: Dictionary = _col_kind[c]
		var srow := _surface_row(c)
		var atlas := Vector2i(1, 0)
		if info["type"] == "flat":
			if c == 0:
				atlas = Vector2i(0, 0)  # 左端头(留60px)
			elif c == map_columns - 1:
				atlas = Vector2i(2, 0)  # 右端头(留100px)
		else:
			var table := RISE_TILES if info["dir"] > 0 else FALL_TILES
			atlas = table[info["w"]][info["k"]]
		_ground.set_cell(Vector2i(c, srow), SRC_GROUND, atlas)
		# 填充到底线：中段(x,1)，底行(x,2)；x部分随列位置取端头变体
		var x_part := 0 if c == 0 else (2 if c == map_columns - 1 else 1)
		for r in range(srow + 1, _base_row + 1):
			var fill := Vector2i(x_part, 2 if r == _base_row else 1)
			if x_part == 1 and _rng.randf() < ground_decor_chance:
				fill = GROUND_DECOR[_rng.randi_range(0, GROUND_DECOR.size() - 1)]
			_ground.set_cell(Vector2i(c, r), SRC_GROUND, fill)


func _place_upper() -> void:
	for c in range(map_columns):
		var info: Dictionary = _col_kind[c]
		var srow := _surface_row(c)
		if info["type"] == "flat":
			var atlas: Vector2i
			if c == 0:
				atlas = Vector2i(0, 0)  # 左端
			elif c == map_columns - 1:
				atlas = Vector2i(2, 0)  # 右端
			else:
				atlas = UPPER_DECOR[_rng.randi_range(0, UPPER_DECOR.size() - 1)]  # 中段随机装饰
			_upper.set_cell(Vector2i(c, srow), SRC_UPPER, atlas)
		else:
			# 坡道每格两块：面层(顶面顺坡)在上，裙边(底面顺坡)垂下一格
			var crust := U_RISE_CRUST if info["dir"] > 0 else U_FALL_CRUST
			var skirt := U_RISE_SKIRT if info["dir"] > 0 else U_FALL_SKIRT
			_upper.set_cell(Vector2i(c, srow), SRC_UPPER, crust[info["w"]][info["k"]])
			_upper.set_cell(Vector2i(c, srow + 1), SRC_UPPER, skirt[info["w"]][info["k"]])


## 合并碰撞：表面折线直接由高度表生成（零弯折）+ 凸峰圆角，每段凸四边形
func _build_collision() -> void:
	var polys: Array = []
	var src := _ground.tile_set.get_source(SRC_GROUND) as TileSetAtlasSource
	for cell in _ground.get_used_cells():
		var ac := _ground.get_cell_atlas_coords(cell)
		var td := src.get_tile_data(ac, 0)
		if td.get_collision_polygons_count(0) == 0:
			continue
		var origin := Vector2(cell.x * TW + TW / 2, cell.y * TH + TH / 2)
		var g := PackedVector2Array()
		for p in td.get_collision_polygon_points(0, 0):
			g.append(origin + p)
		polys.append(g)

	var x_min := INF
	var x_max := -INF
	var y_bottom := -INF
	for g in polys:
		for p in g:
			x_min = minf(x_min, p.x)
			x_max = maxf(x_max, p.x)
			y_bottom = maxf(y_bottom, p.y)
	y_bottom += 4.0

	# 表面折线=高度表边界点（2026-12-20：不采样瓦片碰撞，采样会在接缝产生弯折卡人）
	var pts: Array = []
	for c in range(map_columns + 1):
		pts.append(Vector2(c * TW, _h[c]))
	# 裁剪到实际有碰撞的x范围（端头瓦片左右留空）
	while pts.size() > 1 and pts[1].x <= x_min:
		pts.pop_front()
	if pts[0].x < x_min:
		pts[0] = Vector2(x_min, surface_y_at(x_min))
	while pts.size() > 1 and pts[-2].x >= x_max:
		pts.pop_back()
	if pts[-1].x > x_max:
		pts[-1] = Vector2(x_max, surface_y_at(x_max))
	pts = _fillet_peaks(pts)

	# 挂到 MergedGround
	var mg := get_parent().get_node_or_null("MergedGround") as StaticBody2D
	if mg == null:
		mg = StaticBody2D.new()
		mg.name = "MergedGround"
		get_parent().add_child(mg)
	for ch in mg.get_children():
		ch.queue_free()

	# 每段坡面/平面一个凸四边形，相邻段共享顶点、侧边垂直向下共线，不外延
	for i in range(pts.size() - 1):
		var a2: Vector2 = pts[i]
		var b2: Vector2 = pts[i + 1]
		if (b2 - a2).length() < 0.5:  # 亚像素碎段：跳过，防退化四边形
			continue
		var cp := CollisionPolygon2D.new()
		cp.polygon = PackedVector2Array([a2, b2, Vector2(b2.x, y_bottom), Vector2(a2.x, y_bottom)])
		mg.add_child(cp)


## 凸峰圆角（2026-12-20）：胶囊体蹭过尖峰顶点时，引擎顶点法线方向"抛硬币"，
## 偶尔给出朝左下的"墙"法线把速度清零形成死锁（floor_block_on_wall=false 也救不回）。
## 把每个凸峰（表面向下弯的顶点）切成 R=PEAK_FILLET_R 的圆弧，法线在坡面间平滑过渡，永不下指。
const PEAK_FILLET_R := 96.0  ## 坡顶圆角半径（偏离原顶点<1px，视觉无感）
const PEAK_FILLET_SEGS := 8  ## 圆弧离散段数
func _fillet_peaks(pts: Array) -> Array:
	var out: Array = [pts[0]]
	for i in range(1, pts.size() - 1):
		var p: Vector2 = pts[i]
		var d1: Vector2 = (p - pts[i - 1]).normalized()
		var d2: Vector2 = (pts[i + 1] - p).normalized()
		var cross: float = d1.x * d2.y - d1.y * d2.x
		if cross <= 0.0:  # 平面/山谷（凹）不动；只削凸峰
			out.append(p)
			continue
		var theta: float = acos(clampf(d1.dot(d2), -1.0, 1.0))
		var t: float = PEAK_FILLET_R * tan(theta / 2.0)
		if t < 2.0:  # 亚像素"微峰"（浮点尾差）：圆角无意义，还会产生退化四边形
			out.append(p)
			continue
		var t1: Vector2 = p - d1 * t
		var t2: Vector2 = p + d2 * t
		var center: Vector2 = p + (d2 - d1).normalized() * (PEAK_FILLET_R / cos(theta / 2.0))
		var a1: float = (t1 - center).angle()
		var a2: float = (t2 - center).angle()
		var sweep: float = fposmod(a2 - a1 + PI, TAU) - PI  # 短弧方向
		out.append(t1)
		for k in range(1, PEAK_FILLET_SEGS):
			var ang: float = a1 + sweep * k / PEAK_FILLET_SEGS
			out.append(center + Vector2(cos(ang), sin(ang)) * PEAK_FILLET_R)
		out.append(t2)
	out.append(pts[-1])
	return out


## 把角色和怪放到路面上
func _move_actors() -> void:
	var root := get_parent()
	var player := root.get_node_or_null("Player") as Node2D
	if player:
		var px := float(TW + TW / 2)
		player.global_position = Vector2(px, surface_y_at(px) - 80.0)
	var gw := root.get_node_or_null("Guaiwu001") as Node2D
	if gw:
		var gx := float(4 * TW + TW / 2)
		gw.global_position = Vector2(gx, surface_y_at(gx) - 80.0)


## 相机边界匹配地图范围
func _fit_camera() -> void:
	var root := get_parent()
	var right := map_columns * TW
	var bottom := (_base_row + 1) * TH
	for name in ["Camera2D", "PhantomCamera2D"]:
		var cam := root.get_node_or_null(name)
		if cam:
			cam.set("limit_right", right)
			cam.set("limit_bottom", bottom)
