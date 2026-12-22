extends CharacterBody2D

## guaiwu001 怪物状态机（2026-12-15 v2）
## 状态：待机 IDLE / 巡逻移动 MOVE / 攻击 ATTACK / 受击 HIT / 起身 GETUP / 死亡 DEAD
## 行为：平时 待机↔巡逻 交替；玩家在 notice_range 内时朝玩家走；水平距离 <= attack_range 时攻击
## 受击接口 take_hit(weapon_id, damage, source_x)：
##   近战三连击(jinzhan)→hit1  踢腿(kick)/来福枪(laifu)→hit2  狙击枪(juji)→hit3
##   手枪(shouqiang)/机枪(jiqiang)→只闪白不打断动作
## 2026-12-15 用户改版（事件帧驱动）：
##   attack 的命中判定=attack 事件帧（不再用计时）
##   hit2/hit3 击退位移=动画 start→end 事件帧窗口（距离锁定不变：速度按窗口时长反算）
##   hit1 不变（仍前 kb_frames_hit1 帧匀速位移）
##   hit3 播完没再挨打→播 getup 起身→回待机；倒地期间再挨打→播 hit4（倒地连击），
##   从倒地起最多 1.5 秒强制 getup；getup 期间照扣血但不打断起身动画（2026-12-23 用户改：无敌→扣血）
##   （只有 hit3 是倒地；hit1/hit2 普通受击，播完直接回待机）
##   dead 死亡位移=start→end 事件帧窗口内匀速向后（替代原摩擦模式）
## Spine 注意：必须 set_update_mode(Manual) + 每帧 update_skeleton，否则和引擎自动推进叠加=2倍速

