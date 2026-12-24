extends Node2D
## 横向滚动和循环由 Parallax2D 负责。按相机实际可见高度对齐天幕和近处的护栏。

@onready var clouds: Sprite2D = $Sky/Clouds
@onready var horizon: Sprite2D = $DistantCity/Horizon
@onready var towers: Sprite2D = $DistantCity/RuinedTowers
@onready var bridge: Sprite2D = $Midground/Viaduct
@onready var rails: Sprite2D = $Foreground/BrokenRailings

var _last_height := Vector2.ZERO


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_2d()
	if camera == null:
		return
	var height := get_viewport_rect().size.y
	var view_height := height / camera.zoom.y
	var sizes := Vector2(height, view_height)
	if sizes == _last_height:
		return
	_last_height = sizes

	# scroll_scale.y 为零时，视差层保留了相机绕视口中心缩放产生的偏移。
	var top := (height - view_height) * 0.5
	clouds.position.y = top - 4.0
	clouds.scale.y = (view_height + 8.0) / clouds.texture.get_height()
	horizon.position.y = top + view_height * 0.38
	horizon.scale.y = view_height * 0.64 / horizon.texture.get_height()
	towers.position.y = top + view_height * 0.025
	towers.scale.y = view_height / towers.texture.get_height()
	bridge.position.y = top + view_height * 0.31
	bridge.scale.y = view_height * 0.72 / bridge.texture.get_height()
	rails.scale.y = view_height / 1610.0
	rails.position.y = top + view_height - rails.texture.get_height() * rails.scale.y + 2.0
