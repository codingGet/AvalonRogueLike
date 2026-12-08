extends Node
## 触屏流程测试（注入真实的 InputEventScreenTouch / ScreenDrag）：
##   godot --path . res://scenes/game.tscn -- --char=arthur --seed=42 --touchtest
## 可加 --resolution 2340x1080（手机）或 2048x1536（平板）检查不同比例下的布局。
## 若系统自动缩小窗口，在 -- 后同时加 --touch-resolution=2048x1536，强制校验实际尺寸。

var _fails: Array[String] = []
var _feedback_completed := false

func _check(cond: bool, what: String) -> void:
	print("  [%s] %s" % ["OK" if cond else "FAIL", what])
	if not cond:
		_fails.append(what)

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout

## 测试给的是画布坐标；注入前换算成窗口像素（引擎会再按拉伸换算回来）
func _screen(p: Vector2) -> Vector2:
	return get_viewport().get_screen_transform() * p

func _touch(i: int, p: Vector2, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = i
	e.position = _screen(p)
	e.pressed = down
	Input.parse_input_event(e)

func _drag(i: int, p: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = i
	e.position = _screen(p)
	Input.parse_input_event(e)

func _ready() -> void:
	_run()

func _run() -> void:
	await _wait(1.2)
	# 启动器会把超出显示器高度的窗口缩小；测试显式恢复请求尺寸。
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--touch-resolution="):
			var parts := arg.trim_prefix("--touch-resolution=").split("x")
			if parts.size() == 2:
				var requested := Vector2i(int(parts[0]), int(parts[1]))
				get_window().min_size = requested
				get_window().size = requested
				await _wait(0.1)
				_check(DisplayServer.window_get_size() == requested, "窗口保持请求的精确触屏测试分辨率")
	var game := get_tree().current_scene
	var hud = game.hud
	var tc: TouchControls = hud.touch
	var p = game.player
	var saved_touch := {}
	for key in ["vibration", "button_size", "button_opacity", "left_handed", "auto_attack", "joy_deadzone"]:
		saved_touch[key] = Settings.get(key)
	Settings.button_size = 1.0
	Settings.button_opacity = 1.0
	Settings.left_handed = false
	Settings.auto_attack = false
	Settings.joy_deadzone = 0.18
	p.invuln = 999.0
	hud.auto_pause = false   # 窗口模式跑测试时窗口可能没焦点，别让游戏自动暂停
	if get_tree().paused:
		hud.resume()
	var vs := get_viewport().get_visible_rect().size
	print("TOUCHTEST start  canvas=", vs, " window=", DisplayServer.window_get_size())

	# 1. 第一次触摸自动进入触屏模式
	_check(not GameData.touch_mode, "初始为键鼠模式")
	_touch(0, Vector2(220, vs.y - 200), true)
	await _wait(0.05)
	_check(GameData.touch_mode and tc.visible, "第一次触摸切换到触屏模式，按钮出现")
	# 手机浏览器触摸后补发的兼容鼠标移动（真鼠标设备号、跳跃很大）不能把触屏模式关掉
	var compat := InputEventMouseMotion.new()
	compat.position = _screen(Vector2(600, 300))
	compat.global_position = compat.position
	compat.relative = Vector2(300, -120)
	Input.parse_input_event(compat)
	await _wait(0.05)
	_check(GameData.touch_mode and tc.visible and tc._joy_finger == 0, "触摸后的兼容鼠标事件不关闭触屏、不松开摇杆")
	# 注入触屏阶段锁定设备模式，避免系统调整窗口产生的桌面鼠标移动打断测试。
	GameData.set_process_input(false)
	var has_mouse := false
	for ev in InputMap.action_get_events("attack"):
		has_mouse = has_mouse or ev is InputEventMouseButton
	_check(not has_mouse, "触屏模式下拿掉鼠标左键→攻击的绑定")
	_check(not hud._help.visible and not hud._toggles.visible, "隐藏键盘提示和 F 键开关")

	# 2. 浮动摇杆：在落点出现，向右拖 → 角色向右走
	_check(tc._joy_finger == 0, "左半屏按下生成摇杆")
	var x0: float = p.global_position.x
	_drag(0, Vector2(220 + 80, vs.y - 200))
	await _wait(0.05)
	var mv := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	_check(mv.x > 0.7 and absf(mv.y) < 0.1, "摇杆右拖得到向右的模拟量 %s" % str(mv))
	_check(not Input.is_action_pressed("attack"), "左半屏的触摸不会误触发攻击")
	await _wait(0.5)
	_check(p.global_position.x > x0 + 20.0 or p.get_real_velocity().x > 0.0 or game.is_solid_world(p.global_position + Vector2(30, 0)), "角色向右移动（或被墙挡住）")
	# 拖出半径：底座跟随，仍然满量
	_drag(0, Vector2(220 + 300, vs.y - 200))
	await _wait(0.05)
	_check(Input.get_vector("move_left", "move_right", "move_up", "move_down").x > 0.95 and tc._joy_base.x > 300.0, "拖出半径时底座跟随手指")

	# 3. 多点触控：摇杆按住的同时按攻击键
	tc._layout()
	var atk: Vector2 = tc._buttons["attack"].pos
	_check(atk.x > vs.x * 0.6 and atk.y > vs.y * 0.6 and atk.x < vs.x and atk.y < vs.y, "攻击键在右下角且在屏幕内 %s" % str(atk))
	p.cd_primary = 0.0
	_touch(1, atk, true)
	await _wait(0.1)
	_check(Input.is_action_pressed("attack") and tc._joy_finger == 0, "多指：移动的同时按住攻击")
	_check(p.cd_primary > 0.0, "按住攻击键会出招")
	# 拖动 = 手动瞄准（向左上）
	_drag(1, atk + Vector2(-60, -60))
	await _wait(0.1)
	_check(tc.aim.dot(Vector2(-1, -1).normalized()) > 0.95 and p.aim_dir.dot(Vector2(-1, -1).normalized()) > 0.95, "攻击键上拖动手动瞄准 aim=%s" % str(p.aim_dir))
	var world_line: PackedVector2Array = p.touch_aim_line()
	_check(world_line.size() == 2 and world_line[0].is_equal_approx(p.hit_center()) and (world_line[1] - world_line[0]).normalized().dot(tc.aim) > 0.99, "手动瞄准线从角色身上出发且方向正确")
	_touch(1, atk + Vector2(-60, -60), false)
	_touch(0, Vector2(520, vs.y - 200), false)
	await _wait(0.05)
	_check(not Input.is_action_pressed("attack") and Input.get_vector("move_left", "move_right", "move_up", "move_down") == Vector2.ZERO, "抬起手指后全部释放")

	# 4. 自动瞄准：把一个敌人放到玩家正下方，按住攻击不拖
	var target: Node2D = null
	for e in get_tree().get_nodes_in_group("enemies"):
		if not e.dead:
			target = e
			break
	if target:
		var spot: Vector2 = p.global_position + Vector2(0, 110)
		if not game.is_solid_world(spot) and game.line_of_sight(p.global_position, spot):
			target.global_position = spot
			target.set_physics_process(false)
			_touch(1, atk, true)
			await _wait(0.12)
			_check(p.aim_dir.y > 0.8, "按住不拖时自动瞄准最近的敌人 aim=%s" % str(p.aim_dir))
			_check(p.touch_feedback_target() == target, "自动瞄准圈对应实际目标敌人脚下")
			_touch(1, atk, false)
			target.set_physics_process(true)
	# 5. 冲刺 / 锁定
	p.cd_dash = 0.0
	_touch(2, tc._buttons["dash"].pos + Vector2(30, 20), true)   # 偏离圆心也能按到
	await _wait(0.4)   # 覆盖攻击取消缓冲及命中顿帧
	_touch(2, tc._buttons["dash"].pos, false)
	_check(p.cd_dash > 0.0, "冲刺键（含扩大判定范围）")

	# 5b. 移动中同时攻击 + 冲刺
	var dash_pos: Vector2 = tc._buttons["dash"].pos
	var jy := vs.y - 200
	await _wait(0.6)
	p.cd_dash = 0.0
	p.cd_primary = 0.0
	_touch(0, Vector2(220, jy), true)
	_drag(0, Vector2(300, jy))
	_touch(1, atk, true)
	await _wait(0.1)
	_touch(2, dash_pos, true)
	await _wait(0.4)   # 前半段缓冲结束后仍保留摇杆和攻击输入
	_touch(2, dash_pos, false)
	_check(Input.get_vector("move_left", "move_right", "move_up", "move_down").x > 0.7 and Input.is_action_pressed("attack") and p.cd_dash > 0.0 and p.cd_primary > 0.0,
		"三指：摇杆移动 + 按住攻击 + 点冲刺同时生效")
	# 右手一根手指：按住攻击滑到冲刺键 → 冲刺，攻击不断
	await _wait(0.6)
	p.cd_dash = 0.0
	_drag(1, (atk + dash_pos) * 0.5)
	_drag(1, dash_pos)
	await _wait(0.4)   # 近战前半段最多缓冲 0.15 秒，到可取消帧才冲刺
	_check(p.cd_dash > 0.0 and Input.is_action_pressed("attack"), "按住攻击滑到冲刺键：缓冲后冲刺且保持攻击输入")
	await _wait(0.6)
	var cd_before: float = p.cd_dash
	_drag(1, dash_pos + Vector2(5, 5))
	await _wait(0.05)
	_check(p.cd_dash <= cd_before, "停在冲刺键上不会重复冲刺")
	_touch(1, dash_pos, false)
	_touch(0, Vector2(300, jy), false)
	await _wait(0.05)
	# 左手双击：点一下再按住 → 朝刚才的方向冲刺，第二下接着当摇杆
	p.cd_dash = 0.0
	_touch(0, Vector2(220, jy), true)
	await _wait(0.05)
	_touch(0, Vector2(220, jy), false)
	await _wait(0.08)
	_touch(0, Vector2(220, jy), true)
	await _wait(0.06)
	_check(p.cd_dash > 0.0 and p._dash_dir.x > 0.9 and tc._joy_finger == 0, "左半屏双击冲刺（方向=上次移动方向 %s），第二下仍是摇杆" % str(p._dash_dir))
	_touch(0, Vector2(220, jy), false)
	# 慢慢重新按（不是双击）不冲刺
	await _wait(0.6)
	p.cd_dash = 0.0
	_touch(0, Vector2(220, jy), true)
	await _wait(0.4)
	_touch(0, Vector2(220, jy), false)
	await _wait(0.1)
	_touch(0, Vector2(220, jy), true)
	await _wait(0.06)
	_check(p.cd_dash <= 0.0, "按住久了再按不算双击，不会误冲刺")
	_touch(0, Vector2(220, jy), false)
	# 自动攻击开关：敌人进入射程自动出招
	var old_auto: bool = Settings.auto_attack
	_touch(4, tc._buttons["auto"].pos, true)
	_touch(4, tc._buttons["auto"].pos, false)
	await _wait(0.05)
	_check(Settings.auto_attack != old_auto, "右上「自动」键切换自动攻击")
	Settings.auto_attack = true
	target = null
	for e in get_tree().get_nodes_in_group("enemies"):
		if not e.dead:
			target = e
			break
	_check(target != null, "场上还有敌人可用来测自动攻击")
	if target:
		# 固定战斗夹具，避免前面的冲刺把玩家留在墙边、或其他敌人抢走最近目标。
		tc.release_all()
		p._dash_t = 0.0
		p.knock_vel = Vector2.ZERO
		p.lock_on = false
		p.global_position = game.cell_center(game.gen.rooms[game.gen.start_room].get_center())
		game.cam.snap_to(p.global_position)
		var others := []
		for enemy in get_tree().get_nodes_in_group("enemies"):
			if enemy != target:
				others.append([enemy, enemy.global_position, enemy.is_physics_processing()])
				enemy.set_physics_process(false)
				enemy.global_position = p.global_position + Vector2(2000, 2000)
		var off := Vector2(0, 70)
		for o in [Vector2(0, 70), Vector2(70, 0), Vector2(-70, 0), Vector2(0, -70)]:
			if not game.is_solid_world(p.global_position + o) and game.line_of_sight(p.hit_center(), p.hit_center() + o):
				off = o
				break
		target.global_position = p.global_position + off
		target.set_physics_process(false)
		# 高文重斩可一击杀死普通敌人；保留目标以观察出招后的瞄准方向。
		var target_hp: int = target.hp
		target.hp = 10000
		p.cd_primary = 0.0
		p._auto_scan = 0.0
		await _wait(0.12)
		_check(p.cd_primary > 0.0 and not Input.is_action_pressed("attack") and p.aim_dir.dot(off.normalized()) > 0.8, "自动攻击：没按攻击键也朝射程内的敌人出招")
		_check(p.touch_feedback_target() == target, "自动攻击时目标瞄准圈跟随被攻击敌人")
		target.hp = target_hp
		target.set_physics_process(true)
		for saved in others:
			if is_instance_valid(saved[0]):
				saved[0].global_position = saved[1]
				saved[0].set_physics_process(saved[2])
	Settings.auto_attack = old_auto
	Settings.save()

	# 新交互按钮也参与镜像和最大尺寸布局检查。
	var fountain := RoomEvent.new()
	fountain.game = game
	fountain.kind = "spring"
	fountain.position = p.position
	game.level.add_child(fountain)
	game.events.append(fountain)
	p.set_physics_process(false)
	# 自定义：镜像、透明度和三种屏幕比例下的最大按钮。
	Settings.left_handed = true
	Settings.button_opacity = 0.3
	tc._layout()
	_check(tc._buttons.attack.pos.x < vs.x * 0.5 and tc._buttons.attack.pos.y > vs.y * 0.5, "左手模式攻击键在左下")
	_check(is_equal_approx(tc.draw_alpha, 0.3) and is_equal_approx(tc.self_modulate.a, 0.3), "透明度倍率用于实际绘制")
	_touch(8, Vector2(vs.x * 0.75, vs.y * 0.5), true)
	await _wait(0.02)
	_check(tc._joy_finger == 8, "左手模式右半屏生成摇杆")
	_touch(8, Vector2(vs.x * 0.75, vs.y * 0.5), false)
	_touch(8, Vector2(vs.x * 0.25, vs.y * 0.3), true)
	await _wait(0.02)
	_check(tc._joy_finger == -1, "左手模式左半屏不生成摇杆")
	_touch(8, Vector2(vs.x * 0.25, vs.y * 0.3), false)
	var original_size := tc.size
	Settings.button_size = 1.4
	for screen in [Vector2(1280, 720), Vector2(2340, 1080), Vector2(2048, 1536)]:
		tc.size = screen
		for left in [false, true]:
			Settings.left_handed = left
			tc._layout()
			var fits := true
			var separate := true
			var ids := tc._buttons.keys()
			for i in range(ids.size()):
				var b: Dictionary = tc._buttons[ids[i]]
				fits = fits and b.pos.x >= b.r and b.pos.y >= b.r and b.pos.x + b.r <= screen.x and b.pos.y + b.r <= screen.y
				for j in range(i + 1, ids.size()):
					var other: Dictionary = tc._buttons[ids[j]]
					separate = separate and b.pos.distance_to(other.pos) >= b.r + other.r
			_check(fits and separate, "最大按钮完整且互不重叠 %s 左手=%s" % [screen, left])
	tc.size = original_size
	Settings.button_size = 1.0
	Settings.left_handed = false
	tc._layout()
	_check(tc._buttons.has("interact"), "靠近事件才显示交互按钮")
	p.hp = p.max_hp - 30
	var before_interact: int = p.hp
	var interact_pos: Vector2 = tc._buttons["interact"].pos
	_touch(9, interact_pos, true)
	_touch(9, interact_pos, false)
	await _wait(0.05)
	_check(fountain.used and p.hp > before_interact, "真实触摸交互按钮使用圣杯泉")
	tc._layout()
	_check(not tc._buttons.has("interact"), "事件使用后交互按钮消失")
	game.events.erase(fountain)
	fountain.queue_free()
	p.set_physics_process(true)
	Settings.vibration = true
	var requests: int = Fx.vibration_requests
	Fx.vibrate(40)
	_check(Fx.vibration_requests == requests + 1 and Fx.last_vibration_ms == 40, "触屏且开关开启时请求震动")
	Settings.vibration = false
	Fx.vibrate(80)
	_check(Fx.vibration_requests == requests + 1, "关闭震动后忽略请求")
	Settings.vibration = true
	GameData.set_touch_mode(false)
	Fx.vibrate(80)
	_check(Fx.vibration_requests == requests + 1, "键鼠模式忽略震动")
	GameData.set_touch_mode(true)
	await _wait(0.07)
	requests = Fx.vibration_requests
	Fx.vibrate(15)
	Fx.vibrate(15)
	_check(Fx.vibration_requests == requests + 1, "同帧多次命中只震一次")
	Fx._last_hit_frame = -1   # 模拟“下一帧”，不靠真实等待（窗口卡顿时 0.02 秒可能超过 60 毫秒）
	Fx.vibrate(15)
	_check(Fx.vibration_requests == requests + 1, "命中震动在六十毫秒内限流")

	await _feedback_checks(game, tc, p)
	_check(_feedback_completed, "触屏反馈检查完整执行至三选一保护结束")
	await _menu_checks(game)

	# 6. 暂停键 → 暂停菜单；菜单打开时按钮隐藏，触摸不驱动角色
	_touch(3, tc._buttons["pause"].pos, true)
	_touch(3, tc._buttons["pause"].pos, false)
	await _wait(0.1)
	_check(not hud.is_paused_menu(), "暂停键第一次点击不暂停")
	await _wait(1.55)
	_touch(3, tc._buttons["pause"].pos, true)
	_touch(3, tc._buttons["pause"].pos, false)
	await _wait(0.03)
	_check(not hud.is_paused_menu(), "超过一秒半后点击重新计数，不会误暂停")
	_touch(3, tc._buttons["pause"].pos, true)
	_touch(3, tc._buttons["pause"].pos, false)
	await _wait(0.1)
	_check(hud.is_paused_menu() and get_tree().paused, "一秒半内第二次点击打开暂停菜单")
	_touch(0, Vector2(220, vs.y - 200), true)
	await _wait(0.05)
	_check(tc._joy_finger == -1, "暂停时触摸不生成摇杆")
	_touch(0, Vector2(220, vs.y - 200), false)
	# 暂停菜单的按钮在当前屏幕尺寸里完整可见
	var rb := hud._pause.find_child("Abandon", true, false) as Button
	var r := rb.get_global_rect()
	_check(r.position.y > 0 and r.end.y < vs.y and r.size.y >= 44.0, "暂停菜单按钮可见且够大 %s" % str(r))
	hud.resume()
	await _wait(0.1)

	# 7. 按键盘切回键鼠模式，鼠标绑定恢复
	GameData.set_process_input(true)
	var k := InputEventKey.new()
	k.keycode = KEY_W
	k.physical_keycode = KEY_W
	k.pressed = true
	Input.parse_input_event(k)
	k = k.duplicate()
	k.pressed = false
	Input.parse_input_event(k)
	await _wait(0.05)
	has_mouse = false
	for ev in InputMap.action_get_events("attack"):
		has_mouse = has_mouse or ev is InputEventMouseButton
	_check(not GameData.touch_mode and not tc.visible and has_mouse, "按键盘切回键鼠模式并恢复鼠标绑定")

	# 8. 结算页有可点的按钮（触屏没有 R / Esc）
	GameData.set_touch_mode(true)
	game._finish(true, "")
	await _wait(0.2)
	var again := hud._end.find_child("Again", true, false) as Button
	var back := hud._end.find_child("Back", true, false) as Button
	_check(again != null and back != null and again.get_global_rect().end.y < vs.y, "结算页有“再来一局 / 返回选人”按钮")
	_check(not tc.active(), "结算时隐藏操作按钮")
	again.emit_signal("pressed")
	await _wait(0.8)
	var g2 := get_tree().current_scene
	_check(g2 != game and g2.has_method("start_floor") and GameData.touch_mode and g2.hud.touch.visible, "再来一局：新场景仍保持触屏模式")

	for key in saved_touch:
		Settings.set(key, saved_touch[key])
	Settings.save()
	print("TOUCHTEST end: %s fails=%s" % ["PASS" if _fails.is_empty() else "FAIL", str(_fails)])
	Sfx.quit_clean(0 if _fails.is_empty() else 1)

## 新增触屏反馈与保护，使用真实输入并在每个目标窗口尺寸运行。
func _feedback_checks(game: Node, tc: TouchControls, p: Node) -> void:
	tc.release_all()
	p.set_physics_process(false)
	p.lock_on = false
	var base := Vector2(240, 400)
	_touch(0, base, true)
	Settings.joy_deadzone = 0.35
	_drag(0, base + Vector2(25, 0))
	await _wait(0.03)
	_check(tc._move == Vector2.ZERO, "提高摇杆死区后忽略小幅拖动")
	Settings.joy_deadzone = 0.05
	_drag(0, base + Vector2(25, 0))
	await _wait(0.03)
	_check(tc._move.x > 0.2, "降低死区后相同拖动生效")
	_touch(0, base, false)
	Settings.joy_deadzone = 0.18
	p.cd_secondary = 1.2
	p.cd_dash = 0.8
	await _wait(0.05)
	_check(tc.cooldown_text("skill") == "1.2" and tc.cooldown_text("dash") == "0.8", "技能与冲刺按钮显示一位小数冷却数字")
	p.cd_secondary = 0.0
	p.cd_dash = 0.0
	await _wait(0.03)
	_check(tc._ready_flash.get("skill", 0.0) > 0.0 and tc._ready_flash.get("dash", 0.0) > 0.0, "技能与冲刺冷却完成时短暂亮起")
	tc._layout()
	var skill: Vector2 = tc._buttons.skill.pos
	_touch(1, skill, true)
	_drag(1, skill + Vector2(-70, 30))
	await _wait(0.03)
	# 各技能的数据字段不同，用已知数值覆盖飞弹、范围、突刺、格挡和治疗。
	var saved_data: Dictionary = p.data
	var saved_range: float = p.range_mult
	p.range_mult = 1.2
	var cases := {"arthur": 680.0 * 2.2 + 18.0, "gawain": 150.0 * 1.2, "lancelot_good": 175.0 * 1.2, "percival": 90.0 * 1.2, "guinevere": 80.0 * 1.2}
	for id in cases:
		p.data = GameData.get_char(id)
		var line: PackedVector2Array = p.touch_aim_line()
		_check(line.size() == 2 and is_equal_approx(line[0].distance_to(line[1]), cases[id]) and (line[1] - line[0]).normalized().dot(tc.aim) > 0.99, "技能世界瞄准线方向与弹道射程正确：%s" % id)
	p.data = saved_data
	p.range_mult = saved_range
	_touch(1, skill, false)
	var safe := Rect2(Vector2(60, 28), tc.size - Vector2(110, 60))
	TouchUi.safe_override = safe
	await _wait(0.03)
	_check(game.hud._portrait_frame.position == safe.position + Vector2(16, 16), "HUD 头像跟随安全区偏移")
	for left in [false, true]:
		Settings.left_handed = left
		Settings.button_size = 1.4
		tc._layout()
		var inside := true
		for b in tc._buttons.values():
			inside = inside and safe.encloses(Rect2(b.pos - Vector2.ONE * b.r, Vector2.ONE * b.r * 2))
		_check(inside, "安全区偏移后所有按钮仍在屏内，左手模式：%s" % left)
	TouchUi.safe_override = Rect2()
	Settings.left_handed = false
	Settings.button_size = 1.0
	tc._layout()
	_check(game.hud._info.get_theme_font_size("font_size") == int(round(16 * TouchUi.font_scale(get_viewport()))), "小屏触屏 HUD 字号随视口放大")
	var picked := [false]
	game.hud.show_choices([game.UPGRADES[0], game.UPGRADES[1], game.UPGRADES[2]], func(_o): picked[0] = true)
	var button: Button = game.hud._choice.get_child(0).get_child(0).get_child(1).get_child(0)
	_check(button.get_theme_font_size("font_size") == int(round(16 * TouchUi.font_scale(get_viewport()))), "小屏三选一卡片字号随视口放大")
	button.emit_signal("pressed")
	_check(not picked[0] and game.hud.choosing(), "三选一出现后 0.35 秒内忽略点击")
	await _wait(0.38)
	button.emit_signal("pressed")
	_check(picked[0] and not game.hud.choosing(), "三选一保护结束后可正常选择")
	p.set_physics_process(true)
	_feedback_completed = true

func _menu_checks(game: Node) -> void:
	game.hud.open_pause()
	game.hud.hide()
	var emulated := Input.emulate_touch_from_mouse
	Input.emulate_touch_from_mouse = true
	var menu = load("res://scenes/main_menu.tscn").instantiate()
	var menu_layer := CanvasLayer.new()
	menu_layer.layer = 20
	menu_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().root.add_child(menu_layer)
	menu_layer.add_child(menu)
	# 选人界面会恢复游戏运行，这里显式暂停战斗，菜单仍接收输入。
	menu.process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().paused = true
	await _wait(0.1)
	for id in menu._cards:
		var card: Button = menu._cards[id]
		var pt := card.get_global_rect().position + Vector2(12, 12)
		_ui_drag(pt, Vector2.ZERO)
		_ui_touch(pt, true)
		await _wait(0.02)
		_ui_touch(pt, false)
		await _wait(0.02)
		_check(GameData.selected_id == id, "点击头像卡片任意位置选择：%s" % id)
	for kind in ["menu", "talents", "codex", "settings"]:
		var panel: Node = menu
		if kind == "talents":
			menu.open_talents()
			panel = menu._talents
		elif kind == "codex":
			menu.open_codex()
			panel = menu._codex
		elif kind == "settings":
			menu.open_settings()
			panel = menu._settings
			panel.set_value("joy_deadzone", 0.27)
			Settings.save()
			Settings.joy_deadzone = 0.18
			Settings.load_settings()
			_check(is_equal_approx(Settings.joy_deadzone, 0.27), "触屏死区滑条实时生效并可保存读取")
			Settings.joy_deadzone = 0.18
		await _wait(0.1)
		var scroll := panel.find_children("*", "ScrollContainer", true, false)[0] as ScrollContainer
		# 限制测试窗口高度以验证溢出内容的实际手指滚动，覆盖平板无溢出的情况。
		var original := scroll.custom_minimum_size
		if kind == "menu":
			menu.get_child(0).offset_bottom = -get_viewport().get_visible_rect().size.y + 240
		elif kind == "codex":
			panel.offset_bottom = -get_viewport().get_visible_rect().size.y + 240
		scroll.custom_minimum_size.y = 140
		scroll.size.y = 140
		await _wait(0.05)
		var pt := scroll.get_global_rect().position + Vector2(60, 100)
		var before := scroll.scroll_vertical
		_ui_touch(pt, true)
		for step in 5:
			_ui_drag(pt - Vector2(0, (step + 1) * 14), Vector2(0, -14))
			await _wait(0.02)
		_ui_touch(pt - Vector2(0, 70), false)
		await _wait(0.05)
		_check(scroll.scroll_vertical > before, "菜单可用手指拖动滚动：%s" % kind)
		var large := true
		for b in panel.find_children("*", "BaseButton", true, false):
			if not b is ScrollBar:
				large = large and b.size.y >= 48.0
		_check(large, "菜单可点按钮高度至少 48：%s" % kind)
		scroll.custom_minimum_size = original
		if panel != menu:
			panel.close() if panel.has_method("close") else panel.queue_free()
			await _wait(0.05)
	menu_layer.queue_free()
	await _wait(0.05)
	GameData.selected_id = "arthur"
	Input.emulate_touch_from_mouse = emulated
	game.hud.show()
	game.hud.resume()

## 桌面测试没有硬件触屏，注入触摸模拟鼠标事件验证原生 GUI 路径。
func _ui_touch(pos: Vector2, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.device = InputEvent.DEVICE_ID_EMULATION
	event.position = _screen(pos)
	event.global_position = event.position
	event.button_index = MOUSE_BUTTON_LEFT
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	event.pressed = down
	Input.parse_input_event(event)

func _ui_drag(pos: Vector2, relative: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.device = InputEvent.DEVICE_ID_EMULATION
	event.position = _screen(pos)
	event.global_position = event.position
	event.relative = get_viewport().get_screen_transform().basis_xform(relative)
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(event)
