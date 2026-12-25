extends CanvasModulate
## 地表夜景。只改变世界画布的环境色，HUD 和对话所在的 CanvasLayer 保持原色。

## 过场可直接给这个值打关键帧。0 是原来的白天，1 是深夜。
@export_range(0.0, 1.0, 0.01) var night_amount := 1.0:
	set(value):
		night_amount = clampf(value, 0.0, 1.0)
		if is_node_ready():
			_apply_lighting()
## 夜晚的环境色。
@export var night_tint := Color("#505970"):
	set(value):
		night_tint = value
		if is_node_ready():
			_apply_lighting()
## 玩家身上的灯光锚点。过场可将此节点移动到提灯位置。
@export var lantern_anchor: Node2D
## 固定街区，路灯和门外照明随各自的建筑、灯杆一起移动。
@export var street: Node2D
## 随身灯照亮的半径，单位为世界像素。
@export_range(120, 950, 10) var lantern_radius := 500.0:
	set(value):
		lantern_radius = value
		if is_node_ready():
			_update_lantern()
## 随身灯的暖色。
@export var lantern_color := Color("#ffd47a"):
	set(value):
		lantern_color = value
		if is_node_ready():
			_update_lantern()
## 随身灯亮度倍率。0 可单独熄灭随身灯。
@export_range(0.0, 2.0, 0.01) var lantern_power := 1.0:
	set(value):
		lantern_power = value
		if is_node_ready():
			_apply_lighting()
## 路灯和室外门灯的亮度倍率。
@export_range(0.0, 2.0, 0.01) var street_power := 1.0:
	set(value):
		street_power = value
		if is_node_ready():
			_apply_lighting()
## 按 N 预览昼夜过渡。关闭后仍能用 fade_to 或过场动画控制。
@export var preview_key_enabled := true

const STREET_COLOR := Color("#ffbe74")
const SOLAR := preload("res://图片文件/场景/废城街区/solar.png")
const DOOR_COLOR := Color("#ffa559")
const BEAM_SHADER := "shader_type canvas_item;
render_mode unshaded, blend_add;
varying vec4 tint;
void vertex() { tint = COLOR; }
void fragment() {
	float t = UV.y;
	float edge = abs(UV.x * 2.0 - 1.0) / (0.105 + 0.895 * t);
	float shaft = 1.0 - smoothstep(0.26, 1.0, edge);
	shaft *= smoothstep(0.0, 0.045, t) * (1.0 - smoothstep(0.76, 1.0, t));
	COLOR = vec4(tint.rgb, tint.a * shaft * mix(1.0, 0.14, sqrt(t)));
}"

var _falloff := GradientTexture2D.new()
var _additive := CanvasItemMaterial.new()
var _beam := ShaderMaterial.new()
var _lights: Dictionary[PointLight2D, float] = {}
var _glows: Dictionary[Sprite2D, float] = {}
var _lantern: PointLight2D
var _aura: Sprite2D
var _transition: Tween
var _target := 1.0
var _indoors := false


func _ready() -> void:
	_target = night_amount
	_setup_materials()
	if lantern_anchor:
		_lantern = _point(lantern_anchor, Vector2.ZERO, Vector2.ONE * lantern_radius, lantern_color, 1.33)
		_aura = _halo(lantern_anchor, Vector2.ONE * lantern_radius * 0.72, lantern_color, 0.078)
	if street:
		light_markers(street)
	var props := get_node_or_null("../CityBlocks/StreetProps")
	if props:
		light_markers(props)
	_apply_lighting()


func light_markers(layer: Node2D) -> void:
	for marker: Marker2D in layer.find_children("*", "Marker2D", true, false):
		if marker.is_in_group("street_light"):
			_lamp(marker, true)
		elif marker.is_in_group("porch_light"):
			_lamp(marker, false)
	_apply_lighting()


## 室内只有透窗的环境色。关闭整套街灯及随身光，不改变过场或昼夜进度。
func set_indoors(value: bool) -> void:
	_indoors = value
	_apply_lighting()


func _setup_materials() -> void:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.15, 0.4, 0.72, 1.0])
	gradient.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0.88),
			Color(1, 1, 1, 0.45), Color(1, 1, 1, 0.09), Color(1, 1, 1, 0)])
	gradient.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CUBIC
	_falloff.gradient = gradient
	_falloff.width = 512
	_falloff.height = 512
	_falloff.use_hdr = true
	_falloff.fill = GradientTexture2D.FILL_RADIAL
	_falloff.fill_from = Vector2(0.5, 0.5)
	_falloff.fill_to = Vector2(1.0, 0.5)
	_additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_additive.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	_beam.shader = Shader.new()
	_beam.shader.code = BEAM_SHADER


