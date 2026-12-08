class_name TalentsPanel
extends Control
## 局外天赋面板：购买立即存盘，下局开局生效。

signal closed
var _balance: Label
var _buttons := {}

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.65)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.name = "TalentPanel"
	panel.custom_minimum_size = Vector2(620, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.02, 0.04, 0.09, 0.98)
	sb.border_color = GameData.GOOD
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	for side in ["left", "right", "top", "bottom"]:
		sb.set("content_margin_" + side, 24.0)
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(620, 480)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(v)
	_balance = Label.new()
	_balance.add_theme_font_size_override("font_size", 24)
	v.add_child(_balance)
	for id in Progress.TALENTS:
		var info: Dictionary = Progress.TALENTS[id]
		var label := Label.new()
		label.text = info.name + "　" + info.desc
		label.add_theme_font_size_override("font_size", 18)
		v.add_child(label)
		var button := Button.new()
		button.custom_minimum_size.y = 44
		button.pressed.connect(func(): Progress.upgrade(id))
		v.add_child(button)
		_buttons[id] = button
	var back := Button.new()
	back.text = "返回"
	back.custom_minimum_size.y = 44
	back.pressed.connect(close)
	v.add_child(back)
	Progress.changed.connect(_refresh)
	_refresh()
	TouchUi.prepare(self)

func _refresh() -> void:
	_balance.text = "天赋 · 圣杯碎片：%d" % Progress.shards
	for id in _buttons:
		var level := Progress.talent_level(id)
		var cost := Progress.talent_cost(id)
		var b: Button = _buttons[id]
		b.disabled = level >= 3 or Progress.shards < cost
		b.text = "已满级（3 / 3）" if level >= 3 else "等级 %d / 3 · 升级 %d 碎片%s" % [level, cost, "（还差 %d）" % (cost - Progress.shards) if Progress.shards < cost else ""]

func close() -> void:
	closed.emit()
	queue_free()

func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("menu"):
		get_viewport().set_input_as_handled()
		close()
