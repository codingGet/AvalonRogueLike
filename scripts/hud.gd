class_name Hud
extends CanvasLayer
## HUD：头像血条、资源胶囊、冷却圆环、临时提示、升级三选一与结算。

var game: Node
var _portrait_frame: Panel
var _portrait: TextureRect
var _bars: Control
var _info: Label
var _toggles: Label
var _msg: Label
var _msg_t := 0.0
var _achievement: Label
var _achievement_queue: Array[String] = []
var _achievement_t := 0.0
var _choice_opened_ms := 0
var _choice: Control
var _end: Control
var _pause: Control      # 暂停菜单（Esc）
var _confirm: Control    # “确定放弃本局？”那一行
var _settings: Control   # 从暂停菜单打开的设置面板
var touch: TouchControls  # 手机 / 平板触屏操作层
var _help: Label
var _text_scale := 0.0
var _fps: Label
var _hint_age := 0.0
var _toggle_t := 0.0
var _hp_trail := 1.0
var _hp_last := 1.0
var _hp_delay := 0.0
var _pulse := 0.0
var _health_frame: StyleBoxFlat
var _health_fill: GradientTexture2D
var _capsule: StyleBoxFlat
var _coin_icon := preload("res://assets/props/coin.png")
var _resources: Control
const COOLDOWN_SLOTS := ["skill", "dash"]

func setup(g: Node) -> void:
	game = g
	_health_frame = UiTheme.box(GameData.faction_color(GameData.selected_id), Color(0.01, 0.025, 0.055), 2, 5)
	_health_frame.set_content_margin_all(0)
	var gradient := Gradient.new()
	var faction := GameData.faction_color(GameData.selected_id)
	gradient.colors = PackedColorArray([faction.darkened(0.55), faction, faction.lightened(0.4)])
	_health_fill = GradientTexture2D.new()
	_health_fill.gradient = gradient
	_health_fill.width = 300
	_health_fill.height = 18
	_capsule = UiTheme.box(Color(UiTheme.CYAN, 0.3), UiTheme.INK, 1, 2)
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	var c := GameData.faction_color(GameData.selected_id)

	_portrait_frame = Panel.new()
	_portrait_frame.position = Vector2(16, 16)
	_portrait_frame.size = Vector2(84, 84)
	_portrait_frame.add_theme_stylebox_override("panel", _box(c, Color.BLACK, 3))
	add_child(_portrait_frame)
	_portrait = TextureRect.new()
	_portrait.texture = GameData.portrait(GameData.selected_id)
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_portrait.position = Vector2(3, 3)
	_portrait.size = Vector2(78, 78)
	_portrait_frame.add_child(_portrait)

	_bars = Control.new()
	_bars.position = Vector2(110, 18)
	_bars.size = Vector2(320, 90)
	_bars.draw.connect(_draw_bars)
	add_child(_bars)

	_info = _label("", 16, Color(0.75, 0.86, 0.96))
	_info.position = Vector2(16, 108)
	add_child(_info)
	_resources = Control.new()
	_resources.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_resources.draw.connect(_draw_resources)
	add_child(_resources)

	_toggles = _label("", 14, Color(0.7, 0.8, 0.9))
	_toggles.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_toggles.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_toggles.position = Vector2(-300, 14)
	_toggles.size = Vector2(284, 120)
	_toggles.visible = false
	add_child(_toggles)

	_msg = _label("", 30, Color(1, 1, 1))
	_msg.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_msg.position = Vector2(-400, 150)
	_msg.size = Vector2(800, 50)
	_msg.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	_msg.add_theme_constant_override("outline_size", 6)
	add_child(_msg)
	_achievement = _label("", 20, Color(1.0, 0.85, 0.3))
	_achievement.position = Vector2(16, 250)
	add_child(_achievement)
	Progress.achievement_earned.connect(func(title: String, reward: int):
		_achievement_queue.append("成就达成：%s · +%d 圣杯碎片" % [title, reward]))

	_help = _label("WASD 移动  左键 主武器  右键 技能  空格 冲刺  Q 锁敌  E 交互  Esc 暂停", 14, Color(0.5, 0.62, 0.75))
	_help.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_help.position = Vector2(16, -30)
	add_child(_help)

	touch = TouchControls.new()
	add_child(touch)
	touch.setup(game)
	_fps = _label("", 16, GameData.GOOD)
	_fps.position = Vector2(16, 180)
	add_child(_fps)

