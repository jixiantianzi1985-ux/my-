## player.gd
## 横版角色控制器 + 手枪（duanqiang）动作状态机。
## 手感参数全部 @export 暴露在检查器（点 Player 节点，右侧直接改，不用动代码）。
##
## 规则（用户定）：
## - 朝向跟鼠标：鼠标在人物左=朝左，右=朝右；瞄准骨骼 miaozhun 转向鼠标
## - 待机：下半身动画按武器表 idle 字段（默认 gongyong/idledown；投掷=touzhi/idle）+ 武器 attack 融合
## - 朝鼠标方向移动（前进）：下半身按武器表 move 字段（默认 gongyong/rundown；投掷=gongyong/run）+ 武器 attack，速度 forward_speed
## - 背对鼠标方向移动（后退）：下半身按武器表 move_back 字段（默认 gongyong/retrogression，
##   投掷武器也只覆盖前进→后退仍是 retrogression）+ 武器 attack，速度 backward_speed
## - 跳跃：jumpup（蓄力，蓄力期间保持当前移动速度）→ 播完才真正起跳 → jumping（滞空停最后一帧，
##   空中不做任何融合，只有移动物理）→ 落地按滞空时间接 jumpdonwn1(<land_anim_threshold)/jumpdonwn2(>=land_anim_threshold) → 回正常状态
## - 左键开火：动画名按武器 WEAPONS 映射，叠加在 2 号轨道（仅待机/移动，缓动0）；
##   冲锋枪（auto=true）长按连发——按住不放，上一发播完自动补下一发；其他武器单击单发
## - 投掷武器（throw=true）：按住左键拖拽，圆心=手部 point1 骨骼实时位置（跟随人物移动；半径 throw_drag_radius，鼠标只能在圆内活动），
##   miaozhun 骨骼跟随鼠标，朝向=鼠标方向，投掷方向=拖拽方向——三者统一（2026-12-06 用户定，不再是反向弹射）；
##   显示抛物线弹道预览；松开左键才播放 touzhi/fire（轨道机制和其他武器完全一样）并生成抛物线投掷物——拖得越远初速度越大、飞得越远
## - 右键踢腿：gongyong/kick + duanqiang/attack 融合
## - Shift 翻滚：roll，方向=移动方向（非鼠标）；不可打断播完才结束（播完若在空中自动接 jumping）
## - CapsLock 奔跑：runfast，单击触发（不用长按），方向=移动方向；松开方向键即停；离地转 jumping；翻滚/跳跃/开火可打断
## - S 下蹲（按住）：gongyong/down 循环 + 武器 attack 融合；不能移动/跳跃/翻滚/奔跑，但可以开枪（规则同正常状态）；松开S起身
## - 近战武器（jinzhan，2026-12-07 用户定规则）：
##   朝向=移动方向（不看鼠标，没动就保持上次方向）；待机=jinzhan/idle直接播放（不融合上半身）；
##   移动=jinzhan/run直接播放（快速奔跑=jinzhan/runfast）；翻滚/跳跃逻辑不变（动画组自动=jinzhan前缀）；
##   左键攻击（2026-12-08 新规则，不再融合）：点击=整体播放jinzhan/fire1（0号轨道缓动0，ATTACK状态：移动键无效、朝向锁定）；
##   连击窗口combo_window=0.5s内再点=立即切fire2、再点=fire3（立即替换，无队列）；**连击最小间隔0.25s：点击后0.25秒内无法再连击（COMBO_MIN_INTERVAL写死，2026-12-08用户定）**；fire3后点击忽略直到动画播完回正常；窗口超时再点=重新fire1；
##   每段动画事件帧start→end之间匀速前冲（无缓动），距离=melee_lunge_1/2/3（@export可调）；
##   前冲速度=距离÷(start→end时长)，时长用实测缓存（每局首次播放用估值0.15s，之后自动校准；fire1目前没配end事件→位移到动画结束）；
##   攻击中不换武器；走出平台边缘取消攻击转jumping；
##   长按右键=蓄力：原地不动，jinzhan/attack播一次→接jinzhan/attack1循环（不再融合）；松开右键播放jinzhan/attack2，播完回正常（2026-12-09 用户改）
## - F 钓鱼（鱼竿专用，不在滚轮里）：按F自动切鱼竿+抛竿(fishing_begin→fishing_loop循环等鱼)；
##   鱼上钩后长按左键拉杆(deadlock_begin→deadlock_loop1鼠标在左/loop2鼠标在右)；
##   鱼产生随机左右力(平滑变动)，玩家按住左键移动鼠标产生反向力抵消（鼠标距离=力大小），
##   合力失衡超阈值持续一段时间=鱼逃跑(回fish_idle)，保持平衡则鱼体力耗尽→deadlock_end→fish_idle；
##   fish_idle时按F重新抛竿；钓鱼中按F/跳跃/翻滚/滚轮=收竿切回之前的武器；钓鱼时不能移动

extends CharacterBody2D

## 前进速度（朝鼠标方向移动，像素/秒）
@export var forward_speed := 450.0
## 后退速度（背对鼠标方向移动，像素/秒）
@export var backward_speed := 300.0
## 空中前进速度（像素/秒）：跳跃滞空时朝鼠标方向的水平速度，直接决定跳跃水平距离（距离≈滞空时间×此值）
@export var air_forward_speed := 600.0
## 空中后退速度（像素/秒）：滞空时背对鼠标方向的水平速度
@export var air_backward_speed := 400.0
## 跳跃力度（越大跳得越高）
@export var jump_velocity := 1100.0
## 重力倍率（>1 下落更快更干脆，<1 更飘）
@export var gravity_scale := 2.0
## 下落加重倍率（只在下落阶段额外生效，1=不加重；>1 落得更快，跳跃上升段不受影响）
@export var fall_multiplier := 2.8
## 落地动画判定时间（秒）：滞空时间小于它用 jumpdonwn1，大于等于用 jumpdonwn2
@export var land_anim_threshold := 1.0
## 翻滚速度（像素/秒）
@export var roll_speed := 900.0
## 翻滚无敌时间（秒，2026-12-14 用户要求：动作游戏标准躲避无敌帧）
@export var roll_invincible_time := 0.4
## ============ 玩家生命（2026-12-14）============
## 玩家生命值上限
@export var max_hp := 100
## 受击击退初速度（像素/秒，朝远离攻击者方向）
@export var hurt_knockback := 220.0
## 受击击退的摩擦衰减（每秒减速多少，越大停得越快）
@export var hurt_friction := 700.0
## 受击后无敌时间（秒，期间闪烁提示）
@export var hurt_invincible_time := 1.0
## 左上角血量占位显示（正式UI以后换）
@export var debug_hp_ui := true
## 快速奔跑速度（像素/秒）
@export var fast_speed := 700.0
## 奔跑换方向宽限（秒）：方向键全松开的时长超过它才退出奔跑；换方向那几帧的空档不会打断奔跑
@export var runfast_dir_grace := 0.15
## 掉落判定宽限（秒）：离地持续超过它才判定为掉落；瞬间离地（斜坡抖动等）不触发掉落状态
@export var fall_grace := 0.1

## 离地计时（秒）：在地面清零，离地持续累计
var _floor_lost_time := 0.0
## 贴地吸附距离（像素）：默认只有 1px，高速移动滚过瓦片凹凸会被颠飞打断动作；调大后小凹凸贴着走，真悬崖照样掉
@export var floor_snap := 16.0
## 凸包贴地探测深度（像素）：越过向上凸的坡顶时身体被抛离地面（Godot 吸附此时不生效），
## 从脚底向下探测这么深，有地面就贴回去，不当掉落；探测不到（真悬崖）才正常掉落
@export var crest_probe := 48.0
## 下蹲碰撞体总高（世界像素，2026-12-16）：下蹲时胶囊压到这个高度，起身自动还原站立高度
@export var crouch_col_height := 130.0
## 下蹲碰撞体中心高度（像素，负数=在角色脚下原点上方）
@export var crouch_col_y := -70.0
## 投掷拖拽半径（像素）：按下左键后以此为圆心，鼠标只能拖这么远（拉满=最大力道）
@export var throw_drag_radius := 200.0
## 投掷最大初速度（像素/秒）：拖满半径时的出手速度，直接决定最远投掷距离
@export var throw_max_speed := 1400.0
## 投掷最小力道比例（0~1）：几乎没拖也按这个比例抛出，避免原地掉脚下
@export var throw_min_power := 0.25
## 投掷后朝向锁定秒数：出手后保持投掷朝向这么久再恢复跟随鼠标，
## 防止松手瞬间跟随鼠标翻转——看着像向后扔（用户反馈 2026-12-06）
@export var throw_face_hold := 0.5
## 投掷瞄准水平禁区（像素）：拖拽时瞄准骨骼的水平位置不进入人物中心 ±该值范围，
## 越界钳到投掷方向一侧的边缘——和瞄准的 aim_dead_zone 同理，防止 IK 穿帮（用户要求 2026-12-06）
@export var throw_aim_dead_zone := 140.0
## 投掷后瞄准骨骼保持秒数：出手后保持出手瞬间的瞄准姿势这么久再恢复跟随鼠标（用户要求 2026-12-06）
@export var throw_aim_hold := 0.5
## 开火CD（秒）：每把武器的最小开火间隔，点 Player 节点在右侧逐把调
## 冲锋枪长按连发也受它限制（射速上限）；近战/鱼竿没有开火动画，预留备用
## 近战连击CD（秒）
@export var cd_jinzhan := 0.4
## 冲锋枪开火CD（秒）
@export var cd_jiqiang := 0.1
## 狙击枪开火CD（秒）
@export var cd_juji := 1.0
## 来福枪开火CD（秒）
@export var cd_laifu := 0.5
## 手枪开火CD（秒）
@export var cd_shouqiang := 0.25
## 投掷武器开火CD（秒）
@export var cd_touzhi := 0.8
## 鱼竿CD（秒，预留）
@export var cd_yugan := 0.5
## ============ 武器伤害（2026-12-14 战斗闭环，都可在检查器调）============
## 手枪命中伤害
@export var dmg_shouqiang := 8
## 冲锋枪每发命中伤害
@export var dmg_jiqiang := 5
## 狙击枪命中伤害
@export var dmg_juji := 45
## 来福枪命中伤害
@export var dmg_laifu := 25
## 近战每段命中的伤害
@export var dmg_jinzhan := 12
## 投掷物命中伤害
@export var dmg_touzhi := 30
## 踢腿命中伤害（命中播怪物hit2）
@export var dmg_kick := 15
## 近战挥砍判定框尺寸/位置（像素，2026-12-14 用户要求扩大2.5倍：70/60→175/150）
## 近战判定框宽度（像素）
@export var melee_box_width := 175.0
## 近战判定框中心向前偏移（像素）
@export var melee_box_offset := 150.0
## 近战命中窗口（秒）：攻击事件帧 attack 触发判定后，保持这么久自动关闭（2026-12-15 用户定：攻击帧=attack事件帧）
@export var melee_hit_duration := 0.1
## 跳跃攻击判定框（2026-12-15 用户定：覆盖上方+前方+下方）：比地面挥砍高大得多，中心基本正对人物
## 跳跃攻击判定框宽度（像素）
@export var air_box_width := 200.0
## 跳跃攻击判定框高度（像素，覆盖上下）
@export var air_box_height := 400.0
## 跳跃攻击判定框中心向前偏移（像素，前后覆盖之差）
@export var air_box_forward := 40.0
## 踢腿判定框尺寸/位置（比近战大，2026-12-14 用户要求）
## 踢腿判定框宽度（像素）
@export var kick_box_width := 110.0
## 踢腿判定框中心向前偏移（像素）
@export var kick_box_offset := 75.0
## 子弹飞行速度（像素/秒）。⚠️ 别超过约2400：子弹是逐帧瞬移，速度太快会一帧穿过怪物身体（打不中）
@export var bullet_speed := 2400.0
## ============ 钓鱼参数（都可在检查器调）============
## 抛竿后鱼上钩的最短等待（秒）——以后接提示小特效
@export var fish_bite_min := 2.0
## 抛竿后鱼上钩的最长等待（秒）
@export var fish_bite_max := 5.0
## 鱼的力：换方向的平均间隔（秒，实际±50%随机）
@export var fish_force_interval := 1.2
## 鱼的最大力（0~1，1=需要鼠标拉满才能抵消）
@export var fish_force_max := 0.8
## 鱼的力平滑速度（越大鱼的变向越突然，越小越平滑）
@export var fish_force_smooth := 2.0
## 鼠标拉满距离（像素）：鼠标离人物这么远时玩家的拉力最大
@export var player_force_range := 300.0
## 失衡阈值：合力（鱼的力+玩家的力）绝对值超过它开始累计逃跑
@export var fish_escape_threshold := 0.4
## 逃跑时间（秒）：持续失衡这么久鱼逃跑
@export var fish_escape_time := 1.5
## 鱼体力消耗速度（/秒）：保持平衡时鱼的体力持续下降，降到0钓上来
@export var fish_stamina_drain := 0.25
## ============ 近战参数 ============
## 近战连击窗口（秒）：点击后这么久内再点击升级下一段（fire1→fire2→fire3），超时重新从fire1开始
@export var combo_window := 0.5
## 三段连击的前冲位移距离（像素）：动画事件帧 start→end 之间匀速移动这段距离（无缓动），点 Player 在右侧调
## 第1击前冲距离（像素）
@export var melee_lunge_1 := 60.0
## 第2击前冲距离（像素）
@export var melee_lunge_2 := 60.0
## 第3击前冲距离（像素）
@export var melee_lunge_3 := 80.0
## 近战连击最小间隔（秒）：fire1/fire2 点击后这么久内无法再连击（2026-12-08 用户定，写死不调）
const COMBO_MIN_INTERVAL := 0.25
## 长枪（冲锋枪/狙击枪/来福枪）开火动画播完→回到持枪动作的过渡时间（秒，0=瞬间切换）
@export var gun_fire_end_mix := 0.12
## ============ 枪口火光（冲锋枪专用，2026-12-12）============
## 火光每次开火的显示时长（秒）：连发时每发重置，所以按住左键火光连续
@export var qianghuo_lifetime := 0.25
## 火光方向修正（度）：特效贴图朝向和 point_attack 骨骼方向不一致时调这个（+逆时针/-顺时针）
@export var qianghuo_rot_offset := 0.0
## 子弹方向修正（度）：子弹飞行方向和 point_attack 骨骼方向不一致时调这个（+逆时针/-顺时针）
@export var bullet_rot_offset := 0.0
## 弹壳向后抛出的水平初速度（像素/秒，±20%随机）
@export var shell_speed_x := 150.0
## 弹壳向上抛出的初速度（像素/秒，±20%随机）
@export var shell_speed_y := 260.0
## 弹壳存在时长（秒），到时间后淡出消失（最后0.3秒用于淡出）
@export var shell_lifetime := 1.5
## S+跳穿透平台后，该平台碰撞恢复的时间（秒）：太短会在平台中间被弹回台面（胶囊完全穿出台面约需0.46s），太长则短时间内跳不回这层
@export var platform_drop_recover := 0.5
## 打印状态切换日志（调试时打开，平时关掉）
@export var debug_log := false  ## 调试日志：打印状态切换/攻击帧等。⚠️开着会在编辑器里造成100ms+卡顿，只在排查问题时开

