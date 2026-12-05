@tool
## zhujue1_skin.gd
## 挂在 SpineSprite 节点上：负责 zhujue1 的皮肤组合与武器切换。
## 套装固定为 taozhuang01，武器用滚轮在 7 种之间切换（到两端滚不动，不循环）。
## @tool 让换肤在编辑器预览里也生效（打开场景即可看到角色），运行时同样适用。

extends SpineSprite

## 套装皮肤（固定穿这一件）
const SUIT_SKIN := "taozhuang/taozhuang01"

## 武器清单：滚轮切换按这个顺序走。
## id     = 武器代号（打印日志用）
## skin   = 皮肤名（必须和 Spine 编辑器里的皮肤名完全一致，含路径前缀，区分大小写）
## anim   = 动画分组（切换后优先播放 分组/idle；后续动作状态机也按这个分组）
## 对应关系：jinzhan近战 / jiqiang冲锋枪 / juji狙击 / laifu来福（这三把用 changqiang 长枪动作）
##           shouqiang手枪（duanqiang 短枪动作）/ touzhi投掷 / yugan鱼竿（diaoyu 钓鱼动作）
const WEAPONS: Array[Dictionary] = [
	{"id": "jinzhan",   "skin": "wuqi/jinzhan/futou01",     "anim": "jinzhan"},
	{"id": "jiqiang",   "skin": "wuqi/jiqiang/jiqiang01",   "anim": "changqiang"},
	{"id": "juji",      "skin": "wuqi/juji/juji01",         "anim": "changqiang"},
	{"id": "laifu",     "skin": "wuqi/laifu/laifu01",       "anim": "changqiang"},
	{"id": "shouqiang", "skin": "wuqi/shouqiang/shouqiang01", "anim": "duanqiang"},
	{"id": "touzhi",    "skin": "wuqi/touzhi/touzhi01",     "anim": "touzhi"},
	{"id": "yugan",     "skin": "wuqi/yugan/yugan01",       "anim": "diaoyu"},
]

## 开局默认武器（0~6，对应上面清单的顺序；默认 4=手枪，点 SpineSprite 节点在右侧可改）
@export var default_weapon := 4

## 当前武器序号（0 开始）
var current_weapon := 0


func _ready() -> void:
	if not is_inside_tree():
		return
	if get_skeleton() == null:
		return
	switch_weapon_to(default_weapon)
	_print_diagnostics()


## 滚轮切换：step=+1 下一把，-1 上一把。
## 滚到第一把或最后一把就停住，不循环。
func switch_weapon(step: int) -> void:
	var target = clampi(current_weapon + step, 0, WEAPONS.size() - 1)
	if target == current_weapon:
		return  # 已经到顶/到底了
	switch_weapon_to(target)


## 直接切到某一把武器
func switch_weapon_to(index: int) -> void:
	current_weapon = clampi(index, 0, WEAPONS.size() - 1)
	var w = WEAPONS[current_weapon]
	_apply_skins([SUIT_SKIN, w["skin"]])
	_play_idle(w["anim"])
	if not Engine.is_editor_hint():
		print("当前武器: %s (%d/%d)" % [w["id"], current_weapon + 1, WEAPONS.size()])


## 组合皮肤：套装 + 当前武器
func _apply_skins(names: Array) -> void:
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


## 播放待机动画：优先用武器对应分组的 idle
func _play_idle(group: String) -> void:
	var skeleton_data = get_skeleton().get_data()
	var available: Array[String] = []
	for a in skeleton_data.get_animations():
		available.append(a.get_name())

	# 按优先级找第一个存在的动画；找不到就保持当前动画不变（钓鱼组没有 idle 就属于这种情况）
	for cand in [group + "/idle", "gongyong/idle", "idle"]:
		if available.has(cand):
			# 在 0 号轨道上循环播放（参数顺序：动画名, 是否循环, 轨道号）
			get_animation_state().set_animation(cand, true, 0)
			return


func _print_diagnostics() -> void:
	var data = get_skeleton().get_data()
	print("=== zhujue1 诊断 ===")
	print("  骨架尺寸: %.0f x %.0f 像素" % [data.get_width(), data.get_height()])
	print("  骨架原点偏移: (%.0f, %.0f)" % [data.get_x(), data.get_y()])
	print("  SpineSprite 位置: ", position)
	print("  可见性: ", visible)