func _box(border: Color, bg: Color, w := 2) -> StyleBoxFlat:
	return UiTheme.box(border, bg, w, 6)

func _label(t: String, size_px: int, col: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.set_meta("base_font_size", size_px)
	l.add_theme_font_size_override("font_size", int(round(size_px * TouchUi.font_scale(get_viewport()))))
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 4)
	return l

func flash_message(t: String, dur := 1.6) -> void:
	_msg.text = t
	_msg_t = dur
	_msg.modulate.a = 1.0

func _process(dt: float) -> void:
	if not get_tree().paused:
		_hint_age += dt / maxf(Engine.time_scale, 0.0001)
		_pulse += dt
	_toggle_t = maxf(0.0, _toggle_t - dt / maxf(Engine.time_scale, 0.0001))
	var text_scale := TouchUi.font_scale(get_viewport())
	if not is_equal_approx(_text_scale, text_scale):
		_text_scale = text_scale
		for label in [_info, _msg, _achievement, _fps]:
			label.add_theme_font_size_override("font_size", int(round(label.get_meta("base_font_size") * text_scale)))
	var safe := TouchUi.safe_rect(get_viewport())
	_portrait_frame.position = safe.position + Vector2(16, 16)
	_bars.position = safe.position + Vector2(110, 18)
	_info.position = safe.position + Vector2(16, 108)
	_resources.position = safe.position + Vector2(16, 180)
	_resources.queue_redraw()
	_fps.position = safe.position + Vector2(16, 218)
	_fps.visible = Settings.show_fps
	_fps.text = "帧率：%d" % Engine.get_frames_per_second()
	_achievement_t -= dt
	if _achievement_t <= 0:
		_achievement.text = "" if _achievement_queue.is_empty() else _achievement_queue.pop_front()
		_achievement_t = 3.0 if _achievement.text != "" else 0.0
	_bars.queue_redraw()
	if _msg_t > 0.0:
		_msg_t -= dt / maxf(Engine.time_scale, 0.0001)
		_msg.modulate.a = clampf(_msg_t / 0.4, 0.0, 1.0)
	var p = game.player
	if is_instance_valid(p):
		var c := GameData.get_char(GameData.selected_id)
		_info.text = "%s「%s」  第 %d/%d 层  敌人 %d  击杀 %d" % [c.name, c.title, game.floor_n, GameData.FLOORS, game.enemies_alive, p.kills]
		var hp_ratio := clampf(p.hp / float(p.max_hp), 0.0, 1.0)
		if hp_ratio < _hp_last:
			_hp_delay = 0.35
		_hp_last = hp_ratio
		_health_frame.border_color = Color(GameData.EVIL, 0.55 + 0.35 * sin(_pulse * 4.0)) if hp_ratio < 0.3 else GameData.faction_color(GameData.selected_id)
		_health_frame.shadow_color = Color(_health_frame.border_color, 0.25)
		_hp_delay = maxf(0.0, _hp_delay - dt)
		if hp_ratio >= _hp_trail:
			_hp_trail = hp_ratio
		elif _hp_delay <= 0.0 and not get_tree().paused:
			_hp_trail = move_toward(_hp_trail, hp_ratio, dt * 0.35)
		var event: RoomEvent = game.nearby_event()
		if event and not GameData.touch_mode:
			_info.text += "\nE 交互 · " + RoomEvent.NAMES[event.kind]
	# 触屏时键盘提示和 F 键开关都没用，藏起来给按钮让位
	_help.modulate.a = clampf((9.0 - _hint_age), 0.0, 1.0)
	_help.visible = not GameData.touch_mode and _hint_age < 9.0
	_toggles.modulate.a = clampf(_toggle_t / 0.6, 0.0, 1.0)
	_toggles.visible = not GameData.touch_mode and _toggle_t > 0.0
	var t := GameData.toggles
	_toggles.text = "F1 A* 寻路 AI：%s\nF2 动作手感：%s\nF3 冷月光影：%s\nF5 显示寻路线：%s\nF6 声音：%s" % [
		_on(t.ai), _on(t.feel), _on(t.shader and Settings.quality != 2), _on(t.debug_path), _on(not Sfx.muted)]

