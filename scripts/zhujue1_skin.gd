@tool
## zhujue1_skin.gd
## 挂在 SpineSprite 节点上：加载 zhujue1 的组合皮肤（套装01 + 手枪01），然后播放待机动画。
## @tool 让换肤在编辑器预览里也生效（打开场景即可看到角色），运行时同样适用。

extends SpineSprite

## 要组合的皮肤名（必须和 Spine 编辑器里的皮肤名完全一致，含路径前缀，区分大小写）
## 一件套装 + 一把武器，缺哪个部位就在这里补对应的皮肤名
const SKIN_NAMES: Array[String] = ["taozhuang/taozhuang01", "wuqi/shouqiang/shouqiang01"]

## 待机动画名候选（按优先级尝试，第一个存在的会被循环播放）
## 动画按武器分组：changqiang 长枪 / duanqiang 短枪（配手枪皮肤）/ jinzhan 近战 / touzhi 投掷 / diaoyu 钓鱼 / gongyong 通用
const IDLE_CANDIDATES: Array[String] = ["duanqiang/idle", "gongyong/idle", "idle"]


func _ready() -> void:
	if not is_inside_tree():
		return
	var skeleton = get_skeleton()
	if skeleton == null:
		return
	_apply_skins(SKIN_NAMES)
	_play_idle()
	_print_diagnostics()


func _apply_skins(names: Array[String]) -> void:
	var skeleton_data = get_skeleton().get_data()
	var combined = new_skin("combined")

	var all_found := true
	for skin_name in names:
		var skin = skeleton_data.find_skin(skin_name)
		if skin == null:
			push_error("找不到皮肤: " + skin_name)
			all_found = false
		else:
			combined.add_skin(skin)

	if not all_found:
		print("=== 该骨架实际包含的皮肤 ===")
		for s in skeleton_data.get_skins():
			print("  - ", s.get_name())
		return

	get_skeleton().set_skin(combined)
	# 换肤后必须重置一次插槽到初始姿态，皮肤附件才会正确显示
	get_skeleton().set_slots_to_setup_pose()


func _play_idle() -> void:
	var skeleton_data = get_skeleton().get_data()
	var available: Array[String] = []
	for a in skeleton_data.get_animations():
		available.append(a.get_name())

	for cand in IDLE_CANDIDATES:
		if available.has(cand):
			# 在 0 号轨道上循环播放（参数顺序：动画名, 是否循环, 轨道号）
			get_animation_state().set_animation(cand, true, 0)
			return

	push_error("没有找到待机动画，候选名都不存在")
	print("=== 该骨架实际包含的动画 ===")
	for n in available:
		print("  - ", n)


func _print_diagnostics() -> void:
	var data = get_skeleton().get_data()
	print("=== zhujue1 诊断 ===")
	print("  骨架尺寸: %.0f x %.0f 像素" % [data.get_width(), data.get_height()])
	print("  骨架原点偏移: (%.0f, %.0f)" % [data.get_x(), data.get_y()])
	print("  SpineSprite 位置: ", position)
	print("  可见性: ", visible)
