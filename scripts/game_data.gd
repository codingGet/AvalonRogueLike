extends Node
## 全局数据：角色表、本局种子、调试开关、输入映射、中文字体。

const GOOD := Color(0.22, 0.84, 1.0)   # 正义方：青蓝霓虹
const EVIL := Color(1.0, 0.25, 0.36)   # 邪恶方：猩红霓虹
const FLOORS := 3

# 武器类型：
#   arc    扇形挥砍  range / arc(度) / knock
#   thrust 直线突刺  range / width / knock
#   bolt   弹道      speed / count / spread(度) / pierce / homing / size
#   nova   环形爆发  radius / knock
#   heal   治疗      amount(最大生命比例)
#   guard  格挡      duration(无敌秒数) + 小范围震退
const CHARACTERS: Array[Dictionary] = [
	{"id": "arthur", "name": "亚瑟", "title": "永恒之王", "faction": "good", "hp": 120, "speed": 230,
		"passive": {"name": "王者光环", "desc": "身边140像素内敌人受到伤害增加12%"},
		"primary": {"name": "王剑横斩", "type": "arc", "damage": 22, "cooldown": 0.38, "range": 74, "arc": 120, "knock": 260},
		"secondary": {"name": "王者剑气", "type": "bolt", "damage": 34, "cooldown": 3.0, "speed": 680, "count": 1, "spread": 0, "pierce": 99, "homing": 0.0, "size": 15}},
	{"id": "lancelot_good", "name": "兰斯洛特", "title": "湖上骑士", "faction": "good", "hp": 105, "speed": 262,
		"passive": {"name": "连击加速", "desc": "连续命中获得6%攻速，最多5层，2秒未命中清空"},
		"primary": {"name": "疾风突刺", "type": "thrust", "damage": 17, "cooldown": 0.22, "range": 100, "width": 24, "knock": 160},
		"secondary": {"name": "贯星一枪", "type": "thrust", "damage": 52, "cooldown": 2.4, "range": 175, "width": 34, "knock": 420}},
	{"id": "percival", "name": "帕西瓦尔", "title": "圣枪骑士", "faction": "good", "hp": 135, "speed": 222,
		"passive": {"name": "圣枪延伸", "desc": "突刺射程增加35%"},
		"primary": {"name": "圣枪刺击", "type": "thrust", "damage": 24, "cooldown": 0.42, "range": 115, "width": 28, "knock": 240},
		"secondary": {"name": "圣盾", "type": "guard", "damage": 12, "cooldown": 5.0, "duration": 1.4, "radius": 90, "knock": 380}},
	{"id": "gawain", "name": "高文", "title": "太阳骑士", "faction": "good", "hp": 145, "speed": 212,
		"passive": {"name": "烈日", "desc": "每8秒蓄能，下一次攻击伤害翻倍"},
		"primary": {"name": "烈日重斩", "type": "arc", "damage": 32, "cooldown": 0.55, "range": 80, "arc": 150, "knock": 360},
		"secondary": {"name": "日轮", "type": "nova", "damage": 38, "cooldown": 5.0, "radius": 150, "knock": 420}},
	{"id": "guinevere", "name": "桂妮薇儿", "title": "玫瑰王后", "faction": "good", "hp": 92, "speed": 242,
		"passive": {"name": "玫瑰庇护", "desc": "每层第一次致命伤保留1点生命"},
		"primary": {"name": "霓虹玫瑰", "type": "bolt", "damage": 14, "cooldown": 0.28, "speed": 540, "count": 1, "spread": 0, "pierce": 0, "homing": 1.5, "size": 9},
		"secondary": {"name": "圣愈", "type": "heal", "cooldown": 9.0, "amount": 0.3}},
	{"id": "merlin", "name": "梅林", "title": "大法师", "faction": "good", "hp": 86, "speed": 226,
		"passive": {"name": "飞弹弹射", "desc": "飞弹命中后弹射另一敌人一次，造成60%伤害"},
		"primary": {"name": "奥术飞弹", "type": "bolt", "damage": 16, "cooldown": 0.34, "speed": 430, "count": 1, "spread": 0, "pierce": 0, "homing": 4.0, "size": 11},
		"secondary": {"name": "星界新星", "type": "nova", "damage": 32, "cooldown": 4.0, "radius": 165, "knock": 360}},
	{"id": "servant", "name": "忠臣", "title": "圆桌守卫", "faction": "good", "hp": 165, "speed": 215,
		"passive": {"name": "坚守", "desc": "静止0.8秒后受到伤害减少30%"},
		"primary": {"name": "盾击", "type": "arc", "damage": 18, "cooldown": 0.45, "range": 64, "arc": 110, "knock": 440},
		"secondary": {"name": "铁壁", "type": "guard", "damage": 16, "cooldown": 4.5, "duration": 1.6, "radius": 100, "knock": 460}},
	{"id": "mordred", "name": "莫德雷德", "title": "叛逆之子", "faction": "evil", "hp": 140, "speed": 232,
		"passive": {"name": "叛逆", "desc": "生命低于40%时伤害增加25%"},
		"primary": {"name": "血枪", "type": "thrust", "damage": 26, "cooldown": 0.45, "range": 112, "width": 28, "knock": 260},
		"secondary": {"name": "叛逆冲击", "type": "nova", "damage": 34, "cooldown": 4.5, "radius": 140, "knock": 400}},
	{"id": "morgana", "name": "莫甘娜", "title": "妖女", "faction": "evil", "hp": 90, "speed": 236,
		"passive": {"name": "诅咒", "desc": "命中叠加诅咒，3层引爆周围敌人"},
		"primary": {"name": "诅咒双弹", "type": "bolt", "damage": 11, "cooldown": 0.22, "speed": 580, "count": 2, "spread": 12, "pierce": 0, "homing": 0.0, "size": 9},
		"secondary": {"name": "血月新星", "type": "nova", "damage": 30, "cooldown": 4.0, "radius": 160, "knock": 340}},
	{"id": "assassin", "name": "刺客", "title": "暗影之刃", "faction": "evil", "hp": 85, "speed": 285,
		"passive": {"name": "背刺", "desc": "从敌人背后命中，伤害增加50%"},
		"primary": {"name": "影刃", "type": "arc", "damage": 15, "cooldown": 0.17, "range": 58, "arc": 95, "knock": 120},
		"secondary": {"name": "飞刀扇", "type": "bolt", "damage": 15, "cooldown": 2.2, "speed": 720, "count": 5, "spread": 40, "pierce": 1, "homing": 0.0, "size": 8}},
	{"id": "lancelot_evil", "name": "堕落兰斯洛特", "title": "黑骑士", "faction": "evil", "hp": 122, "speed": 246,
		"passive": {"name": "黑暗冲锋", "desc": "每次冲刺穿过敌人造成24点伤害"},
		"primary": {"name": "黑枪连刺", "type": "thrust", "damage": 21, "cooldown": 0.3, "range": 104, "width": 26, "knock": 200},
		"secondary": {"name": "堕落冲锋", "type": "thrust", "damage": 48, "cooldown": 2.6, "range": 180, "width": 36, "knock": 460}},
	{"id": "oberon", "name": "奥伯伦", "title": "赤袍隐者", "faction": "evil", "hp": 110, "speed": 236,
		"passive": {"name": "猎手标记", "desc": "弩箭命中标记敌人，使其受到伤害增加20%"},
		"primary": {"name": "穿心弩", "type": "bolt", "damage": 20, "cooldown": 0.45, "speed": 640, "count": 1, "spread": 0, "pierce": 2, "homing": 0.0, "size": 10},
		"secondary": {"name": "赤影", "type": "guard", "damage": 14, "cooldown": 5.0, "duration": 1.3, "radius": 90, "knock": 360}},
	{"id": "minion", "name": "爪牙", "title": "叛军先锋", "faction": "evil", "hp": 155, "speed": 220,
		"passive": {"name": "怒火", "desc": "每次受伤积累15%伤害，最多3层，下次攻击消耗"},
		"primary": {"name": "重拳", "type": "arc", "damage": 24, "cooldown": 0.5, "range": 66, "arc": 140, "knock": 380},
		"secondary": {"name": "战吼", "type": "nova", "damage": 26, "cooldown": 4.5, "radius": 130, "knock": 440}},
]

