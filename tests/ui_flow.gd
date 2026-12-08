extends Node
## UI 流程测试（在游戏场景里跑）：
##   godot --path . res://scenes/game.tscn -- --char=arthur --seed=42 --uitest
## 暂停 → 设置改值 → 存盘 → 读盘 → 震屏/闪光开关生效 → 方位音效 → 放弃本局（含取消）→ 选人界面的设置按钮。
## 会备份并恢复玩家原有的 settings.cfg。

var _fails: Array[String] = []
var _backup := ""
var _had_backup := false

func _check(cond: bool, what: String) -> void:
	print("  [%s] %s" % ["OK" if cond else "FAIL", what])
	if not cond:
		_fails.append(what)

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout

func _ready() -> void:
	if FileAccess.file_exists(Settings.PATH):
		_had_backup = true
		_backup = FileAccess.get_file_as_string(Settings.PATH)
	_run()

func _run() -> void:
	await _wait(1.2)
	var game := get_tree().current_scene
	var hud = game.hud
	print("UITEST start")

	# 1. 暂停
	var ev := InputEventAction.new()
	ev.action = "menu"
	ev.pressed = true
	Input.parse_input_event(ev)
	await _wait(0.2)
	_check(get_tree().paused and hud.is_paused_menu(), "Esc 打开暂停菜单并暂停")
	var px: Vector2 = game.player.global_position
	await _wait(0.4)
	_check(game.player.global_position == px, "暂停时世界不动")

	# 2. 设置
	hud.open_settings()
	await _wait(0.1)
	var panel = hud.settings_panel()
	_check(panel.find_child("SeedEdit", true, false) == null, "暂停菜单里的设置不显示种子输入")
	_check(panel != null and not hud._pause.visible, "设置面板打开，暂停菜单隐藏")
	panel.set_value("music", 0.3)
	panel.set_value("sfx", 0.0)
	panel.set_value("shake", 0.0)
	_check(not panel.find_child("TouchOptions", true, false).visible, "键鼠模式隐藏触屏设置")
	GameData.set_touch_mode(true)
	_check(panel.find_child("TouchOptions", true, false).visible, "触屏模式显示触屏设置")
	panel.set_value("button_size", 1.4)
	panel.set_value("button_opacity", 0.3)
	(panel.find_child("vibration", true, false) as CheckBox).button_pressed = false
	(panel.find_child("left_handed", true, false) as CheckBox).button_pressed = true
	GameData.set_touch_mode(false)
	(panel.find_child("ReduceFlash", true, false) as CheckBox).button_pressed = true
	var mi := AudioServer.get_bus_index("Music")
	_check(is_equal_approx(AudioServer.get_bus_volume_db(mi), linear_to_db(0.3) + Sfx.MUSIC_DB), "音乐滑条改动 Music 总线音量")
	_check(AudioServer.is_bus_mute(AudioServer.get_bus_index("SFX")), "音效滑到 0 时 SFX 总线静音")
	_check((panel.find_child("Slider_music", true, false) as HSlider).value == 0.3, "滑条显示同步")
	# Esc 关闭设置面板，回到暂停菜单
	Input.parse_input_event(ev)
	await _wait(0.2)
	_check(hud.settings_panel() == null and hud._pause.visible and get_tree().paused, "Esc 关闭设置，回到暂停菜单")
	var c := ConfigFile.new()
	_check(c.load(Settings.PATH) == OK, "settings.cfg 已写入")
	_check(is_equal_approx(c.get_value("audio", "music", -1.0), 0.3) and c.get_value("feel", "reduce_flash", false) == true, "存盘内容正确")
	# 读盘
	_check(c.get_value("touch", "vibration", true) == false and c.get_value("touch", "left_handed", false) == true and is_equal_approx(c.get_value("touch", "button_size", 0.0), 1.4) and is_equal_approx(c.get_value("touch", "button_opacity", 0.0), 0.3), "四项触屏设置写入配置")
	Settings.vibration = true
	Settings.left_handed = false
	Settings.button_size = 1.0
	Settings.button_opacity = 1.0
	Settings.music = 0.9
	Settings.load_settings()
	_check(not Settings.vibration and Settings.left_handed and is_equal_approx(Settings.button_size, 1.4) and is_equal_approx(Settings.button_opacity, 0.3), "四项触屏设置重新读回")
	_check(is_equal_approx(Settings.music, 0.3) and Settings.shake == 0.0, "重新读盘恢复设置")

	# 3. 震屏强度 0 不加创伤；减少闪光峰值 0.3
	var cam = Fx.camera
	var tr0: float = cam.trauma if cam and "trauma" in cam else 0.0
	Fx.shake(1.0)
	_check(cam == null or not ("trauma" in cam) or cam.trauma == tr0, "震屏强度 0 时不震")
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/sprite.gdshader")
	Fx.flash(mat)
	_check(is_equal_approx(float(mat.get_shader_parameter("flash")), 0.3), "减少闪光：峰值 0.3")
	Settings.shake = 0.5
	Fx.shake(0.4)
	_check(cam == null or not ("trauma" in cam) or cam.trauma > tr0, "震屏强度 >0 时恢复震动")

	# 4. 方位音效：镜头左/右/远处
	var vp := get_viewport()
	var center: Vector2 = vp.get_canvas_transform().affine_inverse() * (vp.get_visible_rect().size * 0.5)
	var left: Vector2 = Sfx.hearing(center + Vector2(-500, 0))
	var right: Vector2 = Sfx.hearing(center + Vector2(500, 0))
	var near: Vector2 = Sfx.hearing(center + Vector2(60, 0))
	var far: Vector2 = Sfx.hearing(center + Vector2(1300, 0))
	print("  hearing near=", near, " left=", left, " right=", right, " far=", far)
	_check(left.y < -0.5 and right.y > 0.5, "左边的声音偏左、右边的偏右")
	_check(near.x > left.x and left.x > 0.0 and far.x == 0.0, "越远越小，超出范围听不到")
	Settings.sfx = 0.9
	Settings.apply()
	Sfx.play_at("enemy_swing", center + Vector2(-500, 0))
	var playing := 0
	for n in Sfx.get_children():
		if n is AudioStreamPlayer2D and n.playing:
			playing += 1
	_check(playing >= 1, "play_at 用 2D 播放器播放")

	# 5. 放弃本局：先取消，再确认
	hud._ask_abandon()
	await _wait(0.1)
	_check(hud._confirm != null, "放弃本局弹出确认")
	Input.parse_input_event(ev)   # Esc 取消确认
	await _wait(0.2)
	_check(hud._confirm == null and hud.is_paused_menu(), "Esc 取消确认，仍在暂停菜单")
	hud._ask_abandon()
	await _wait(0.1)
	(hud._confirm.find_child("Yes", true, false) as Button).emit_signal("pressed")
	await _wait(0.6)
	var menu := get_tree().current_scene
	_check(menu != null and menu.has_method("open_settings") and not get_tree().paused and Engine.time_scale == 1.0, "确认后回到选人，解除暂停")

	# 6. 选人界面的设置按钮
	(menu.find_child("SettingsButton", true, false) as Button).emit_signal("pressed")
	await _wait(0.1)
	_check(is_instance_valid(menu._settings), "选人界面能打开设置")
	var seed_ed := menu._settings.find_child("SeedEdit", true, false) as LineEdit
	_check(seed_ed != null and menu.find_child("SeedEdit", true, false) == seed_ed, "选人界面的种子输入在设置面板里")
	menu._settings.set_seed("123")
	var s1 := GameData.custom_seed
	menu._settings.set_seed("  ")
	_check(s1 == 123 and GameData.custom_seed == -1, "输入种子生效，清空后恢复随机")
	Input.parse_input_event(ev)
	await _wait(0.2)
	_check(not is_instance_valid(menu._settings) and get_tree().current_scene == menu, "Esc 关闭设置，不会开局")

	# 恢复玩家原来的设置
	if _had_backup:
		var f := FileAccess.open(Settings.PATH, FileAccess.WRITE)
		f.store_string(_backup)
		f.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	var defaults: Node = load("res://scripts/settings.gd").new()
	for k in ["master", "music", "sfx", "shake", "reduce_flash", "auto_attack", "vibration", "button_size", "button_opacity", "left_handed"]:
		Settings.set(k, defaults.get(k))
	defaults.free()
	Settings.load_settings()
	Settings.apply()
	print("UITEST end: %s fails=%s" % ["PASS" if _fails.is_empty() else "FAIL", str(_fails)])
	Sfx.quit_clean(0 if _fails.is_empty() else 1)
