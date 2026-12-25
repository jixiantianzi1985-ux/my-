extends Node2D
## 随机地图生成器（2026-12-20 多宽度坡版）
## 规则（用户定）：
## - 每列宽1024；路面随机漫步，平路与坡道交替；坡道每次升降恰好1级(256px)
## - 坡道宽度三种：1格陡坡/2格中坡/3格缓坡，随机权重=slope_w*_weight（用户定：缓坡最多陡坡最少）
## - 道路两端不控制高度；端头是平路时用端头块（左(0,0)右(2,0)，带60/100px空隙）
## - 表面以下填充到统一底线（实心地块），底行用(x,2)毛边底
## - 图集1上层对应生成：单独TileMapLayer(节点y=-128，无碰撞)，平路左右拼接+随机装饰；
##   坡道每格放两块：面层(顶面顺坡)+裙边(底面顺坡)，垂向叠放（同陡坡的旧逻辑）
## - 同级连续平路上随机撒后层装饰图（图片文件/场景/道路后层图，按宽度分文件夹，底部对齐路面，z=-3在道路后方）
## - 生成后自动合并碰撞（高度表直接生成理想折线+凸峰圆角）、放置角色/怪、设置相机边界

## 路面已完成，供前景按实际地势布置独立物件。
signal road_built(width: float, spawn_x: float, height_at: Callable)

## 地图长度（列数，每列1024像素）
@export var map_columns := 40
## 路面高度范围（每级=一块瓦片高256像素）
@export var min_level := 0
@export var max_level := 4
## 最低路面再往下填几行土
@export var fill_rows_below := 2
## 每列保持平路的概率（越大越平缓；1-它=尝试起坡的概率）
@export var flat_chance := 0.5
## 消峰填谷：起坡后至少多少列平路才允许下一次起坡（越大水平路越长越多）
@export var min_flat_run := 3
## 消峰填谷：相邻两次坡道方向相反（形成山峰/山谷）的概率，0=永不掉头一路平坡，1=完全随机
@export var peak_valley_chance := 0.15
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
## 手工出生街区，中心对齐出生点。指定后在地图中间预留 10 列平路，左右照常生成。
@export var start_street: Node2D
## 后层装饰：每个放置机会的成功率（越大越密，0=关闭）
@export var back_decor_chance := 0.65
## 后层装饰：两件之间的最小间距（像素）
@export var back_decor_gap_min := 64.0
## 后层装饰：两件之间的最大间距（像素）
@export var back_decor_gap_max := 384.0
## 后层装饰：大件（≥1024宽）优先概率——每条放得下的平路段以此概率放一件大件，在平台生成【之前】执行（2026-12-24 用户定提高1024/2048出现率）
@export var back_decor_large_chance := 0.4
## 后层装饰：底部往地里沉几像素（让根部扎进路面，更自然）
@export var back_decor_sink := 8.0
## 后层装饰层节点路径
@export var back_decor_layer_path: NodePath = "../BackDecorLayer"
## 跳跃平台：每段够长的平路生成平台的概率（0=关闭）
@export var platform_chance := 0.35
## 跳跃平台：命中堆叠时，长(2048)在下面、短(1024)在上面的概率（短的不超出长的范围，层间距=platform_drop）
@export var platform_stack_chance := 0.5
## 跳跃平台：平台图底从路面位置向下沉入的像素（2026-12-24 用户定20：图底扎进路面下20px，
## 台面=碰撞面露出在路面上方≈307px（图342高时），玩家跳跃≈308勉强够到——再调小台面就跳不上去了；堆叠时每层图底再向上100）
@export var platform_drop := 20.0
## 堆叠时小平台(1024)图底从大平台(2048)台面【向下】扎入的像素（2026-12-24 用户定20：和大平台扎路面同一逻辑，层差≈307px=跳跃极限内）
@export var platform_stack_gap := 20.0
## 跳跃平台：碰撞框从图顶下移的像素（2026-12-24 用户定15）
@export var platform_col_drop := 15.0
## 跳跃平台：碰撞框厚度（像素，单向碰撞——下面跳得上去、上面站得住、水平走不挡路）
@export var platform_col_thick := 24.0
## 平台物品贴图（显示宽度最大 96 像素），留空时使用原来的 64 宽装饰。
@export var platform_items: Array[Texture2D] = []
## 每个平台刷随机物品的概率。
@export var platform_item_chance := 0.7
## 平台物品：每个平台最多刷几个
@export var platform_item_max := 2
## 平台层节点路径（不存在会自动创建，z=-5 在道路后方）
@export var platform_layer_path: NodePath = "../PlatformLayer"