const WEAPON_HINT := {
	"arc": "扇形挥砍，可弹反敌方飞弹", "thrust": "直线突刺，射程远", "bolt": "远程弹道",
	"nova": "环形爆发，震退周围敌人", "heal": "恢复生命", "guard": "短暂无敌并震退",
}

## 触屏模式：手机/平板默认开启；电脑上第一次触摸时自动切换，按键盘/动鼠标切回
signal touch_mode_changed(on: bool)
var touch_mode := false
var _mouse_events := {}   # 触屏模式下暂时拿掉的鼠标按键绑定（否则手指点哪都会触发“攻击”）

var selected_id := "arthur"
var debug_character := false
var run_seed := 0
var custom_seed := -1
## F1 AI / F2 手感 / F3 光影 / F5 寻路线 —— 视频里的“实机开关对照”
var toggles := {"ai": true, "feel": true, "shader": true, "debug_path": false}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_setup_font()
	_setup_input()
	_parse_debug_args()
	if OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios"):
		set_touch_mode(true)

func set_touch_mode(on: bool) -> void:
	if on == touch_mode:
		return
	touch_mode = on
	for action in ["attack", "skill"]:
		if on:
			_mouse_events[action] = []
			for ev in InputMap.action_get_events(action):
				if ev is InputEventMouseButton:
					_mouse_events[action].append(ev)
					InputMap.action_erase_event(action, ev)
			Input.action_release(action)
		else:
			for ev in _mouse_events.get(action, []):
				InputMap.action_add_event(action, ev)
			_mouse_events.erase(action)
	touch_mode_changed.emit(on)

