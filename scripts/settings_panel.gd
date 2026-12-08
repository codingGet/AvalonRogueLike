class_name SettingsPanel
extends Control
## 设置面板（选人界面和暂停菜单共用）。改动实时生效，关闭时保存。

signal closed

var _rows := {}
var show_seed := false   # 选人界面打开时显示“地牢种子”输入；暂停菜单里不显示

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(520, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.02, 0.04, 0.09, 0.97)
	sb.border_color = GameData.GOOD
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.shadow_color = Color(GameData.GOOD.r, GameData.GOOD.g, GameData.GOOD.b, 0.35)
	sb.shadow_size = 10
	sb.content_margin_left = 28
	sb.content_margin_right = 28
	sb.content_margin_top = 22
	sb.content_margin_bottom = 22
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	panel.add_child(v)
	var title := Label.new()
	title.text = "设置"
	title.add_theme_font_size_override("font_size", 30)
	title.add_theme_color_override("font_color", Color(0.85, 0.97, 1.0))
	v.add_child(title)

	_slider_row(v, "master", "总音量", Settings.master)
	_slider_row(v, "music", "音乐", Settings.music)
	_slider_row(v, "sfx", "音效", Settings.sfx)
	_slider_row(v, "shake", "震屏强度", Settings.shake)

	var flash := CheckBox.new()
	flash.name = "ReduceFlash"
	flash.text = "减少闪光（受击闪白改为淡色调）"
	flash.button_pressed = Settings.reduce_flash
	flash.add_theme_font_size_override("font_size", 18)
	flash.toggled.connect(func(on: bool):
		Settings.reduce_flash = on
		Sfx.play("click", 0.0))
	v.add_child(flash)

	var touch_options := VBoxContainer.new()
	touch_options.name = "TouchOptions"
	touch_options.visible = GameData.touch_mode
	v.add_child(touch_options)
	GameData.touch_mode_changed.connect(func(on: bool): touch_options.visible = on)
	for option in [["vibration", "震动"], ["left_handed", "左手模式"]]:
		var check := CheckBox.new()
		check.name = option[0]
		check.text = option[1]
		check.button_pressed = Settings.get(option[0])
		check.add_theme_font_size_override("font_size", 18)
		check.toggled.connect(_set_touch_toggle.bind(option[0]))
		touch_options.add_child(check)
	_slider_row(touch_options, "button_size", "按钮大小", Settings.button_size, 0.8, 1.4)
	_slider_row(touch_options, "button_opacity", "按钮透明度", Settings.button_opacity, 0.3, 1.0)

	if show_seed:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		v.add_child(h)
		var l := Label.new()
		l.text = "地牢种子"
		l.custom_minimum_size = Vector2(110, 0)
		l.add_theme_font_size_override("font_size", 18)
		h.add_child(l)
		var ed := LineEdit.new()
		ed.name = "SeedEdit"
		ed.placeholder_text = "留空 = 随机"
		ed.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
		ed.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ed.custom_minimum_size = Vector2(0, 40)
		ed.add_theme_font_size_override("font_size", 18)
		if GameData.custom_seed >= 0:
			ed.text = str(GameData.custom_seed)
		ed.text_changed.connect(set_seed)
		h.add_child(ed)

	var back := Button.new()
	back.name = "Back"
	back.text = "返回"
	back.custom_minimum_size = Vector2(0, 44)
	back.add_theme_font_size_override("font_size", 20)
	back.pressed.connect(close)
	v.add_child(back)

func _slider_row(parent: Control, key: String, label: String, value: float, minimum := 0.0, maximum := 1.0) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	parent.add_child(h)
	var l := Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(110, 0)
	l.add_theme_font_size_override("font_size", 18)
	h.add_child(l)
	var s := HSlider.new()
	s.name = "Slider_" + key
	s.min_value = minimum
	s.max_value = maximum
	s.step = 0.05
	s.value = value
	s.custom_minimum_size = Vector2(260, 24)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(s)
	var pct := Label.new()
	pct.text = "%d%%" % int(round(value * 100))
	pct.custom_minimum_size = Vector2(56, 0)
	pct.add_theme_font_size_override("font_size", 18)
	h.add_child(pct)
	s.value_changed.connect(func(x: float):
		pct.text = "%d%%" % int(round(x * 100))
		set_value(key, x))
	_rows[key] = s

## 改一项设置并立即生效（测试也走这里）
func set_value(key: String, x: float) -> void:
	match key:
		"button_size": Settings.button_size = clampf(x, 0.8, 1.4)
		"button_opacity": Settings.button_opacity = clampf(x, 0.3, 1.0)
		"master": Settings.master = x
		"music": Settings.music = x
		"sfx":
			Settings.sfx = x
			Sfx.play("hit", 0.0, 0.0)   # 拖动时给一个试听
		"shake":
			Settings.shake = x
			Fx.shake(0.4)               # 拖动时演示一下震屏强度
	Settings.apply()
	if _rows.has(key) and not is_equal_approx(_rows[key].value, x):
		_rows[key].set_value_no_signal(x)

func _set_touch_toggle(on: bool, key: String) -> void:
	Settings.set(key, on)
	Sfx.play("click", 0.0)

## 同一个种子永远生成同一套地牢；空或非数字 = 每局随机
func set_seed(t: String) -> void:
	t = t.strip_edges()
	GameData.custom_seed = int(t) if t.is_valid_int() and int(t) >= 0 else -1

func close() -> void:
	Settings.save()
	Sfx.play("click", 0.0)
	closed.emit()
	queue_free()

func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("menu"):
		get_viewport().set_input_as_handled()
		close()
