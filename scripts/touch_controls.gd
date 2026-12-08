class_name TouchControls
extends Control
## 触屏操作层（手机 / 平板）：
##   左半屏任意位置按下 → 浮动摇杆（在手指落点出现），控制移动
##   右下大按钮 = 主武器：按住连发；按住后拖动 = 手动瞄准，不拖 = 自动瞄准最近的敌人
##   技能按钮同样可以拖动瞄准；冲刺、锁定是点按；右上角是暂停
## 只把手指状态翻译成已有的输入动作（Input.action_press），角色代码不需要知道输入来自哪里。

const JOY_RADIUS := 92.0
const JOY_DEAD := 0.18
const AIM_DEAD := 22.0          # 按钮上拖动超过这个距离（像素）才算手动瞄准

var game: Node
var aim := Vector2.ZERO          # 手动瞄准方向；为零表示交给自动瞄准
var aiming_skill := false

# 每个按钮：中心（相对右下角 / 右上角）、半径、对应动作、标签
var _buttons := {}
var _joy_finger := -1
var _joy_base := Vector2.ZERO
var _joy_knob := Vector2.ZERO
var _btn_finger := {}            # finger index -> button id
var _btn_start := {}             # button id -> 起始触点
var _move := Vector2.ZERO

func setup(g: Node) -> void:
	game = g
	name = "TouchControls"
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE   # 不挡住暂停菜单、三选一等按钮
	visible = GameData.touch_mode
	GameData.touch_mode_changed.connect(_on_mode)

func _on_mode(on: bool) -> void:
	visible = on
	if not on:
		release_all()

## 按钮布局随屏幕比例变化（手机 19.5:9 更宽，平板 4:3 更高）
func _layout() -> void:
	var s := size
	var c := GameData.faction_color(GameData.selected_id)
	var p = game.player if game else null
	var skill_name: String = p.data.secondary.name if is_instance_valid(p) else "技能"
	var atk_name: String = p.data.primary.name if is_instance_valid(p) else "攻击"
	_buttons = {
		"attack": {"pos": Vector2(s.x - 150, s.y - 150), "r": 78.0, "action": "attack", "label": atk_name, "col": c},
		"skill": {"pos": Vector2(s.x - 300, s.y - 96), "r": 54.0, "action": "skill", "label": skill_name, "col": c.lightened(0.15)},
		"dash": {"pos": Vector2(s.x - 108, s.y - 318), "r": 50.0, "action": "dash", "label": "冲刺", "col": Color(0.75, 0.85, 1.0)},
		"lock": {"pos": Vector2(s.x - 268, s.y - 248), "r": 40.0, "action": "lock_target", "label": "锁定", "col": Color(1.0, 0.9, 0.35)},
		"pause": {"pos": Vector2(s.x - 54, 54), "r": 34.0, "action": "", "label": "Ⅱ", "col": Color(0.8, 0.9, 1.0)},
	}

func active() -> bool:
	if not visible or game == null or game.over:
		return false
	if game.hud.choosing() or game.hud.is_paused_menu():
		return false
	return is_instance_valid(game.player) and not game.player.dead

func _process(_dt: float) -> void:
	if not visible:
		return
	if not active() and (_joy_finger >= 0 or not _btn_finger.is_empty()):
		release_all()
	queue_redraw()

func _input(e: InputEvent) -> void:
	if e is InputEventScreenTouch and e.pressed and not GameData.touch_mode:
		GameData.set_touch_mode(true)   # 第一次触摸就要生效，不能等下一次
	if not visible:
		return
	if e is InputEventScreenTouch:
		_touch(e as InputEventScreenTouch)
	elif e is InputEventScreenDrag:
		_drag(e as InputEventScreenDrag)

func _touch(t: InputEventScreenTouch) -> void:
	_layout()
	var pos := _to_local(t.position)
	if t.pressed:
		if not active():
			# 菜单打开时只有右上角暂停键响应（暂停菜单自己的按钮走正常 GUI 点击）
			return
		var hit := _button_at(pos)
		if hit != "":
			_press_button(t.index, hit, pos)
			get_viewport().set_input_as_handled()
		elif pos.x < size.x * 0.5 and _joy_finger < 0:
			_joy_finger = t.index
			_joy_base = pos
			_joy_knob = pos
			_set_move(Vector2.ZERO)
			get_viewport().set_input_as_handled()
	else:
		if t.index == _joy_finger:
			_joy_finger = -1
			_set_move(Vector2.ZERO)
		elif _btn_finger.has(t.index):
			_release_button(t.index)

func _drag(d: InputEventScreenDrag) -> void:
	var pos := _to_local(d.position)
	if d.index == _joy_finger:
		var v := pos - _joy_base
		# 手指拖出摇杆范围时，底座跟着走（不会“摇到头就失灵”）
		if v.length() > JOY_RADIUS:
			_joy_base = pos - v.normalized() * JOY_RADIUS
			v = pos - _joy_base
		_joy_knob = pos
		var m := v / JOY_RADIUS
		_set_move(m if m.length() > JOY_DEAD else Vector2.ZERO)
		get_viewport().set_input_as_handled()
	elif _btn_finger.has(d.index):
		var id: String = _btn_finger[d.index]
		if id == "attack" or id == "skill":
			var v2: Vector2 = pos - _btn_start[id]
			aim = v2.normalized() if v2.length() > AIM_DEAD else Vector2.ZERO
			aiming_skill = id == "skill"
		get_viewport().set_input_as_handled()