## 移动速度（像素/秒）
@export var move_speed := 80.0
## 生命值
@export var max_hp := 100
## 待机最短秒数
@export var idle_wait_min := 1.5
## 待机最长秒数
@export var idle_wait_max := 3.5
## 单次巡逻最短秒数
@export var move_time_min := 1.0
## 单次巡逻最长秒数
@export var move_time_max := 3.0
## 发现玩家的水平距离（发现后朝玩家走）
## 发现距离（像素，圆形半径）：玩家进入这个圆就被发现。2026-12-20 用户改：地形有起伏/以后有平台，
## 不再用"水平+垂直"矩形判定，改欧氏距离圆（原点都在脚底，起伏地形上高度差天然算进距离里）
@export var notice_range := 320.0
## 警觉时间（秒，2026-12-20 用户定）：被玩家攻击后，发现距离翻倍持续这么久
@export var alert_time := 5.0
## 警觉时发现距离倍率（2026-12-20 用户定：翻倍）
@export var alert_sight_mult := 2.0
## 攻击触发的水平距离
@export var attack_range := 90.0
## 攻击冷却秒数
@export var attack_cd := 1.5
## 攻击伤害
@export var attack_damage := 10
## 命中判定的水平距离（必须比 attack_range 大，玩家可能后退）
@export var attack_hit_range := 120.0
## 命中判定的垂直容差
@export var attack_hit_height := 100.0
## 被近战命中的击退速度（像素/秒，hit1 前 kb_frames_hit1 帧内匀速位移）
@export var knockback_jinzhan := 150.0
## 被踢腿命中的击退速度（换算距离用，见下）
@export var knockback_kick := 200.0
## 被来福枪命中的击退速度（换算距离用，见下）
@export var knockback_laifu := 260.0
## 被狙击枪命中的击退速度（换算距离用，见下）
@export var knockback_juji := 400.0
## hit1 击退位移的帧数范围（0~N帧，30帧/秒，帧窗口模式）
@export var kb_frames_hit1 := 10.0
## hit2 击退【距离】=速度×帧数/30（事件窗口内匀速，速度自动反算保持距离不变）
@export var kb_frames_hit2 := 10.0
## hit3 击退【距离】=速度×帧数/30（同上）
@export var kb_frames_hit3 := 15.0
## 来福枪命中触发倒地（hit3 整套：倒地+起身）的概率（0~1，2026-12-17 用户定：没触发=普通受击 hit2）
@export var laifu_knockdown_chance := 0.1
## 狙击枪命中触发倒地（hit3 整套）的概率（0~1，2026-12-17 用户定：没触发=普通受击 hit2）
@export var juji_knockdown_chance := 0.7
## 近战三连击最后一击（fire3）触发倒地（hit3 整套）的概率（0~1，2026-12-23 用户定：没触发=普通受击 hit1）
@export var fire3_knockdown_chance := 0.3
## 死亡后位移速度（dead 动画 start→end 事件帧窗口内匀速，2026-12-15）
@export var knockback_dead := 200.0
## 倒地连击保护（秒）：从倒地起最多这么久强制 getup 起身
@export var downed_max_time := 1.5
## 打击感停顿（秒，2026-12-20 用户定）：任何攻击命中后【怪物自己】定住这么久（物理/动画冻结，闪白照常；
## 玩家和全局时间不受影响——用户明确：只有怪物停顿）。连续命中刷新计时
@export var hit_stop_time := 0.06
## 冲锋枪（机枪）专属停顿（秒，2026-12-20 用户定）：射速快，单独给短停顿防把怪钉死
@export var hit_stop_jiqiang := 0.02
## 震屏强度（像素，2026-12-20 用户定）：来福枪命中
@export var shake_laifu := 7.0
## 震屏强度（像素）：狙击枪命中
@export var shake_juji := 12.0
## 震屏强度（像素）：近战三连击最后一击（fire3）命中
@export var shake_fire3 := 9.0
## 震屏强度（像素）：蓄力攻击（attack2）命中
@export var shake_charge := 10.0
## 倒地碰撞体（2026-12-16 改用矩形，可任意压扁）：hit3/hit4 倒地期间生效，起身恢复站立胶囊
## 数值=世界像素（已自动抵消 CollisionShape2D 节点缩放），开"调试→显示碰撞形状"边跑边调
## 躺倒碰撞体水平长度（像素）
@export var downed_col_length := 200.0
## 躺倒碰撞体垂直厚度（像素，想压多扁都行）
@export var downed_col_thick := 60.0
## 躺倒碰撞体中心高度（像素，负数=在怪物脚下原点上方）
@export var downed_col_y := -30.0
## 躺倒碰撞体中心水平偏移（像素，正=右负=左；躺倒的身体往一边倒时用它对齐）
@export var downed_col_x := 0.0
## 倒地碰撞体延迟（秒）：倒地动画开始后这么久才切换躺倒碰撞体（2026-12-17 用户定）
@export var downed_col_delay := 0.1
## 重力倍率（1=正常，越大掉得越快）
@export var gravity_scale := 1.0
## spine 原图是否面朝左（和主角同规则）
@export var sprite_faces_left := true
## 打印状态切换日志（调试时打开，平时关掉）
@export var debug_log := false  ## 调试日志：打印AI状态。⚠️开着会在编辑器里造成100ms+卡顿，只在排查问题时开

enum State { IDLE, MOVE, ATTACK, HIT, GETUP, DEAD }
const HIT_ANIMS := ["hit1", "hit2", "hit3"]
const DOWNED_ANIMS := ["hit3", "hit4"]  # 倒地类动画（只有 hit3 是倒地，倒地中再挨打接 hit4）

