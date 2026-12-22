@tool
## zhujue1_skin.gd
## 挂在 SpineSprite 节点上：负责 zhujue1 的皮肤组合、武器切换、多轨道动画播放和瞄准骨骼。
## 轨道分工：0=下半身/全身（待机、跑、跳、翻滚…），1=上半身（持枪瞄准），2=开火叠加层。
## @tool 让换肤在编辑器预览里也生效，运行时同样适用。

extends SpineSprite

## 轨道编号（Spine 动画状态的多轨道，不同轨道同时播放即"融合"）
const TRACK_BASE := 0
const TRACK_UPPER := 1
const TRACK_FIRE := 2

## 套装皮肤（固定穿这一件）
const SUIT_SKIN := "taozhuang/taozhuang01"

## 瞄准骨骼名（在 Spine 里建的，代码让它转向鼠标方向）
const AIM_BONE := "miaozhun"

## 武器清单：滚轮切换按这个顺序走。
## id     = 武器代号（打印日志用）
## skin   = 皮肤名（必须和 Spine 编辑器里的皮肤名完全一致，含路径前缀，区分大小写）
## anim   = 动画分组（切换后优先播放 分组/idle；后续动作状态机也按这个分组）
## attack = 上半身持枪/攻击动画（1 号轨道循环）
## fire   = 开火动画名（空字符串=该武器没有开火动画；开火规则见 player.gd 的 _fire()）
## auto   = true 时长按左键连发（上一发播完自动补下一发），false 时单击单发（用户定：只有冲锋枪连发）
## idle   = 待机下半身动画（可选；不写默认 gongyong/idledown）
## move   = 移动下半身动画（可选；不写默认 gongyong/rundown）
## move_back = 后退移动动画（可选；不写默认 gongyong/retrogression）
##           ——投掷武器只覆盖前进（move=gongyong/run），后退仍是 retrogression（用户定 2026-12-06）
## throw  = true 时按住左键进入拖拽投掷（愤怒的小鸟式：拖得越远飞得越远），松开才播放 fire 并生成弹道
##           ——投掷动画本身与其他武器共用同一套轨道机制（用户定 2026-12-06）
## attack2 = 向前跑时的上半身动画（可选；不写=前进也融合 attack）。
##           长枪组(changqiang)和手枪组(duanqiang)有 attack2（2026-12-07 用户新导出）
## 对应关系：jinzhan近战 / jiqiang冲锋枪 / juji狙击 / laifu来福（这三把用 changqiang 长枪动作）
##           shouqiang手枪（duanqiang 短枪动作）/ touzhi投掷 / yugan鱼竿（diaoyu 钓鱼动作）
## changqiang 组实测有 attack / attack2 / fire1 / fire2（2026-12-05 实测）
const WEAPONS: Array[Dictionary] = [
	{"id": "jinzhan",   "skin": "wuqi/jinzhan/futou01",     "anim": "jinzhan",    "attack": "jinzhan/attack",    "fire": "",                "auto": false, "idle": "jinzhan/idle", "move": "jinzhan/run", "move_back": "jinzhan/run"},
	{"id": "jiqiang",   "skin": "wuqi/jiqiang/jiqiang01",   "anim": "changqiang", "attack": "changqiang/attack", "fire": "changqiang/fire1", "auto": true,  "attack2": "changqiang/attack2", "mag": 30, "reload": "changqiang/change1"},
	{"id": "juji",      "skin": "wuqi/juji/juji01",         "anim": "changqiang", "attack": "changqiang/attack", "fire": "changqiang/fire2", "auto": false, "attack2": "changqiang/attack2", "mag": 8,  "reload": "changqiang/change1"},
	{"id": "laifu",     "skin": "wuqi/laifu/laifu01",       "anim": "changqiang", "attack": "changqiang/attack", "fire": "changqiang/fire3", "auto": false, "attack2": "changqiang/attack2", "mag": 10, "reload": "changqiang/change2"},
	{"id": "shouqiang", "skin": "wuqi/shouqiang/shouqiang01", "anim": "duanqiang", "attack": "duanqiang/attack",  "fire": "duanqiang/fire",  "auto": false, "attack2": "duanqiang/attack2", "mag": 15, "reload": "duanqiang/change"},
	{"id": "touzhi",    "skin": "wuqi/touzhi/touzhi01",     "anim": "touzhi",     "attack": "touzhi/attack",     "fire": "touzhi/fire",      "auto": false, "idle": "touzhi/idle", "move": "gongyong/run", "throw": true},
	{"id": "yugan",     "skin": "wuqi/yugan/yugan01",       "anim": "diaoyu",     "attack": "diaoyu/attack",     "fire": "",                "auto": false, "no_wheel": true},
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
	# 骨骼覆盖（瞄准）需要：手动更新模式 → 脚本先驱动骨架更新，再写骨骼姿态
	# 默认 Process 模式下扩展内部更新会把脚本写的骨骼覆盖冲掉
	set_update_mode(SpineConstant.UpdateMode_Manual)
	switch_weapon_to(default_weapon)
	_print_diagnostics()


## 滚轮切换：step=+1 下一把，-1 上一把。
## 滚到第一把或最后一把就停住，不循环。
## ⚠️ 带 no_wheel 的武器（鱼竿）不进滚轮：钓鱼专用，按 F 自动切换（2026-12-06 用户定）
func switch_weapon(step: int) -> void:
	var max_wheel := WEAPONS.size() - 1
	while max_wheel > 0 and WEAPONS[max_wheel].get("no_wheel", false):
		max_wheel -= 1
	var target = clampi(current_weapon + step, 0, max_wheel)
	if target == current_weapon:
		return  # 已经到顶/到底了
	switch_weapon_to(target)


## 直接切到某一把武器
func switch_weapon_to(index: int) -> void:
	current_weapon = clampi(index, 0, WEAPONS.size() - 1)
	var w = WEAPONS[current_weapon]
	_apply_skins([SUIT_SKIN, w["skin"]])
	if Engine.is_editor_hint():
		# 编辑器预览：没有状态机驱动，播个 idle 让预览有姿势
		_play_idle(w["anim"])
	else:
		# 运行时：0 号轨道归 player.gd 状态机管（待机=gongyong/idledown 等），
		# 这里不能播 idle——否则换武器瞬间下半身姿势被 idle 覆盖，
		# 而 player.gd 的 _base_anim 缓存会让它一直留着，直到做别的动作才恢复
		# （2026-12-05 用户实测反馈的"切换后姿势不对"）
		print("当前武器: %s (%d/%d)" % [w["id"], current_weapon + 1, WEAPONS.size()])


## 当前武器对应的动画分组名（状态机据此拼接动画名，如 duanqiang/jumpup）
func current_anim_group() -> String:
	return WEAPONS[current_weapon]["anim"]


## 当前武器的开火动画名（空字符串=该武器没有开火动画）
func current_fire_anim() -> String:
	return WEAPONS[current_weapon]["fire"]


## 当前武器弹匣容量（2026-12-22 用户定：手枪15/机枪30/狙击8/来福10；0=不用弹药）
func current_mag_size() -> int:
	return int(WEAPONS[current_weapon].get("mag", 0))


## 当前武器换弹夹动画（上半身，2026-12-22：机枪/狙击=change1，来福=change2，手枪=duanqiang/change）
func current_reload_anim() -> String:
	return String(WEAPONS[current_weapon].get("reload", ""))


## 当前武器是否长按连发（true=冲锋枪类，按住左键重复开火；false=单击单发）
func current_fire_auto() -> bool:
	return WEAPONS[current_weapon]["auto"]


## 当前武器是否拖拽投掷（true=投掷武器：按住左键拖拽，松开才播放 fire 并生成弹道）
func current_is_throw() -> bool:
	return WEAPONS[current_weapon].get("throw", false)


## 当前武器的代号（jinzhan/jiqiang/juji/laifu/shouqiang/touzhi/yugan；player.gd 按它查开火 CD）
func current_weapon_id() -> String:
	return WEAPONS[current_weapon]["id"]


## 当前武器的待机下半身动画（0 号轨道；默认 gongyong/idledown）
func current_idle_anim() -> String:
	return WEAPONS[current_weapon].get("idle", "gongyong/idledown")


## 当前武器的移动下半身动画（0 号轨道；forward=true 前进 false 后退）
## 默认：前进 gongyong/rundown、后退 gongyong/retrogression；
## 投掷武器只写了 move=gongyong/run（覆盖前进），move_back 没写→后退仍用 retrogression（用户定 2026-12-06）
func current_move_anim(forward: bool) -> String:
	if forward:
		return WEAPONS[current_weapon].get("move", "gongyong/rundown")
	return WEAPONS[current_weapon].get("move_back", "gongyong/retrogression")


## 当前武器的上半身持枪/攻击动画名（1 号轨道循环用）
func current_attack_anim() -> String:
	return WEAPONS[current_weapon]["attack"]


## 移动时的上半身动画（1 号轨道）：向前跑（移动方向=鼠标方向）用 attack2，
## 没有 attack2 的武器/后退移动回落到 attack（2026-12-07 用户新导出 attack2）
func current_attack_anim_move(forward: bool) -> String:
	if forward:
		return WEAPONS[current_weapon].get("attack2", WEAPONS[current_weapon]["attack"])
	return WEAPONS[current_weapon]["attack"]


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


## 取骨骼当前位置（Godot 全局坐标）；找不到返回 fallback。
## 骨骼原点 = 自身局部空间的 (0,0)，local_to_world 换算到骨架坐标，再经节点变换转全局（镜像也正确）
func bone_global_pos(bone_name: String, fallback: Vector2) -> Vector2:
	var b = get_skeleton().find_bone(bone_name)
	if b == null:
		return fallback
	return to_global(b.local_to_world(Vector2.ZERO))


## 取骨骼当前朝向（Godot 全局角度，弧度）：用骨骼局部 +X 方向的世界向量算角度，
## 镜像翻转自动包含在变换里（2026-12-12 为枪口特效方向新增）
func bone_global_rotation(bone_name: String) -> float:
	var b = get_skeleton().find_bone(bone_name)
	if b == null:
		return 0.0
	var o := to_global(b.local_to_world(Vector2.ZERO))
	var x := to_global(b.local_to_world(Vector2(1, 0)))
	return (x - o).angle()


## 在指定轨道上播放动画。mix >= 0 时覆盖融合缓动时长（0=瞬间切入）
func play_track(anim: String, loop: bool, track: int, mix: float = -1.0) -> void:
	var entry = get_animation_state().set_animation(anim, loop, track)
	if mix >= 0.0 and entry:
		entry.set_mix_duration(mix)


## 清空指定轨道（空动画 + 淡出）
func clear_track(track: int, mix: float = 0.2) -> void:
	get_animation_state().set_empty_animation(track, mix)


## 检查动画是否存在（用于不同武器组动作名差异的兜底）
func has_animation(anim: String) -> bool:
	for a in get_skeleton().get_data().get_animations():
		if a.get_name() == anim:
			return true
	return false


## 瞄准缓动速度（越大越跟手，越小越柔；点 SpineSprite 节点在右侧可改）
@export var aim_smooth := 8.0

## 瞄准水平禁区（像素）：鼠标与人物的水平距离小于它时，瞄准骨骼停在禁区边缘不再跟进，
## 防止鼠标贴近人物正上方时手臂 IK 翻转穿帮；垂直方向正常跟随。点 SpineSprite 节点可改
@export var aim_dead_zone := 30.0

var _aim_enabled := false
var _aim_target := Vector2.ZERO
var _aim_pos := Vector2.ZERO
var _aim_inited := false

## 测试锁定：true 时 _process 完全不碰瞄准骨骼（供诊断脚本做受控实验用）
var aim_test_lock := false


## 开启瞄准：让瞄准骨骼转向某个世界坐标点（缓动平滑跟随）
func set_aim_target(global_point: Vector2) -> void:
	_aim_enabled = true
	_aim_target = global_point


## 关闭瞄准：骨骼回到动画自己的姿势
func disable_aim() -> void:
	_aim_enabled = false
	_aim_inited = false  # 重新启用时直接吸附目标，避免从旧镜像坐标系的残留值缓动过来（换边卡顿的根源）


## 关键：miaozhun 是 IK 目标骨骼——要改的是骨骼"本地坐标"（不是世界坐标）。
## 原因：update_world_transform 会从本地坐标重新算出世界坐标并解算 IK，
## 只改世界坐标会被这次重算覆盖回去；改本地坐标才能留下来并带动手臂。
func _process(delta: float) -> void:
	# 手动模式：由脚本驱动骨架（动画推进 + 姿态计算 + 约束解算）。
	# ⚠️ 编辑器预览也必须更新——手动模式下编辑器里不更新就什么都不渲染
	# （2026-12-06 用户反馈：套装+武器在编辑器场景里一直不显示，运行时正常）
	update_skeleton(delta)
	if Engine.is_editor_hint():
		return  # 编辑器里只渲染，不做瞄准骨骼覆盖
	if aim_test_lock or not _aim_enabled:
		return
	var bone = get_skeleton().find_bone(AIM_BONE)
	if bone == null:
		return
	var pose = bone.get_pose()
	if pose == null:
		return
	# Godot 全局坐标 → SpineSprite 本地坐标。
	# 实测（受控实验）：miaozhun 的世界坐标系就是 Godot 本地坐标系（y 轴向下），
	# 不需要手动翻转 y——翻转会变成"鼠标向上、骨骼向下"。
	var target_pos = to_local(_aim_target)
	# 水平禁区：骨骼水平位置不进入 ±aim_dead_zone 范围；在禁区内一律放到身前侧。
	# 本地 -x 恒为身前（面向左无镜像：身前=世界左=本地 -30；面向右镜像：身前=世界右=本地 -30）。
	# 旧逻辑按鼠标侧钳制：鼠标落在身后侧（贴近中心线）时骨骼被钳到背后，判定为"人物身后"
	if absf(target_pos.x) < aim_dead_zone:
		target_pos.x = -aim_dead_zone
	# 换边立即吸附：目标与骨骼当前位置异侧（含镜像坐标系翻转瞬间的旧值）时直接到位。
	# 否则旧缓动值会落在错误一侧，要爬约 0.2s 才回来——玩家看到"鼠标在左、骨骼在右"
	if not _aim_inited or signf(target_pos.x) != signf(_aim_pos.x):
		_aim_pos = target_pos
		_aim_inited = true
	else:
		# 同侧移动保持缓动：骨骼位置逐渐逼近鼠标位置（帧率无关）
		_aim_pos = _aim_pos.lerp(target_pos, minf(1.0, aim_smooth * delta))
	# 世界坐标 → 骨骼本地坐标。miaozhun 挂在根骨骼下，父骨骼矩阵带 y 翻转，
	# 用父骨骼的 world_to_local 换算（不能用骨骼自身的，那是相对自身的偏移）
	var parent_bone = bone.get_parent()
	var bone_local: Vector2
	if parent_bone != null:
		bone_local = parent_bone.world_to_local(_aim_pos)
	else:
		bone_local = Vector2(_aim_pos.x, -_aim_pos.y)
	pose.set_x(bone_local.x)
	pose.set_y(bone_local.y)
	# 从本地坐标重算所有骨骼世界变换，IK 约束随之带动手臂指向新目标
	get_skeleton().update_world_transform(SpineConstant.Physics_Update)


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
	print("  瞄准骨骼: ", "找到" if get_skeleton().find_bone(AIM_BONE) else "未找到!")
