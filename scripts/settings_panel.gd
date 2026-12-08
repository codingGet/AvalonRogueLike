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
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(560, 590)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)

	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 8)
	scroll.add_child(v)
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
	var quality := OptionButton.new()
	quality.name = "Quality"
	for text in ["画质：高", "画质：中", "画质：低"]:
		quality.add_item(text)
	quality.selected = Settings.quality
	quality.item_selected.connect(Settings.set_quality)
	v.add_child(quality)
	var fps := CheckBox.new()
	fps.name = "ShowFPS"
	fps.text = "显示帧率"
	fps.button_pressed = Settings.show_fps
	fps.toggled.connect(func(on: bool):
		Settings.show_fps = on
		Settings.save())
	v.add_child(fps)
	for importing in [false, true]:
		var transfer := Button.new()
		transfer.name = "ImportSave" if importing else "ExportSave"
		transfer.text = "导入存档" if importing else "导出存档"
		transfer.custom_minimum_size.y = 40
		transfer.pressed.connect(_save_dialog.bind(importing))
		v.add_child(transfer)

	var touch_options := VBoxContainer.new()
	touch_options.name = "TouchOptions"
	touch_options.visible = GameData.touch_mode
	v.add_child(touch_options)
	GameData.touch_mode_changed.connect(_touch_mode_changed)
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

	_slider_row(touch_options, "joy_deadzone", "摇杆死区", Settings.joy_deadzone, 0.05, 0.35)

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
	TouchUi.prepare(self)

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
	s.step = 0.01 if key == "joy_deadzone" else 0.05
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
		"joy_deadzone": Settings.joy_deadzone = clampf(x, 0.05, 0.35)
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

## 文本框保留手动复制途径，浏览器拒绝剪贴板权限时仍可备份。
func _save_dialog(importing: bool) -> void:
	var dialog := AcceptDialog.new()
	dialog.title = "导入存档" if importing else "导出存档"
	dialog.ok_button_text = "关闭"
	dialog.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(dialog)
	var contents := VBoxContainer.new()
	dialog.add_child(contents)
	var edit := TextEdit.new()
	edit.name = "SaveCode"
	edit.custom_minimum_size = Vector2(580, 220)
	edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	edit.placeholder_text = "在此粘贴完整存档码"
	contents.add_child(edit)
	var message := Label.new()
	message.name = "SaveMessage"
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message.custom_minimum_size = Vector2(580, 64)
	contents.add_child(message)
	var action := Button.new()
	action.name = "SaveAction"
	action.custom_minimum_size.y = 48
	action.text = "校验并导入（覆盖当前设置和局外进度）" if importing else "复制存档码"
	contents.add_child(action)
	if importing:
		action.pressed.connect(func():
			var error := Settings.import_code(edit.text)
			message.text = error if error != "" else "存档导入成功，已立即生效"
			if error == "":
				_refresh_values())
	else:
		edit.text = Settings.export_code()
		edit.select_all()
		message.text = "请复制并妥善保存此文本码，可迁移设置和局外进度。"
		action.pressed.connect(func():
			if OS.has_feature("web"):
				JavaScriptBridge.eval("navigator.clipboard.writeText(" + JSON.stringify(edit.text) + ").catch(() => {});")
				message.text = "已请求复制；若浏览器未授权，请长按或全选文本手动复制。"
			else:
				DisplayServer.clipboard_set(edit.text)
				message.text = "存档码已复制")
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	TouchUi.prepare(dialog)
	dialog.popup_centered()
	TouchUi.prepare(dialog.get_ok_button())

func _refresh_values() -> void:
	for key in _rows:
		_rows[key].set_value_no_signal(Settings.get(key))
		(_rows[key].get_parent().get_child(2) as Label).text = "%d%%" % int(round(float(Settings.get(key)) * 100))
	(find_child("Quality", true, false) as OptionButton).selected = Settings.quality
	(find_child("ShowFPS", true, false) as CheckBox).set_pressed_no_signal(Settings.show_fps)
	(find_child("ReduceFlash", true, false) as CheckBox).set_pressed_no_signal(Settings.reduce_flash)
	for key in ["vibration", "left_handed"]:
		(find_child(key, true, false) as CheckBox).set_pressed_no_signal(Settings.get(key))

func _touch_mode_changed(on: bool) -> void:
	(find_child("TouchOptions", true, false) as Control).visible = on