var _last_touch_ms := -100000

func note_touch() -> void:
	_last_touch_ms = Time.get_ticks_msec()

func _input(e: InputEvent) -> void:
	if e is InputEventScreenTouch or e is InputEventScreenDrag:
		note_touch()
	if e is InputEventScreenTouch and e.pressed and not touch_mode:
		set_touch_mode(true)
	elif touch_mode and e is InputEventKey and e.pressed and not e.echo and e.keycode != KEY_BACK:
		set_touch_mode(false)
	elif touch_mode and e is InputEventMouseMotion and _real_mouse(e as InputEventMouseMotion):
		set_touch_mode(false)

## 手机浏览器每次触摸后会补发“兼容鼠标事件”（Godot 当成真鼠标），
## 以前一碰屏幕就被当成换回鼠标，触屏按钮被隐藏、摇杆被松开 → 角色走不动。
## 手机上永远不因鼠标退出触屏模式；电脑触屏本也要离最后一次触摸 1.5 秒以上才算。
func _real_mouse(m: InputEventMouseMotion) -> bool:
	if m.device == InputEvent.DEVICE_ID_EMULATION or m.relative.length() <= 6.0:
		return false
	if OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios"):
		return false
	return Time.get_ticks_msec() - _last_touch_ms > 1500

## 安卓返回键 = Esc；切到后台自动暂停（由 HUD 处理）
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		var ev := InputEventAction.new()
		ev.action = "menu"
		ev.pressed = true
		Input.parse_input_event(ev)