enum State { NORMAL, JUMP_UP, JUMPING, LAND, ROLL, RUNFAST, KICK, CROUCH, FISHING, CHARGE, ATTACK, HURT, DEAD }

## 钓鱼子阶段：抛竿→等鱼→拉杆起手→拉扯→收鱼→鱼护待机
enum FishPhase { CAST, WAIT, PULL_BEGIN, PULL, CATCH, IDLE }

@onready var sprite = $SpineSprite
## 刀光 Spine 节点（daoguang01）：近战 fire1/2/3 对应播放 attack1/2/3，跟随人物（Player 子节点）
@onready var daoguang = get_node_or_null("DaoguangSprite")
@onready var _col: CollisionShape2D = $CollisionShape2D

## 下蹲碰撞体（2026-12-16）：站立胶囊参数在 _ready 记录，下蹲压扁/起身还原由 _set_crouch_collision 处理
var _stand_cap_height := 0.0   # 站立胶囊高度（本地单位，未乘节点缩放）
var _stand_col_y := 0.0        # 站立碰撞体中心高度
var _crouch_col_on := false    # 当前是否蹲姿碰撞

## 枪口火光实例（_ready 里生成，Player 子节点）与剩余显示时间
var _qh_fx: Node2D = null
var _qh_left := 0.0
var _qh_hide_left := 0.0  # 停止发射后等粒子消散的倒计时（取所有粒子最长 lifetime）
var _invincible_left := 0.0  # 无敌剩余时间（翻滚时充值，2026-12-14）
var hp := 0                  # 当前生命值（_ready 里=max_hp）
var _hp_label: Label = null  # 血量占位显示（debug_hp_ui）
var _ammo_label: Label = null  # 弹药占位显示（debug_hp_ui，正式UI以后换）

## 近战命中判定（2026-12-14 战斗闭环）：代码创建的 Area2D，前冲事件帧（start→end）期间开启
## 挥击瞬间的刀锋范围=攻击判定；每段挥击每只怪只命中一次
var _melee_box: Area2D = null
var _melee_box_shape: RectangleShape2D = null  # 判定框形状（踢腿时加宽，近战恢复默认）
var _melee_box_offset := 60.0   # 判定框身前偏移（踢腿=kick_box_offset，近战=60）
var _melee_hit_ids: Array = []  # 本段挥击已命中的怪物 instance_id
var _melee_hit_left := 0.0      # 命中窗口剩余秒数（attack 事件帧开启，倒计时自动关）
var _melee_box_weapon := "jinzhan"  # 当前判定框的武器类型（jinzhan=近战挥砍 / kick=踢腿，2026-12-14）
var _melee_box_tag := ""             # 当前判定框的招式标记（fire3=三连击最后一击 / charge=蓄力攻击，震屏用，2026-12-20）
var _melee_box_damage := 12

## 投掷物场景（占位弹道，战斗闭环时扩展伤害）
const PROJECTILE_SCENE := preload("res://scenes/projectile.tscn")
const BULLET_SCENE := preload("res://scenes/bullet.tscn")  # 枪械子弹（2026-12-14）
const SHELL_SCENE := preload("res://scenes/zidanke.tscn")  # 弹壳（2026-12-22）
## 会抛壳的武器→弹壳贴图（2026-12-22 用户定：手枪/机枪/狙击开火瞬间抛壳；来福第18帧抛壳，见 laifu_shell_frame）
const SHELL_TEX := {
	"shouqiang": "res://图片文件/子弹/shouqiangzidan.png",
	"jiqiang": "res://图片文件/子弹/jiqiangzidan.png",
	"juji": "res://图片文件/子弹/jujiqiangzidan.png",
	"laifu": "res://图片文件/子弹/laifuzidan.png",
}
const Fx = preload("res://scripts/fx.gd")  # 特效触发口（命中火花/扬尘等，2026-12-17）

## 枪口火光特效场景（冲锋枪开火用，2026-12-12 用户自制）
const QIANGHUO_SCENE := preload("res://scenes/qianghuo01.tscn")

## 钓鱼辅助UI脚本（力度条+上钩提示）
const FISHING_UI_SCRIPT := preload("res://scripts/fishing_ui.gd")

var gravity: float = ProjectSettings.get_setting("physics/2d/default_gravity")

var state: State = State.NORMAL
var face := 1                  # 朝向：1=右 -1=左
@onready var _entry := get_node_or_null("../BuildingEntry")
var _using_door := false
var _stair_down_held := false
var roll_dir := 1              # 翻滚方向（进入翻滚时锁定）
var air_time := 0.0            # 滞空时间（决定落地用哪个动画）
var _runfast_no_dir := 0.0     # 奔跑中方向键全松开的累计时长（超过宽限才退出奔跑）
var _base_anim := ""           # 0 号轨道当前动画（避免每帧重播）
var _base_loop := true         # 0 号轨道当前动画是否循环（受击期间补待机用，2026-12-14）
var _upper_anim := ""          # 1 号轨道当前动画
var _hurt_anim := ""           # 受击时 1 号轨道播的武器组 hit 动画（完成事件核名用，2026-12-14）
var _fire_playing := false     # 开火动画正在播放中（连发武器用它判断何时补下一发）
var _dragging := false         # 投掷拖拽中（按住左键）
var _throw_line: Line2D = null    # 弹道预览虚线（拖拽中显示）
var _throw_face := 1              # 出手瞬间锁定的朝向（投掷后保持一段时间）
var _throw_face_hold_left := 0.0  # 投掷后朝向锁定的剩余时间
var _hold_aim_target := Vector2.ZERO  # 出手瞬间的瞄准目标（保持期间用）
var _throw_aim_hold_left := 0.0   # 投掷后瞄准骨骼保持的剩余时间
var _fire_cd_left := 0.0          # 开火CD剩余时间（每把武器独立，见 cd_xxx 参数）
var _track2_anim := ""            # 2号轨道最后播放的动画名（防止被打断的旧动画的完成事件误清新动画）
var _ammo: Dictionary = {}        # 弹药库存：武器id -> 剩余子弹（2026-12-22；切枪各自保留）
var _reloading := false           # 换弹夹中（不可打断但挨打照扣血；动画在2号轨道）
# ============ 钓鱼状态变量 ============
var _fish_phase: FishPhase = FishPhase.IDLE  # 钓鱼子阶段
var _prev_weapon := 0             # 钓鱼前拿的武器（收竿时切回去）
var _fish_bite_timer := 0.0       # 鱼上钩倒计时
var _fish_bitten := false         # 鱼已上钩（等待玩家长按左键拉杆）
var _fish_force := 0.0            # 鱼当前的力（-1=左 ~ 1=右，平滑变动）
var _fish_force_target := 0.0     # 鱼的力的目标值（随机，定时换）
var _fish_force_timer := 0.0      # 鱼换力倒计时
var _fish_stamina := 1.0          # 鱼的体力（0=钓上来）
var _fish_imbalance := 0.0        # 失衡累计时间（超过 fish_escape_time 鱼逃跑）
var _fish_ui: Control = null      # 钓鱼辅助UI（力度条+上钩提示，进钓鱼才创建）
# ============ 近战连击/蓄力状态变量 ============
var _combo_stage := 0             # 连击到第几级（0=未连击，1~3=fire1~fire3）
var _combo_window := 0.0          # 连击窗口剩余时间（超时未点击，连击重置）
var _combo_since_swing := 999.0   # 距本段连击开播的时间（连击最小间隔判定用）
var _lunge_active := false        # 前冲位移中（动画事件帧 start→end 之间）
var _lunge_speed := 0.0           # 前冲速度（像素/秒）=位移距离÷start到end时长
var _lunge_start_time := 0.0      # start 事件触发时的轨道时间（测时长用）
var _lunge_dur_cache := {}        # 各连击动画 start→end 实测时长缓存（第一次播放后启用实测值）
var _crouch_attacking := false    # 近战下蹲攻击播放中（播完前点击无效）


func _ready() -> void:
	floor_snap_length = floor_snap  # 贴地吸附：防高速滚过瓦片凹凸被颠飞（默认仅 1px）
	# 蹭到坡顶顶点时引擎偶尔给出"墙"法线，开着会把速度清零卡死（2026-12-20 无头测试实锤）
	floor_block_on_wall = false
	add_to_group("player")  # 怪物/系统靠这个组找到玩家（2026-12-14）
	collision_mask = 3  # 平时撞世界(层1)+怪物(层2)；翻滚时 _physics_process 会改成 1 穿怪（2026-12-14）
	hp = max_hp
	# 记录站立碰撞体参数（下蹲压扁/起身还原用，2026-12-16）
	_stand_cap_height = (_col.shape as CapsuleShape2D).height
	_stand_col_y = _col.position.y
	_create_hp_ui()
	_create_melee_hitbox()
	_register_input_actions()
	sprite.animation_completed.connect(_on_anim_completed)
	sprite.animation_event.connect(_on_spine_event)  # 近战前冲的事件帧（start/end）
	if daoguang != null:
		daoguang.animation_completed.connect(_on_daoguang_completed)
	# 枪口火光：常驻实例（不每发建/删），初始隐藏，开火时播放（2026-12-12）
	_qh_fx = QIANGHUO_SCENE.instantiate()
	_qh_fx.visible = false
	add_child(_qh_fx)
	_set_qh_emitting(false)