var _state: int = State.IDLE
var _dir := -1.0              # 朝向/移动方向：-1=左 1=右
var _hp := 0
var _wait_left := 0.0         # 当前状态剩余秒数（待机等待/巡逻时长）
var _attack_cd_left := 0.0
var _alert_left := 0.0        # 警觉剩余秒数（被攻击后发现距离翻倍，2026-12-20）
var _attack_hit_done := false  # 本次攻击是否已判定过命中（每次 _enter_attack 重置）
var _flash_left := 0.0        # 闪白剩余秒数
var _player: Node2D = null
var _downed_left := 0.0       # 倒地连击保护剩余秒数（hit2/hit3 进入时充值 downed_max_time）
## 击退位移：模式1=帧窗口（hit1）；模式2=事件帧窗口（hit2/hit3/hit4/dead，start开end关）
var _kb_mode := 0
var _kb_dir := 0.0            # 击退方向（-1左/1右）
var _kb_speed := 0.0          # 击退速度（像素/秒，窗口内匀速）
var _kb_window := 0.0         # 帧窗口（秒）=帧数÷30（模式1用）
var _kb_dist := 0.0           # 锁定击退距离（模式2用，速度=距离÷窗口时长）
var _kb_est := 0.0            # 当前击退窗口的时长（秒，_set时从动画数据读出）
var _kb_t0 := 0.0             # start 事件帧的轨道时间（测窗口时长用）
var _kb_dur_cache := {}       # 各动画实测的 start→end 窗口时长（备用兜底）
const SPINE_FPS := 30.0       # Spine 动画帧率（帧数↔秒换算用）

@onready var sprite: SpineSprite = $SpineSprite
@onready var _col: CollisionShape2D = $CollisionShape2D

# 站立碰撞体原始状态（_ready 时记录，起身恢复用）
var _stand_shape: Shape2D = null
var _stand_x := 0.0
var _stand_y := 0.0
var _down_rect := RectangleShape2D.new()  # 倒地用矩形（可任意压扁，2026-12-16）
# 倒地碰撞体延迟切换（2026-12-17 用户定：倒地后 downed_col_delay 秒再换碰撞体，集中对账处理）
var _downed_col_on := false       # 当前是否躺倒碰撞
var _downed_col_pending := false  # 是否正在等待延迟切换
var _downed_col_wait := 0.0       # 延迟切换剩余秒数


func _ready() -> void:
	_hp = max_hp
	# 同玩家：蹭到坡顶顶点不被偶发"墙"法线卡死（2026-12-20）
	floor_block_on_wall = false
	# 记录站立碰撞体（倒地切换/起身恢复用）
	_stand_shape = _col.shape
	_stand_x = _col.position.x
	_stand_y = _col.position.y
	# ⚠️ 必须设 Manual：否则引擎自动推进 + 脚本 update_skeleton 双重推进，动画 2 倍速播放
	sprite.set_update_mode(SpineConstant.UpdateMode_Manual)
	add_to_group("monster")
	if not sprite.animation_completed.is_connected(_on_anim_completed):
		sprite.animation_completed.connect(_on_anim_completed)
	if not sprite.animation_event.is_connected(_on_spine_event):
		sprite.animation_event.connect(_on_spine_event)  # attack命中帧 + start/end位移窗口（2026-12-15）
	_player = get_tree().get_first_node_in_group("player")
	_enter_idle()
	_log("怪物就位 hp=%d" % _hp)


## Spine 手动驱动 + 闪白计时
func _process(delta: float) -> void:
	if _hit_stop_left > 0.0:
		# 打击感停顿中：动画冻结（不推进骨骼），只走闪白反馈（2026-12-20）
		_hit_stop_left -= delta
	else:
		sprite.update_skeleton(delta)
	if _flash_left > 0.0:
		_flash_left -= delta
		sprite.modulate = Color(4, 4, 4, 1) if _flash_left > 0.0 else Color.WHITE


