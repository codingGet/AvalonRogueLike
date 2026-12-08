extends Node
## UI 流程测试（在游戏场景里跑）：
##   godot --path . res://scenes/game.tscn -- --char=arthur --seed=42 --uitest
## 暂停 → 设置改值 → 存盘 → 读盘 → 震屏/闪光开关生效 → 方位音效 → 放弃本局（含取消）→ 选人界面的设置按钮。
## 备份并恢复隔离的 settings_test.cfg，不读写玩家设置。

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
	_test_art_ui(game)
	_test_portability(game)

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
	Settings.music = 0.333
	(panel.find_child("ExportSave", true, false) as Button).emit_signal("pressed")
	var exported := panel.find_child("SaveCode", true, false) as TextEdit
	var exported_code := exported.text
	_check(exported_code == Settings.export_code(), "导出按钮显示可复制存档码")
	var export_dialog := exported.get_parent().get_parent() as AcceptDialog
	_check(export_dialog.get_ok_button().custom_minimum_size.y >= 48 and (panel.find_child("SaveAction", true, false) as Button).custom_minimum_size.y >= 48, "存档对话框按钮高度至少 48")
	export_dialog.queue_free()
	await _wait(0.05)
	(panel.find_child("ImportSave", true, false) as Button).emit_signal("pressed")
	var imported := panel.find_child("SaveCode", true, false) as TextEdit
	imported.text = "坏码"
	(panel.find_child("SaveAction", true, false) as Button).emit_signal("pressed")
	_check((panel.find_child("SaveMessage", true, false) as Label).text.contains("格式"), "导入面板显示中文错误")
	imported.text = exported_code
	(panel.find_child("SaveAction", true, false) as Button).emit_signal("pressed")
	_check((panel.find_child("SaveMessage", true, false) as Label).text.contains("成功"), "导入按钮校验成功并应用")
	_check(is_equal_approx(Settings.music, 0.333), "刷新滑条不改变导入的精确数值")
	(imported.get_parent().get_parent() as AcceptDialog).queue_free()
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
	for k in Settings.KEYS:
		Settings.set(k, defaults.get(k))
	defaults.free()
	Settings.load_settings()
	Settings.apply()
	print("UITEST end: %s fails=%s" % ["PASS" if _fails.is_empty() else "FAIL", str(_fails)])
	Sfx.quit_clean(0 if _fails.is_empty() else 1)

## 存档与画质均使用独立文件，最后还原内存与测试文件。
func _test_portability(game: Node) -> void:
	var original_path: String = Progress.path
	var isolated := "user://progress_ui_portability_test.cfg"
	var existed := FileAccess.file_exists(isolated)
	var backup := FileAccess.get_file_as_bytes(isolated) if existed else PackedByteArray()
	var original := Progress.snapshot()
	var settings_code := Settings.export_code()
	Progress.path = isolated
	Progress.shards = 137
	Progress.talents = {"body": 2}
	Progress.archive = {"enemies": {"grunt": 12}, "blessings": {"fire": true}, "wins": {"arthur": 2}, "achievements": {"kill": true}, "daily": {"20261208": {"floor": 2, "kills": 12, "time": 37.5}}}
	Settings.set_quality(1)
	Settings.show_fps = true
	var code := Settings.export_code()
	var snapshot := Progress.snapshot()
	Progress.shards = 0
	Settings.music = 0.99
	Settings.set_quality(2)
	var import_error := Settings.import_code(code)
	_check(import_error == "" and JSON.stringify(Progress.snapshot()) == JSON.stringify(snapshot) and Settings.quality == 1 and Settings.show_fps, "存档码往返一致并立即应用设置")
	game.hud._process(0.0)
	_check(game.hud._fps.visible, "帧率开关即时显示 HUD")
	Settings.show_fps = false
	game.hud._process(0.0)
	_check(not game.hud._fps.visible, "帧率开关即时隐藏 HUD")
	var unchanged := Settings.export_code()
	_check(Settings.import_code("坏码") != "" and Settings.export_code() == unchanged, "坏码被拒且存档不变")
	var parts := code.split(".")
	parts[2] = "错误校验"
	_check(Settings.import_code(".".join(parts)) != "" and Settings.export_code() == unchanged, "校验失败被拒且存档不变")
	Settings.set_quality(2)
	_check(not game._post.visible and game.player.visual.body.material == null and not game.player.get_node("Light").visible, "低画质关闭后处理、精灵 shader 与光源")
	Fx.burst(game.level, game.player.position, Color.WHITE, 20, 100)
	_check(game.level.get_child(game.level.get_child_count() - 1).amount == 10, "低画质粒子减半")
	Settings.set_quality(1)
	Fx.burst(game.level, game.player.position, Color.WHITE, 20, 100)
	_check(game._post.visible and game.player.visual.body.material != null and game.level.get_child(game.level.get_child_count() - 1).amount == 15, "中画质恢复描边且粒子为四分之三")
	Settings.set_quality(0)
	Settings.load_settings()
	_check(Settings.quality == 0 and Settings.particle_ratio() == 1.0, "高画质持久化并恢复全部粒子")
	# 新手引导已移除：开局 HUD 里没有引导节点；旧版存档码里的解锁角色 / 引导字段仍能导入
	_check(game.hud.find_child("*Tutorial*", true, false) == null, "开局不显示新手引导")
	var old_style := Progress.snapshot()
	old_style["unlocked"] = ["arthur", "merlin", "mordred", "morgana"]
	old_style["tutorial_done"] = true
	old_style.archive.achievements["unlocked"] = true
	_check(Progress.valid_snapshot(old_style), "旧版存档码（含已移除字段）仍可导入")
	Settings.import_code(settings_code)
	Progress.path = original_path
	Progress.restore_snapshot(original)
	if existed:
		var file := FileAccess.open(isolated, FileAccess.WRITE)
		file.store_buffer(backup)
		file.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(isolated))

