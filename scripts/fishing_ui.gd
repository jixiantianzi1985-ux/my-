## fishing_ui.gd —— 钓鱼辅助UI（占位调试用，正式美术以后替换）
## 底部力度条：长框+中间圆球，球的位置=人和鱼的力抵消后的合力（左偏=鱼的力偏左，右偏=偏右）
## 球绿色=平衡中，红色=失衡快跑鱼；框上两条红线=失衡阈值（球出红线范围就开始累计逃跑）
## 鱼上钩提示：屏幕上方闪烁的红点+感叹号（正式粒子特效以后做）
extends Control

var balance := 0.0    # 合力 -1~1（player.gd 每帧写入）
var threshold := 0.4  # 失衡阈值（画红色警戒线用）
var stamina := 1.0    # 鱼的剩余体力 0~1（框中间数字显示）
var bitten := false   # 鱼已上钩=显示闪烁提示
var pulling := false  # 拉扯中=显示力度条

var _blink := 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE  # 不挡鼠标


func _process(delta: float) -> void:
	_blink += delta
	queue_redraw()


func _draw() -> void:
	# 用视口尺寸算位置（Control 挂在 CanvasLayer 下，size 不一定及时生效）
	# ⚠️ 变量不能叫 size——和 Control 自带属性重名会报警告
	var vp := get_viewport_rect().size
	# 鱼上钩提示：中上方闪烁（红点+感叹号）
	if bitten and not pulling:
		if fmod(_blink, 0.6) < 0.35:
			var c := Vector2(vp.x * 0.5, vp.y * 0.2)
			draw_circle(c, 18.0, Color(1.0, 0.25, 0.15))
			draw_string(ThemeDB.fallback_font, c + Vector2(-5, 10), "!", HORIZONTAL_ALIGNMENT_CENTER, -1, 28, Color.WHITE)

	# 力度条：拉扯阶段才显示
	if pulling:
		var bar_w := vp.x * 0.5
		var bar_h := 24.0
		var center := Vector2(vp.x * 0.5, vp.y * 0.85)
		var rect := Rect2(center - Vector2(bar_w / 2, bar_h / 2), Vector2(bar_w, bar_h))
		# 底框
		draw_rect(rect, Color(0.0, 0.0, 0.0, 0.55))
		draw_rect(rect, Color.WHITE, false, 2.0)
		# 中线
		draw_line(center + Vector2(0, -bar_h * 0.7), center + Vector2(0, bar_h * 0.7), Color(1, 1, 1, 0.4), 1.0)
		# 失衡警戒线（球越过这两条线就开始累计逃跑）
		for s in [-1.0, 1.0]:
			var tx: float = center.x + s * threshold * bar_w / 2.0
			draw_line(Vector2(tx, rect.position.y - 6), Vector2(tx, rect.end.y + 6), Color(1.0, 0.35, 0.2), 3.0)
		# 圆球：位置=合力，绿色=平衡，红色=失衡
		var bx: float = center.x + clampf(balance, -1.0, 1.0) * bar_w / 2.0
		var col := Color(0.3, 1.0, 0.4) if absf(balance) <= threshold else Color(1.0, 0.3, 0.2)
		draw_circle(Vector2(bx, center.y), bar_h * 0.75, col)
		# 鱼的剩余体力：框中间上方显示百分比数字
		var stamina_text := "鱼体力 %d%%" % int(roundf(stamina * 100.0))
		draw_string(ThemeDB.fallback_font, center + Vector2(0, -bar_h), stamina_text, HORIZONTAL_ALIGNMENT_CENTER, -1, 22, Color.WHITE)