const TW := 1024  ## 瓦片宽
const TH := 256   ## 瓦片高
const STREET_COLUMNS := 10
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
## 后层装饰图根目录（按宽度分文件夹：宽度64图/128图/...，文件夹名解析出宽度）
const BACK_DECOR_DIR := "res://图片文件/场景/道路后层图"
## ≤此宽度的后层装饰可刷在全地形（含坡道，2026-12-20 用户定：64/128/256全地形，大件只刷平路）
const BACK_DECOR_ALL_TERRAIN_MAX_W := 256
## 跳跃平台图文件夹名（宽度→文件夹）：1024/2048平台（2026-12-24）
const PLATFORM_DIRS := { 1024: "宽度1024平台", 2048: "宽度2048平台" }

var _rng := RandomNumberGenerator.new()
var _street_begin := 0
var _street_end := 0  # 不含这一列。两者均为 0 时整张图都走随机生成。
var _ground: TileMapLayer
var _upper: TileMapLayer
var _h: Array[float] = []   ## 列边界路面高度（世界像素y，数量=列数+1；y越小越高）
var _col_kind: Array = []   ## 每列内容：{"type":"flat","level":int} 或 {"type":"ramp","dir":±1,"w":1~3,"k":0~w-1,"level_lower":int}
var _base_row := 0          ## 填充底线所在网格行
var _back_decor_lib: Dictionary = {}  ## 后层装饰库：宽度px -> Texture2D数组（首次生成时加载）
var _placed_intervals: Array = []     ## 已放装饰的x区间(Vector2=x0,x1)，防重叠
var _platform_lib: Dictionary = {}    ## 平台贴图库：宽度px(1024/2048) -> Texture2D数组
var _platform_intervals: Array = []   ## 已放一层平台的x区间（同层防重叠；上下堆叠不算重叠）
var _platform_layer: Node2D = null    ## 平台层缓存：首次创建时父节点正忙只能 deferred 入树，靠缓存复用防重复建层


func _ready() -> void:
	if generate_on_ready:
		generate()


## 生成整张地图（通关后重新开始时再调一次即可重新生成）
func generate() -> void:
	_ground = get_node(ground_layer_path) as TileMapLayer
	_rng.seed = map_seed if map_seed != 0 else randi()
	_base_row = max_level - min_level + fill_rows_below
	_setup_upper_layer()
	_reserve_street()
	_gen_levels()
	_ground.clear()
	_upper.clear()
	_place_ground()
	_place_upper()
	_place_large_decor()  # 大件装饰(≥1024)最先放：平台覆盖约7成路面，平台之后大件找不到空档（2026-12-24 用户要求提高1024/2048出现率）
	_place_platforms()    # 平台其次（功能性地形优先于小装饰），避开大件装饰；小装饰最后避开平台和一切（平台和装饰不重叠）
	_place_back_decor()
	_build_collision()
	_move_actors()
	_fit_camera()
	road_built.emit(float(map_columns * TW), _spawn_x(), surface_y_at)
	_warm_textures.call_deferred()  # 等场景装配完再预热（直接调用会撞"父节点正忙"被拒）
	print("地图生成完成: %d列, 高度%d~%d, 种子%d" % [map_columns, min_level, max_level, _rng.seed])


## 纹理预热（2026-12-20，治"跑一段卡一下"）：贴图首次进入视野才上传显卡，
## 大图上传=峰值帧100ms+。开局把全部装饰贴图缩微到镜头前渲染3帧，强制提前上传。
func _warm_textures() -> void:
	if _back_decor_lib.is_empty() and _platform_lib.is_empty():
		return
	var holder := Node2D.new()
	holder.name = "_TexWarm"
	holder.z_index = -50  # 保留视口内预热，放在天空后面，开场不露出缩略图黑点
	get_parent().add_child(holder)
	var base := Vector2(_spawn_x(), surface_y_at(_spawn_x()) - 400.0)
	var x := 0.0
	for w in _back_decor_lib:
		for tex in _back_decor_lib[w]:
			var sp := Sprite2D.new()
			sp.texture = tex
			sp.scale = Vector2(0.005, 0.005)  # 缩到几乎看不见，只为触发上传
			sp.position = base + Vector2(x, 0)
			holder.add_child(sp)
			x += 12.0
	# 平台大图也预热（2026-12-24：大图首次进视野才上传显卡=峰值卡顿，必须提前）
	for pw in _platform_lib:
		for tex in _platform_lib[pw]:
			var sp := Sprite2D.new()
			sp.texture = tex
			sp.scale = Vector2(0.005, 0.005)
			sp.position = base + Vector2(x, 0)
			holder.add_child(sp)
			x += 12.0
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	holder.queue_free()