func _on(v: bool) -> String:
	return "开" if v else "关"

func _draw_bars() -> void:
	var p = game.player
	if not is_instance_valid(p):
		return
	var c := GameData.faction_color(GameData.selected_id)
	var f := _info.get_theme_font("font")
	var fs := int(round(14 * TouchUi.font_scale(get_viewport())))
	# 金属底座、渐变能量与受伤后的白色残血拖尾。
	var w := 300.0
	var hp_ratio := clampf(p.hp / float(p.max_hp), 0.0, 1.0)
	_bars.draw_style_box(_health_frame, Rect2(-3, 3, w + 6, 24))
	_bars.draw_rect(Rect2(0, 6, w * _hp_trail, 18), Color(0.9, 0.96, 1.0, 0.7))
	if hp_ratio > 0:
		_bars.draw_texture_rect(_health_fill, Rect2(0, 6, w * hp_ratio, 18), false)
	_bars.draw_line(Vector2(1, 7), Vector2(w - 1, 7), Color(0.8, 0.94, 1.0, 0.35), 1.0)
	_bars.draw_string(f, Vector2(8, 21), "%d / %d" % [p.hp, p.max_hp], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
	# 外圈始终保留底轨，就绪时柔光点亮，冷却时用圆弧显示恢复进度。
	var tm := GameData.touch_mode
	var titles := [str(p.data.secondary.name), "冲刺"]
	for i in COOLDOWN_SLOTS.size():
		var center := Vector2(22 + i * 150, 57)
		var ratio: float = p.cooldown_ratio(COOLDOWN_SLOTS[i])
		if ratio <= 0.0:
			_bars.draw_circle(center, 23, Color(c, 0.07))
			_bars.draw_arc(center, 19, 0, TAU, 48, Color(c, 0.2), 6, true)
		_bars.draw_circle(center, 17, UiTheme.INK)
		_bars.draw_arc(center, 18, 0, TAU, 48, Color(c, 0.2), 3, true)
		if ratio < 1.0:
			_bars.draw_arc(center, 18, -PI / 2, -PI / 2 + TAU * (1.0 - ratio), 48, c if ratio <= 0.0 else Color(c, 0.7), 3, true)
		var glyph: String = titles[i].substr(0, 1)
		var tw := f.get_string_size(glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		_bars.draw_string(f, center + Vector2(-tw * 0.5, 5), glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c.lightened(0.4))
		var caption: String = titles[i] if tm else (["右键 · ", "空格 · "][i] + titles[i])
		_bars.draw_string(f, center + Vector2(26, 5), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UiTheme.TEXT)
	if p.lock_on:
		_bars.draw_string(f, Vector2(0, 86), "Q 锁定中", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 0.9, 0.3))
	# Boss 血条
	var boss = game.boss
	if is_instance_valid(boss) and not boss.dead:
		var vw: float = _bars.get_viewport_rect().size.x
		var bw := 560.0
		var vh: float = _bars.get_viewport_rect().size.y
		if GameData.touch_mode:
			bw = minf(bw, vw - 760.0)   # 让出左右两侧的摇杆和按钮
		var org := Vector2((vw - bw) * 0.5, (vh - 80.0) if not GameData.touch_mode else 92.0) - _bars.position
		_bars.draw_string(f, org + Vector2(0, -6), boss.kind.name + "「叛逆之子」", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, GameData.EVIL.lightened(0.3))
		_bars.draw_rect(Rect2(org, Vector2(bw, 14)), Color(0, 0, 0, 0.75))
		_bars.draw_rect(Rect2(org, Vector2(bw * boss.hp / float(boss.max_hp), 14)), GameData.EVIL)
		_bars.draw_rect(Rect2(org, Vector2(bw, 14)), GameData.EVIL.lightened(0.4), false, 1.5)

## 升级三选一
func show_choices(options: Array, on_pick: Callable) -> void:
	_clear_choice()
	_choice = _panel_root()
	_choice_opened_ms = Time.get_ticks_msec()
	var v := _choice.get_child(0).get_child(0) as VBoxContainer
	v.add_child(_label("选择一项圆桌赐福", 28, Color(0.85, 0.97, 1.0)))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	v.add_child(row)
	var c := GameData.faction_color(GameData.selected_id)
	for i in options.size():
		var o: Dictionary = options[i]
		var b := Button.new()
		b.custom_minimum_size = Vector2(310, 220)
		var links: Array[String] = game.player.synergies(o.id)
		var existing: Array[String] = game.player.synergies()
		var preview := "暂无联动"
		if not links.is_empty():
			preview = ("已有联动：" if links == existing else "触发联动：") + "、".join(links)
		b.text = "\n%s · 等级 %d\n\n%s\n\n%s\n[%d]" % [ "稀有" if o.id in ["sword", "fire", "blood", "thunder", "frost", "orbit", "parry", "swift"] else "普通", game.player.blessing_level(o.id) + 1, o.desc, preview, i + 1]
		b.add_theme_font_size_override("font_size", int(round(16 * TouchUi.font_scale(get_viewport()))))
		b.add_theme_stylebox_override("normal", _box(c.darkened(0.3), Color(0.03, 0.05, 0.1, 0.95)))
		b.add_theme_stylebox_override("hover", _box(c, Color(0.06, 0.09, 0.16, 1.0), 3))
		b.add_theme_stylebox_override("pressed", _box(Color.WHITE, Color(0.06, 0.09, 0.16, 1.0), 3))
		b.mouse_entered.connect(func(): Sfx.play("tick", 0.05))
		b.pressed.connect(func():
			if Time.get_ticks_msec() - _choice_opened_ms < 350:
				return
			_clear_choice()
			on_pick.call(o))
		row.add_child(b)
		var heading := _label(o.name, 24, c.lightened(0.35))
		heading.name = "CardTitle"
		heading.mouse_filter = Control.MOUSE_FILTER_IGNORE
		heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		heading.set_anchors_preset(Control.PRESET_TOP_WIDE)
		heading.offset_left = 12
		heading.offset_right = -12
		heading.offset_top = 12
		b.add_child(heading)
		b.add_theme_color_override("font_color", UiTheme.MUTED.lightened(0.3))
	add_child(_choice)

func _panel_root() -> Control:
	var root := ColorRect.new()
	root.color = Color(0.005, 0.01, 0.03, 0.82)
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 20)
	center.add_child(v)
	var backing := UiTheme.box(Color(GameData.faction_color(GameData.selected_id), 0.5), UiTheme.INK, 1, 10)
	v.draw.connect(func(): v.draw_style_box(backing, Rect2(Vector2(-24, -24), v.size + Vector2(48, 48))))
	return root

