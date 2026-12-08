extends Node
## 玩家设置：音量、震屏强度、减少闪光。保存在 user://settings.cfg，启动时读取。
## 必须排在 Sfx 之后加载（Sfx 先创建 Music / SFX 总线）。

var PATH := "user://settings.cfg"
signal quality_changed
const KEYS := ["master", "music", "sfx", "shake", "reduce_flash", "vibration", "button_size", "button_opacity", "left_handed", "auto_attack", "joy_deadzone", "quality", "show_fps"]
var quality := 0
var show_fps := false
var web_notice_seen := false

var master := 0.9
var music := 0.7
var sfx := 0.9
var shake := 1.0          # 0 = 完全不震屏
var reduce_flash := false  # 受击闪白改为淡淡的色调，不再整块变白
var vibration := true
var button_size := 1.0
var button_opacity := 1.0
var left_handed := false
var joy_deadzone := 0.18
var auto_attack := false   # 触屏：有敌人进入射程就自动出主武器，右手只管冲刺和技能

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	quality = 1 if OS.has_feature("web") and GameData.touch_mode else 0
	for arg in OS.get_cmdline_user_args():
		if arg.ends_with("test"):
			PATH = "user://settings_test.cfg"
	load_settings()
	apply()
	if OS.has_feature("web") and not web_notice_seen:
		_web_notice.call_deferred()

func _web_notice() -> void:
	web_notice_seen = true
	save()
	var dialog := AcceptDialog.new()
	dialog.title = "存档备份提醒"
	dialog.dialog_text = "存档保存在浏览器里，清理缓存会丢失，可在设置中导出备份"
	dialog.ok_button_text = "知道了"
	dialog.process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().root.add_child(dialog)
	dialog.confirmed.connect(func():
		dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered()

func load_settings() -> void:
	var c := ConfigFile.new()
	if c.load(PATH) != OK:
		return
	quality = clampi(int(c.get_value("video", "quality", quality)), 0, 2)
	show_fps = bool(c.get_value("video", "show_fps", false))
	web_notice_seen = bool(c.get_value("web", "notice_seen", false))
	master = clampf(c.get_value("audio", "master", master), 0.0, 1.0)
	music = clampf(c.get_value("audio", "music", music), 0.0, 1.0)
	sfx = clampf(c.get_value("audio", "sfx", sfx), 0.0, 1.0)
	shake = clampf(c.get_value("feel", "shake", shake), 0.0, 1.0)
	reduce_flash = bool(c.get_value("feel", "reduce_flash", reduce_flash))
	joy_deadzone = clampf(c.get_value("touch", "joy_deadzone", joy_deadzone), 0.05, 0.35)
	auto_attack = bool(c.get_value("touch", "auto_attack", auto_attack))
	vibration = bool(c.get_value("touch", "vibration", vibration))
	button_size = clampf(c.get_value("touch", "button_size", button_size), 0.8, 1.4)
	button_opacity = clampf(c.get_value("touch", "button_opacity", button_opacity), 0.3, 1.0)
	left_handed = bool(c.get_value("touch", "left_handed", left_handed))

func save() -> void:
	var c := ConfigFile.new()
	c.set_value("audio", "master", master)
	c.set_value("audio", "music", music)
	c.set_value("audio", "sfx", sfx)
	c.set_value("feel", "shake", shake)
	c.set_value("feel", "reduce_flash", reduce_flash)
	c.set_value("touch", "auto_attack", auto_attack)
	for key in ["vibration", "button_size", "button_opacity", "left_handed", "joy_deadzone"]:
		c.set_value("touch", key, get(key))
	c.set_value("video", "quality", quality)
	c.set_value("video", "show_fps", show_fps)
	c.set_value("web", "notice_seen", web_notice_seen)
	c.save(PATH)

func apply() -> void:
	_bus("Master", master, 0.0)
	_bus("Music", music, Sfx.MUSIC_DB)
	_bus("SFX", sfx, 0.0)

func _bus(bus_name: String, v: float, offset_db: float) -> void:
	var i := AudioServer.get_bus_index(bus_name)
	if i < 0:
		return
	AudioServer.set_bus_volume_db(i, linear_to_db(maxf(v, 0.0001)) + offset_db)
	# 滑到 0 就真正静音；F6 静音作用在 Master 上，和滑条互不覆盖
	AudioServer.set_bus_mute(i, v <= 0.001 or (bus_name == "Master" and Sfx.muted))

## 画质只改变表现，F3 仍可独立控制冷月光影。
func set_quality(value: int) -> void:
	quality = clampi(value, 0, 2)
	quality_changed.emit()
	save()

func particle_ratio() -> float:
	return [1.0, 0.75, 0.5][quality]

## 版本、原始长度和 SHA-256 校验；解压上限避免异常输入耗尽内存。
func export_code() -> String:
	var values := {}
	for key in KEYS:
		values[key] = get(key)
	var data := JSON.stringify({"settings": values, "progress": Progress.snapshot()}).to_utf8_buffer()
	return "AVALON1.%d.%s.%s" % [data.size(), data.hex_encode().sha256_text(), Marshalls.raw_to_base64(data.compress(FileAccess.COMPRESSION_DEFLATE))]

func import_code(code: String) -> String:
	var parts := code.strip_edges().split(".")
	if parts.size() != 4 or parts[0] != "AVALON1":
		return "存档码格式或版本不支持"
	if not parts[1].is_valid_int() or int(parts[1]) <= 0 or int(parts[1]) > 1048576 or parts[3].length() > 1500000:
		return "存档码长度无效"
	var packed := Marshalls.base64_to_raw(parts[3])
	if packed.is_empty():
		return "存档码内容无效"
	var data := packed.decompress_dynamic(1048576, FileAccess.COMPRESSION_DEFLATE)
	if data.size() != int(parts[1]) or data.hex_encode().sha256_text() != parts[2]:
		return "存档码校验失败，请重新复制完整文本"
	var value = JSON.parse_string(data.get_string_from_utf8())
	if not value is Dictionary or not value.get("settings") is Dictionary or not value.get("progress") is Dictionary:
		return "存档内容无效"
	var values: Dictionary = value.settings
	# 旧版存档没有死区设置，保留原来的默认手感。
	if not values.has("joy_deadzone"):
		values.joy_deadzone = 0.18
	for key in KEYS:
		if not values.has(key):
			return "存档设置不完整"
		if get(key) is bool:
			if not values[key] is bool:
				return "存档设置类型错误"
		elif not (values[key] is float or values[key] is int) or not is_finite(float(values[key])):
			return "存档设置数值无效"
	for key in ["master", "music", "sfx", "shake", "button_size", "button_opacity", "joy_deadzone", "quality"]:
		var limits: Array = {"joy_deadzone": [0.05, 0.35], "button_size": [0.8, 1.4], "button_opacity": [0.3, 1.0], "quality": [0, 2]}.get(key, [0, 1])
		if values[key] < limits[0] or values[key] > limits[1]:
			return "存档设置超出范围"
	if float(values.quality) != floorf(float(values.quality)) or not Progress.valid_snapshot(value.progress):
		return "局外进度内容无效"
	for key in KEYS:
		set(key, int(values[key]) if key == "quality" else values[key])
	Progress.restore_snapshot(value.progress)
	apply()
	quality_changed.emit()
	save()
	Progress.save()
	return ""