## 上层装饰层：场景中已有的独立TileMapLayer（上移128px，无碰撞，2026-12-20 用户定）
func _setup_upper_layer() -> void:
	_upper = get_parent().get_node("UpperLayer") as TileMapLayer


func _reserve_street() -> void:
	_street_begin = 0
	_street_end = 0
	if start_street == null:
		return
	# 两端至少各留两列，短测试地图仍可独立使用。
	start_street.visible = map_columns >= STREET_COLUMNS + 4
	start_street.process_mode = PROCESS_MODE_INHERIT if start_street.visible else PROCESS_MODE_DISABLED
	if start_street.visible:
		_street_begin = floori((map_columns - STREET_COLUMNS) * 0.5)
		_street_end = _street_begin + STREET_COLUMNS


func _spawn_x() -> float:
	if _street_end > 0:
		return (_street_begin + _street_end) * TW * 0.5
	return TW * 1.5


## 路面随机漫步：平路/坡道交替。坡道一次升降恰好1级，宽度按权重随机（1/2/3格）
func _gen_levels() -> void:
	_h.resize(map_columns + 1)
	_col_kind.resize(map_columns)
	var bl: Array[float] = []  # 边界高度（单位=级，越大越高）
	bl.resize(map_columns + 1)
	var level := float(min_level + max_level) / 2.0
	var c := 0
	var flat_since_ramp := min_flat_run  # 距上次坡道结束的平路列数（开局即可起坡）
	var last_dir := 0                    # 上一次坡道方向（消峰填谷：倾向延续）
	bl[0] = level
	while c < map_columns:
		# 限制整段坡的宽度，它的最后一块也不能伸进固定建筑脚下。
		var remaining := _street_begin - c if c < _street_begin else map_columns - c
		var dir := 0
		var in_street := c >= _street_begin and c < _street_end
		if not in_street and _rng.randf() >= flat_chance and remaining >= 2 and flat_since_ramp >= min_flat_run:
			var dirs: Array[int] = []
			if level < max_level:
				dirs.append(1)
			if level > min_level:
				dirs.append(-1)
			if dirs.size() > 0:
				if last_dir != 0 and dirs.has(last_dir) and _rng.randf() >= peak_valley_chance:
					dir = last_dir  # 延续上次坡向（消峰填谷：减少掉头）
				else:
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
			last_dir = dir
			flat_since_ramp = 0
			c += w
		else:
			_col_kind[c] = {"type": "flat", "level": int(level)}
			bl[c + 1] = level
			flat_since_ramp += 1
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
			elif c >= _street_begin and c < _street_end:
				atlas = UPPER_DECOR[(c - _street_begin) % UPPER_DECOR.size()]
			else:
				atlas = UPPER_DECOR[_rng.randi_range(0, UPPER_DECOR.size() - 1)]  # 中段随机装饰
			_upper.set_cell(Vector2i(c, srow), SRC_UPPER, atlas)
		else:
			# 坡道每格两块：面层(顶面顺坡)在上，裙边(底面顺坡)垂下一格
			var crust := U_RISE_CRUST if info["dir"] > 0 else U_FALL_CRUST
			var skirt := U_RISE_SKIRT if info["dir"] > 0 else U_FALL_SKIRT
			_upper.set_cell(Vector2i(c, srow), SRC_UPPER, crust[info["w"]][info["k"]])
			_upper.set_cell(Vector2i(c, srow + 1), SRC_UPPER, skirt[info["w"]][info["k"]])