## 注册额外输入动作（开火=左键 / 踢腿=右键 / 翻滚=Shift / 奔跑=CapsLock）
## 用代码注册而不用输入映射表，避免键位码写错；以后要做键位设置界面再挪过去
func _register_input_actions() -> void:
	_add_mouse_action("fire", MOUSE_BUTTON_LEFT)
	_add_mouse_action("kick", MOUSE_BUTTON_RIGHT)
	_add_key_action("roll", KEY_SHIFT)
	_add_key_action("runfast", KEY_CAPSLOCK)
	_add_key_action("crouch", KEY_S)  # 下蹲=S（按住下蹲，松开起身）
	_add_key_action("fish", KEY_F)    # 钓鱼=F（自动切鱼竿/收竿）
	_add_move_action("move_left", [KEY_A, KEY_LEFT])
	_add_move_action("move_right", [KEY_D, KEY_RIGHT])
	_add_move_action("stairs_up", [KEY_W, KEY_UP])
	_add_move_action("stairs_down", [KEY_S, KEY_DOWN])


func _add_mouse_action(action: String, button: MouseButton) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)


func _add_key_action(action: String, keycode: Key) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventKey.new()
	ev.keycode = keycode
	InputMap.action_add_event(action, ev)


## 注册移动动作：move_left=A+左箭头，move_right=D+右箭头
## （引擎内置的 ui_left/ui_right 只绑了方向键，所以之前 A/D 没反应）
func _add_move_action(action: String, keycodes: Array[Key]) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for k in keycodes:
		var ev := InputEventKey.new()
		ev.keycode = k
		InputMap.action_add_event(action, ev)


func _physics_process(delta: float) -> void:
	# 碰撞层维护（2026-12-14）：翻滚时只撞世界（mask=1，穿过怪物身体）；平时撞世界+怪物（mask=3）
	# 分层：世界=第1层，怪物=第2层，玩家=第3层（player.tscn layer=4）；怪物 mask=1 只撞世界不撞玩家，
	# 否则怪物的物理挤出会把重叠的玩家推开（用户实测"穿怪变成挤走怪物"，根因）
	var want_mask: int = 1 if state == State.ROLL else 3
	if collision_mask != want_mask:
		collision_mask = want_mask
	# 下蹲碰撞体跟随状态（2026-12-16）：蹲下压扁、起身还原；每帧对账集中处理，任何状态切换路径都不会漏
	var want_crouch_col := state == State.CROUCH
	if want_crouch_col != _crouch_col_on:
		_set_crouch_collision(want_crouch_col)
	if _invincible_left > 0.0:
		_invincible_left -= delta
	# 无敌期间半透明闪烁（占位表现：翻滚无敌+受击后无敌都有，2026-12-14）
	if state != State.DEAD:
		sprite.modulate.a = 0.35 + 0.65 * absf(sin(Time.get_ticks_msec() * 0.025)) if _invincible_left > 0.0 and state != State.ROLL else 1.0  # 翻滚无敌不变透明（2026-12-20 用户定）
	_update_melee_hitbox()  # 近战判定框跟随朝向（2026-12-14）
	# 武器切换：滚轮上=上一把，滚轮下=下一把（钓鱼中滚轮=收竿退出）
	if Input.is_action_just_pressed("switch_weapon_up") or Input.is_action_just_pressed("switch_weapon_down"):
		if state == State.FISHING:
			_exit_fishing()
		elif not _reloading and not [State.ATTACK, State.ROLL, State.RUNFAST, State.JUMP_UP, State.JUMPING, State.LAND, State.HURT, State.DEAD].has(state):  # 换弹/挥击/翻滚/奔跑/跳跃/受击/死亡不换武器
			sprite.switch_weapon(-1 if Input.is_action_just_pressed("switch_weapon_up") else 1)
			_refresh_upper_on_switch()
			_cancel_drag()  # 换武器时取消正在进行的拖拽投掷
			_update_ammo_ui()  # 切枪刷新弹药显示（每把独立库存，2026-12-22）

	# 门口、拾取点和安装位优先。消耗整次左键按住，避免换场后连发或拉出投掷轨迹。
	if not Input.is_action_pressed("fire"):
		_using_door = false
	var click := Input.is_action_just_pressed("fire")
	var fish := Input.is_action_just_pressed("fish")
	if not Input.is_action_pressed("crouch"):
		_stair_down_held = false
	# 楼梯沿台阶连线移动，穿过楼板期间由导航接管位置，不触发掉落或二次起跳。
	if _entry and _entry.indoors and state in [State.NORMAL, State.RUNFAST] and not _dragging:
		var stair_dir: int = _entry.move_on_stairs(delta)
		if stair_dir != 0:
			if state == State.RUNFAST:
				_enter_normal()
			_stair_down_held = Input.is_action_pressed("crouch")
			velocity = Vector2.ZERO
			face = stair_dir
			sprite.scale.x = -face
			sprite.disable_aim()
			_normal_move(float(face))
			return
	if _entry and state == State.NORMAL and is_on_floor() and not _dragging:
		if _entry.interact(fish, click, Input.is_action_just_pressed("ui_cancel")):
			_using_door = click or _using_door
			return
	if fish and (not _entry or not _entry.indoors):
		_on_fish_key()

	# 投掷拖拽（仅投掷武器）：按住左键开始拖拽，圆心=手部 point1 骨骼实时位置（跟随人物移动）；
	# 松开左键才投掷。跳跃/翻滚/奔跑等离开正常状态时取消拖拽
	# 拖拽开始也受开火CD限制：CD 没走完按左键不进入拖拽（防止疯狂连扔）
	# ⚠️ 用 is_action_pressed 而不是 just_pressed：拖拽中掉落/落地后左键还按着，
	# 回到正常状态时自动恢复瞄准拖拽（2026-12-06 用户反馈：掉下台阶起身后瞄准没了）
	if not _using_door and not _dragging and Input.is_action_pressed("fire") and sprite.current_is_throw() and (state == State.NORMAL or state == State.CROUCH) and _fire_cd_left <= 0.0:
		_dragging = true
	if _dragging and state != State.NORMAL and state != State.CROUCH:
		_cancel_drag()
	if _dragging and Input.is_action_just_released("fire"):
		_throw_release()

	var dir := Input.get_axis("move_left", "move_right")

	# 投掷后朝向锁定计时：倒计时结束后恢复跟随鼠标
	if _throw_face_hold_left > 0.0:
		_throw_face_hold_left -= delta
	# 投掷后瞄准保持计时：倒计时结束后恢复跟随鼠标
	if _throw_aim_hold_left > 0.0:
		_throw_aim_hold_left -= delta
	# 开火CD倒计时
	if _fire_cd_left > 0.0:
		_fire_cd_left -= delta
	if _melee_hit_left > 0.0:
		_melee_hit_left -= delta
		if _melee_hit_left <= 0.0:
			_melee_hitbox_off()  # 命中窗口到点自动关
		elif _melee_box != null:
			# 窗口内每物理帧轮询重叠（body_entered 信号在短窗口下偶尔漏发，2026-12-15 测试实锤）
			for body in _melee_box.get_overlapping_bodies():
				_on_melee_box_hit(body)
	# 近战连击窗口倒计时（只负责关窗；攻击中的动画播完照常回正常，段数在结束/取消时重置）
	_combo_since_swing += delta
	if _combo_window > 0.0:
		_combo_window -= delta

	# 朝向跟鼠标（翻滚/奔跑期间除外，那两种状态用移动方向；钓鱼期间朝向锁定——
	# 鱼塘只有一个方向，不需要翻转，2026-12-06 用户定）；
	# 拖拽投掷期间朝向=鼠标方向（和其他武器同一逻辑，2026-12-06 用户定）；
	# 出手后锁定朝向 throw_face_hold 秒，防止松手瞬间跟随鼠标翻转（看着像向后扔）
	if state != State.ROLL and state != State.RUNFAST and state != State.FISHING and state != State.ATTACK and state != State.HURT and state != State.DEAD:
		if _dragging:
			# 拖拽期间朝向=鼠标方向（和其他武器同一逻辑：鼠标在左朝左、在右朝右）
			var drag_mx: float = get_global_mouse_position().x - global_position.x
			if absf(drag_mx) > 2.0:
				face = 1 if drag_mx > 0 else -1
			# 鼠标正好压在中线上：保持当前朝向不变
		elif sprite.current_weapon_id() == "jinzhan":
			# 近战武器：朝向=移动方向，不看鼠标；没动就保持上次方向（2026-12-07 用户定）
			if dir != 0:
				face = int(sign(dir))
		elif _throw_face_hold_left > 0.0:
			face = _throw_face  # 出手后短暂保持投掷朝向
		else:
			var mouse_x := get_global_mouse_position().x
			if absf(mouse_x - global_position.x) > 2.0:
				face = 1 if mouse_x > global_position.x else -1

	# 重力：不在地面就持续加速下落；下落阶段再加重，让下落更干脆
	if not is_on_floor():
		velocity.y += gravity * gravity_scale * delta
		if velocity.y > 0:
			velocity.y += gravity * gravity_scale * (fall_multiplier - 1.0) * delta

	match state:
		State.NORMAL:
			_state_normal(dir)
		State.JUMP_UP:
			pass  # 起跳蓄力期间保持当前移动速度（惯性），不做任何干预
		State.JUMPING:
			_state_jumping(dir, delta)
		State.LAND:
			velocity.x = 0.0  # 落地缓冲时站住
		State.ROLL:
			_state_roll(delta)
		State.RUNFAST:
			_state_runfast(dir, delta)
		State.KICK:
			velocity.x = 0.0
			if _floor_gone():
				_enter_jumping()
		State.CROUCH:
			_state_crouch()
		State.FISHING:
			_state_fishing(delta)
		State.CHARGE:
			_state_charge()
		State.ATTACK:
			_state_attack()
		State.HURT, State.DEAD:
			# 受击硬直/死亡：击退按摩擦衰减，无操控（2026-12-14）
			velocity.x = move_toward(velocity.x, 0.0, hurt_friction * delta)

	move_and_slide()
	_crest_glue()  # 凸包贴地：越过向上凸的坡顶被抛离时贴回地面（2026-12-20）

	# 离地宽限计时：掉落判定不用 is_on_floor() 的瞬时结果，
	# 要求持续离地 fall_grace 秒才算（2026-12-20 用户定，防斜坡/接缝抖动误判）
	if is_on_floor():
		_floor_lost_time = 0.0
	else:
		_floor_lost_time += delta

	# 朝向翻转：角色原图面朝左，朝右时水平镜像
	match state:
		State.ROLL:
			sprite.scale.x = -roll_dir
		State.RUNFAST:
			sprite.scale.x = -int(sign(dir)) if dir != 0 else -face
		_:
			sprite.scale.x = -face

	# 瞄准骨骼转鼠标（仅上身持枪瞄准激活的状态；缓动在 sprite 脚本里做）
	# 拖拽投掷期间：骨骼目标=【统一锚点（X=人物中心，Y=point1高度）+投掷向量】（2026-12-06 用户定）。
	# X 必须归零到人物中心——从手部 point1 算时，手被动画甩到身后骨骼就跟着落在身后，
	# 投掷向量的水平分量和朝向打架（"朝正面却向后扔"/"又能朝后扔"）。
	# Y 用 point1 实时高度——按下左键时骨骼垂直位置与手部统一，再随鼠标拖拽偏移。
	# 只有弹道预览线和投掷物出手点完全跟随 point1。
	# 骨骼水平位置保持在投掷方向一侧、不进入人物中心 ±throw_aim_dead_zone（防 IK 穿帮）；
	# 出手后保持瞄准姿势 throw_aim_hold 秒再恢复跟随鼠标（2026-12-06 用户要求）
	if (state == State.NORMAL or state == State.KICK or state == State.CROUCH) and sprite.current_weapon_id() != "jinzhan":
		# 近战武器不需要瞄准骨骼（朝向=移动方向，不看鼠标，2026-12-07 用户定）
		if _dragging:
			sprite.set_aim_target(_drag_aim_target())
			_update_throw_preview()
		elif _throw_aim_hold_left > 0.0:
			sprite.set_aim_target(_hold_aim_target)  # 出手后保持瞄准姿势
		else:
			sprite.set_aim_target(get_global_mouse_position())
	else:
		sprite.disable_aim()

	# 枪口火光：显示期间每帧跟随 point_attack 骨骼（位置+方向+镜像），倒计时结束隐藏（2026-12-12）
	if _qh_fx != null and _qh_fx.visible:
		var qh_pos: Vector2 = sprite.bone_global_pos("point_attack", _qh_fx.global_position)
		var qh_ang: float = sprite.bone_global_rotation("point_attack") + deg_to_rad(qianghuo_rot_offset)
		# 手动组基向量：x轴=骨骼方向；人物镜像时y轴取反（镜像分量——纯旋转表达不了镜像，
		# 枪口上下侧的偏移/不对称细节才正确）。⚠️不能用 scaled()：它连平移分量一起缩放，位置会飞掉
		var qh_x := Vector2(cos(qh_ang), sin(qh_ang))
		var qh_y := Vector2(-sin(qh_ang), cos(qh_ang))
		if sprite.scale.x < 0.0:
			qh_y = -qh_y
		_qh_fx.global_transform = Transform2D(qh_x, qh_y, qh_pos)
		if _qh_left > 0.0:
			_qh_left -= delta
			if _qh_left <= 0.0:
				# 只停发射不隐藏：等粒子各自活完生命周期、自然消散后再隐藏（2026-12-13 用户要求）
				_set_qh_emitting(false)
				_qh_hide_left = 0.0
				for child in _qh_fx.get_children():
					if child is GPUParticles2D:
						_qh_hide_left = maxf(_qh_hide_left, child.lifetime)
		elif _qh_hide_left > 0.0:
			_qh_hide_left -= delta
			if _qh_hide_left <= 0.0:
				_qh_fx.visible = false