func _clear_choice() -> void:
	if is_instance_valid(_choice):
		_choice.queue_free()
	_choice = null

func choosing() -> bool:
	return is_instance_valid(_choice)

## 调试开关提示按真实时间计时，不消费原有 F 键输入。
func _input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo:
		var key: int = e.physical_keycode if e.physical_keycode != 0 else e.keycode
		if key >= KEY_F1 and key <= KEY_F6:
			_toggle_t = 4.0

func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("menu"):
		get_viewport().set_input_as_handled()
		on_menu_key()
		return
	if choosing() and e is InputEventKey and e.pressed:
		var idx := [KEY_1, KEY_2, KEY_3].find(e.physical_keycode)
		if idx >= 0:
			var row := _choice.get_child(0).get_child(0).get_child(1)
			if idx < row.get_child_count():
				row.get_child(idx).emit_signal("pressed")

## ---- 暂停菜单 ----
## Esc 的行为按当前状态分流：结算页→回选人；三选一时不响应；菜单开着→关确认/继续；游戏中→暂停
func on_menu_key() -> void:
	if is_instance_valid(_settings):
		return   # 设置面板自己处理 Esc
	if game.over:
		go_to_menu()
	elif choosing():
		return
	elif is_paused_menu():
		if is_instance_valid(_confirm):
			_close_confirm()
		else:
			resume()
	else:
		open_pause()

