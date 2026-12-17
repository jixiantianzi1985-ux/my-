extends RefCounted
## 特效统一触发口（2026-12-17）：
##   引用：const Fx = preload("res://scripts/fx.gd")
##   调用：Fx.play(父节点, "特效名", 世界坐标, 方向) 一行搞定，自动实例化 + 播完自动销毁
## 特效模板在 scenes/fx/（数量/速度/颜色等都在场景检查器里调，代码不用动）；
## 贴图在 图片文件/特效/（程序生成的占位图，可换成自己画的，同名覆盖即可）
## ⚠️ 加新特效：① scenes/fx/ 里建场景，根节点挂 fx_one_shot.gd ② 下面表加一行 ③ 完事
const SCENES := {
	"hit_spark": preload("res://scenes/fx/hit_spark.tscn"),    # 命中火花（打中怪物）
	"dust": preload("res://scenes/fx/dust.tscn"),              # 扬尘（落地/翻滚）
	"wall_spark": preload("res://scenes/fx/wall_spark.tscn"),  # 打墙火星（子弹命中世界）
}

## 播一个特效：parent=挂在哪个节点下（一般传调用方的 get_parent()），pos=世界坐标，
## dir=朝向（定向特效用，默认零向量=不旋转）。返回特效节点（一般不用管）
static func play(parent: Node, fx_name: String, pos: Vector2, dir := Vector2.ZERO) -> Node2D:
	var scene: PackedScene = SCENES.get(fx_name)
	if scene == null:
		push_warning("Fx: 未知特效名 " + fx_name)
		return null
	var fx: Node2D = scene.instantiate()
	parent.add_child(fx)
	fx.global_position = pos
	if dir.length() > 0.001:
		fx.rotation = dir.angle()
	return fx
