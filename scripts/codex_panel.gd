class_name CodexPanel
extends PanelContainer
## 三栏图鉴与成就列表；滚动容器适应触屏。

signal closed

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	offset_left = 20
	offset_top = 20
	offset_right = -20
	offset_bottom = -20
	var root := VBoxContainer.new()
	add_child(root)
	var close := Button.new()
	close.text = "关闭图鉴"
	close.custom_minimum_size.y = 44
	close.pressed.connect(func(): closed.emit(); queue_free())
	root.add_child(close)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(scroll)
	var columns := HBoxContainer.new()
	columns.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(columns)
	var enemies := _column(columns, "敌人")
	var game_script = load("res://scripts/game.gd")
	for id in game_script.ENEMY_KINDS:
		var kind: Dictionary = game_script.ENEMY_KINDS[id]
		var seen: bool = Progress.archive.enemies.has(id)
		var icon := TextureRect.new()
		icon.texture = load(kind.sprite)
		icon.custom_minimum_size = Vector2(64, 64)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.modulate = Color.WHITE if seen else Color(0, 0, 0, 1)
		enemies.add_child(icon)
		_text(enemies, "%s · %d" % [kind.name if seen else "？？？", Progress.archive.enemies.get(id, 0)])
	var blessings := _column(columns, "赐福")
	for u in game_script.UPGRADES:
		_text(blessings, u.name + "\n" + u.desc if Progress.archive.blessings.has(u.id) else "？？？")
	var characters := _column(columns, "角色与成就")
	for c in GameData.CHARACTERS:
		_text(characters, "%s：通关 %d 次" % [c.name, Progress.archive.wins.get(c.id, 0)])
	for id in Progress.ACHIEVEMENTS:
		var a: Array = Progress.ACHIEVEMENTS[id]
		_text(characters, "%s %s（%d 碎片）\n%s" % ["已达成" if Progress.archive.achievements.has(id) else "未达成", a[0], a[2], a[1]])

	TouchUi.prepare(self)

func _column(parent: Control, title: String) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.custom_minimum_size.x = 290
	parent.add_child(column)
	_text(column, title)
	var heading := column.get_child(0) as Label
	heading.add_theme_font_size_override("font_size", 28)
	heading.add_theme_color_override("font_color", UiTheme.CYAN)
	column.add_theme_constant_override("separation", 12)
	return column

func _text(parent: Control, text: String) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 17)
	label.add_theme_color_override("font_color", UiTheme.MUTED.lightened(0.3))
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)