## ============ 各状态逻辑 ============

func _state_normal(dir: float) -> void:
	velocity.x = _normal_move(dir)

	# S+跳：站在单向平台上时穿透落到下一层（2026-12-24 用户定；站在大路上按=无效果，该干嘛干嘛）
	if Input.is_action_just_pressed("ui_accept") and Input.is_action_pressed("crouch") and is_on_floor():
		var plat := _standing_on_platform()
		if plat != null:
			_drop_through(plat)
			return
	if not _stair_down_held and Input.is_action_pressed("crouch") and is_on_floor():
		_enter_crouch()
	elif Input.is_action_just_pressed("ui_accept") and is_on_floor():
		_enter_jumpup()
	elif Input.is_action_just_pressed("roll") and is_on_floor():
		_enter_roll(dir)
	elif Input.is_action_just_pressed("runfast") and dir != 0 and is_on_floor():
		_enter_runfast()
	elif Input.is_action_just_pressed("kick") and is_on_floor():
		# 近战武器右键=蓄力攻击，其他武器=踢腿（2026-12-07 用户定）
		if sprite.current_weapon_id() == "jinzhan":
			_enter_charge()
		else:
			_enter_kick()
	elif _floor_gone():
		_enter_jumping()  # 走出平台边缘自然下落（宽限后）

	# 开火：只在待机/移动时融合，其他动作不融合
	# 近战武器：左键=连击（整体播放 fire1→fire2→fire3，不再融合，2026-12-08 新规则），不走开火CD
	# 连发武器（冲锋枪）：长按左键，上一发动画播完立刻补下一发（_fire_playing 防每帧重播）
	# 投掷武器：走拖拽流程（按住拖拽、松开投掷），不走这里的普通开火
	# 单发武器（其他）：单击一次打一发
	# 所有武器都受开火CD限制（每把独立，cd_xxx 参数可调）
	var want_fire := false
	if sprite.current_weapon_id() == "jinzhan":
		if Input.is_action_just_pressed("fire"):
			_melee_click()
	elif _fire_cd_left <= 0.0:
		if sprite.current_fire_auto():
			want_fire = not _using_door and Input.is_action_pressed("fire") and not _fire_playing
		elif sprite.current_is_throw():
			want_fire = false
		else:
			want_fire = Input.is_action_just_pressed("fire")
	if want_fire and state == State.NORMAL:
		_fire()


## 正常状态的移动：返回水平速度，并同步下半身+上半身动画
## 下半身按武器表读取（投掷武器= touzhi/idle、gongyong/run；近战= jinzhan/idle、jinzhan/run）
## 上半身：待机/后退=attack，向前跑=attack2（长枪组和手枪组有，2026-12-07 新增；没有的武器回落attack）
## 近战武器：待机/移动都"直接播放"，不融合上半身（2026-12-07 用户定）
func _normal_move(dir: float) -> float:
	if dir == 0:
		_set_base(sprite.current_idle_anim(), true)
		if sprite.current_weapon_id() == "jinzhan":
			if _upper_anim != "":
				_clear_upper()
		else:
			_set_upper(sprite.current_attack_anim(), true)
		return 0.0
	var forward = (dir * face) > 0  # 移动方向与鼠标朝向一致=前进，相反=后退
	_set_base(sprite.current_move_anim(forward), true)
	if sprite.current_weapon_id() == "jinzhan":
		if _upper_anim != "":
			_clear_upper()
	else:
		_set_upper(sprite.current_attack_anim_move(forward), true)
	return dir * (forward_speed if forward else backward_speed)


func _state_jumping(dir: float, delta: float) -> void:
	air_time += delta
	# 空中保持移动，用空中速度（可调跳跃距离）；动画只有 jumping，不做任何融合
	if dir != 0:
		var forward = (dir * face) > 0
		velocity.x = dir * (air_forward_speed if forward else air_backward_speed)
	else:
		velocity.x = 0.0
	# 近战专属：空中点击左键=跳跃攻击（融合 jumping_attack，播一次；判定由 attack 事件帧触发）
	if Input.is_action_just_pressed("fire") and sprite.current_anim_group() == "jinzhan" \
			and _base_anim != "jinzhan/jumping_attack":
		_set_base("jumping_attack", false)
		_play_daoguang_named("attack4")  # 刀光（2026-12-15）
	# 起跳瞬间地板检测有延迟，加 0.15 秒宽限，防止刚离地就误判落地
	if is_on_floor() and air_time > 0.15:
		_enter_land()


func _state_roll(delta: float) -> void:
	velocity.x = roll_dir * roll_speed
	# 翻滚不可打断，播完才结束。实测：高速滚过瓦片凹凸会真实离地 0.2s+（被颠飞），
	# 离地检测无法区分"颠簸"和"悬崖"（2026-12-05 自动测试 30 次验证），
	# 所以翻滚期间不做离地切换；播完时若在空中由完成信号转 jumping。
	# 翻滚期间在空中的时间也累计滞空时间——播完转 jumping 后，
	# 落地动画按总滞空时间选择（含翻滚期间的空中时间）
	if not is_on_floor():
		air_time += delta


func _state_runfast(dir: float, delta: float) -> void:
	velocity.x = dir * fast_speed if dir != 0 else 0.0

	# 跳跃 / 翻滚 / 开火 都能打断奔跑
	if Input.is_action_just_pressed("ui_accept") and is_on_floor():
		_enter_jumpup()
		return
	if Input.is_action_just_pressed("roll") and is_on_floor():
		_enter_roll(dir)
		return
	if Input.is_action_just_pressed("fire") and _fire_cd_left <= 0.0:
		_enter_normal()
		_fire()
		return
	# 换方向时 A/D 切换间隙会有几帧 dir==0，加宽限不打断奔跑；
	# 只有方向键全松开超过宽限（真的停下来了）才回正常状态
	if dir == 0:
		_runfast_no_dir += delta
		if _runfast_no_dir >= runfast_dir_grace:
			_enter_normal()
			return
	else:
		_runfast_no_dir = 0.0
	if _floor_gone():
		_enter_jumping()


## ============ 状态进入 ============

func _enter_normal() -> void:
	_melee_hitbox_off()  # 回正常状态兜底关近战判定（落地打断跳跃攻击等情况，2026-12-14）
	state = State.NORMAL
	# 近战武器待机直接播放，不融合上半身（2026-12-07 用户定）
	if sprite.current_weapon_id() == "jinzhan":
		if _upper_anim != "":
			_clear_upper()
	else:
		_set_upper(sprite.current_attack_anim(), true)
	_log("状态: NORMAL")


## 换武器后刷新上半身动画：正常/下蹲状态下立即换到新武器的攻击动画（近战则清空）
func _refresh_upper_on_switch() -> void:
	if state == State.NORMAL or state == State.CROUCH:
		if sprite.current_weapon_id() == "jinzhan":
			if _upper_anim != "":
				_clear_upper()
		else:
			_set_upper(sprite.current_attack_anim(), true)


func _enter_jumpup() -> void:
	state = State.JUMP_UP
	air_time = 0.0
	_clear_upper()
	_set_base("jumpup", false)
	_log("状态: JUMP_UP")


## 离地是否已超过宽限：true 才允许进入掉落状态（2026-12-20）
func _floor_gone() -> bool:
	return _floor_lost_time >= fall_grace


## 脚下踩着的跳跃平台（jump_platform 组的 StaticBody2D；没踩着=null）
## ⚠️ 用脚下点查询而不是 get_last_slide_collision——静止不动时没有滑动就拿不到 slide 碰撞，
## 蹲久了 S+跳 会失效（2026-12-24 用户实机反馈）
func _standing_on_platform() -> StaticBody2D:
	if not is_on_floor():
		return null
	var q := PhysicsPointQueryParameters2D.new()
	q.position = global_position + Vector2(0, 4)  # 玩家原点在脚底，探脚下4px
	q.collision_mask = 1  # 世界层（平台碰撞层）
	q.exclude = [self]
	var hits := get_world_2d().direct_space_state.intersect_point(q, 4)
	for h in hits:
		var col = h["collider"]
		if col != null and col.is_in_group("jump_platform"):
			return col as StaticBody2D
	return null


## S+跳穿透平台（2026-12-24 用户定）：临时禁用该平台碰撞，玩家自然下落穿过，
## platform_drop_recover 秒后恢复（必须够久——胶囊完全穿出台面约需0.46s，恢复早了会把玩家弹回台面）
func _drop_through(plat: StaticBody2D) -> void:
	for ch in plat.get_children():
		if ch is CollisionShape2D:
			ch.set_deferred("disabled", true)
			_log("穿透平台下落")
			await get_tree().create_timer(platform_drop_recover).timeout
			if is_instance_valid(ch):
				ch.disabled = false
			return