## 美术回归检查逻辑状态，画面与触屏截图由实机验收。
func _test_art_ui(game: Node) -> void:
	var hud: Hud = game.hud
	var theme := get_tree().root.theme
	_check(theme.has_stylebox("hover", "Button") and theme.default_font == ThemeDB.fallback_font, "根窗口应用统一主题且保留中文字体")
	_check((theme.get_stylebox("normal", "Button") as StyleBoxFlat).corner_radius_top_left == 6, "按钮统一六像素圆角")
	_check(theme.has_icon("grabber", "HSlider") and theme.has_icon("checked", "CheckBox") and theme.has_icon("checked", "CheckButton"), "滑块与勾选控件使用生成图标")
	_check(hud._bars.draw.is_connected(hud._draw_bars) and hud.COOLDOWN_SLOTS == ["skill", "dash"] and hud._health_fill.gradient.get_point_count() == 3, "HUD 冷却圆环和渐变生命条已连接绘制")
	_check(not hud._toggles.visible and not hud._info.text.contains("种子") and hud._coin_icon != null, "开关默认隐藏、HUD 去除种子并使用金币图标")
	var age: float = hud._hint_age
	for key in [KEY_F1, KEY_F2, KEY_F3, KEY_F4, KEY_F5, KEY_F6]:
		var e := InputEventKey.new()
		e.keycode = key
		e.pressed = true
		hud._input(e)
		hud._process(0.0)
		_check(hud._toggles.visible and is_equal_approx(hud._toggle_t, 4.0), "F 键触发四秒状态提示")
	hud._process(3.7)
	_check(hud._toggles.visible and hud._toggles.modulate.a < 1.0, "状态提示四秒内渐隐")
	hud._process(0.4)
	_check(not hud._toggles.visible, "状态提示四秒后隐藏")
	hud._hint_age = 8.5
	hud._process(0.0)
	_check(hud._help.visible and is_equal_approx(hud._help.modulate.a, 0.5), "底部提示八秒后淡出")
	hud._hint_age = 9.0
	hud._process(0.0)
	_check(not hud._help.visible, "底部提示淡出后不再常驻")
	hud._hint_age = age
	var hp: int = game.player.hp
	game.player.hp = game.player.max_hp
	hud._process(0.0)
	game.player.hp = int(game.player.max_hp * 0.2)
	hud._process(0.1)
	_check(is_equal_approx(hud._hp_trail, 1.0), "受伤白色残血拖尾短暂保留")
	_check(hud._health_frame.border_color.r == GameData.EVIL.r and hud._health_frame.border_color.a < 1.0, "低于三成生命边框变红并脉动" )
	hud._process(0.5)
	_check(hud._hp_trail < 1.0 and hud._hp_trail > hud._hp_last, "残血拖尾缓慢追赶真实生命")
	game.player.hp = hp
	hud._process(0.0)
	for child in game.level.get_children():
		if child is DungeonView:
			var mat := child.void_background.material as ShaderMaterial
			_check(child.void_background.z_index < 0 and mat.shader != null, "地牢底层存在虚空背景")
			var quality: int = Settings.quality
			Settings.set_quality(2)
			_check(not mat.get_shader_parameter("animate"), "低画质冻结虚空动画")
			Settings.set_quality(quality)