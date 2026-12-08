extends Node
## 玩家设置：音量、震屏强度、减少闪光。保存在 user://settings.cfg，启动时读取。
## 必须排在 Sfx 之后加载（Sfx 先创建 Music / SFX 总线）。

const PATH := "user://settings.cfg"

var master := 0.9
var music := 0.7
var sfx := 0.9
var shake := 1.0          # 0 = 完全不震屏
var reduce_flash := false  # 受击闪白改为淡淡的色调，不再整块变白
var vibration := true
var button_size := 1.0
var button_opacity := 1.0
var left_handed := false
var auto_attack := false   # 触屏：有敌人进入射程就自动出主武器，右手只管冲刺和技能

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	load_settings()
	apply()

func load_settings() -> void:
	var c := ConfigFile.new()
	if c.load(PATH) != OK:
		return
	master = clampf(c.get_value("audio", "master", master), 0.0, 1.0)
	music = clampf(c.get_value("audio", "music", music), 0.0, 1.0)
	sfx = clampf(c.get_value("audio", "sfx", sfx), 0.0, 1.0)
	shake = clampf(c.get_value("feel", "shake", shake), 0.0, 1.0)
	reduce_flash = bool(c.get_value("feel", "reduce_flash", reduce_flash))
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
	for key in ["vibration", "button_size", "button_opacity", "left_handed"]:
		c.set_value("touch", key, get(key))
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