## 凸包贴地（2026-12-20）：越过向上凸的坡顶时，速度沿旧坡向把身体抛离新地面，
## Godot 自带 floor_snap 在"远离地面"方向不生效 → 滞空超宽限 → 误判掉落 → 落地动画锁操作
## （用户实机"只要向上凸的地形都会卡"）。处理：上一帧还在地面、本帧离地、且处于地面状态
## （非跳跃/滞空/死亡）时，从脚底向下探测 crest_probe 像素，有地面就瞬移贴回并清零垂直速度；
## 探测不到说明是真悬崖，不干预。配合更大数值的 floor_snap 也无效——吸附机制本身不适用凸包
func _crest_glue() -> void:
	if is_on_floor() or _floor_lost_time > 0.0:
		return  # 在地面上，或离地已超一帧（真跳跃/真掉落），不管
	match state:
		State.NORMAL, State.RUNFAST, State.ROLL, State.KICK, State.CROUCH, State.CHARGE, State.ATTACK, State.HURT:
			pass
		_:
			return  # 跳跃/滞空/落地/钓鱼/死亡：不贴
	if velocity.y < -400.0:
		return  # 明显在大力向上飞（投掷击退等），不贴
	var q := PhysicsRayQueryParameters2D.create(
		global_position + Vector2(0.0, -4.0),  # 起点略高于脚底：站在地上时射线起点不在地面多边形内部（从内部出发打不到）
		global_position + Vector2(0.0, crest_probe),
		1  # 只撞世界层（层1），不撞怪物
	)
	var hit := get_world_2d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return  # 脚下 crest_probe 内没地面 = 真悬崖
	global_position.y = (hit["position"] as Vector2).y
	velocity.y = 0.0


## 进入滞空：默认从真正离地那一刻计滞空时间（含宽限期，落地动画时长判断更准）；
## keep_air_time=true 时保留已累计的滞空时间（翻滚跌落用——翻滚期间在空中的时间也算）
func _enter_jumping(keep_air_time := false) -> void:
	state = State.JUMPING
	if not keep_air_time:
		air_time = _floor_lost_time  # 滞空计时从真正离地这一刻开始（含宽限期）
	_clear_upper()
	_set_base("jumping", false)  # 播一次后停在最后一帧
	_log("状态: JUMPING")


func _enter_land() -> void:
	state = State.LAND
	# 滞空时间 <land_anim_threshold 用 jumpdonwn1，否则用 jumpdonwn2
	# jumping→落地动画瞬间切换（缓动=0，不做融合），落地更干脆
	_set_base("jumpdonwn1" if air_time < land_anim_threshold else "jumpdonwn2", false, 0.0)
	Fx.play(get_parent(), "dust", global_position)  # 落地扬尘（2026-12-17；位置=脚下原点）
	_log("状态: LAND (滞空 %.2fs)" % air_time)


func _enter_roll(dir: float) -> void:
	state = State.ROLL
	air_time = 0.0  # 清零旧值：翻滚期间的空中时间从这里开始重新累计
	_invincible_left = roll_invincible_time  # 翻滚无敌帧（2026-12-14）
	# 翻滚方向=当前移动方向；站着没动就用朝向
	roll_dir = int(sign(dir)) if dir != 0 else face
	_clear_upper()
	_set_base("roll", false)
	Fx.play(get_parent(), "dust", global_position)  # 翻滚扬尘（2026-12-17）
	_log("状态: ROLL (方向 %d, 无敌 %.2fs)" % [roll_dir, roll_invincible_time])


## 无敌状态查询（怪物攻击/伤害判定接进来时调用，2026-12-14）
func is_invincible() -> bool:
	return _invincible_left > 0.0


## 受击入口（怪物攻击调用，2026-12-14）：翻滚无敌/受击后无敌期间免疫
## source_x=攻击者世界x（击退方向=远离攻击者；不传则朝背后飞）
func take_damage(damage: int, source_x: Variant = null) -> void:
	if state == State.DEAD or is_invincible():
		return
	hp -= damage
	_invincible_left = hurt_invincible_time  # 受击后短暂无敌（闪烁提示）
	var push := -float(face)
	if source_x != null:
		push = signf(global_position.x - float(source_x))
		if push == 0.0:
			push = -float(face)
	_log("受击! damage=%d hp=%d/%d" % [damage, hp, max_hp])
	_update_hp_ui()
	if hp <= 0:
		_enter_dead()
		return
	_cancel_drag()
	velocity.x = push * hurt_knockback
	_enter_hurt()


func is_dead() -> bool:
	return state == State.DEAD


func _enter_hurt() -> void:
	state = State.HURT
	_melee_hitbox_off()
	# 受击=基础动作（当前操作状态）不断 + 武器组 hit 叠 1 号轨道融合（2026-12-14 用户定）：
	# 长枪=changqiang/hit、短枪=duanqiang/hit、近战=jinzhan/hit、投掷=touzhi/hit
	var hit: String = sprite.current_anim_group() + "/hit"
	if not sprite.has_animation(hit):
		hit = "gongyong/hit"  # 没有对应 hit 动画的武器（如鱼竿）兜底
	_hurt_anim = hit
	# 强制重播（同 _base_anim 的坑：同名跳过会等不到完成事件、永久卡受击）
	_upper_anim = ""
	_set_upper(hit, false)
	_log("状态: HURT (%s)" % hit)


func _enter_dead() -> void:
	state = State.DEAD
	velocity = Vector2.ZERO
	_melee_hitbox_off()
	_cancel_drag()
	_clear_upper()
	_base_anim = ""  # 同 _enter_hurt：强制重播，防止同名校验跳过
	_set_base("gongyong/die", false)
	_log("状态: DEAD")


## ============ 血量占位显示（左上角文字，正式UI以后换）============
func _create_hp_ui() -> void:
	if not debug_hp_ui:
		return
	var layer := CanvasLayer.new()
	layer.layer = 10
	_hp_label = Label.new()
	_hp_label.position = Vector2(20, 14)
	_hp_label.add_theme_font_size_override("font_size", 28)
	layer.add_child(_hp_label)
	_ammo_label = Label.new()
	_ammo_label.position = Vector2(20, 50)
	_ammo_label.add_theme_font_size_override("font_size", 28)
	layer.add_child(_ammo_label)
	add_child(layer)
	_update_hp_ui()
	_update_ammo_ui()


func _update_hp_ui() -> void:
	if _hp_label != null:
		_hp_label.text = "HP: %d / %d" % [hp, max_hp]


## 弹药占位显示（2026-12-22；不用弹药的武器显示 --；换弹中提示）
func _update_ammo_ui() -> void:
	if _ammo_label == null or sprite == null:
		return
	if sprite.current_mag_size() > 0:
		_ammo_label.text = "子弹: %d/%d%s" % [_ammo_left(), sprite.current_mag_size(), " 换弹中…" if _reloading else ""]
	else:
		_ammo_label.text = "子弹: --"


func _enter_runfast() -> void:
	state = State.RUNFAST
	_runfast_no_dir = 0.0  # 换方向宽限从 0 重新计
	_clear_upper()
	_set_base("runfast", true)
	_log("状态: RUNFAST")


func _enter_kick() -> void:
	state = State.KICK
	# 踢腿=下半身 kick + 上身 attack 融合（attack 持续循环，不动）
	_set_base("gongyong/kick", false)
	# 前进中踢腿：上半身统一回站立持枪 attack（不保留跑动持枪 attack2；
	# 站立/后退踢时上半身本就是 attack，等效不变。2026-12-09 用户定，其他不变）
	_set_upper(sprite.current_attack_anim(), true)
	_melee_hitbox_off()  # 判定由 kick 动画事件帧 start/end 开关（2026-12-14 用户定）；这里兜底关上一次的
	_log("状态: KICK")


## 下蹲碰撞体切换（2026-12-16）：on=true 压扁胶囊到 crouch_col_height，false 恢复站立
## 用 set_deferred：受击/死亡在怪物攻击或子弹的物理信号里触发状态切换，直接改碰撞会报 flushing queries 错
## 胶囊高度填的是世界像素，除以节点缩放 y（1.9）换成本地单位；胶囊最小高度=2×半径，压不到会更小
func _set_crouch_collision(on: bool) -> void:
	_crouch_col_on = on
	var cap: CapsuleShape2D = _col.shape
	if on:
		var sy: float = maxf(absf(_col.scale.y), 0.001)
		cap.set_deferred("height", maxf(crouch_col_height / sy, cap.radius * 2.0))
		_col.set_deferred("position", Vector2(_col.position.x, crouch_col_y))
	else:
		cap.set_deferred("height", _stand_cap_height)
		_col.set_deferred("position", Vector2(_col.position.x, _stand_col_y))


## 进入下蹲：下半身 gongyong/down 循环 + 上身武器 attack 融合
## 近战武器=直接播放 jinzhan/down（不融合，2026-12-08 用户定）
## 下蹲时不能移动/跳跃/翻滚/奔跑，但可以开枪（用户定 2026-12-06）
func _enter_crouch() -> void:
	state = State.CROUCH
	_crouch_attacking = false  # 每次进下蹲重置（防上次攻击被打断后锁死）
	if sprite.current_weapon_id() == "jinzhan":
		_set_base("jinzhan/down", true)
	else:
		_set_base("gongyong/down", true)
		_set_upper(sprite.current_attack_anim(), true)
	_log("状态: CROUCH")


## 下蹲状态：站住不动；松开S起身；走出平台边缘转下落；开火逻辑和正常状态一样
## 近战例外：左键=直接播放 jinzhan/down_attack 一次，播完回下蹲姿势（2026-12-08 用户定）
func _state_crouch() -> void:
	velocity.x = 0.0  # 下蹲不能移动

	if not Input.is_action_pressed("crouch"):
		_enter_normal()  # 松开S起身
		return
	# 蹲着按跳=穿透平台落到下一层（2026-12-24 用户定）
	if Input.is_action_just_pressed("ui_accept") and is_on_floor():
		var plat := _standing_on_platform()
		if plat != null:
			_drop_through(plat)
			return
	if _floor_gone():
		_enter_jumping()  # 下蹲时平台塌了等情况
		return

	# 近战下蹲攻击：直接播放 down_attack（不走连击/不走开火CD；播完前点击无效，2026-12-09 用户定）
	if sprite.current_weapon_id() == "jinzhan":
		if Input.is_action_just_pressed("fire") and not _crouch_attacking:
			_crouch_melee_attack()
		return

	# 开火：和正常状态完全同一套规则（连发/单发/CD/投掷拖拽）
	var want_fire := false
	if _fire_cd_left <= 0.0:
		if sprite.current_fire_auto():
			want_fire = not _using_door and Input.is_action_pressed("fire") and not _fire_playing
		elif sprite.current_is_throw():
			want_fire = false
		else:
			want_fire = Input.is_action_just_pressed("fire")
	if want_fire:
		_fire()


## 近战下蹲攻击：整体播放 jinzhan/down_attack（0号轨道，播完由完成事件回 jinzhan/down）
func _crouch_melee_attack() -> void:
	if not sprite.has_animation("jinzhan/down_attack"):
		_log("近战下蹲攻击动画不存在: jinzhan/down_attack（需要在 Spine 里导出）")
		return
	_base_anim = "jinzhan/down_attack"
	_crouch_attacking = true
	sprite.play_track("jinzhan/down_attack", false, 0, 0.0)
	_play_daoguang_named("attack6")  # 刀光（2026-12-15；判定由 attack 事件帧触发）
	_log("近战: 下蹲攻击")


func _fire() -> void:
	if _reloading:
		return  # 换弹夹中不能开火（2026-12-22）
	# 开火叠加在 2 号轨道，缓动为 0（瞬间切入），不影响 base/upper
	# 动画名按武器映射（机枪=fire1，狙击=fire2，来福=fire3，手枪=duanqiang/fire，见 WEAPONS 表）
	var anim: String = sprite.current_fire_anim()
	if anim == "":
		return  # 该武器没有开火动画（近战/鱼竿等）
	# 弹药检查：弹匣打空→自动换弹夹（2026-12-22 用户定）
	var wid: String = sprite.current_weapon_id()
	if sprite.current_mag_size() > 0 and _ammo_left() <= 0:
		_enter_reload()
		return
	if not sprite.has_animation(anim):
		_log("开火动画不存在: %s（需要在 Spine 里导出）" % anim)
		return
	sprite.play_track(anim, false, 2, 0.0)
	_track2_anim = anim  # 记录2号轨道当前动画
	_fire_playing = true  # 标记开火动画播放中；播完回调里清零（连发武器靠它补下一发）
	_fire_cd_left = _weapon_cd()  # 开火成功才重置CD；CD期间无法再次开火
	# 冲锋枪专用枪口火光（2026-12-12）：节奏跟开火CD走（每发一次），不用单独CD
	if wid == "jiqiang":
		_play_qianghuo()
	_spawn_bullet()  # 弹壳由开火动画的 paodanke 事件帧触发（2026-12-23，见 _on_spine_event）
	if sprite.current_mag_size() > 0:
		_ammo[wid] -= 1
		_update_ammo_ui()
	_log("开火! (%s)" % anim)