# ---- 调试截图钩子：仅当命令行带 -- --shot=路径 时生效，正常游玩不受影响 ----
var _shot_path := ""
var _shot_time := 2.0
var _shot_combat := false
var _shot_t := 0.0
var _shot_moved := false
var _autotest := false
var _shot_open := ""   # --open=pause / settings：截图前自动打开菜单
var _auto_t := 0.0
var _auto_log: Array[String] = []

func _parse_debug_args() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			_shot_path = a.substr(7)
		elif a.begins_with("--shot-time="):
			_shot_time = float(a.substr(12))
		elif a == "--combat":
			_shot_combat = true
		elif a.begins_with("--char="):
			selected_id = a.substr(7)
			debug_character = true
		elif a.begins_with("--seed="):
			custom_seed = int(a.substr(7))
			new_run()
		elif a == "--path":
			toggles.debug_path = true
		elif a == "--autotest":
			_autotest = true
		elif a == "--no-shader":
			toggles.shader = false
		elif a.begins_with("--open="):
			_shot_open = a.substr(7)
		elif a == "--touch":
			set_touch_mode.call_deferred(true)
		elif a == "--touchtest":
			var tt: Node = load("res://tests/touch_flow.gd").new()
			tt.process_mode = Node.PROCESS_MODE_ALWAYS
			add_child.call_deferred(tt)
		elif a == "--meta2test":
			var mt2: Node = load("res://tests/meta2_flow.gd").new()
			add_child.call_deferred(mt2)
		elif a == "--metatest":
			var mt: Node = load("res://tests/meta_flow.gd").new()
			mt.process_mode = Node.PROCESS_MODE_ALWAYS
			add_child.call_deferred(mt)
		elif a == "--atktest":
			var at: Node = load("res://tests/attack_anim.gd").new()
			at.process_mode = Node.PROCESS_MODE_ALWAYS
			add_child.call_deferred(at)
		elif a == "--feeltest":
			var ft: Node = load("res://tests/feel_flow.gd").new()
			ft.process_mode = Node.PROCESS_MODE_ALWAYS
			add_child.call_deferred(ft)
		elif a == "--enemyatktest":
			var et: Node = load("res://tests/enemy_attack_anim.gd").new()
			et.process_mode = Node.PROCESS_MODE_ALWAYS
			add_child.call_deferred(et)
		elif a == "--roomstest":
			var rt: Node = load("res://tests/rooms_upgrades.gd").new()
			add_child.call_deferred(rt)
		elif a == "--jittertest":
			add_child.call_deferred(load("res://tests/jitter_probe.gd").new())
		elif a == "--elitetest":
			var ep: Node = load("res://tests/elite_passive.gd").new()
			add_child.call_deferred(ep)
		elif a == "--uitest":
			# 暂停菜单 / 设置 / 方位音效的流程测试，见 tests/ui_flow.gd
			var t: Node = load("res://tests/ui_flow.gd").new()
			t.process_mode = Node.PROCESS_MODE_ALWAYS
			add_child.call_deferred(t)

func _process(dt: float) -> void:
	if _autotest:
		_autotest_step(dt)
		return
	if _shot_path == "":
		return
	_shot_t += dt / maxf(Engine.time_scale, 0.0001)
	var game := get_tree().current_scene
	if _shot_combat and not _shot_moved and _shot_t > 0.8 and game and game.has_method("start_floor"):
		_shot_moved = true
		# 把玩家传送到离起点最近的有敌人的房间门口，制造交战画面
		var best: Vector2 = game.player.global_position
		var bd := INF
		for e in get_tree().get_nodes_in_group("enemies"):
			var d: float = e.global_position.distance_to(game.player.global_position)
			if d < bd:
				bd = d
				best = e.global_position
		var dir: Vector2 = (game.player.global_position - best).normalized()
		var spot: Vector2 = best + dir * 150.0
		if game.is_solid_world(spot):
			spot = best + Vector2(0, 120)
		game.player.global_position = spot
		game.cam.snap_to(spot)
	if _shot_open != "" and _shot_t > 1.2:
		var cur := get_tree().current_scene
		if cur and cur.has_method("start_floor"):
			cur.hud.open_pause()
			if _shot_open == "settings":
				cur.hud.open_settings()
		elif cur and cur.has_method("open_settings"):
			cur.open_settings()
		_shot_open = ""
	if _shot_t >= _shot_time:
		var img := get_viewport().get_texture().get_image()
		if img == null:   # 无头模式没有渲染器，截不了图
			print("SHOT skipped: no renderer")
			Sfx.quit_clean()
			return
		img.save_png(_shot_path)
		print("SHOT saved ", _shot_path)
		_shot_path = ""
		Sfx.quit_clean()

