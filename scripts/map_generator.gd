extends Node2D
## 随机地图生成器（2026-12-20）
## 规则（用户定）：
## - 每列宽1024，相邻列路面高差<=1块瓦片(256px)，高差处放斜坡（升=(0,3)，降=(1,3)）
## - 道路两端不控制高度；端头是平路时用端头块（左(0,0)右(2,0)，带60/100px空隙）
## - 表面以下填充到统一底线（实心地块），底行用(x,2)毛边底
## - 图集1上层对应生成：单独TileMapLayer(上移128px，无碰撞)，平路左右拼接，
##   斜坡上放斜边对（升放左斜边(0,1)(0,2)，降放右斜边(2,1)(2,2)），中段随机装饰
## - 生成后自动合并碰撞（整条多边形无接缝）、放置角色/怪、设置相机边界

## 地图长度（列数，每列1024像素）
@export var map_columns := 40
## 路面高度范围（每级=一块瓦片高256像素）
@export var min_level := 0
@export var max_level := 4
## 最低路面再往下填几行土
@export var fill_rows_below := 2
## 相邻列保持同高的概率（越大越平缓）
@export var flat_chance := 0.5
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
const SAMPLE_STEP := 8 ## 合并碰撞表面采样间距(像素)

## 图集2泥土填充的随机装饰池
const GROUND_DECOR := [
	Vector2i(2, 3), Vector2i(2, 4), Vector2i(2, 5), Vector2i(2, 6),
	Vector2i(0, 5), Vector2i(0, 6), Vector2i(1, 5), Vector2i(1, 6), Vector2i(1, 1),
]
## 图集1平路中段的随机装饰池
const UPPER_DECOR := [
	Vector2i(1, 0), Vector2i(0, 3), Vector2i(1, 3), Vector2i(2, 3), Vector2i(1, 1),
]

var _rng := RandomNumberGenerator.new()
var _ground: TileMapLayer
var _upper: TileMapLayer
var _levels: Array[int] = []  ## 列边界高度(数量=列数+1)，每级256px
var _base_row := 0            ## 填充底线所在网格行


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


## 高度随机漫步：相邻列高差<=1级
func _gen_levels() -> void:
	_levels.resize(map_columns + 1)
	var lv := (min_level + max_level) / 2
	for i in range(map_columns + 1):
		_levels[i] = lv
		if _rng.randf() >= flat_chance:
			lv += 1 if _rng.randf() < 0.5 else -1
			lv = clampi(lv, min_level, max_level)


## 该列与右邻的高差：0=平路 1=升坡 -1=降坡
func _col_slope(c: int) -> int:
	return _levels[c + 1] - _levels[c]


## 该列表面瓦片所在网格行
func _surface_row(c: int) -> int:
	if _col_slope(c) == 0:
		return max_level - _levels[c]
	return max_level - maxi(_levels[c], _levels[c + 1])


## 世界坐标x处的路面高度（供放置角色/怪）
func surface_y_at(x: float) -> float:
	var c := clampi(int(x / TW), 0, map_columns - 1)
	var d := _col_slope(c)
	var top_y := float(_surface_row(c) * TH)
	if d == 0:
		return top_y
	var frac := clampf((x - c * TW) / TW, 0.0, 1.0)
	if d > 0:  # "/" 左低右高
		return top_y + TH * (1.0 - frac)
	# "\" 左高右低
	return top_y + TH * frac


func _place_ground() -> void:
	for c in range(map_columns):
		var d := _col_slope(c)
		var srow := _surface_row(c)
		var atlas := Vector2i(1, 0)
		if d == 0:
			if c == 0:
				atlas = Vector2i(0, 0)  # 左端头(留60px)
			elif c == map_columns - 1:
				atlas = Vector2i(2, 0)  # 右端头(留100px)
		else:
			atlas = Vector2i(0, 3) if d > 0 else Vector2i(1, 3)  # 升坡/降坡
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
		var d := _col_slope(c)
		var srow := _surface_row(c)
		if d == 0:
			var atlas: Vector2i
			if c == 0:
				atlas = Vector2i(0, 0)  # 左端
			elif c == map_columns - 1:
				atlas = Vector2i(2, 0)  # 右端
			else:
				atlas = UPPER_DECOR[_rng.randi_range(0, UPPER_DECOR.size() - 1)]  # 中段随机装饰
			_upper.set_cell(Vector2i(c, srow), SRC_UPPER, atlas)
		else:
			# 斜边成对出现：升坡放左斜边(0,1)(0,2)，降坡放右斜边(2,1)(2,2)
			var pair := [Vector2i(0, 1), Vector2i(0, 2)] if d > 0 else [Vector2i(2, 1), Vector2i(2, 2)]
			_upper.set_cell(Vector2i(c, srow), SRC_UPPER, pair[0])
			_upper.set_cell(Vector2i(c, srow + 1), SRC_UPPER, pair[1])


## 合并碰撞：采样所有瓦片碰撞取最上表面线，合成整条多边形（无接缝）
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

	# 表面折线直接由高度表生成：列边界c处 y=(max_level-levels[c])*TH，
	# 和表面瓦片的理想线（平底/对角斜面）完全一致。
	# 不从瓦片碰撞多边形采样：采样会在瓦片接缝处产生几像素的弯折，高速爬坡会卡住（2026-12-20 实测）
	var pts: Array = []
	for c in range(map_columns + 1):
		pts.append(Vector2(c * TW, (max_level - _levels[c]) * TH))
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

	# 每段坡面/平面一个凸四边形，相邻段共享顶点、侧边垂直向下共线，不外延。
	# 不用整块凹多边形：Godot会把凹多边形拆成凸块，坡顶凹顶点处的拆分接缝会卡住胶囊体；
	# 也不能沿表面线外延：外延会在坡顶翘出小台阶卡人（2026-12-20 三次实测）
	for i in range(pts.size() - 1):
		var a2: Vector2 = pts[i]
		var b2: Vector2 = pts[i + 1]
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


func _surface_at(g: PackedVector2Array, x: float) -> float:
	var best := INF
	for i in range(g.size()):
		var a := g[i]
		var b := g[(i + 1) % g.size()]
		if is_equal_approx(a.x, b.x):
			continue
		if x < minf(a.x, b.x) - 0.01 or x > maxf(a.x, b.x) + 0.01:
			continue
		var y: float = a.y + (b.y - a.y) * (x - a.x) / (b.x - a.x)
		if y < best:
			best = y
	return best


## 共线合并，减少顶点数
func _simplify(pts: Array, tol := 0.6) -> Array:
	var out: Array = [pts[0]]
	for i in range(1, pts.size() - 1):
		var p0: Vector2 = out[-1]
		var p1: Vector2 = pts[i]
		var p2: Vector2 = pts[i + 1]
		var cross := (p1.x - p0.x) * (p2.y - p0.y) - (p1.y - p0.y) * (p2.x - p0.x)
		if absf(cross) > tol * maxf(1.0, absf(p2.x - p0.x)):
			out.append(p1)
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