func _physics_process(delta: float) -> void:
	if _hit_stop_left > 0.0:
		return  # 打击感停顿中：物理/移动/AI 全部冻结（计时在 _process 走）
	if not is_on_floor():
		velocity.y += ProjectSettings.get_setting("physics/2d/default_gravity", 980) * gravity_scale * delta
	if _attack_cd_left > 0.0:
		_attack_cd_left -= delta
	if _alert_left > 0.0:
		_alert_left -= delta
	# 倒地碰撞体延迟切换（2026-12-17 用户定）：倒地动画开始 downed_col_delay 秒后才换躺倒矩形，
	# 离开倒地立即恢复站立。每帧对账集中处理，任何状态切换路径都不会漏
	var want_downed := _state == State.HIT and _base_anim() in DOWNED_ANIMS
	if want_downed and not _downed_col_on:
		if not _downed_col_pending:
			_downed_col_pending = true
			_downed_col_wait = downed_col_delay
		_downed_col_wait -= delta
		if _downed_col_wait <= 0.0:
			_downed_col_pending = false
			_set_downed_collision(true)
	elif not want_downed:
		_downed_col_pending = false
		if _downed_col_on:
			_set_downed_collision(false)

	match _state:
		State.IDLE:
			velocity.x = 0.0
			_wait_left -= delta
			if _try_attack_player():
				pass
			elif _player_in_sight():
				# 发现玩家：朝玩家方向走
				_dir = signf(_player.global_position.x - global_position.x)
				if _dir == 0.0:
					_dir = 1.0
				_enter_move()
			elif _wait_left <= 0.0:
				_dir = -1.0 if randf() < 0.5 else 1.0
				_enter_move()
		State.MOVE:
			velocity.x = _dir * move_speed
			_wait_left -= delta
			if _try_attack_player():
				pass
			elif _player_in_attack_range():
				# 攻击冷却中：停在原地等CD，不再往前顶（2026-12-17 修复"怪物推着玩家走"——
				# 怪物物理上不碰玩家，走进玩家身体后玩家被自己的碰撞规则往外挤=看着像被推）
				velocity.x = 0.0
				_dir = signf(_player.global_position.x - global_position.x)
				if _dir == 0.0:
					_dir = 1.0
				_apply_facing()
			elif is_on_wall():
				_dir = -_dir
				_apply_facing()
			elif _wait_left <= 0.0 and not _player_in_sight():
				_enter_idle()
			elif _player_in_sight():
				# 追玩家时持续刷新巡逻时长，不触发随机停下
				_dir = signf(_player.global_position.x - global_position.x)
				if _dir == 0.0:
					_dir = 1.0
				_apply_facing()
		State.ATTACK:
			velocity.x = 0.0
			# 命中判定改由 attack 事件帧触发（_on_spine_event，2026-12-15）
		State.HIT:
			if _kb_mode == 1:
				# hit1 帧窗口击退：动画前 N 帧内匀速位移，过窗口立刻停（不变）
				if _kb_speed > 0.0:
					var entry = sprite.get_animation_state().get_track(0)
					var t: float = entry.get_track_time() if entry != null else 999.0
					velocity.x = _kb_dir * _kb_speed if t <= _kb_window else 0.0
				else:
					velocity.x = 0.0
			else:
				# hit2/hit3/hit4 事件窗口击退：start 事件算出速度，end 事件清零（_on_spine_event）
				velocity.x = _kb_dir * _kb_speed
			# 倒地连击保护：倒地类动画累计计时，到点强制起身（2026-12-15 用户定）
			if _base_anim() in DOWNED_ANIMS:
				_downed_left -= delta
				if _downed_left <= 0.0:
					_log("倒地保护到点，强制起身")
					_enter_getup()
		State.GETUP:
			velocity.x = 0.0
			# 起身期间照扣血但不打断（take_hit 里扣血后 return），getup 播完回待机
		State.DEAD:
			# 死亡位移：dead 动画 start→end 事件窗口内匀速向后（2026-12-15 替代摩擦模式）
			velocity.x = _kb_dir * _kb_speed

	move_and_slide()


## ============ 对外接口 ============