func get_char(id: String) -> Dictionary:
	for c in CHARACTERS:
		if c.id == id:
			return c
	return CHARACTERS[0]

func faction_color(id: String) -> Color:
	return GOOD if get_char(id).faction == "good" else EVIL

func portrait(id: String) -> Texture2D:
	return load("res://imgAsset/%s.webp" % id)

var daily_date := 0
var nightmare := false
const DAILY_RULES := ["精英潮：精英概率三倍", "疾风：玩家移速增加三成", "孤注一掷：最大生命减半", "双重祝福：每层随机获得两个赐福", "死亡爆炸：敌人死亡伤害附近玩家"]

## 可注入日期，默认读取本地日期。
func daily_info(date: String = "") -> Dictionary:
	if date == "":
		date = Time.get_date_string_from_system()
	var day := int(Time.get_unix_time_from_datetime_string(date + "T00:00:00") / 86400)
	return {"seed": int(date.replace("-", "")), "rule": posmod(day, 5), "character": CHARACTERS[posmod(day, CHARACTERS.size())].id}

func daily_rule() -> int:
	if daily_date == 0:
		return -1
	var date := str(daily_date)
	return daily_info(date.substr(0, 4) + "-" + date.substr(4, 2) + "-" + date.substr(6, 2)).rule

func select_nightmare(enabled: bool) -> bool:
	nightmare = enabled and Progress.victories > 0
	return nightmare

func mode_name() -> String:
	return ("每日挑战 · " if daily_date != 0 else "") + ("噩梦" if nightmare else "普通")

func start_daily(date: String = "") -> void:
	var info := daily_info(date)
	daily_date = info.seed
	selected_id = info.character
	nightmare = false
	new_run()

func achievement_rewards() -> int:
	var total := 0
	for id in Progress.archive.achievements:
		if Progress.ACHIEVEMENTS.has(id):   # 旧存档里已移除的成就（圆桌集结）跳过
			total += Progress.ACHIEVEMENTS[id][2]
	return total

func new_run() -> void:
	if daily_date != 0:
		run_seed = daily_date
		return
	if custom_seed >= 0:
		run_seed = custom_seed
	else:
		var r := RandomNumberGenerator.new()
		r.randomize()
		run_seed = r.randi_range(100000, 999999)

## 每层、每种用途各自一条子种子：同一种子永远生成同样的地图，
## 不受上一层打了多少下的影响（roguelike SKILL：sub-seed per floor and purpose）。
func sub_seed(floor_n: int, purpose: int) -> int:
	var h := run_seed * 1000003 + floor_n * 7919 + purpose * 104729 + 17
	return int(posmod(h, 2147483647))

func _setup_font() -> void:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "PingFang SC", "Noto Sans CJK SC", "Source Han Sans SC", "sans-serif"])
	f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	# 网页版没有系统中文字体：内置按游戏用字裁剪的思源黑体 Noto Sans SC 作后备（OFL，见 assets/fonts）
	f.fallbacks = [load("res://assets/fonts/ui_cjk.otf")]
	ThemeDB.fallback_font = f
	var t := Theme.new()
	t.default_font = f
	t.default_font_size = 18
	get_tree().root.theme = t
	# CanvasLayer 下的控件（HUD）不继承根窗口主题，会退回引擎默认主题：那里也换成同一字体
	ThemeDB.get_default_theme().default_font = f