func is_paused_menu() -> bool:
	return is_instance_valid(_pause)

func open_pause() -> void:
	if is_paused_menu() or game.over or choosing():
		return
	get_tree().paused = true
	Fx.refresh_time()
	Sfx.play("click", 0.0)
	_pause = _panel_root()
	_pause.name = "PauseMenu"
	var v := _pause.get_child(0).get_child(0) as VBoxContainer
	var title := _label("暂停", 40, Color(0.85, 0.97, 1.0))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var sub := _label("种子 %d · 第 %d/%d 层" % [GameData.run_seed, game.floor_n, GameData.FLOORS], 16, Color(0.6, 0.75, 0.9))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	var first := _menu_button(v, "Resume", "继续", resume)
	_menu_button(v, "Settings", "设置", open_settings)
	_menu_button(v, "Abandon", "放弃本局", _ask_abandon)
	add_child(_pause)
	first.grab_focus()   # 手柄 / 键盘也能直接确认

func _menu_button(parent: Control, node_name: String, text: String, cb: Callable) -> Button:
	var c := GameData.faction_color(GameData.selected_id)
	var b := Button.new()
	b.name = node_name
	b.text = text
	b.custom_minimum_size = Vector2(300, 48)
	b.add_theme_font_size_override("font_size", 22)
	b.add_theme_stylebox_override("normal", _box(c.darkened(0.35), Color(0.03, 0.05, 0.1, 0.95)))
	b.add_theme_stylebox_override("hover", _box(c, Color(0.06, 0.09, 0.16, 1.0), 3))
	b.add_theme_stylebox_override("focus", _box(c.lightened(0.2), Color(0.06, 0.09, 0.16, 1.0), 3))
	b.add_theme_stylebox_override("pressed", _box(Color.WHITE, Color(0.06, 0.09, 0.16, 1.0), 3))
	b.mouse_entered.connect(func(): Sfx.play("tick", 0.05))
	b.pressed.connect(cb)
	parent.add_child(b)
	return b

func resume() -> void:
	if not is_paused_menu():
		return
	_pause.queue_free()
	_pause = null
	_confirm = null
	get_tree().paused = false
	Fx.refresh_time()
	Sfx.play("click", 0.0)

func open_settings() -> void:
	if is_instance_valid(_settings):
		return
	Sfx.play("click", 0.0)
	_pause.visible = false
	_settings = SettingsPanel.new()
	_settings.closed.connect(func():
		_settings = null
		if is_paused_menu():
			_pause.visible = true
			(_pause.find_child("Settings", true, false) as Button).grab_focus())
	add_child(_settings)

func settings_panel() -> Control:
	return _settings

## 放弃本局要二次确认，防止误按把一局打没
func _ask_abandon() -> void:
	if is_instance_valid(_confirm):
		return
	Sfx.play("warn", 0.0)
	var v := _pause.get_child(0).get_child(0) as VBoxContainer
	_confirm = VBoxContainer.new()
	_confirm.name = "Confirm"
	_confirm.add_theme_constant_override("separation", 10)
	var q := _label("确定放弃本局？进度不会保存。", 18, GameData.EVIL.lightened(0.3))
	q.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_confirm.add_child(q)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	_confirm.add_child(row)
	var yes := Button.new()
	yes.name = "Yes"
	yes.text = "放弃"
	yes.custom_minimum_size = Vector2(140, 42)
	yes.add_theme_font_size_override("font_size", 20)
	yes.add_theme_stylebox_override("normal", _box(GameData.EVIL, Color(0.1, 0.02, 0.04, 0.95)))
	yes.add_theme_stylebox_override("hover", _box(GameData.EVIL.lightened(0.3), Color(0.16, 0.03, 0.06, 1.0), 3))
	yes.pressed.connect(go_to_menu)
	row.add_child(yes)
	var no := Button.new()
	no.name = "No"
	no.text = "取消"
	no.custom_minimum_size = Vector2(140, 42)
	no.add_theme_font_size_override("font_size", 20)
	no.pressed.connect(_close_confirm)
	row.add_child(no)
	v.add_child(_confirm)
	no.grab_focus()   # 默认焦点在“取消”，回车不会误放弃