## 受击入口（战斗系统调用）：weapon_id=武器代号（jinzhan/laifu/juji/shouqiang/jiqiang/touzhi 等）
## source_x=攻击者的世界x坐标（算击退方向用；不传则用玩家位置）
## tag=攻击细分标记（近战区分招式：fire3=三连击最后一击，charge=蓄力攻击；震屏用，2026-12-20）
func take_hit(weapon_id: String, damage: int = 10, source_x: Variant = null, tag: String = "") -> void:
	if _state == State.DEAD:
		return
	_hp -= damage
	_flash_left = 0.12  # 所有命中都闪白
	_alert_left = alert_time  # 被打警觉：发现距离翻倍一段时间（2026-12-20 用户定）
	# 打击感停顿：只定住自己，玩家照动（2026-12-20 用户定）；冲锋枪射速快用专属短停顿
	_hit_stop_left = hit_stop_jiqiang if weapon_id == "jiqiang" else hit_stop_time
	# 震屏：重攻击才震（2026-12-20 用户定：来福枪/狙击枪/三连击最后一击/蓄力攻击）
	match weapon_id:
		"laifu": _shake(shake_laifu)
		"juji": _shake(shake_juji)
		"jinzhan":
			if tag == "fire3":
				_shake(shake_fire3)
			elif tag == "charge":
				_shake(shake_charge)
	# 击退方向=远离攻击者；攻击者和自己同x时朝背后飞
	var sx: float = global_position.x
	if source_x != null:
		sx = float(source_x)
	elif _player != null:
		sx = _player.global_position.x
	var push_dir := signf(global_position.x - sx)
	if push_dir == 0.0:
		push_dir = -float(_dir)
	# 面向攻击者（2026-12-14 用户要求：被打时必然转身面向玩家）
	_dir = -signf(push_dir)
	_apply_facing()
	_log("受击 weapon=%s damage=%d hp=%d" % [weapon_id, damage, _hp])
	if _hp <= 0:
		# 死亡位移：dead 动画 start→end 事件窗口内匀速向后
		_kb_mode = 2
		_kb_dir = push_dir
		_kb_speed = 0.0  # start 事件时才给速度
		_enter_dead()
		return
	# 起身期间照扣血（上面已扣），但不打断起身动画、不做击退/受击切换（2026-12-23 用户定：倒地后的无敌改成扣血，其他不变）
	if _state == State.GETUP:
		return
	# 手枪/机枪永远只闪白不打断（倒地中也一样）
	if weapon_id == "shouqiang" or weapon_id == "jiqiang":
		return
	# 倒地中（hit3/hit4 播放中）再被打→hit4 倒地连击（2026-12-15 用户定：只有 hit3 是倒地，hit1/hit2 不倒地）
	# hit4 不做击退位移（2026-12-15 用户定）：倒地原地挨揍
	if _state == State.HIT and _base_anim() in DOWNED_ANIMS:
		_kb_mode = 0
		_kb_speed = 0.0
		_enter_hit4()
		return
	match weapon_id:
		"jinzhan":
			# 三连击最后一击（fire3）概率倒地（2026-12-23 用户定）：中=hit3 倒地套，没中=hit1 普通受击
			if tag == "fire3" and randf() < fire3_knockdown_chance:
				_set_knockback_event(push_dir, knockback_jinzhan * kb_frames_hit3 / SPINE_FPS, "hit3")
				_enter_hit("hit3")
				_log("三连击最后一击触发倒地（概率 %.0f%%）" % (fire3_knockdown_chance * 100.0))
			else:
				_set_knockback_frames(push_dir, knockback_jinzhan, kb_frames_hit1)  # hit1 前10帧位移（不变）
				_enter_hit("hit1")
		"kick":
			_set_knockback_event(push_dir, knockback_kick * kb_frames_hit2 / SPINE_FPS, "hit2")
			_enter_hit("hit2")
		"laifu":
			# 概率倒地（2026-12-17 用户定）：中=hit3 倒地套（击退帧数也按 hit3 算），没中=hit2 普通受击
			if randf() < laifu_knockdown_chance:
				_set_knockback_event(push_dir, knockback_laifu * kb_frames_hit3 / SPINE_FPS, "hit3")
				_enter_hit("hit3")
				_log("来福枪触发倒地（概率 %.0f%%）" % (laifu_knockdown_chance * 100.0))
			else:
				_set_knockback_event(push_dir, knockback_laifu * kb_frames_hit2 / SPINE_FPS, "hit2")
				_enter_hit("hit2")
		"juji":
			# 同上：概率倒地（2026-12-17 用户定）
			if randf() < juji_knockdown_chance:
				_set_knockback_event(push_dir, knockback_juji * kb_frames_hit3 / SPINE_FPS, "hit3")
				_enter_hit("hit3")
				_log("狙击枪触发倒地（概率 %.0f%%）" % (juji_knockdown_chance * 100.0))
			else:
				_set_knockback_event(push_dir, knockback_juji * kb_frames_hit2 / SPINE_FPS, "hit2")
				_enter_hit("hit2")
		_:
			_set_knockback_frames(push_dir, knockback_jinzhan, kb_frames_hit1)
			_enter_hit("hit1")