func _add_key(action: String, keys: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for k in keys:
		var e := InputEventKey.new()
		e.physical_keycode = k
		InputMap.action_add_event(action, e)

func _add_mouse(action: String, button: MouseButton) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var e := InputEventMouseButton.new()
	e.button_index = button
	InputMap.action_add_event(action, e)

func _setup_input() -> void:
	_add_key("move_up", [KEY_W, KEY_UP])
	_add_key("move_down", [KEY_S, KEY_DOWN])
	_add_key("move_left", [KEY_A, KEY_LEFT])
	_add_key("move_right", [KEY_D, KEY_RIGHT])
	_add_mouse("attack", MOUSE_BUTTON_LEFT)
	_add_key("attack", [KEY_J])
	_add_mouse("skill", MOUSE_BUTTON_RIGHT)
	_add_key("skill", [KEY_K])
	_add_key("dash", [KEY_SPACE, KEY_SHIFT])
	_add_key("lock_target", [KEY_Q])
	_add_key("interact", [KEY_E])
	_add_key("toggle_ai", [KEY_F1])
	_add_key("toggle_feel", [KEY_F2])
	_add_key("toggle_shader", [KEY_F3])
	_add_key("toggle_path", [KEY_F5])
	_add_key("toggle_mute", [KEY_F6])
	_add_key("restart", [KEY_R])
	_add_key("menu", [KEY_ESCAPE])

## 自动流程测试：每 0.5 秒推进一步 —— 清怪→进门→选升级→下一层……→击败 Boss→通关
func _autotest_step(dt: float) -> void:
	_auto_t += dt / maxf(Engine.time_scale, 0.0001)
	if _auto_t < 0.5:
		return
	_auto_t = 0.0
	var game := get_tree().current_scene
	if game == null or not game.has_method("start_floor"):
		return
	if game.over:
		var expected: int = game.elite_kills * 5 + game.normal_kills + game.floor_n * 10 + game.bosses_killed * 50 + 30
		var meta_ok: bool = game.earned_shards == expected and Progress.shards == expected + achievement_rewards() and Progress.victories == 1 and Progress.best_floor == FLOORS
		print("AUTOTEST meta: earned=", game.earned_shards, " total=", Progress.shards, " correct=", meta_ok)
		print("AUTOTEST end: sfx_loaded=", Sfx.loaded_count(), " music=", ResourceLoader.exists("res://assets/audio/music/boss.wav"), " victory=", game.player.hp > 0, " floor=", game.floor_n, " blessings=", game.player.blessings, " log=", _auto_log)
		Sfx.quit_clean(0 if game.floor_n == FLOORS and game.player.hp > 0 and meta_ok else 1)
		return
	game.player.invuln = 99.0
	if game.hud.choosing():
		_auto_log.append("pick@%d" % game.floor_n)
		var row: Node = game.hud._choice.get_child(0).get_child(0).get_child(1)
		var chosen := 0
		for i in row.get_child_count():
			if row.get_child(i).text.contains("稀有"):
				chosen = i
				break
		var levels_before: int = game.player.blessings.values().reduce(func(total, value): return total + value, 0)
		row.get_child(chosen).emit_signal("pressed")
		var levels_after: int = game.player.blessings.values().reduce(func(total, value): return total + value, 0)
		if levels_after != levels_before + 1:
			push_error("AUTOTEST 赐福选择未生效")
			Sfx.quit_clean(1)
		return
	if not game.portal_open:
		var es := get_tree().get_nodes_in_group("enemies")
		_auto_log.append("seed%d f%d kill %d boss=%s" % [run_seed, game.floor_n, es.size(), str(is_instance_valid(game.boss))])
		for e in es:
			e.take_damage(99999, Vector2.ZERO, "")
		return
	game.player.global_position = game.portal.global_position