func _to_local(p: Vector2) -> Vector2:
	# 引擎已按拉伸模式把触点换算成画布坐标（基准 1280×720，expand 时随屏幕比例变宽/变高）
	return p

func _button_at(pos: Vector2) -> String:
	for id in _buttons:
		var b: Dictionary = _buttons[id]
		# 判定范围比画出来的圆大 25%，手指粗一点也能按到
		if pos.distance_to(b.pos) <= b.r * 1.25:
			return id
	return ""

func _press_button(finger: int, id: String, pos: Vector2) -> void:
	if id == "pause":
		game.hud.open_pause()
		release_all()
		return
	_btn_finger[finger] = id
	_btn_start[id] = pos
	if id == "attack" or id == "skill":
		aim = Vector2.ZERO
	Input.action_press(_buttons[id].action)

func _release_button(finger: int) -> void:
	var id: String = _btn_finger[finger]
	_btn_finger.erase(finger)
	if _buttons.has(id) and _buttons[id].action != "":
		Input.action_release(_buttons[id].action)
	if id == "attack" or id == "skill":
		aim = Vector2.ZERO

func _set_move(v: Vector2) -> void:
	_move = v
	# 用动作强度表达摇杆幅度，Input.get_vector 会自动得到模拟量
	for pair in [["move_left", -v.x], ["move_right", v.x], ["move_up", -v.y], ["move_down", v.y]]:
		if pair[1] > 0.0:
			Input.action_press(pair[0], clampf(pair[1], 0.0, 1.0))
		else:
			Input.action_release(pair[0])

func release_all() -> void:
	_joy_finger = -1
	_set_move(Vector2.ZERO)
	for f in _btn_finger.keys():
		_release_button(f)
	_btn_finger.clear()
	aim = Vector2.ZERO

func holding(id: String) -> bool:
	return _btn_finger.values().has(id)

func _draw() -> void:
	if not visible or game == null:
		return
	_layout()
	var f := ThemeDB.fallback_font
	var show_controls := active()
	# 摇杆：没按时在左下角画一个淡淡的提示位置
	if show_controls:
		var base := _joy_base if _joy_finger >= 0 else Vector2(170, size.y - 170)
		var knob := _joy_knob if _joy_finger >= 0 else base
		var a := 0.55 if _joy_finger >= 0 else 0.22
		draw_circle(base, JOY_RADIUS, Color(0.02, 0.05, 0.1, a * 0.7))
		draw_arc(base, JOY_RADIUS, 0, TAU, 48, Color(0.6, 0.85, 1.0, a), 2.5)
		var kv := knob - base
		if kv.length() > JOY_RADIUS:
			kv = kv.normalized() * JOY_RADIUS
		draw_circle(base + kv, 38, Color(0.6, 0.85, 1.0, a + 0.15))
	var p = game.player
	for id in _buttons:
		if not show_controls and id != "pause":
			continue
		if id == "pause" and (game.over or game.hud.is_paused_menu() or game.hud.choosing()):
			continue
		var b: Dictionary = _buttons[id]
		var col: Color = b.col
		var down := holding(id)
		draw_circle(b.pos, b.r, Color(0.02, 0.04, 0.09, 0.62 if down else 0.45))
		draw_arc(b.pos, b.r, 0, TAU, 48, Color(col.r, col.g, col.b, 0.95 if down else 0.7), 4.0 if down else 2.5)
		# 冷却遮罩
		var ratio := 0.0
		if is_instance_valid(p):
			match id:
				"skill": ratio = p.cooldown_ratio("skill")
				"dash": ratio = p.cooldown_ratio("dash")
		if ratio > 0.0:
			draw_arc(b.pos, b.r - 7, -PI / 2, -PI / 2 + TAU * ratio, 40, Color(0.4, 0.45, 0.55, 0.8), 8)
		if id == "lock" and is_instance_valid(p) and p.lock_on:
			draw_circle(b.pos, b.r - 8, Color(col.r, col.g, col.b, 0.35))
		var fs := 26 if id == "pause" else (20 if b.r > 60 else 16)
		var txt: String = b.label
		var tw := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string_outline(f, b.pos + Vector2(-tw / 2, fs * 0.35), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, 0.8))
		draw_string(f, b.pos + Vector2(-tw / 2, fs * 0.35), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.95))
	# 手动瞄准时，从按钮画出方向指示
	if show_controls and aim != Vector2.ZERO:
		var src: Vector2 = _buttons["skill" if aiming_skill else "attack"].pos
		draw_line(src, src + aim * 110.0, Color(1, 1, 1, 0.7), 4.0)