## 大件后层装饰（≥1024宽，2026-12-24）：在平台生成【之前】放——实测平台覆盖约7成路面，
## 平台之后大件几乎找不到1024以上的连续空档。每条同级连续平路段按 back_decor_large_chance 概率放一件；
## 平台生成时会避开已放装饰（_overlaps_placed），占用区间记录在 _placed_intervals
func _place_large_decor() -> void:
	_placed_intervals.clear()
	if _street_end > 0:
		_placed_intervals.append(Vector2(_street_begin * TW, _street_end * TW))
	var layer := get_node_or_null(back_decor_layer_path) as Node2D
	if layer == null:
		return
	for ch in layer.get_children():
		ch.queue_free()  # 重新生成时清空装饰层（本函数最先跑，清层放这里）
	_load_back_decor_lib()
	if _back_decor_lib.is_empty() or back_decor_large_chance <= 0.0:
		return
	var large: Array = _back_decor_lib.keys().filter(func(w): return int(w) >= 1024)
	if large.is_empty():
		return
	var count := 0
	var c := 0
	while c < map_columns:
		if c == _street_begin and _street_end > 0:
			c = _street_end
			continue
		var info: Dictionary = _col_kind[c]
		if info["type"] != "flat":
			c += 1
			continue
		var level: int = info["level"]
		var run_start := c
		var run_end := _street_begin if c < _street_begin else map_columns
		while c < run_end and _col_kind[c]["type"] == "flat" and int(_col_kind[c]["level"]) == level:
			c += 1
		var run_len_px := float((c - run_start) * TW)
		var fit: Array = large.filter(func(w): return float(w) <= run_len_px)
		if fit.is_empty() or _rng.randf() > back_decor_large_chance:
			continue
		var w: int = fit[_rng.randi_range(0, fit.size() - 1)]
		var px := _rng.randf_range(float(run_start * TW), float(c * TW) - float(w))
		_spawn_decor(w, px, float(max_level - level) * TH, layer)
		count += 1
	print("大件装饰: %d件" % count)


## 后层装饰（2026-12-20 用户定）：图片按宽度分文件夹，随机刷在同高度的连续平路上，
## 底部对齐路面（图集2地形的上边缘），图层在道路后方（BackDecorLayer z=-3）
func _place_back_decor() -> void:
	var layer := get_node_or_null(back_decor_layer_path) as Node2D
	if layer == null:
		return
	_load_back_decor_lib()
	if _back_decor_lib.is_empty() or back_decor_chance <= 0.0:
		return
	var widths := _back_decor_lib.keys()
	widths.sort()
	# 第一遍：找出所有"同级连续平路段"，逐段撒装饰（所有宽度）
	var count := 0
	var c := 0
	while c < map_columns:
		var info: Dictionary = _col_kind[c]
		if info["type"] != "flat":
			c += 1
			continue
		var level: int = info["level"]
		var run_start := c
		while c < map_columns and _col_kind[c]["type"] == "flat" and int(_col_kind[c]["level"]) == level:
			c += 1
		count += _scatter_in_run(run_start, c, level, widths, layer)
	# 第二遍：小件（≤256宽）撒全地形含坡道
	count += _scatter_small_all_terrain(widths, layer)
	print("后层装饰: %d件" % count)


## 在一段连续平路（列[col0,col1)，同一高度）里随机撒装饰（大件已在 _place_large_decor 里先放了，这里主要撒中小件）
func _scatter_in_run(col0: int, col1: int, level: int, widths: Array, layer: Node2D) -> int:
	var surface_y := float(max_level - level) * TH
	var x := float(col0 * TW)
	var end_x := float(col1 * TW)
	var placed := 0
	while x + 64.0 <= end_x:
		if _rng.randf() < back_decor_chance:
			var fit: Array = widths.filter(func(w): return x + float(w) <= end_x)
			if not fit.is_empty():
				var w: int = fit[_rng.randi_range(0, fit.size() - 1)]
				# 避开平台和已放装饰（2026-12-24 用户定：平台和装饰不能重叠）
				if not _overlaps_platform(x, x + float(w)) and not _overlaps_placed(x, x + float(w)):
					_spawn_decor(w, x, surface_y, layer)
					placed += 1
					x += float(w) + _rng.randf_range(back_decor_gap_min, back_decor_gap_max)
					continue
		x += 64.0
	return placed