## 当前武器剩余弹药（首次访问自动按弹匣容量补满）
func _ammo_left() -> int:
	var wid: String = sprite.current_weapon_id()
	if not _ammo.has(wid):
		_ammo[wid] = sprite.current_mag_size()
	return _ammo[wid]


## 换弹夹（2026-12-22 用户定）：动画放2号轨道（上半身叠加层），
## 移动/跳跃/受击都不会打断它，挨打照扣血；播完回调里补满弹药
func _enter_reload() -> void:
	var anim: String = sprite.current_reload_anim()
	var wid: String = sprite.current_weapon_id()
	if anim == "" or not sprite.has_animation(anim):
		_ammo[wid] = sprite.current_mag_size()  # 没动画直接补满，不卡玩家
		_update_ammo_ui()
		_log("换弹夹动画不存在: %s（需要在 Spine 里导出），直接补满弹药" % anim)
		return
	_reloading = true
	_fire_playing = false
	_track2_anim = anim
	sprite.play_track(anim, false, 2, 0.0)
	_update_ammo_ui()  # 显示"换弹中…"
	_log("换弹夹! (%s)" % anim)


## 枪械子弹生成（2026-12-14 战斗闭环）：出生=point_attack 骨骼位置；
## 方向=point_attack 骨骼方向（2026-12-14 用户定：骨骼朝向已在 Spine 里对准枪管，
## 和枪口火光同一读法 bone_global_rotation；有偏差就调 bullet_rot_offset）。
## 近战/投掷/鱼竿不生成子弹
func _spawn_bullet() -> void:
	var wid: String = sprite.current_weapon_id()
	if wid not in ["shouqiang", "jiqiang", "juji", "laifu"]:
		return
	var pos: Vector2 = sprite.bone_global_pos("point_attack", global_position + Vector2(50 * face, -90))
	var ang: float = sprite.bone_global_rotation("point_attack") + deg_to_rad(bullet_rot_offset)
	var b = BULLET_SCENE.instantiate()
	get_parent().add_child(b)
	b.setup(pos, ang, bullet_speed, wid, _weapon_damage(wid), global_position.x, self)


## 抛弹壳（2026-12-23 用户定：改事件帧驱动）：由开火动画里的 paodanke 事件帧触发
## （_on_spine_event 里接收），从 danke 骨骼位置抛出；时机由动画事件帧决定，代码不再写死帧数。
## 真实物理（RigidBody2D 受重力、撞世界层弹跳），shell_lifetime 秒后消失。
## ⚠️ 开火动画里必须有 paodanke 事件帧，否则该武器永不抛壳
func _eject_shell() -> void:
	var wid: String = sprite.current_weapon_id()
	if not SHELL_TEX.has(wid):
		return  # 该武器不抛壳（近战/投掷/鱼竿）
	var tex := load(SHELL_TEX[wid]) as Texture2D
	var pos: Vector2 = sprite.bone_global_pos("danke", global_position + Vector2(-20 * face, -90))
	var s = SHELL_SCENE.instantiate()
	get_parent().add_child(s)
	s.global_position = pos
	s.setup(tex, float(face), shell_lifetime, shell_speed_x, shell_speed_y)


## 当前武器的单发伤害（读 dmg_xxx 参数）
func _weapon_damage(wid: String) -> int:
	match wid:
		"shouqiang": return dmg_shouqiang
		"jiqiang": return dmg_jiqiang
		"juji": return dmg_juji
		"laifu": return dmg_laifu
		"jinzhan": return dmg_jinzhan
		"touzhi": return dmg_touzhi
	return 10


## ============ 近战命中判定（2026-12-14）============

## 创建近战判定框：身前 60 像素、70×110 的矩形（跟随朝向镜像），默认关闭
func _create_melee_hitbox() -> void:
	_melee_box = Area2D.new()
	_melee_box.name = "MeleeHitbox"
	var shape := CollisionShape2D.new()
	_melee_box_shape = RectangleShape2D.new()
	_melee_box_shape.size = Vector2(70, 110)
	shape.shape = _melee_box_shape
	shape.position = Vector2(0, -90)  # 对准躯干高度
	_melee_box.add_child(shape)
	_melee_box.monitoring = false
	_melee_box.collision_layer = 0
	_melee_box.collision_mask = 2  # 只检测怪物层（第2层），不碰世界（2026-12-14）
	_melee_box.body_entered.connect(_on_melee_box_hit)
	add_child(_melee_box)


## 每帧让判定框跟在身前（朝向镜像）；在近战事件帧 start→end 期间才开启
func _update_melee_hitbox() -> void:
	if _melee_box == null:
		return
	_melee_box.position.x = _melee_box_offset * face


func _melee_hitbox_on(weapon: String = "jinzhan", damage: int = -1, air: bool = false, tag: String = "") -> void:
	_melee_hit_ids.clear()
	_melee_box_weapon = weapon
	_melee_box_tag = tag
	_melee_box_damage = damage if damage >= 0 else dmg_jinzhan
	# 判定框尺寸按攻击类型切换（2026-12-14/15）：踢腿=kick_box，跳跃攻击=air_box（上+前+下），近战=melee_box
	if _melee_box_shape != null:
		if weapon == "kick":
			_melee_box_shape.size.x = kick_box_width
			_melee_box_shape.size.y = 110.0
			_melee_box_offset = kick_box_offset
		elif air:
			_melee_box_shape.size = Vector2(air_box_width, air_box_height)
			_melee_box_offset = air_box_forward
		else:
			_melee_box_shape.size.x = melee_box_width
			_melee_box_shape.size.y = 110.0
			_melee_box_offset = melee_box_offset
	if _melee_box != null:
		_melee_box.set_deferred("monitoring", true)  # 物理回调里不能直接改，延迟到物理帧结束


func _melee_hitbox_off() -> void:
	if _melee_box != null:
		_melee_box.set_deferred("monitoring", false)


func _on_melee_box_hit(body: Node) -> void:
	if not body.is_in_group("monster"):
		return
	var id: int = body.get_instance_id()
	if id in _melee_hit_ids:
		return  # 本段挥击已经命中过这只
	_melee_hit_ids.append(id)
	body.take_hit(_melee_box_weapon, _melee_box_damage, global_position.x, _melee_box_tag)
	# 命中火花（2026-12-17）：位置=怪物躯干（怪物原点在脚底，上移 50 到胸口），方向=人物朝向
	Fx.play(get_parent(), "hit_spark", body.global_position + Vector2(0, -50), Vector2(float(face), 0.0))


## 枪口火光：显示+重播粒子+重置倒计时；位置方向在 _physics_process 里每帧跟 point_attack 骨骼
func _play_qianghuo() -> void:
	if _qh_fx == null:
		return
	_qh_fx.visible = true
	_qh_left = qianghuo_lifetime
	for child in _qh_fx.get_children():
		if child is GPUParticles2D:
			child.restart()


## 枪口火光：统一开关特效场景里所有粒子节点（特效可能不止一个粒子，如 GPUParticles2D2 烟雾，2026-12-13）
func _set_qh_emitting(on: bool) -> void:
	if _qh_fx == null:
		return
	for child in _qh_fx.get_children():
		if child is GPUParticles2D:
			child.emitting = on


## 当前武器的开火CD（秒）：读 cd_xxx 参数，每把独立可调
func _weapon_cd() -> float:
	match sprite.current_weapon_id():
		"jinzhan":
			return cd_jinzhan
		"jiqiang":
			return cd_jiqiang
		"juji":
			return cd_juji
		"laifu":
			return cd_laifu
		"shouqiang":
			return cd_shouqiang
		"touzhi":
			return cd_touzhi
		"yugan":
			return cd_yugan
	return 0.3  # 兜底默认值（新武器忘了配时用）


## ============ 近战：连击（2026-12-08 新规则）+ 蓄力 ============
## 左键点击=整体播放 jinzhan/fire1（0号轨道，不再融合）；窗口（combo_window=0.5s）内
## 再点=立即切 fire2，再点=fire3；fire3 之后的点击忽略，直到动画播放结束回正常。
## 每段动画的事件帧 start→end 之间匀速前冲（无缓动），距离=melee_lunge_1/2/3（可调）。

## 近战左键点击（正常状态=起第一击；攻击中=窗口内升段 / 窗口外重新 fire1）
func _melee_click() -> void:
	if state == State.ATTACK:
		if _combo_stage >= 3 and _combo_window > 0.0:
			return  # 第三击必须播完，期间点击忽略（用户定：直到动画播放结束）
		if _combo_window > 0.0:
			if _combo_since_swing < COMBO_MIN_INTERVAL:
				return  # 连击最小间隔：点击后0.25秒内无法再连击（2026-12-08 用户定）
			_start_melee_swing(_combo_stage + 1)
		else:
			_start_melee_swing(1)  # 窗口已过=重新从第一击开始
	else:
		_start_melee_swing(1)


## 播放一段连击：整体动画（0号轨道，缓动0=无融合过渡），重置前冲状态
func _start_melee_swing(stage: int) -> void:
	var anim := "jinzhan/fire%d" % stage
	if not sprite.has_animation(anim):
		_log("近战动画不存在: %s（需要在 Spine 里导出）" % anim)
		return
	state = State.ATTACK
	_combo_stage = stage
	_combo_window = combo_window
	_combo_since_swing = 0.0
	_lunge_active = false
	_lunge_speed = 0.0
	_melee_hitbox_off()  # 上次挥击的判定兜底关闭（事件帧 start 会重新开）
	if _upper_anim != "":
		_clear_upper()
	_base_anim = anim
	sprite.play_track(anim, false, 0, 0.0)  # 不用 _set_base——同一动画也要能强制重播（窗口外重新 fire1）
	_play_daoguang(stage)
	_log("近战: fire%d" % stage)


## 刀光（daoguang01）：近战攻击时播放对应刀光动画，动作间零缓动（2026-12-11 用户方案）
## 映射（2026-12-15 扩充）：fire1/2/3→attack1/2/3、jumping_attack→attack4、attack2(蓄力释放)→attack5、down_attack→attack6
## 节点是 Player 子节点→自动跟随人物；朝向镜像跟主精灵一致
func _play_daoguang(stage: int) -> void:
	_play_daoguang_named("attack%d" % stage)


func _play_daoguang_named(danim: String) -> void:
	if daoguang == null:
		return
	var found := false
	for a in daoguang.get_skeleton().get_data().get_animations():
		if a.get_name() == danim:
			found = true
			break
	if not found:
		_log("刀光动画不存在: %s" % danim)
		return
	daoguang.scale.x = sprite.scale.x  # 朝向镜像跟人物一致
	daoguang.visible = true  # 播放时才显示（平时隐藏，等效"不用时销毁"）
	var entry = daoguang.get_animation_state().set_animation(danim, false, 0)
	if entry:
		entry.set_mix_duration(0.0)  # 动作之间不要缓动


## 刀光动画播完→清成空动画（不残留在最后一帧）
## ⚠️ 只认 attack 开头动画的完成事件——<empty> 占位动画每帧都发完成事件，不理会（防死循环刷屏）
func _on_daoguang_completed(_sp, _anim_state, entry) -> void:
	if daoguang == null:
		return
	var anim := ""
	if entry != null and entry.has_method("get_animation"):
		var a = entry.get_animation()
		if a != null:
			anim = a.get_name()
	if anim.begins_with("attack"):
		daoguang.get_animation_state().set_empty_animation(0, 0.0)
		daoguang.visible = false  # 播完隐藏（防止 setup pose 有可见贴图时残留在人物身上）