func _close_confirm() -> void:
	if is_instance_valid(_confirm):
		_confirm.queue_free()
	_confirm = null
	Sfx.play("click", 0.0)
	if is_paused_menu():
		(_pause.find_child("Abandon", true, false) as Button).grab_focus()

func go_to_menu() -> void:
	get_tree().paused = false
	Fx.reset_time()
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")

## 切到别的窗口时自动暂停，回来不会发现角色已经被围死
var auto_pause := true   # 窗口模式的自动测试会关掉：测试窗口没焦点也要继续跑

func _notification(what: int) -> void:
	if (what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED) and auto_pause and game != null and not DisplayServer.get_name() == "headless":
		open_pause()

## 结算
func show_end(victory: bool, lines: String) -> void:
	if is_instance_valid(_end):
		_end.queue_free()
	_end = _panel_root()
	var v := _end.get_child(0).get_child(0) as VBoxContainer
	var title := _label("圣杯归来 · 通关！" if victory else "阵亡", 48, GameData.GOOD if victory else GameData.EVIL)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var body := _label(lines, 20, Color(0.85, 0.9, 1.0))
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(body)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	v.add_child(row)
	var again := _menu_button(row, "Again", "再来一局（R）", game.restart_run)
	again.custom_minimum_size = Vector2(240, 56)
	var back := _menu_button(row, "Back", "返回选人（Esc）", go_to_menu)
	back.custom_minimum_size = Vector2(240, 56)
	add_child(_end)
	again.grab_focus()

## 商店复用选择遮罩；购买后留在商店，关闭才恢复战斗。
func show_shop(shop: RoomEvent) -> void:
	_clear_choice()
	get_tree().paused = true
	_choice = _panel_root()
	var v := _choice.get_child(0).get_child(0) as VBoxContainer
	v.add_child(_label("霓虹商店 · 金币 %d" % game.coins, 28, Color.CYAN))
	var row := HBoxContainer.new()
	v.add_child(row)
	for i in 3:
		var b := Button.new()
		b.custom_minimum_size = Vector2(260, 120)
		b.text = "%s\n%d 金币%s" % [["回复 40% 生命", "随机赐福", "备用冲刺充能 +1"][i], shop.price(i), "（售罄）" if shop.sold.has(i) else ""]
		b.disabled = shop.sold.has(i) or game.coins < shop.price(i)
		b.pressed.connect(func():
			if shop.buy(i):
				show_shop(shop))
		row.add_child(b)
	var close := Button.new()
	close.text = "离开商店"
	close.custom_minimum_size = Vector2(260, 48)
	close.pressed.connect(func():
		_clear_choice()
		get_tree().paused = false)
	v.add_child(close)
	add_child(_choice)

## 紧凑资源胶囊；种子仅保留在暂停菜单。
func _draw_resources() -> void:
	var p = game.player
	if not is_instance_valid(p):
		return
	var f := _info.get_theme_font("font")
	var fs := _info.get_theme_font_size("font_size")
	var values := [str(game.coins), str(p.dash_charges), GameData.mode_name()]
	var x := 0.0
	for i in 3:
		var text: String = values[i]
		var width := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 46
		_resources.draw_style_box(_capsule, Rect2(x, -22, width, 30))
		if i == 0:
			_resources.draw_texture_rect(_coin_icon, Rect2(x + 7, -19, 24, 24), false)
		elif i == 1:
			_resources.draw_polyline(PackedVector2Array([Vector2(x + 20, -16), Vector2(x + 13, -7), Vector2(x + 23, -7), Vector2(x + 16, 2)]), UiTheme.CYAN, 2, true)
		else:
			_resources.draw_arc(Vector2(x + 18, -7), 6, 0, TAU, 16, Color.GOLD, 1.5, true)
		_resources.draw_string(f, Vector2(x + 34, -1), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UiTheme.TEXT)
		x += width + 8