## 放一件后层装饰：水平居中于x起点的w宽占位，底部对齐 surface_y 并下沉 back_decor_sink，记录占用区间
func _spawn_decor(w: int, x: float, surface_y: float, layer: Node2D) -> void:
	var pool: Array = _back_decor_lib[w]
	var tex: Texture2D = pool[_rng.randi_range(0, pool.size() - 1)]
	var sp := Sprite2D.new()
	sp.texture = tex
	sp.position = Vector2(x + float(w) / 2.0, surface_y - tex.get_height() / 2.0 + back_decor_sink)
	layer.add_child(sp)
	_placed_intervals.append(Vector2(x, x + float(w)))


## 第二遍：小件装饰（≤BACK_DECOR_ALL_TERRAIN_MAX_W）撒全地形（含坡道），底部对齐所在位置的路面高度
func _scatter_small_all_terrain(widths: Array, layer: Node2D) -> int:
	var small: Array = widths.filter(func(w): return int(w) <= BACK_DECOR_ALL_TERRAIN_MAX_W)
	if small.is_empty():
		return 0
	var placed := 0
	var x := float(TW)  # 两端各留一列不刷
	var end_x := float((map_columns - 1) * TW)
	while x + 64.0 <= end_x:
		if _rng.randf() < back_decor_chance:
			var w: int = small[_rng.randi_range(0, small.size() - 1)]
			var cx := x + float(w) / 2.0
			# 避开其他装饰，也避开平台（2026-12-24 用户定：平台和装饰不能重叠）
			if not _overlaps_placed(x, x + float(w)) and not _overlaps_platform(x, x + float(w)):
				var pool: Array = _back_decor_lib[w]
				var tex: Texture2D = pool[_rng.randi_range(0, pool.size() - 1)]
				var sp := Sprite2D.new()
				sp.texture = tex
				# 坡道上按装饰中心点的路面高度对齐
				sp.position = Vector2(cx, surface_y_at(cx) - tex.get_height() / 2.0 + back_decor_sink)
				layer.add_child(sp)
				_placed_intervals.append(Vector2(x, x + float(w)))
				placed += 1
				x += float(w) + _rng.randf_range(back_decor_gap_min, back_decor_gap_max)
				continue
		x += 64.0
	return placed


## 检查x区间是否与已放装饰重叠
func _overlaps_placed(x0: float, x1: float) -> bool:
	for iv in _placed_intervals:
		if x0 < iv.y and x1 > iv.x:
			return true
	return false


## ============ 跳跃平台（2026-12-24）============
## 平台=立在路面上的单向碰撞石墙：图底=路面+platform_drop(扎进路面下100px)，
## 碰撞框在图顶再下移 platform_col_drop(15px)，台面露出在路面上方约227px（跳跃≈308可上）。
## 单向碰撞（one_way）：从下面跳上去、站在上面不掉、水平走不挡路（没执行跳跃默认走大路）。
## 斜坡：参考路面=平台范围内路面的最低点（y最大处），保证图底各处都扎进路面。
## 堆叠：长(2048)在下、短(1024)在上（图底再向上100px，台面更高），短的x范围⊂长的。
## ⚠️ 图层顺序（2026-12-24 用户定）：越上方的平台越靠后——上层 z=0、下层 z=1；物品 z=2 永远在所有平台前方
## ⚠️ 平台和后层装饰不能重叠（2026-12-24 用户定；以后有例外用户会单独说）
func _place_platforms() -> void:
	var layer := _platform_layer
	if layer == null or not is_instance_valid(layer):
		layer = get_node_or_null(platform_layer_path) as Node2D
	if layer == null:
		# 场景里没有就自动建在道路和装饰后面。
		# ⚠️ _ready 链里父节点正忙，add_child 会被拒——deferred 入树；平台先挂上游离的 layer，入树时一起激活
		layer = Node2D.new()
		layer.name = "PlatformLayer"
		layer.z_index = -5  # 平台全局z=-5/-4，物品=-3——图集2道路(-2)/图集1上层(-1)都在平台前面（2026-12-24 用户定）；⚠️内部z会叠加，-3时下层平台全局=-2会和道路撞车同层后画盖住道路
		get_parent().add_child.call_deferred(layer)
		_platform_layer = layer
	for ch in layer.get_children():
		ch.queue_free()
	_load_platform_lib()
	_platform_intervals.clear()
	if platform_items.is_empty():
		_load_back_decor_lib()
	if _platform_lib.is_empty() or platform_chance <= 0.0:
		return
	var count := 0
	var x := float(TW)  # 两端各留一列不刷
	var end_x := float((map_columns - 1) * TW)
	while x + 1024.0 <= end_x:
		if _rng.randf() < platform_chance:
			# 选宽度：右侧空间够才允许2048
			var width_choices: Array = [1024]
			if _platform_lib.has(2048) and x + 2048.0 <= end_x:
				width_choices.append(2048)
			var w: int = width_choices[_rng.randi_range(0, width_choices.size() - 1)]
			# 平台避开同层平台，也避开已放的大件装饰（大件装饰先于平台生成，2026-12-24）
			if not _overlaps_platform(x, x + float(w)) and not _overlaps_placed(x, x + float(w)):
				# 参考路面=平台范围内路面的最低点（斜坡取低点）
				var ref_y := _lowest_surface_y(x, x + float(w))
				var bottom_y := ref_y + platform_drop  # 图底扎进路面下100px
				if w == 2048 and _platform_lib.has(1024) and _rng.randf() < platform_stack_chance:
					# 双层（2026-12-24 用户定）：长(2048)在下，短(1024)在上——短平台图底扎进【大平台台面】platform_stack_gap 像素，
					# 和平台扎路面同一逻辑（层差=大墙高-gap-15≈307px，跳跃极限内）；短的x范围⊂长的
					var sx := _rng.randf_range(x, x + float(w) - 1024.0)
					var lower_walk: float = _create_platform(w, x + float(w) / 2.0, bottom_y, layer, false)
					count += 1
					_create_platform(1024, sx + 512.0, lower_walk + platform_stack_gap, layer, true)  # 返回值是台面y坐标，不能加进计数
					count += 1
				else:
					_create_platform(w, x + float(w) / 2.0, bottom_y, layer, false)
					count += 1
				_platform_intervals.append(Vector2(x, x + float(w)))
				x += float(w) + _rng.randf_range(128.0, 512.0)
				continue
		x += 64.0
	print("跳跃平台: %d个" % count)


