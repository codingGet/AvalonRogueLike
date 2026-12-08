extends Node
## 手感层（game-feel SKILL）：顿帧、震屏、闪白、粒子、伤害数字。
## 只改表现，不改模拟；F2 关闭后全部失效，用来做“打怪像打空气”的对照。

var camera: Camera2D = null
var _hit_stop_id := 0
var vibration_requests := 0
var last_vibration_ms := 0
var _last_hit_ms := -100000
var _last_hit_frame := -1

## 手机震动独立于震屏；记录通过设置门控的请求，供测试读取。
func vibrate(ms: int, amplitude := 1.0) -> void:
	if not GameData.touch_mode or not Settings.vibration:
		return
	if ms == 15:
		var now := Time.get_ticks_msec()
		var frame := Engine.get_physics_frames()
		if frame == _last_hit_frame or now - _last_hit_ms < 60:
			return
		_last_hit_ms = now
		_last_hit_frame = frame
	vibration_requests += 1
	last_vibration_ms = ms
	if DisplayServer.get_name() != "headless":
		Input.vibrate_handheld(ms, amplitude)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

func enabled() -> bool:
	return GameData.toggles.feel

## 分档：small / medium / large（见 game-feel SKILL 的 Tiers 表）
func feedback(tier: String, parent: Node, pos: Vector2, color: Color) -> void:
	if not enabled():
		return
	match tier:
		"small":
			shake(0.15)
			burst(parent, pos, color, 4, 120.0)
		"medium":
			shake(0.35)
			hit_stop(0.05)
			burst(parent, pos, color, 10, 220.0)
		"large":
			shake(0.8)
			hit_stop(0.12)
			burst(parent, pos, color, 28, 340.0)

func shake(amount: float) -> void:
	var k: float = Settings.shake
	if enabled() and k > 0.0 and camera and camera.has_method("add_trauma"):
		camera.add_trauma(amount * k)

## 只有最新一次顿帧负责恢复时间，叠加的命中不会提前解冻。
func hit_stop(duration := 0.06, slow := 0.05) -> void:
	if not enabled():
		return
	_hit_stop_id += 1
	var my_id := _hit_stop_id
	Engine.time_scale = slow
	await get_tree().create_timer(duration, true, false, true).timeout
	if my_id == _hit_stop_id:
		Engine.time_scale = 1.0

func reset_time() -> void:
	_hit_stop_id += 1
	Engine.time_scale = 1.0

func flash(mat: ShaderMaterial) -> void:
	if not enabled() or mat == null:
		return
	# 减少闪光：峰值从整块变白降到淡淡一层（game-feel SKILL 的光敏性要求）
	var peak := 0.3 if Settings.reduce_flash else 1.0
	mat.set_shader_parameter("flash", peak)
	var tw := create_tween()
	tw.tween_method(func(v: float): mat.set_shader_parameter("flash", v), peak, 0.0, 0.14)

func pop(node: Node2D, base_scale: Vector2) -> void:
	if not enabled():
		return
	node.scale = base_scale * Vector2(1.25, 0.78)
	var tw := node.create_tween()
	tw.tween_property(node, "scale", base_scale, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func burst(parent: Node, pos: Vector2, color: Color, count: int, speed: float) -> void:
	if not enabled() or parent == null or count <= 0:
		return
	var p := CPUParticles2D.new()
	p.one_shot = true
	p.emitting = false
	p.amount = count
	p.lifetime = 0.45
	p.explosiveness = 1.0
	p.spread = 180.0
	p.direction = Vector2.RIGHT
	p.initial_velocity_min = speed * 0.4
	p.initial_velocity_max = speed
	p.damping_min = speed * 1.2
	p.damping_max = speed * 1.8
	p.scale_amount_min = 2.0
	p.scale_amount_max = 4.5
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 1))
	grad.set_color(1, Color(color.r, color.g, color.b, 0.0))
	grad.add_point(0.25, color)
	p.color_ramp = grad
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	p.material = mat
	p.position = pos
	parent.add_child(p)
	p.emitting = true
	p.finished.connect(p.queue_free)

func damage_number(parent: Node, pos: Vector2, amount: int, color: Color, big := false) -> void:
	if not enabled() or parent == null:
		return
	var l := Label.new()
	l.text = str(amount)
	l.z_index = 50
	l.add_theme_font_size_override("font_size", 26 if big else 18)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 5)
	l.position = pos + Vector2(randf_range(-10, 10) - 12, -36)
	parent.add_child(l)
	l.pivot_offset = Vector2(12, 12)
	l.scale = Vector2(1.6, 1.6) if big else Vector2(1.3, 1.3)
	var tw := l.create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "position:y", l.position.y - 34, 0.6).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, 0.3).set_delay(0.35)
	tw.chain().tween_callback(l.queue_free)