## 打击感停顿剩余秒数（2026-12-20 用户改：只定住怪物，玩家照动，不再冻结全局时间）
var _hit_stop_left := 0.0


## 震屏（2026-12-20）：找当前活动 Camera2D（挂着 camera_shake.gd）触发抖动；没挂脚本就静默跳过
func _shake(strength: float) -> void:
	if strength <= 0.0:
		return
	var cam := get_viewport().get_camera_2d()
	if cam != null and cam.has_method("shake"):
		cam.shake(strength)


## 帧窗口击退（hit1）：动画前 frames 帧内匀速位移
func _set_knockback_frames(dir: float, speed: float, frames: float) -> void:
	_kb_mode = 1
	_kb_dir = dir
	_kb_speed = speed
	_kb_window = frames / SPINE_FPS


## 事件窗口击退（hit2/hit3/hit4）：位移距离锁定为 dist，start 事件时按窗口时长反算速度
func _set_knockback_event(dir: float, dist: float, anim: String) -> void:
	_kb_mode = 2
	_kb_dir = dir
	_kb_dist = dist
	_kb_speed = 0.0  # start 事件时才给速度
	# 窗口时长直接从动画数据读（EventTimeline 首尾帧时间差），精确；读不到用实测缓存兜底
	_kb_est = _event_window(anim, _kb_dur_cache.get(anim, 10.0 / SPINE_FPS))


## 从动画数据里读 start→end 事件窗口时长（EventTimeline 首尾帧时间差；读不到用 fallback）
func _event_window(anim: String, fallback: float) -> float:
	var a = sprite.get_skeleton().get_data().find_animation(anim)
	if a == null:
		return fallback
	for tl in a.get_timelines():
		if tl.get_type() == "EventTimeline":
			var frames = tl.get_frames()
			if frames.size() >= 2:
				var w: float = frames[frames.size() - 1] - frames[0]
				if w > 0.001:
					return w
	return fallback


func is_dead() -> bool:
	return _state == State.DEAD


## 当前 0 号轨道在播的动画名（调试/测试用）
func _base_anim() -> String:
	var entry = sprite.get_animation_state().get_track(0)
	if entry == null:
		return ""
	return entry.get_animation().get_name()


## ============ 内部状态 ============

func _enter_idle() -> void:
	_state = State.IDLE
	_wait_left = randf_range(idle_wait_min, idle_wait_max)
	velocity.x = 0.0
	_kb_speed = 0.0
	_kb_mode = 0
	_play("idle", true)
	_apply_facing()


func _enter_move() -> void:
	_state = State.MOVE
	_wait_left = randf_range(move_time_min, move_time_max)
	_kb_speed = 0.0
	_kb_mode = 0
	_play("move", true)
	_apply_facing()


func _enter_attack() -> void:
	_state = State.ATTACK
	_attack_cd_left = attack_cd
	_attack_hit_done = false  # 本次攻击还没判定命中
	velocity.x = 0.0
	_kb_speed = 0.0
	_kb_mode = 0
	_play("attack", false)
	_apply_facing()
	_log("攻击!")


