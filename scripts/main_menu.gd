extends Control
## 选人界面：13 张头像卡（上排圆桌正义方，下排叛军邪恶方），右侧显示详情。

var _t := 0.0
var _cards := {}           # id -> Button
var _big: TextureRect
var _big_frame: Panel
var _name: Label
var _title: Label
var _stats: Label
var _weapons: RichTextLabel
var _seed_edit: LineEdit
var _start: Button
var _settings: Control
var _hint: Label
const KEY_HINT := "WASD 移动 · 鼠标左键 主武器 · 右键 技能 · 空格 冲刺 · Q 自动锁敌
F1 AI开关 · F2 手感开关 · F3 光影开关 · F5 显示 A* 寻路线 · F6 静音 · 游戏中 Esc 暂停"
const TOUCH_HINT := "左半屏拖动 移动 · 右下大键 攻击（按住拖动可手动瞄准）
技能 / 冲刺 / 锁定 按键在右下 · 右上角 Ⅱ 暂停"

var _bg: Texture2D

func _ready() -> void:
	if ResourceLoader.exists("res://assets/bg/menu.jpg"):
		_bg = load("res://assets/bg/menu.jpg")
	Fx.reset_time()
	get_tree().paused = false
	_build()
	_select(GameData.selected_id)
	Sfx.play_music("menu", 1.5)

func _process(dt: float) -> void:
	_t += dt
	queue_redraw()