## 攻击状态：移动键无效；前冲期间恒速位移（无缓动），其余时间站住；走出平台边缘转下落
func _state_attack() -> void:
	velocity.x = face * _lunge_speed if _lunge_active else 0.0
	if Input.is_action_just_pressed("fire"):
		_melee_click()
	if state == State.ATTACK and not is_on_floor():
		_lunge_active = false
		_combo_stage = 0
		_combo_window = 0.0
		_enter_jumping()


## Spine 动画事件帧：start/end=近战前冲位移；attack=攻击帧（开命中判定，2026-12-15 用户定）
func _on_spine_event(_sp, _as, entry, event) -> void:
	if event == null:
		return
	if not event.has_method("get_data") or event.get_data() == null:
		return
	var ev_name: String = event.get_data().get_event_name()
	# 抛弹壳（2026-12-23 用户定：事件帧 paodanke 驱动）：开火动画在2号轨道，
	# 必须在轨道过滤之前处理；时机由 Spine 动画里的 paodanke 事件帧决定（机枪/狙击/手枪第1帧、来福第18帧）
	if ev_name == "paodanke":
		_eject_shell()
		return
	if entry.get_track_index() != 0:
		return
	# 攻击帧：近战命中窗口开启，melee_hit_duration 秒后自动关
	# 适用：fire1/2/3 连击、jumping_attack 跳跃攻击、attack2 蓄力释放、down_attack 下蹲攻击
	# （踢腿没有 attack 事件，仍走下面 KICK 分支的 start→end）
	# 跳跃攻击用大判定框（上方+前方+下方，2026-12-15 用户定）
	if ev_name == "attack":
		# 招式标记：三连击最后一击=fire3、蓄力释放=charge（怪物侧震屏用，2026-12-20）
		var atk_tag := ""
		if _base_anim == "jinzhan/fire3":
			atk_tag = "fire3"
		elif _base_anim == "jinzhan/attack2":
			atk_tag = "charge"
		_melee_hitbox_on("jinzhan", -1, _base_anim == "jinzhan/jumping_attack", atk_tag)
		_melee_hit_left = melee_hit_duration
		_log("攻击帧: 判定开 %.2fs%s" % [melee_hit_duration, "（空中大判定框）" if _base_anim == "jinzhan/jumping_attack" else ""])
		return
	# 踢腿：命中窗口和 kick 动画事件帧同步——start=怪物受击帧才开判定，end 关（2026-12-14 用户定）
	if state == State.KICK:
		if ev_name == "start":
			_melee_hitbox_on("kick", dmg_kick)
			_log("踢腿判定开")
		elif ev_name == "end":
			_melee_hitbox_off()
			_log("踢腿判定关")
		return
	if state != State.ATTACK:
		return
	var anim := "jinzhan/fire%d" % _combo_stage
	if ev_name == "start":
		_lunge_active = true
		_lunge_start_time = entry.get_track_time()
		_lunge_speed = _lunge_distance(_combo_stage) / _lunge_duration(anim)
		_log("前冲开始: %s 速度=%.1f 时长=%.3f 轨道时间=%.3f" % [anim, _lunge_speed, _lunge_duration(anim), _lunge_start_time])
	elif ev_name == "end" and _lunge_active:
		_lunge_active = false
		_lunge_dur_cache[anim] = entry.get_track_time() - _lunge_start_time  # 记下实测时长，下次前冲速度就准了
		_log("前冲结束: %s 实测时长=%.3f 轨道时间=%.3f" % [anim, _lunge_dur_cache[anim], entry.get_track_time()])


## 该段连击的前冲距离（像素）
func _lunge_distance(stage: int) -> float:
	match stage:
		1:
			return melee_lunge_1
		2:
			return melee_lunge_2
		3:
			return melee_lunge_3
	return 0.0


## 前冲时长：优先用上次播放的实测值（start→end 真实间隔）；第一次播放没实测过用估值，
## 播过一次就自动校准（改动画后同理，从第二次播放起恢复精确）
func _lunge_duration(anim: String) -> float:
	if _lunge_dur_cache.has(anim):
		return maxf(0.03, _lunge_dur_cache[anim])
	return 0.15


## 进入蓄力（近战右键长按）：原地不动，jinzhan/attack 播一次，播完接 jinzhan/attack1 循环
## （2026-12-09 用户改：不再融合 attack+attack1，attack1 由完成事件接续）
func _enter_charge() -> void:
	state = State.CHARGE
	_set_base("jinzhan/attack", false)
	_log("状态: CHARGE (蓄力)")


## 蓄力中：站住不动；松开右键=释放蓄力攻击（jinzhan/attack2 播一次，播完回正常）
func _state_charge() -> void:
	velocity.x = 0.0
	if _floor_gone():
		_enter_jumping()  # 蓄力时脚下塌了
		return
	if not Input.is_action_pressed("kick"):
		if _base_anim == "jinzhan/attack":
			# 起手（第一阶段）没播完就松开=取消蓄力，直接回上一个状态，不放 attack2（2026-12-09 用户改）
			_log("蓄力取消: 起手阶段松开")
			_enter_normal()
			return
		if _base_anim == "jinzhan/attack2":
			return  # 已切到 attack2，等完成事件回正常（防每帧重复触发刷屏）
		if not sprite.has_animation("jinzhan/attack2"):
			# attack2 还没在 Spine 里导出：提示并直接回正常，避免卡死在蓄力状态
			_log("警告: jinzhan/attack2 动画不存在，蓄力直接结束（请在 Spine 导出该动画）")
			_enter_normal()
			return
		_set_base("jinzhan/attack2", false, 0.0)  # 瞬间切换，不和起手动画平滑过渡
		_play_daoguang_named("attack5")  # 刀光（2026-12-15；判定由 attack 事件帧触发）
		_log("蓄力释放: attack2")


## ============ 钓鱼（F键，鱼竿专用） ============

## F键入口：三种情况——没在钓鱼=开始钓鱼；鱼护待机=重新抛竿；钓鱼中=收竿
func _on_fish_key() -> void:
	if state == State.FISHING:
		if _fish_phase == FishPhase.IDLE:
			_fish_cast()
		else:
			_exit_fishing()
	elif state == State.NORMAL and is_on_floor():
		_enter_fishing()


## 开始钓鱼：记住当前武器，切鱼竿，抛竿；显示钓鱼辅助UI
func _enter_fishing() -> void:
	_prev_weapon = sprite.current_weapon
	sprite.switch_weapon_to(6)  # 鱼竿
	_cancel_drag()
	state = State.FISHING
	if _fish_ui == null:
		var layer := CanvasLayer.new()
		layer.layer = 10
		add_child(layer)
		_fish_ui = FISHING_UI_SCRIPT.new()
		layer.add_child(_fish_ui)
	_fish_ui.visible = true
	_fish_ui.threshold = fish_escape_threshold
	_fish_cast()
	_log("状态: FISHING (开始钓鱼)")


## 抛竿：fishing_begin 播一次，完成后（动画回调里）接 fishing_loop 循环等鱼
func _fish_cast() -> void:
	_fish_phase = FishPhase.CAST
	_fish_bitten = false
	_clear_upper()
	_set_base("diaoyu/fishing_begin", false)
	_log("钓鱼: 抛竿")


## 收竿退出：切回钓鱼前的武器，回正常状态；隐藏钓鱼UI
func _exit_fishing() -> void:
	sprite.switch_weapon_to(_prev_weapon)
	_fish_phase = FishPhase.IDLE
	if _fish_ui != null:
		_fish_ui.visible = false
	_enter_normal()
	_log("钓鱼: 收竿")


## 钓鱼状态主逻辑：站住不动，按子阶段走
func _state_fishing(delta: float) -> void:
	velocity.x = 0.0  # 钓鱼时不能移动

	# 跳跃/翻滚=收竿退出
	if Input.is_action_just_pressed("ui_accept") or Input.is_action_just_pressed("roll"):
		_exit_fishing()
		return
	if _floor_gone():
		_exit_fishing()  # 脚下塌了直接收竿（宽限后）
		return

	match _fish_phase:
		FishPhase.WAIT:
			_fish_ui.bitten = _fish_bitten  # 上钩闪烁提示
			_fish_ui.pulling = false
			# 等鱼上钩（随机时间；上钩提示小特效以后做）
			if not _fish_bitten:
				_fish_bite_timer -= delta
				if _fish_bite_timer <= 0.0:
					_fish_bitten = true
					_log("钓鱼: 鱼上钩了! 长按左键拉杆")
			# 鱼上钩后：长按左键开始拉扯
			elif Input.is_action_pressed("fire"):
				_fish_phase = FishPhase.PULL_BEGIN
				_fish_stamina = 1.0
				_fish_imbalance = 0.0
				_fish_force = 0.0
				_fish_force_target = 0.0
				_fish_force_timer = 0.0
				_set_base("diaoyu/fishing_deadlock_begin", false)
				_log("钓鱼: 拉杆!")
		FishPhase.PULL:
			_fish_ui.bitten = false
			_fish_ui.pulling = true
			_update_fish_struggle(delta)


## 拉扯阶段：鱼的随机力 vs 玩家的鼠标反向力
func _update_fish_struggle(delta: float) -> void:
	# 鱼的力：定时随机换方向和大小，平滑逼近目标（两个力都平滑变动）
	_fish_force_timer -= delta
	if _fish_force_timer <= 0.0:
		_fish_force_timer = fish_force_interval * randf_range(0.5, 1.5)
		_fish_force_target = randf_range(-1.0, 1.0) * fish_force_max
	_fish_force = lerpf(_fish_force, _fish_force_target, minf(1.0, fish_force_smooth * delta))

	# 玩家的力：按住左键，鼠标所在侧=拉力方向，鼠标距离=力大小（松开左键=不发力）
	var player_force := 0.0
	var mouse_dx: float = get_global_mouse_position().x - global_position.x
	if Input.is_action_pressed("fire"):
		player_force = clampf(mouse_dx / player_force_range, -1.0, 1.0)

	# 拉扯动画：鼠标在人物前方=loop1，后方=loop2（2026-12-06 用户定：按朝向的前后算，不按屏幕左右；
	# 中线附近保持当前，防来回切）
	if absf(mouse_dx) > 20.0:
		var want := "diaoyu/fishing_deadlock_loop1" if mouse_dx * face > 0 else "diaoyu/fishing_deadlock_loop2"
		if _base_anim != want:
			_set_base(want, true)

	# 合力：玩家要拉鱼的反方向才能抵消。失衡超阈值开始累计逃跑；保持平衡则消耗鱼体力
	var balance: float = _fish_force + player_force
	_fish_ui.balance = balance  # 力度条圆球位置
	_fish_ui.stamina = _fish_stamina  # 鱼体力数字
	if absf(balance) > fish_escape_threshold:
		_fish_imbalance += delta
		if _fish_imbalance >= fish_escape_time:
			_fish_escape()
	else:
		_fish_imbalance = maxf(0.0, _fish_imbalance - delta * 2.0)  # 恢复比累计快一点
		_fish_stamina -= fish_stamina_drain * delta
		if _fish_stamina <= 0.0:
			_fish_caught()


## 鱼钓上来了：播 deadlock_end（拉鱼），完成后（回调里）接 fish_idle 等待再抛
func _fish_caught() -> void:
	_fish_phase = FishPhase.CATCH
	_fish_bitten = false
	_set_base("diaoyu/fishing_deadlock_end", false)
	_log("钓鱼: 钓上来了!")


## 鱼逃跑：回 fish_idle，需要重新抛竿（逃跑表现/提示以后做）
func _fish_escape() -> void:
	_fish_phase = FishPhase.IDLE
	_fish_bitten = false
	_set_base("diaoyu/fish_idle", true)
	_log("钓鱼: 鱼跑了…按F重新抛竿")


## ============ 投掷拖拽（愤怒的小鸟式） ============