## 建一个平台：StaticBody2D + 贴图 + 顶部单向碰撞框。
## bottom_y=图底边的世界y（扎进路面）；碰撞面=图顶下移 platform_col_drop；upper=true 是堆叠的上层（z高一点盖住下层重叠区）
func _create_platform(w: int, center_x: float, bottom_y: float, layer: Node2D, upper: bool) -> float:
	var pool: Array = _platform_lib[w]
	var tex: Texture2D = pool[_rng.randi_range(0, pool.size() - 1)]
	var body := StaticBody2D.new()
	body.collision_layer = 1  # 世界层：玩家mask=3能站；怪物mask=1也会站（one-way水平不挡，怪物不跳无所谓）
	body.collision_mask = 0   # 平台自己不撞任何东西
	body.add_to_group("jump_platform")  # 玩家 S+跳 穿透下落靠这个组识别（2026-12-24）
	body.position = Vector2(center_x, bottom_y - tex.get_height() / 2.0)  # 贴图中心：底边对齐 bottom_y
	var sp := Sprite2D.new()
	sp.texture = tex
	sp.z_index = 0 if upper else 1  # 越上方的平台越靠后（2026-12-24 用户定）；物品 z=2 永远最前
	body.add_child(sp)
	var col := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(float(w), platform_col_thick)
	col.shape = rect
	col.one_way_collision = true  # 单向：下穿得上、站得住、水平不挡
	col.position = Vector2(0, -tex.get_height() / 2.0 + platform_col_drop + platform_col_thick / 2.0)
	body.add_child(col)
	layer.add_child(body)
	# 平台上刷随机物品（行走面=碰撞面=图顶+platform_col_drop）
	var walk_y := bottom_y - tex.get_height() + platform_col_drop
	_place_platform_items(center_x, float(w), walk_y, layer)
	return walk_y  # 返回台面y，堆叠的上层以它为基准


## 每个物品分配一个独立区间，底部对齐行走面。
func _place_platform_items(center_x: float, w: float, walk_y: float, layer: Node2D) -> void:
	if platform_item_max <= 0 or _rng.randf() >= platform_item_chance:
		return
	var pool: Array = platform_items if not platform_items.is_empty() else _back_decor_lib.get(64, [])
	if pool.is_empty():
		return
	var n := _rng.randi_range(1, mini(platform_item_max, floori(w / 128.0)))
	var slot := w / n
	for i in range(n):
		var tex: Texture2D = pool[_rng.randi_range(0, pool.size() - 1)]
		if tex == null:
			continue
		var sp := Sprite2D.new()
		sp.texture = tex
		sp.z_index = 2  # 物品在平台图上方
		sp.scale = Vector2.ONE * minf(1.0, 96.0 / tex.get_width())
		var x := center_x - w * 0.5 + i * slot + _rng.randf_range(56.0, slot - 56.0)
		sp.position = Vector2(x, walk_y - tex.get_height() * sp.scale.y * 0.5)
		layer.add_child(sp)


