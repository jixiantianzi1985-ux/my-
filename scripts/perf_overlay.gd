extends CanvasLayer
## 性能监视器（2026-12-20）：
## F3 开关显示。显示 FPS/平均/峰值帧时间 + 最近3次卡顿的位置（用来定位"固定位置卡一下"）
## F4 隐藏/显示后层装饰层（BackDecorLayer），用来排查卡顿是否由装饰图引起

var _label: Label
var _on := false
var _times: Array[float] = []
var _spikes: Array[String] = []
var _spike_count := 0
var _watch_time := 0.0
var _player: Node2D
## 峰值统计窗口（帧数，越大峰值越"持久"，越小越贴近当前）
@export var window := 180
## 超过多少毫秒算一次卡顿（记入卡顿日志）
@export var spike_ms := 40.0


func _ready() -> void:
	layer = 100
	_label = Label.new()
	_label.position = Vector2(12, 12)
	_label.add_theme_font_size_override("font_size", 22)
	_label.add_theme_color_override("font_color", Color.YELLOW)
	_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	_label.add_theme_constant_override("shadow_offset_x", 2)
	_label.add_theme_constant_override("shadow_offset_y", 2)
	_label.visible = false
	add_child(_label)
	_player = get_node_or_null("../Player") as Node2D


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F3:
			_on = not _on
			_label.visible = _on
			_times.clear()
			_spikes.clear()
			_spike_count = 0
			_watch_time = 0.0
		elif event.keycode == KEY_F4:
			var bl := get_node_or_null("../BackDecorLayer") as CanvasItem
			if bl:
				bl.visible = not bl.visible
				print("后层装饰层: %s" % ("显示" if bl.visible else "隐藏"))


func _process(delta: float) -> void:
	if not _on:
		return
	var ms := delta * 1000.0
	_times.append(ms)
	if _times.size() > window:
		_times.pop_front()
	_watch_time += delta
	if ms >= spike_ms and _player:
		_spike_count += 1
		_spikes.append("%.0fms @x=%.0f" % [ms, _player.global_position.x])
		if _spikes.size() > 3:
			_spikes.pop_front()
		print("卡顿: %.0fms 玩家x=%.0f y=%.0f" % [ms, _player.global_position.x, _player.global_position.y])
	var avg := 0.0
	var mx := 0.0
	for t in _times:
		avg += t
		mx = maxf(mx, t)
	avg /= _times.size()
	var txt := "FPS %d  平均 %.1fms  峰值 %.1fms" % [Engine.get_frames_per_second(), avg, mx]
	if _spike_count > 0:
		txt += "\n卡顿 %d次 / %.0f秒观察（约每%.1f秒1次）" % [_spike_count, _watch_time, _watch_time / _spike_count]
		txt += "\n最近: " + "  |  ".join(_spikes)
	_label.text = txt