## 攻击命中判定（attack 事件帧触发）：只打身前那一侧的玩家
## 玩家翻滚无敌/受击后无敌时 take_damage 自动免疫
func _try_hit_player() -> void:
	if _player == null or not _player.has_method("take_damage"):
		return
	if _player.has_method("is_dead") and _player.is_dead():
		return
	var dx: float = _player.global_position.x - global_position.x
	if absf(dx) > 5.0 and signf(dx) != _dir:
		return  # 玩家在身后，打不到
	if absf(dx) <= attack_hit_range and absf(_player.global_position.y - global_position.y) <= attack_hit_height:
		_log("命中玩家! damage=%d" % attack_damage)
		_player.take_damage(attack_damage, global_position.x)


func _enter_hit(anim: String) -> void:
	_state = State.HIT
	_play(anim, false)
	if anim == "hit3":
		_downed_left = downed_max_time  # 只有 hit3 倒地：倒地连击保护计时开始（2026-12-15）
		# 倒地碰撞体由 _physics_process 对账延迟切换（2026-12-17）


## 倒地碰撞体切换（2026-12-16 改矩形）：on=true 换成躺倒矩形（想多扁都行），false 恢复站立胶囊
## 数值=世界像素（代码里除了节点缩放——2026-12-20 缩放已删除，除 1 无影响，保留兼容）
## ⚠️ 必须用 set_deferred：本函数可能在命中信号（物理刷新中）被调用，直接改 shape/position 会报错（2026-12-16 修）
func _set_downed_collision(on: bool) -> void:
	_downed_col_on = on
	if on:
		var sx: float = maxf(absf(_col.scale.x), 0.001)
		var sy: float = maxf(absf(_col.scale.y), 0.001)
		_down_rect.size = Vector2(downed_col_length / sx, downed_col_thick / sy)
		_col.set_deferred("shape", _down_rect)
		_col.set_deferred("rotation", 0.0)
		_col.set_deferred("position", Vector2(downed_col_x, downed_col_y))
	else:
		_col.set_deferred("shape", _stand_shape)
		_col.set_deferred("rotation", 0.0)
		_col.set_deferred("position", Vector2(_stand_x, _stand_y))


## 倒地中再受击：hit4 播一次（不循环），每次受击都从头重播（2026-12-16 用户定）；起身由 _downed_left 计时器强制
func _enter_hit4() -> void:
	_state = State.HIT
	if _play_check("hit4"):
		# set_animation 每次都会新建播放条目 → 同名也能从头重播，不用等播完
		sprite.get_animation_state().set_animation("hit4", false, 0)
	_log("倒地连击 hit4")


## 起身：播 getup，期间无敌（take_hit 开头拦截），播完回待机
func _enter_getup() -> void:
	_kb_speed = 0.0
	_kb_mode = 0
	velocity.x = 0.0
	if not _play_check("getup"):
		_enter_idle()  # 没有 getup 动画就兜底直接回待机
		return
	_state = State.GETUP
	sprite.get_animation_state().set_animation("getup", false, 0)
	_log("起身 getup（期间无敌）")


func _enter_dead() -> void:
	_state = State.DEAD
	# 不清 velocity.x：死亡位移速度由事件窗口驱动（2026-12-15）
	_play("dead", false)
	_log("死亡")


## 玩家在攻击距离内且冷却好 → 转身攻击，返回是否进入了攻击
func _try_attack_player() -> bool:
	if _player == null or _attack_cd_left > 0.0:
		return false
	if _player.has_method("is_dead") and _player.is_dead():
		return false  # 玩家已死，不攻击
	var dx: float = _player.global_position.x - global_position.x
	var dy: float = absf(_player.global_position.y - global_position.y)
	if absf(dx) <= attack_range and dy <= 80.0:
		_dir = signf(dx)
		if _dir == 0.0:
			_dir = 1.0
		_enter_attack()
		return true
	return false


## 发现判定（2026-12-20 用户改）：圆形半径判定（地形起伏/平台兼容）；被打警觉期间半径翻倍
func _player_in_sight() -> bool:
	if _player == null:
		return false
	var range_now := notice_range * (alert_sight_mult if _alert_left > 0.0 else 1.0)
	return global_position.distance_to(_player.global_position) <= range_now