## 检查x区间是否与已放平台重叠（同层防重叠；上下堆叠走专门分支不算重叠）
func _overlaps_platform(x0: float, x1: float) -> bool:
	for iv in _platform_intervals:
		if x0 < iv.y and x1 > iv.x:
			return true
	return false


## 平台范围内路面的最低点（y最大=最低；斜坡处取低点算平台位置，2026-12-24 用户定）
func _lowest_surface_y(x0: float, x1: float) -> float:
	var y := -INF
	var x := x0
	while x <= x1:
		y = maxf(y, surface_y_at(x))
		x += 64.0
	return maxf(y, surface_y_at(x1))


## 扫描平台图文件夹（宽度1024平台/宽度2048平台），只加载一次
func _load_platform_lib() -> void:
	if not _platform_lib.is_empty():
		return
	for w in PLATFORM_DIRS:
		var sub := DirAccess.open(BACK_DECOR_DIR + "/" + PLATFORM_DIRS[w])
		if sub == null:
			continue
		var arr: Array = []
		for f in sub.get_files():
			if f.ends_with(".png"):
				var tex := load(BACK_DECOR_DIR + "/" + PLATFORM_DIRS[w] + "/" + f) as Texture2D
				if tex:
					arr.append(tex)
		if not arr.is_empty():
			_platform_lib[w] = arr


## 扫描后层装饰图文件夹，建立 宽度->贴图数组 的库（只加载一次）
func _load_back_decor_lib() -> void:
	if not _back_decor_lib.is_empty():
		return
	var root_dir := DirAccess.open(BACK_DECOR_DIR)
	if root_dir == null:
		return
	for dir_name in root_dir.get_directories():
		if dir_name.contains("平台"):
			continue  # 平台图走 _load_platform_lib，不进装饰库（2026-12-24）
		var w := dir_name.replace("宽度", "").replace("图", "").to_int()
		if w <= 0:
			continue
		var sub := DirAccess.open(BACK_DECOR_DIR + "/" + dir_name)
		if sub == null:
			continue
		var arr: Array = []
		for f in sub.get_files():
			if f.ends_with(".png"):
				var tex := load(BACK_DECOR_DIR + "/" + dir_name + "/" + f) as Texture2D
				if tex:
					arr.append(tex)
		if not arr.is_empty():
			_back_decor_lib[w] = arr


## 合并碰撞：表面折线直接由高度表生成（零弯折）+ 凸峰圆角，每段凸四边形
func _build_collision() -> void:
	var polys: Array = []
	var src := _ground.tile_set.get_source(SRC_GROUND) as TileSetAtlasSource
	for cell in _ground.get_used_cells():
		var ac := _ground.get_cell_atlas_coords(cell)
		var td := src.get_tile_data(ac, 0)
		if td.get_collision_polygons_count(0) == 0:
			continue
		var origin := Vector2(cell.x * TW + TW / 2.0, cell.y * TH + TH / 2.0)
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
	var px := _spawn_x()
	if _street_end > 0:
		start_street.position = Vector2(px, surface_y_at(px))
	var player := root.get_node_or_null("Player") as Node2D
	if player:
		player.global_position = Vector2(px, surface_y_at(px) - 80.0)
	var gw := root.get_node_or_null("Guaiwu001") as Node2D
	if gw:
		var gx := px + 3.0 * TW
		gw.global_position = Vector2(gx, surface_y_at(gx) - 80.0)


## 相机边界匹配地图范围
func _fit_camera() -> void:
	var root := get_parent()
	var right := map_columns * TW
	var bottom := (_base_row + 1) * TH
	for cam_name in ["Camera2D", "PhantomCamera2D"]:
		var cam := root.get_node_or_null(cam_name)
		if cam:
			cam.set("limit_right", right)
			cam.set("limit_bottom", bottom)