## 路灯自带独立的小型光伏板和支架，与别墅面板分开计数。
func _solar_cap(marker: Marker2D) -> void:
	var pole := marker.get_parent() as Sprite2D
	var cap := Sprite2D.new()
	cap.texture = SOLAR
	cap.region_enabled = true
	cap.region_rect = Rect2(60, 186, 654, 256)
	cap.region_filter_clip_enabled = true
	cap.scale = Vector2(0.33, 0.24)
	cap.rotation = -0.14
	var straight := absf(marker.position.x) < 40
	var post_x := marker.position.x if straight else -marker.position.x * 0.90
	cap.position = Vector2(post_x, -1010 if straight else -888)
	var bracket := Line2D.new()
	bracket.width = 13
	bracket.default_color = Color("#252834")
	bracket.points = PackedVector2Array([cap.position, cap.position + Vector2(0, 76)])
	pole.add_child(bracket)
	pole.add_child(cap)


func _lamp(marker: Marker2D, outdoors: bool) -> void:
	if outdoors:
		_solar_cap(marker)
	var tint := STREET_COLOR if outdoors else DOOR_COLOR
	var height: float = marker.get_parent().global_position.y + 92.0 - marker.global_position.y
	var size := 1.0 if outdoors else 0.64
	# 灯头、照向地面的散射光和路面上的椭圆光斑。
	_point(marker, Vector2.ZERO, Vector2.ONE * 365.0 * size, tint, 2.1)
	_point(marker, Vector2(0, height * 0.60), Vector2(340 * size, height * 0.86), tint, 0.67)
	_point(marker, Vector2(0, height - 20), Vector2(418, 132) * size, tint, 1.12)
	_halo(marker, Vector2.ONE * 215.0 * size, tint, 0.19)
	_halo(marker, Vector2.ONE * 64.0 * size, tint, 0.58)
	var beam := _halo(marker, Vector2(305 * size, height * 0.54), tint, 0.068)
	beam.material = _beam
	beam.position.y = height * 0.54 / marker.global_scale.y


func _point(anchor: Node2D, offset: Vector2, radius: Vector2, tint: Color, power: float) -> PointLight2D:
	var light := PointLight2D.new()
	light.texture = _falloff
	light.color = tint
	# 只照亮街道、平台和角色，不把远处的城市和最前面的剪影一起照亮。
	light.range_z_min = -7
	light.range_z_max = 2
	light.position = offset / anchor.global_scale
	light.scale = radius * 2.0 / _falloff.get_size() / anchor.global_scale
	anchor.add_child(light)
	_lights[light] = power
	light.tree_exiting.connect(func(): _lights.erase(light))
	return light


func _halo(anchor: Node2D, radius: Vector2, tint: Color, opacity: float) -> Sprite2D:
	var halo := Sprite2D.new()
	halo.texture = _falloff
	halo.material = _additive
	halo.z_as_relative = false
	halo.z_index = -1
	halo.scale = radius * 2.0 / _falloff.get_size() / anchor.global_scale
	halo.self_modulate = tint
	anchor.add_child(halo)
	_glows[halo] = opacity
	halo.tree_exiting.connect(func(): _glows.erase(halo))
	return halo


func _update_lantern() -> void:
	if not _lantern:
		return
	_lantern.scale = Vector2.ONE * lantern_radius * 2.0 / _falloff.get_size() / lantern_anchor.global_scale
	_lantern.color = lantern_color
	_aura.scale = _lantern.scale * 0.72
	_aura.self_modulate = Color(lantern_color, _aura.self_modulate.a)


func _apply_lighting() -> void:
	color = Color.WHITE.lerp(night_tint, night_amount)
	if _indoors:
		color = Color("#d8dfea").lerp(Color("#8795b1"), night_amount)
	var power := 0.0 if _indoors else night_amount
	for light in _lights:
		var strength := lantern_power if light.get_parent() == lantern_anchor else street_power
		light.energy = _lights[light] * strength * power
		light.enabled = light.energy > 0.0
	for halo in _glows:
		var strength := lantern_power if halo.get_parent() == lantern_anchor else street_power
		halo.self_modulate.a = _glows[halo] * strength * power
		halo.visible = halo.self_modulate.a > 0.0


## 可由过场、对话或动画的函数轨调用。再次调用从当前亮度平滑接续。
func fade_to(amount: float, seconds := 1.2) -> void:
	if _transition:
		_transition.kill()
	_target = clampf(amount, 0.0, 1.0)
	if seconds <= 0.0:
		night_amount = _target
		return
	_transition = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_transition.tween_property(self, "night_amount", _target, seconds)


func _unhandled_input(event: InputEvent) -> void:
	if preview_key_enabled and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_N:
		var current := _target if _transition and _transition.is_running() else night_amount
		fade_to(0.0 if current >= 0.5 else 1.0)
		get_viewport().set_input_as_handled()