## 玩家是否已在攻击距离内（不管冷却好没好）：追击到这里就停步，防止走进玩家身体把它挤走（2026-12-17）
func _player_in_attack_range() -> bool:
	if _player == null:
		return false
	if _player.has_method("is_dead") and _player.is_dead():
		return false
	var dx: float = absf(_player.global_position.x - global_position.x)
	var dy: float = absf(_player.global_position.y - global_position.y)
	return dx <= attack_range and dy <= 80.0


func _play(anim: String, loop: bool) -> void:
	if not _play_check(anim):
		return
	sprite.get_animation_state().set_animation(anim, loop, 0)


func _play_check(anim: String) -> bool:
	if sprite.get_skeleton().get_data().find_animation(anim) == null:
		push_warning("guaiwu001 缺少动画: " + anim)
		return false
	return true


## 朝向镜像（和主角同一规则：原图朝左时，向右走 scale.x 取负）
func _apply_facing() -> void:
	var sx: float = absf(sprite.scale.x)
	if sx < 0.001:
		sx = 1.0
	var face_right := _dir > 0.0
	if sprite_faces_left:
		sprite.scale.x = -sx if face_right else sx
	else:
		sprite.scale.x = sx if face_right else -sx


## Spine 事件帧（2026-12-15）：attack=攻击命中帧；start/end=击退/死亡位移窗口
func _on_spine_event(_sp, _as, entry, event) -> void:
	if event == null:
		return
	if entry.get_track_index() != 0:
		return
	if not event.has_method("get_data") or event.get_data() == null:
		return
	var ev_name: String = event.get_data().get_event_name()
	var anim: String = entry.get_animation().get_name()
	# 攻击命中帧
	if _state == State.ATTACK and anim == "attack" and ev_name == "attack":
		if not _attack_hit_done:
			_attack_hit_done = true
			_try_hit_player()
		return
	# 位移窗口（只认当前 0 号轨道正在播的动画——被替换的旧动画事件不理）
	if ev_name == "start":
		if _state == State.DEAD and anim == "dead":
			_kb_t0 = entry.get_track_time()
			_kb_speed = knockback_dead  # 死亡位移速度（恒定）
		elif _state == State.HIT and _kb_mode == 2 and anim == _base_anim():
			# ⚠️ 必须判 _kb_mode==2：hit4 不做位移（mode=0），它自己的 start 事件不能重启击退（2026-12-16 修）
			_kb_t0 = entry.get_track_time()
			_kb_speed = _kb_dist / maxf(_kb_est, 0.033)
	elif ev_name == "end":
		if (_state == State.DEAD and anim == "dead") or (_state == State.HIT and anim == _base_anim()):
			if _kb_speed != 0.0:
				_kb_dur_cache[anim] = entry.get_track_time() - _kb_t0  # 实测窗口，下次速度更准
				_kb_speed = 0.0


## 动画播完回调：只认当前状态对应的动画（spine-godot 会给被替换的旧动画也发完成事件，必须核对 _base_anim）
func _on_anim_completed(_sp: SpineSprite, _state_obj, entry) -> void:
	var anim: String = entry.get_animation().get_name()
	if _state == State.ATTACK and anim == "attack":
		_enter_idle()
	elif _state == State.HIT:
		if (anim == "hit1" or anim == "hit2") and _base_anim() == anim:
			_enter_idle()  # hit1/hit2 普通受击：播完直接回待机（不倒地）
		elif anim == "hit3" and _base_anim() == "hit3":
			# hit3 倒地：播完没再挨打（挨打已切 hit4，轮不到这个分支）→起身
			_enter_getup()
		# hit4 播完停在最后一帧（倒地姿势），不做任何切换：起身由 _downed_left 倒地保护计时器强制
	elif _state == State.GETUP and anim == "getup" and _base_anim() == "getup":
		_enter_idle()


func _log(msg: String) -> void:
	if debug_log:
		print("[Guaiwu001] %s" % msg)