func _draw() -> void:
	var s := size
	if _bg:
		# Codex 生成的赛博卡美洛夜景：铺满（cover）+ 缓慢推镜 + 压暗，保证 UI 可读
		var k := maxf(s.x / _bg.get_width(), s.y / _bg.get_height()) * (1.04 + 0.02 * sin(_t * 0.15))
		var ts := Vector2(_bg.get_width(), _bg.get_height()) * k
		draw_texture_rect(_bg, Rect2((s - ts) * 0.5, ts), false)
		draw_rect(Rect2(Vector2.ZERO, s), Color(0.0, 0.01, 0.04, 0.45))
		draw_rect(Rect2(0, 0, s.x * 0.62, s.y), Color(0.0, 0.01, 0.04, 0.3))
		return
	# 深夜赛博城：渐变天空 + 远景楼群剪影 + 透视霓虹地面网格
	var top := Color(0.02, 0.03, 0.08)
	var bot := Color(0.05, 0.03, 0.10)
	for i in 24:
		var y0 := s.y * i / 24.0
		draw_rect(Rect2(0, y0, s.x, s.y / 24.0 + 1), top.lerp(bot, i / 23.0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var x := 0.0
	while x < s.x:
		var w := rng.randf_range(30, 90)
		var h := rng.randf_range(80, 300)
		var col := Color(0.04, 0.06, 0.14) if rng.randf() < 0.6 else Color(0.08, 0.03, 0.09)
		draw_rect(Rect2(x, s.y * 0.62 - h, w, h), col)
		for k in int(h / 18):
			if rng.randf() < 0.35:
				var wc := GameData.GOOD if rng.randf() < 0.65 else GameData.EVIL
				wc.a = 0.25 + 0.2 * sin(_t * 1.5 + k + x)
				draw_rect(Rect2(x + rng.randf_range(4, w - 10), s.y * 0.62 - h + k * 18 + 6, 5, 3), wc)
		x += w + rng.randf_range(2, 14)
	var horizon := s.y * 0.62
	draw_rect(Rect2(0, horizon, s.x, s.y - horizon), Color(0.015, 0.02, 0.05))
	for i in 14:
		var t := fmod(i / 14.0 + _t * 0.05, 1.0)
		var y := horizon + (s.y - horizon) * t * t
		var c := GameData.GOOD
		c.a = 0.08 + 0.25 * t
		draw_line(Vector2(0, y), Vector2(s.x, y), c, 1.0)
	for i in range(-12, 13):
		var c2 := GameData.GOOD
		c2.a = 0.14
		draw_line(Vector2(s.x * 0.5 + i * 18, horizon), Vector2(s.x * 0.5 + i * 160, s.y), c2, 1.0)
	draw_line(Vector2(0, horizon), Vector2(s.x, horizon), Color(0.5, 0.9, 1.0, 0.5), 2.0)

func _style(border: Color, bg: Color, width := 2) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(width)
	sb.set_corner_radius_all(4)
	sb.shadow_color = Color(border.r, border.g, border.b, 0.35)
	sb.shadow_size = 6
	return sb

func _label(text: String, size_px: int, color := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", color)
	return l

func _build() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 36)
	add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	margin.add_child(root)

	var title := _label("AVALON · 霓虹地牢", 44, Color(0.85, 0.97, 1.0))
	title.add_theme_color_override("font_outline_color", GameData.GOOD)
	title.add_theme_constant_override("outline_size", 3)
	root.add_child(title)
	root.add_child(_label("赛博亚瑟王 · 俯视角地牢肉鸽 —— 选择你的角色", 18, Color(0.6, 0.75, 0.9)))

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 28)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(body)

	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 10)
	body.add_child(left)
	for faction in ["good", "evil"]:
		var head := "圆桌 · 正义方" if faction == "good" else "叛军 · 邪恶方"
		left.add_child(_label(head, 20, GameData.GOOD if faction == "good" else GameData.EVIL))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		left.add_child(row)
		for c in GameData.CHARACTERS:
			if c.faction == faction:
				row.add_child(_make_card(c))

	_hint = _label("WASD 移动 · 鼠标左键 主武器 · 右键 技能 · 空格 冲刺 · Q 自动锁敌\nF1 AI开关 · F2 手感开关 · F3 光影开关 · F5 显示 A* 寻路线 · F6 静音 · 游戏中 Esc 暂停", 15, Color(0.55, 0.68, 0.82))
	left.add_child(_hint)
	_update_hint(GameData.touch_mode)
	GameData.touch_mode_changed.connect(_update_hint)

	var right := PanelContainer.new()
	right.custom_minimum_size = Vector2(340, 0)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_stylebox_override("panel", _style(Color(0.3, 0.5, 0.7, 0.6), Color(0.02, 0.04, 0.09, 0.85)))
	body.add_child(right)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 8)
	right.add_child(rv)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 14)
	rv.add_child(top)
	_big_frame = Panel.new()
	_big_frame.custom_minimum_size = Vector2(170, 170)
	top.add_child(_big_frame)
	_big = TextureRect.new()
	_big.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_big.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_big.set_anchors_preset(Control.PRESET_FULL_RECT)
	_big.offset_left = 4; _big.offset_top = 4; _big.offset_right = -4; _big.offset_bottom = -4
	_big_frame.add_child(_big)
	var nv := VBoxContainer.new()
	top.add_child(nv)
	_name = _label("", 32)
	_title = _label("", 18)
	_stats = _label("", 16, Color(0.8, 0.88, 0.95))
	nv.add_child(_name)
	nv.add_child(_title)
	nv.add_child(_stats)

	_weapons = RichTextLabel.new()
	_weapons.bbcode_enabled = true
	_weapons.fit_content = true
	_weapons.scroll_active = false
	_weapons.add_theme_font_size_override("normal_font_size", 16)
	rv.add_child(_weapons)

	var seed_row := HBoxContainer.new()
	rv.add_child(seed_row)
	seed_row.add_child(_label("种子（可留空）", 16, Color(0.6, 0.75, 0.9)))
	_seed_edit = LineEdit.new()
	_seed_edit.placeholder_text = "随机"
	_seed_edit.custom_minimum_size = Vector2(140, 0)
	if GameData.custom_seed >= 0:
		_seed_edit.text = str(GameData.custom_seed)
	seed_row.add_child(_seed_edit)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	seed_row.add_child(spacer)
	var set_btn := Button.new()
	set_btn.name = "SettingsButton"
	set_btn.text = "设置"
	set_btn.custom_minimum_size = Vector2(96, 0)
	set_btn.add_theme_font_size_override("font_size", 16)
	set_btn.pressed.connect(open_settings)
	seed_row.add_child(set_btn)

	_start = Button.new()
	_start.text = "进入地牢"
	_start.custom_minimum_size = Vector2(0, 52)
	_start.add_theme_font_size_override("font_size", 24)
	_start.pressed.connect(_on_start)
	rv.add_child(_start)

