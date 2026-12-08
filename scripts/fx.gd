extends Node
## 手感层（game-feel SKILL）：顿帧、震屏、闪白、粒子、伤害数字。
## 只改表现，不改模拟；F2 关闭后全部失效，用来做“打怪像打空气”的对照。

var camera: Camera2D = null
var _stop_left := 0.0
var _stop_scale := 0.05
var _boss_left := 0.0
var _clock_us := Time.get_ticks_usec()
var last_hit_duration := 0.0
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

## 使用真实秒计时；暂停保留剩余效果，重叠命中只延长顿帧。
func hit_stop(duration := 0.06, slow := 0.05) -> void:
	if not enabled():
		return
	last_hit_duration = duration * (0.5 if Settings.shake == 0.0 else 1.0)
	_stop_left = maxf(_stop_left, last_hit_duration)
	_stop_scale = slow
	_clock_us = Time.get_ticks_usec()
	refresh_time()

## 普通、重击、暴击、清层依次加长，和粒子规模独立。
func impact(heavy := false, critical := false, last_enemy := false) -> void:
	hit_stop(0.16 if last_enemy else (0.095 if critical else (0.065 if heavy else 0.035)))

func boss_slow_motion() -> void:
	if enabled():
		_boss_left = 1.2
		_clock_us = Time.get_ticks_usec()
		refresh_time()

## 暂停菜单用正常时间运行 UI，世界恢复时继续剩余慢镜头。
func refresh_time() -> void:
	if get_tree().paused:
		Engine.time_scale = 1.0
	elif _stop_left > 0.0:
		Engine.time_scale = _stop_scale
	else:
		Engine.time_scale = lerpf(0.25, 1.0, clampf((0.6 - _boss_left) / 0.6, 0.0, 1.0)) if _boss_left > 0.0 else 1.0

func _process(_dt: float) -> void:
	# 命中会在物理帧中改变 time_scale，不能用当前缩放反推本帧真实时长。
	var now := Time.get_ticks_usec()
	var real_dt := (now - _clock_us) / 1000000.0
	_clock_us = now
	if not get_tree().paused:
		if _stop_left > 0.0:
			_stop_left = maxf(0.0, _stop_left - real_dt)
		else:
			_boss_left = maxf(0.0, _boss_left - real_dt)
	refresh_time()

func reset_time() -> void:
	_stop_left = 0.0
	_boss_left = 0.0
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
	p.amount = maxi(1, int(round(count * Settings.particle_ratio())))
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

func damage_number(parent: Node, pos: Vector2, amount: int, color: Color, big := false, critical := false) -> void:
	if not enabled() or parent == null:
		return
	var l := Label.new()
	l.text = "暴击 %d！" % amount if critical else str(amount)
	l.z_index = 50
	l.add_theme_font_size_override("font_size", 32 if critical else (26 if big else 18))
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