## 投掷的统一锚点：X=人物中心、Y=手部 point1 实时高度（2026-12-06 终版）。
## X 必须归零到人物中心——用 point1 时手一旦被动画甩到身后，
## 投掷向量的水平分量就带着身后偏移，和朝向相反（"又能朝后扔"）；
## Y 用 point1 高度——按下左键时与手部垂直统一
func _aim_origin() -> Vector2:
	return Vector2(global_position.x, _throw_origin().y)


## 拖拽向量 = 当前鼠标 - 统一锚点，长度钳在半径内。
## ⚠️ 投掷方向=拖拽方向（往哪拖往哪扔，2026-12-06 用户定，不再是愤怒的小鸟反向弹射）：
## 朝向=鼠标方向、瞄准骨骼=鼠标位置、弹道=拖拽方向，三者完全统一
func _drag_vector() -> Vector2:
	var d: Vector2 = get_global_mouse_position() - _aim_origin()
	if d.length() > throw_drag_radius:
		d = d.normalized() * throw_drag_radius
	return d


## 拖拽中的瞄准目标：直接跟随鼠标（2026-12-06 用户要求试试不反向——原来指向拖拽反方向=投掷方向）
## 水平位置不进入人物中心 ±throw_aim_dead_zone（按鼠标所在侧钳制，防 IK 穿帮；不再强制钳到投掷方向侧）
func _drag_aim_target() -> Vector2:
	var target: Vector2 = get_global_mouse_position()
	var dx: float = target.x - global_position.x
	if absf(dx) < throw_aim_dead_zone:
		var side := signf(dx) if dx != 0.0 else float(face)
		target.x = global_position.x + side * throw_aim_dead_zone
	return target


## 当前拖拽对应的投掷初速度：方向=拖拽反方向，力度=拖拽距离/半径（拖得越远飞得越远）
func _throw_velocity() -> Vector2:
	var v := _drag_vector()
	var dir: Vector2 = v.normalized() if v.length() >= 1.0 else Vector2(face, 0)
	var power: float = clampf(v.length() / throw_drag_radius, throw_min_power, 1.0)
	return dir * throw_max_speed * power


## 松开左键：结束拖拽，播放投掷动画（和其他武器共用 _fire 轨道机制），并生成抛物线弹道
func _throw_release() -> void:
	_dragging = false
	_clear_throw_preview()
	var vel := _throw_velocity()
	_fire()  # 投掷动画（2 号轨道、缓动0，和其他武器一样）
	_spawn_projectile(vel)
	# 锁定出手瞬间的朝向，保持 throw_face_hold 秒再恢复跟随鼠标（防止看着像向后扔）
	_throw_face = face
	_throw_face_hold_left = throw_face_hold
	# 记录出手瞬间的瞄准目标（含钳制），保持 throw_aim_hold 秒再恢复跟随鼠标
	_hold_aim_target = _drag_aim_target()
	_throw_aim_hold_left = throw_aim_hold
	_log("投掷! 初速度 %.0f" % vel.length())


## 取消拖拽（换武器/跳跃/翻滚等打断），不投掷
func _cancel_drag() -> void:
	_dragging = false
	_clear_throw_preview()


func _clear_throw_preview() -> void:
	if _throw_line != null:
		_throw_line.queue_free()
		_throw_line = null


## 拖拽中的弹道预览（愤怒的小鸟同款抛物线虚线）
func _update_throw_preview() -> void:
	if _throw_line == null:
		_throw_line = Line2D.new()
		_throw_line.width = 3.0
		_throw_line.default_color = Color(1.0, 1.0, 1.0, 0.7)
		get_parent().add_child(_throw_line)
		_throw_line.global_position = Vector2.ZERO
	var vel := _throw_velocity()
	var pos: Vector2 = _throw_origin()  # 出手点=手部 point1 骨骼实时位置
	var dt := 1.0 / 30.0
	var pts := PackedVector2Array()
	for i in 24:
		pts.append(pos)
		vel.y += gravity * dt  # 和投掷物用同一个重力，预览=真实弹道
		pos += vel * dt
	_throw_line.points = pts


## 投掷出手点：手部 point1 骨骼的实时全局位置（找不到骨骼时回退到胶囊中心）
func _throw_origin() -> Vector2:
	return sprite.bone_global_pos("point1", global_position + Vector2(0, -70))


func _spawn_projectile(vel: Vector2) -> void:
	var p = PROJECTILE_SCENE.instantiate()
	get_parent().add_child(p)
	p.setup(_throw_origin(), vel, self, "touzhi", dmg_touzhi)  # 命中怪物→take_hit（2026-12-14）


## ============ 轨道工具 ============

## 0 号轨道（下半身/全身），动画名自动补当前武器组前缀。
## mix >= 0 时覆盖融合缓动时长（0=瞬间切换，不融合）
func _set_base(anim: String, loop: bool, mix: float = -1.0) -> void:
	if not anim.contains("/"):
		anim = sprite.current_anim_group() + "/" + anim
	if _base_anim == anim:
		return
	_base_anim = anim
	_base_loop = loop
	if sprite.has_animation(anim):
		sprite.play_track(anim, loop, 0, mix)


## 1 号轨道（上半身持枪瞄准）
func _set_upper(anim: String, loop: bool) -> void:
	if not anim.contains("/"):
		anim = sprite.current_anim_group() + "/" + anim
	if _upper_anim == anim:
		return
	_upper_anim = anim
	if sprite.has_animation(anim):
		sprite.play_track(anim, loop, 1)


func _clear_upper() -> void:
	_upper_anim = ""
	sprite.clear_track(1, 0.15)


## 动画播完回调：驱动状态机流转
## ⚠️ spine-godot 的 animation_completed 对【循环动画】每次循环、以及【被替换淡出】的上一个动画都会发事件。
## 所以必须核对完成的是哪个动画，只认当前状态对应的那个——否则前一个动画（如 retrogression）
## 淡出时的完成事件会被误当成"翻滚播完"，把动作提前打断（2026-12-05 自动测试实锤的坑）
func _on_anim_completed(_sprite, _anim_state, entry) -> void:
	var track: int = entry.get_track_index()
	var anim := ""
	if entry.has_method("get_animation"):
		var a = entry.get_animation()
		if a != null:
			anim = a.get_name()
	if track == 1:
		# 受击融合动画（1 号轨道武器组 hit）播完：在地上回正常，在空中接滞空（2026-12-14）
		if state == State.HURT and anim == _hurt_anim:
			if is_on_floor():
				_enter_normal()
			else:
				_enter_jumping()
		return
	if track == 0:
		match state:
			State.JUMP_UP:
				# 蓄力动画播完，这一刻才真正起跳
				if anim.ends_with("/jumpup"):
					velocity.y = -jump_velocity
					_enter_jumping()
			State.LAND:
				if anim.ends_with("/jumpdonwn1") or anim.ends_with("/jumpdonwn2"):
					_enter_normal()
			State.JUMPING:
				# 近战空中跳跃攻击播完且还在空中→回到 jumping 滞空姿势（停最后一帧）
				if anim == "jinzhan/jumping_attack" and not is_on_floor():
					_melee_hitbox_off()  # 跳跃攻击判定关（2026-12-14）
					_set_base("jumping", false)
			State.KICK:
				if anim == "gongyong/kick":
					_enter_normal()
			State.CROUCH:
				# 近战下蹲攻击播完回下蹲姿势（jinzhan/down 是循环动画，不发完成事件）
				if anim == "jinzhan/down_attack":
					_crouch_attacking = false
					_melee_hitbox_off()  # 下蹲攻击判定关（2026-12-14）
					_set_base("jinzhan/down", true)
			State.HURT:
				# 受击融合期间基础动作一直播；若基础是非循环动作（踢腿/跳起等）播完了：
				# 在地上补待机循环垫底（避免定格），在空中不管（jumping 本来就停最后一帧）
				if anim == _base_anim and not _base_loop and is_on_floor():
					_set_base(sprite.current_idle_anim(), true)
			State.CHARGE:
				# attack 起手播完→接 attack1 循环蓄力；attack2 释放播完→回正常
				# （attack1 是循环动画，它的完成事件不匹配任何分支，安全）
				if anim == "jinzhan/attack":
					# 起手没播完就松开：attack2 已接管（瞬间切换），忽略它的完成事件
					if _base_anim != "jinzhan/attack2":
						_set_base("jinzhan/attack1", true)
				elif anim == "jinzhan/attack2":
					_enter_normal()
			State.ATTACK:
				# 只认当前段动画自己的完成事件（被连击升段替换掉的旧动画也发完成事件，不能理）
				if anim == "jinzhan/fire%d" % _combo_stage:
					# end 事件缺失的动画（当前 fire1 就没配）：位移持续到动画结束，
					# 按 start→动画结束 记实测时长，下次前冲速度就准了
					if _lunge_active:
						_lunge_active = false
						_lunge_dur_cache[anim] = entry.get_track_time() - _lunge_start_time
					_combo_stage = 0
					_combo_window = 0.0
					_enter_normal()
			State.ROLL:
				# 只认 roll 自己的完成事件：在地上回正常状态；被颠飞在空中则接 jumping
				# keep_air_time=true：保留翻滚期间累计的滞空时间，落地动画按总滞空选择
				if anim.ends_with("/roll"):
					if is_on_floor():
						_enter_normal()
					else:
						_enter_jumping(true)
			State.FISHING:
				# 钓鱼阶段流转：抛竿完→等鱼；拉杆起手完→拉扯循环；收鱼完→鱼护待机
				match _fish_phase:
					FishPhase.CAST:
						if anim == "diaoyu/fishing_begin":
							_fish_phase = FishPhase.WAIT
							_fish_bite_timer = randf_range(fish_bite_min, fish_bite_max)
							_set_base("diaoyu/fishing_loop", true)
							_log("钓鱼: 等待上钩…")
					FishPhase.PULL_BEGIN:
						if anim == "diaoyu/fishing_deadlock_begin":
							_fish_phase = FishPhase.PULL
							var mdx: float = get_global_mouse_position().x - global_position.x
							# 鼠标在人物前方=loop1，后方=loop2（按朝向算）
							_set_base("diaoyu/fishing_deadlock_loop1" if mdx * face > 0 else "diaoyu/fishing_deadlock_loop2", true)
					FishPhase.CATCH:
						if anim == "diaoyu/fishing_deadlock_end":
							_fish_phase = FishPhase.IDLE
							_set_base("diaoyu/fish_idle", true)
							_log("钓鱼: 收获入护，按F再抛一竿")
	elif track == 2:
		# 开火叠加层播完：清零播放标记（连发武器下一帧自动补下一发），并清掉轨道避免残留最后一帧
		# ⚠️ 只处理真实开火动画：clear_track 会播一个名为 <empty> 的占位动画，
		# 它的完成事件会再次触发这里——不拦住就变成"清空→完成→再清空"的无限循环（2026-12-05 自动测试实锤）
		# ⚠️ 还必须核对动画名（2026-12-07 三连击失效的根因）：被打断的旧动画（如三连击中
		# 被fire2替换的fire1）也会发完成事件，不核对就会把刚开播的新动画误清掉
		var fire_anim := ""
		if entry.has_method("get_animation"):
			var fa = entry.get_animation()
			if fa != null:
				fire_anim = fa.get_name()
		if fire_anim != "<empty>" and fire_anim == _track2_anim:
			_track2_anim = ""
			_fire_playing = false
			if _reloading:
				# 换弹夹动画播完→补满弹药（2026-12-22）
				_reloading = false
				_ammo[sprite.current_weapon_id()] = sprite.current_mag_size()
				_update_ammo_ui()
				_log("换弹完成: %d发" % sprite.current_mag_size())
			# 长枪（changqiang组）开火结束→持枪动作平滑过渡（2026-12-08 用户要求，gun_fire_end_mix 可调）；
			# 其他武器（近战三连击等）仍瞬间清空（无过渡，2026-12-07 用户要求）
			var end_mix := 0.0
			if sprite.current_anim_group() == "changqiang":
				end_mix = gun_fire_end_mix
			sprite.clear_track(2, end_mix)


func _log(msg: String) -> void:
	if debug_log:
		print(msg)