func _make_card(c: Dictionary) -> Button:
	var col: Color = GameData.GOOD if c.faction == "good" else GameData.EVIL
	var b := Button.new()
	b.custom_minimum_size = Vector2(104, 128)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_stylebox_override("normal", _style(col.darkened(0.45), Color(0.02, 0.03, 0.07, 0.9)))
	b.add_theme_stylebox_override("hover", _style(col, Color(0.04, 0.06, 0.12, 0.95)))
	b.add_theme_stylebox_override("pressed", _style(Color.WHITE, Color(0.05, 0.08, 0.15, 1.0), 3))
	var tr := TextureRect.new()
	tr.texture = GameData.portrait(c.id)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.position = Vector2(5, 5)
	tr.size = Vector2(94, 94)
	b.add_child(tr)
	var l := _label(c.name, 15, col.lightened(0.3))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.position = Vector2(0, 101)
	l.size = Vector2(104, 22)
	b.add_child(l)
	b.pressed.connect(func():
		Sfx.play("click", 0.0)
		_select(c.id))
	b.mouse_entered.connect(func():
		if GameData.selected_id != c.id:
			Sfx.play("tick", 0.05)
		_select(c.id))
	_cards[c.id] = b
	return b

func _weapon_line(w: Dictionary, slot: String) -> String:
	var bits := []
	if w.has("damage"):
		bits.append("伤害 %d" % w.damage)
	bits.append("冷却 %.2fs" % w.cooldown)
	return "[b]%s · %s[/b]  %s\n[color=#8fb3cc]%s[/color]" % [slot, w.name, " / ".join(bits), GameData.WEAPON_HINT[w.type]]

func _select(id: String) -> void:
	GameData.selected_id = id
	var c := GameData.get_char(id)
	var col: Color = GameData.GOOD if c.faction == "good" else GameData.EVIL
	_big.texture = GameData.portrait(id)
	_big_frame.add_theme_stylebox_override("panel", _style(col, Color.BLACK, 3))
	_name.text = c.name
	_name.add_theme_color_override("font_color", col.lightened(0.35))
	_title.text = "「%s」 · %s" % [c.title, "正义方" if c.faction == "good" else "邪恶方"]
	_title.add_theme_color_override("font_color", col)
	_stats.text = "生命 %d    移速 %d" % [c.hp, c.speed]
	var tm := GameData.touch_mode
	_weapons.text = _weapon_line(c.primary, "攻击键" if tm else "左键") + "\n\n" + _weapon_line(c.secondary, "技能键" if tm else "右键")
	for k in _cards:
		_cards[k].button_pressed = false
		_cards[k].modulate = Color.WHITE if k == id else Color(0.72, 0.72, 0.78)

func _on_start() -> void:
	var t := _seed_edit.text.strip_edges()
	GameData.custom_seed = int(t) if t.is_valid_int() else -1
	Sfx.play("start", 0.0)
	GameData.new_run()
	get_tree().change_scene_to_file("res://scenes/game.tscn")

func _update_hint(touch: bool) -> void:
	_hint.text = TOUCH_HINT if touch else KEY_HINT
	if _weapons:
		_select(GameData.selected_id)

func open_settings() -> void:
	if is_instance_valid(_settings):
		return
	Sfx.play("click", 0.0)
	_settings = SettingsPanel.new()
	_settings.closed.connect(func(): _settings = null)
	add_child(_settings)

func _unhandled_input(e: InputEvent) -> void:
	if is_instance_valid(_settings):
		return
	if e.is_action_pressed("ui_accept"):
		_on_start()
