extends Node2D
## 一局游戏：3 层地牢，清空敌人开启传送门 → 升级三选一 → 下一层；第 3 层击败莫德雷德通关。

const TILE := 32

const ENEMY_KINDS := {
	"grunt": {"name": "叛军机兵", "sprite": "res://assets/sprites/enemies/grunt.png", "portrait": "minion",
		"hp": 38, "speed": 135, "radius": 15, "height": 58, "ai": "melee", "dmg": 10, "range": 24, "sight": 430, "cooldown": 1.0},
	"drone": {"name": "浮游无人机", "sprite": "res://assets/sprites/enemies/drone.png", "portrait": "assassin",
		"hp": 26, "speed": 120, "radius": 14, "height": 50, "ai": "ranged", "dmg": 8, "sight": 470, "cooldown": 1.7, "bolt_speed": 300, "hover": true},
	"dasher": {"name": "暗影刺客", "sprite": "res://assets/sprites/chars/assassin.png", "portrait": "assassin",
		"hp": 34, "speed": 158, "radius": 14, "height": 62, "ai": "dasher", "dmg": 14, "sight": 430, "cooldown": 1.0},
	"caster": {"name": "莫甘娜的幻影", "sprite": "res://assets/sprites/chars/morgana.png", "portrait": "morgana",
		"hp": 30, "speed": 110, "radius": 14, "height": 62, "ai": "ranged", "dmg": 9, "sight": 480, "cooldown": 1.4, "bolt_speed": 270, "count": 3, "spread": 22},
	"tank": {"name": "黑骑士", "sprite": "res://assets/sprites/chars/lancelot_evil.png", "portrait": "lancelot_evil",
		"hp": 110, "speed": 92, "radius": 19, "height": 76, "ai": "melee", "dmg": 20, "range": 32, "sight": 400, "cooldown": 1.3},
	"boss": {"name": "莫德雷德", "sprite": "res://assets/sprites/chars/mordred.png", "portrait": "mordred",
		"hp": 950, "speed": 150, "radius": 30, "height": 128, "ai": "boss", "dmg": 22, "range": 40, "sight": 900, "cooldown": 0.9},
}
const SPAWN_WEIGHTS := {
	1: {"grunt": 6, "drone": 3, "dasher": 1},
	2: {"grunt": 4, "drone": 3, "dasher": 2, "caster": 2, "tank": 1},
	3: {"grunt": 3, "drone": 2, "dasher": 3, "caster": 3, "tank": 2},
}
const FLOOR_ACCENT := [Color(0.22, 0.84, 1.0), Color(0.62, 0.45, 1.0), Color(1.0, 0.3, 0.38)]
const UPGRADES := [
	{"id": "dmg", "name": "王者之力", "desc": "每级伤害乘以 1.2"},
	{"id": "atk", "name": "疾风之誓", "desc": "每级主武器攻速乘以 1.18"},
	{"id": "hp", "name": "圣杯祝福", "desc": "每级最大生命 +25，并回满"},
	{"id": "spd", "name": "湖中女神", "desc": "每级移动速度乘以 1.12"},
	{"id": "range", "name": "圆桌延伸", "desc": "每级近战范围乘以 1.2\n远程额外 +1 弹道"},
	{"id": "steal", "name": "血之契约", "desc": "每级击杀回复 +3 生命"},
	{"id": "cd", "name": "梅林的沙漏", "desc": "每级技能冷却乘以 0.75"},
	{"id": "sword", "name": "剑气", "desc": "每级近战额外一道剑气\n远程额外一枚飞弹"},
	{"id": "fire", "name": "火焰足迹", "desc": "冲刺留火 1.5 秒\n每级每秒造成 16 伤害"},
	{"id": "blood", "name": "嗜血", "desc": "每级击杀回复 +3 生命"},
	{"id": "thunder", "name": "雷霆", "desc": "每第 5 次攻击落雷\n每级造成 30 伤害"},
	{"id": "frost", "name": "冰霜", "desc": "命中 20% 减速 40%，持续 2 秒\n每级延长 2 秒"},
	{"id": "orbit", "name": "回旋护盾", "desc": "两颗环绕光球接触伤敌\n每级每次造成 8 伤害"},
	{"id": "parry", "name": "弹反强化", "desc": "弹反伤害每级额外翻倍\n弹反飞弹追踪敌人"},
	{"id": "swift", "name": "疾行", "desc": "冲刺后 1 秒内\n每级伤害 +30%"},
]

var floor_hurt := false
var coins := 0
var events: Array[RoomEvent] = []
var coin_rng := RandomNumberGenerator.new()
var floor_n := 1
var gen: DungeonGen
var astar: AStarGrid2D
var level: Node2D
var player: Player
var cam: Camera2D
var hud: Hud
var boss: Enemy = null
var portal: Node2D = null
var portal_open := false
var enemies_alive := 0
var light_texture: Texture2D
var run_time := 0.0
var over := false
var normal_kills := 0
var elite_kills := 0
var bosses_killed := 0
var earned_shards := 0
var _post: ColorRect
var _canvas_mod: CanvasModulate
var _moon: Node2D

func _ready() -> void:
	Fx.reset_time()
	get_tree().paused = false
	if GameData.run_seed == 0:
		GameData.new_run()
	light_texture = _make_light_texture()
	cam = Camera2D.new()
	cam.set_script(load("res://scripts/cam.gd"))
	add_child(cam)
	var post_layer := CanvasLayer.new()
	post_layer.layer = 5
	add_child(post_layer)
	_post = ColorRect.new()
	_post.set_anchors_preset(Control.PRESET_FULL_RECT)
	_post.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pm := ShaderMaterial.new()
	pm.shader = load("res://shaders/post.gdshader")
	_post.material = pm
	post_layer.add_child(_post)
	_canvas_mod = CanvasModulate.new()
	add_child(_canvas_mod)
	hud = Hud.new()
	add_child(hud)
	hud.setup(self)
	player = Player.new()
	player.setup(self, GameData.get_char(GameData.selected_id))
	player.died.connect(_on_player_died)
	if GameData.daily_rule() == 1:
		player.speed *= 1.3
	if GameData.daily_rule() == 2:
		player.max_hp = maxi(1, int(player.max_hp / 2))
		player.hp = player.max_hp
	start_floor(1)
	_apply_shader_toggle()
	Settings.quality_changed.connect(_apply_shader_toggle)
	Sfx.play_music("dungeon")
	hud.flash_message("第 1 层 · 卡美洛地下金库", 2.2)

func _make_light_texture() -> Texture2D:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 256
	t.height = 256
	return t

# ---------------------------------------------------------------- 楼层

func start_floor(n: int) -> void:
	floor_n = n
	floor_hurt = false
	portal_open = false
	boss = null
	if is_instance_valid(level):
		if player.get_parent() == level:
			level.remove_child(player)
		level.queue_free()
	level = Node2D.new()
	level.name = "Level"
	level.y_sort_enabled = true   # 俯视 3/4：脚越靠下画得越靠前
	add_child(level)
	move_child(level, 0)

	gen = DungeonGen.new()
	gen.generate(GameData.sub_seed(n, 1), n)
	var accent: Color = FLOOR_ACCENT[n - 1]
	_canvas_mod.color = Color(0.62, 0.66, 0.8) if n < 3 else Color(0.7, 0.58, 0.66)

	var view := DungeonView.new()
	view.z_index = -10
	view.setup(gen, accent)
	level.add_child(view)
	_build_walls()
	_build_astar()
	_build_lights(accent)

	# 传送门（出口房间中心，清怪后点亮）
	portal = Node2D.new()
	portal.set_script(load("res://scripts/portal.gd"))
	portal.position = cell_center(gen.rooms[gen.exit_room].get_center())
	portal.z_index = -5
	level.add_child(portal)

	level.add_child(player)
	player.global_position = cell_center(gen.rooms[gen.start_room].get_center())
	if player.floor_heal > 0.0 and player.hp < player.max_hp:
		player.heal(int(round(player.max_hp * player.floor_heal)))
	player.reset_floor_passive()
	player.knock_vel = Vector2.ZERO
	cam.target = player
	cam.snap_to(player.global_position)
	cam.set_bounds(Rect2(0, 0, DungeonGen.W * TILE, DungeonGen.H * TILE))
	_spawn_enemies(n)
	_build_events()
	coin_rng.seed = GameData.sub_seed(n, 6)
	if GameData.daily_rule() == 3:
		var rng := RandomNumberGenerator.new()
		rng.seed = GameData.sub_seed(n, 7)
		var pool := UPGRADES.duplicate()
		for i in 2:
			grant_upgrade(pool.pop_at(rng.randi_range(0, pool.size() - 1)))
	_apply_shader_toggle()

func _build_walls() -> void:
	var body := StaticBody2D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	level.add_child(body)
	# 每行把连续的实心格合并成一个矩形碰撞体
	for y in DungeonGen.H:
		var x := 0
		while x < DungeonGen.W:
			if gen.is_solid(Vector2i(x, y)):
				var x0 := x
				while x < DungeonGen.W and gen.is_solid(Vector2i(x, y)):
					x += 1
				var cs := CollisionShape2D.new()
				var rs := RectangleShape2D.new()
				rs.size = Vector2((x - x0) * TILE, TILE)
				cs.shape = rs
				cs.position = Vector2(x0 * TILE + (x - x0) * TILE * 0.5, y * TILE + TILE * 0.5)
				body.add_child(cs)
			else:
				x += 1

func _build_astar() -> void:
	astar = AStarGrid2D.new()
	astar.region = Rect2i(0, 0, DungeonGen.W, DungeonGen.H)
	astar.cell_size = Vector2(TILE, TILE)
	astar.offset = Vector2(TILE * 0.5, TILE * 0.5)
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.update()   # update() 会清掉实心标记，所以先 update 再标墙
	for y in DungeonGen.H:
		for x in DungeonGen.W:
			if gen.is_solid(Vector2i(x, y)):
				astar.set_point_solid(Vector2i(x, y), true)

func _build_lights(accent: Color) -> void:
	var lamp_tex: Texture2D = load("res://assets/props/lamp.png") if ResourceLoader.exists("res://assets/props/lamp.png") else null
	var lamps := Node2D.new()
	lamps.name = "Lamps"
	lamps.y_sort_enabled = true
	level.add_child(lamps)
	for c in gen.lamps:
		if gen.cell(c) != DungeonGen.FLOOR:
			continue
		var p := cell_center(c)
		if lamp_tex:
			var s := Sprite2D.new()
			s.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			s.texture = lamp_tex
			var k := 58.0 / lamp_tex.get_height()
			s.scale = Vector2(k, k)
			s.offset = Vector2(0, -lamp_tex.get_height() * 0.5)
			s.position = p + Vector2(0, 12)
			lamps.add_child(s)
		var l := PointLight2D.new()
		l.texture = light_texture
		l.color = Color(0.55, 0.9, 1.0) if floor_n < 3 else Color(1.0, 0.45, 0.5)
		l.energy = 1.1
		l.texture_scale = 2.6
		l.position = p + Vector2(0, -20)
		l.add_to_group("fancy_light")
		lamps.add_child(l)
	# 冷月光柱：每个房间一道斜向光束（加色混合）
	_moon = Node2D.new()
	_moon.set_script(load("res://scripts/moonbeams.gd"))
	_moon.set("rooms", gen.rooms)
	_moon.set("tint", accent.lerp(Color(0.8, 0.9, 1.0), 0.6))
	level.add_child(_moon)

func _spawn_enemies(n: int) -> void:
	enemies_alive = 0
	var rng := RandomNumberGenerator.new()
	rng.seed = GameData.sub_seed(n, 2)   # 刷怪用独立子种子
	for ri in gen.rooms.size():
		if ri == gen.start_room:
			continue   # 安全出生：起始房间不刷怪
		var cells := gen.room_floor_cells(ri)
		if cells.is_empty():
			continue
		var count := rng.randi_range(2, 3) + (n - 1)
		if n == GameData.FLOORS and ri == gen.exit_room:
			_spawn("boss", cell_center(gen.rooms[ri].get_center()), n, rng)
			count = 2
		count = enemy_count(count)
		for i in count:
			# 不放回地抽格子：两只怪生成在同一点时，物理引擎分不开重叠的刚体，
			# 会把它们挤穿墙，卡在墙里每帧来回弹（“莫名跳动”）
			if cells.is_empty():
				cells = gen.room_floor_cells(ri)
			var c: Vector2i = cells.pop_at(rng.randi_range(0, cells.size() - 1))
			var enemy := _spawn(_roll_kind(n, rng), cell_center(c), n, rng)
			if rng.randf() < elite_chance(n):
				enemy.apply_elite(["狂暴", "护盾", "分裂", "吸血"][rng.randi_range(0, 3)])

func _roll_kind(n: int, rng: RandomNumberGenerator) -> String:
	var w: Dictionary = SPAWN_WEIGHTS[n]
	var total := 0
	for k in w:
		total += w[k]
	var r := rng.randi_range(1, total)
	for k in w:
		r -= w[k]
		if r <= 0:
			return k
	return "grunt"

func _spawn(kind_id: String, pos: Vector2, n: int, rng: RandomNumberGenerator) -> Enemy:
	var k: Dictionary = ENEMY_KINDS[kind_id].duplicate()
	if kind_id == "boss" and GameData.selected_id == "mordred":
		k.name = "堕落兰斯洛特"
		k.sprite = "res://assets/sprites/chars/lancelot_evil.png"
		k.portrait = "lancelot_evil"
	k["archive_id"] = kind_id
	var e := Enemy.new()
	e.setup(self, k, n, rng)
	e.position = pos
	level.add_child(e)
	enemies_alive += 1
	if kind_id == "boss":
		boss = e
	return e

## Boss 第一次发现玩家：换 Boss 战音乐 + 咆哮
func on_boss_engaged() -> void:
	Sfx.play_music("boss", 0.8)
	Sfx.play_at("roar", boss.global_position if is_instance_valid(boss) else player.global_position, 0.0, 3.0)
	hud.flash_message("莫德雷德：「卡美洛将属于我！」", 2.4)
	Fx.shake(0.5)

func on_enemy_died(e: Enemy) -> void:
	# 先登记子体再扣母体，最后一个分裂精英不会提前开启传送门。
	if e.elite == "分裂":
		for i in 2:
			var child := Enemy.new()
			var rng := RandomNumberGenerator.new()
			rng.seed = GameData.sub_seed(floor_n, 4) + normal_kills * 2 + i
			child.setup(self, e.kind, floor_n, rng)
			child.max_hp = maxi(1, int(round(e.max_hp * 0.35)))
			child.hp = child.max_hp
			child.scale = Vector2.ONE * 0.7
			child.position = e.position
			level.add_child(child)
			enemies_alive += 1
	if e.elite != "":
		elite_kills += 1
	enemies_alive -= 1
	if e.is_boss:
		bosses_killed += 1
	else:
		normal_kills += 1
	Progress.record_kill(e.kind.get("archive_id", "grunt"), normal_kills + bosses_killed)
	if GameData.daily_rule() == 4 and player.global_position.distance_to(e.global_position) < 85.0:
		player.take_damage(12, Vector2.ZERO, "死亡爆炸")
	drop_coins(e.position, 5 if e.elite != "" else coin_rng.randi_range(1, 2))
	player.on_kill()
	if e == boss:
		hud.flash_message("莫德雷德倒下了！", 2.5)
	if enemies_alive <= 0 and not portal_open:
		portal_open = true
		if not floor_hurt:
			Progress.award("clean")
		portal.set("active", true)
		Sfx.play_at("portal", portal.global_position, 0.0, 4.0)
		if floor_n == GameData.FLOORS:
			Sfx.play_music("dungeon", 2.0)   # Boss 倒下，回到平静的地牢音乐
		hud.flash_message("传送门已开启" if floor_n < GameData.FLOORS else "圣杯之门已开启", 2.2)
		Fx.shake(0.3)

# ---------------------------------------------------------------- 每帧

func _physics_process(dt: float) -> void:
	if over:
		return
	run_time += dt
	if Input.is_action_just_pressed("interact") and not hud.choosing():
		var event := nearby_event()
		if event:
			event.interact()
	if portal_open and not hud.choosing() and is_instance_valid(player) and not player.dead:
		if player.global_position.distance_to(portal.global_position) < 34.0:
			_enter_portal()

func _enter_portal() -> void:
	if floor_n >= GameData.FLOORS:
		_finish(true, "")
		return
	get_tree().paused = true
	Sfx.play("teleport", 0.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = GameData.sub_seed(floor_n, 3)
	var pool := UPGRADES.duplicate()
	var picks := []
	for i in 3:
		picks.append(pool.pop_at(rng.randi_range(0, pool.size() - 1)))
	hud.show_choices(picks, _apply_upgrade)

func _apply_upgrade(u: Dictionary) -> void:
	var before := player.synergies()
	grant_upgrade(u)
	get_tree().paused = false
	start_floor(floor_n + 1)
	if player.synergies() == before:
		hud.flash_message("第 %d 层 · %s" % [floor_n, ["", "卡美洛地下金库", "霓虹墓窟", "叛逆者王座"][floor_n]], 2.2)

## 所有来源共用效果，只有传送门回调推进楼层。
func grant_upgrade(u: Dictionary) -> void:
	Progress.record_blessing(u.id)
	var before := player.synergies()
	player.blessings[u.id] = player.blessing_level(u.id) + 1
	Sfx.play("pick", 0.0)
	match u.id:
		"dmg": player.dmg_mult *= 1.2
		"atk": player.atk_speed *= 1.18
		"hp":
			player.max_hp += 25
			player.hp = player.max_hp
		"spd": player.speed *= 1.12
		"range":
			player.range_mult *= 1.2
			player.extra_bolts += 1
		"steal": player.lifesteal += 3
		"cd": player.skill_cd_mult *= 0.75
	hud.flash_message("获得赐福：%s · 等级 %d" % [u.name, player.blessing_level(u.id)], 2.2)
	for synergy in player.synergies():
		if synergy not in before:
			hud.flash_message("赐福联动：" + synergy, 3.0)

func _on_player_died(cause: String) -> void:
	_finish(false, cause)

func _finish(victory: bool, cause: String) -> void:
	if over:
		return
	over = true
	Fx.reset_time()
	Sfx.stop_music(0.6)
	Sfx.play("victory" if victory else "death", 0.0)
	var c := GameData.get_char(GameData.selected_id)
	var lines := "角色：%s「%s」\n种子：%d    抵达：第 %d/%d 层\n击杀：%d    用时：%d 秒" % [
		c.name, c.title, GameData.run_seed, floor_n, GameData.FLOORS, player.kills, int(run_time)]
	if not victory:
		lines += "\n致命一击：%s" % cause
	earned_shards = Progress.settle(normal_kills, floor_n, bosses_killed, victory, elite_kills, 2 if GameData.nightmare else 1)
	if victory:
		Progress.record_win(GameData.selected_id, GameData.daily_date != 0, GameData.nightmare)
	lines += "\n难度：" + GameData.mode_name()
	if GameData.daily_date != 0:
		var improved := Progress.record_daily(GameData.daily_date, floor_n, normal_kills + bosses_killed, run_time)
		lines += "\n今日最佳：%s\n%s" % [Progress.daily_best(GameData.daily_date), "刷新纪录！" if improved else "未刷新纪录"]
	lines += "\n本局获得 %d 圣杯碎片（共 %d）" % [earned_shards, Progress.shards]
	hud.show_end(victory, lines)

func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("toggle_ai"):
		GameData.toggles.ai = not GameData.toggles.ai
		hud.flash_message("A* 寻路 AI：" + ("开" if GameData.toggles.ai else "关"))
		Sfx.play("click", 0.0)
	elif e.is_action_pressed("toggle_feel"):
		GameData.toggles.feel = not GameData.toggles.feel
		Fx.reset_time()
		hud.flash_message("动作手感：" + ("开" if GameData.toggles.feel else "关"))
		Sfx.play("click", 0.0)
	elif e.is_action_pressed("toggle_shader"):
		GameData.toggles.shader = not GameData.toggles.shader
		_apply_shader_toggle()
		hud.flash_message("冷月光影：" + ("开" if GameData.toggles.shader else "关"))
		Sfx.play("click", 0.0)
	elif e.is_action_pressed("toggle_path"):
		GameData.toggles.debug_path = not GameData.toggles.debug_path
		Sfx.play("click", 0.0)
	elif e.is_action_pressed("toggle_mute"):
		hud.flash_message("声音：" + ("关" if Sfx.toggle_mute() else "开"))
	elif e.is_action_pressed("restart") and over:
		restart_run()
	# Esc 由 HUD 处理（暂停菜单在树暂停时也要能响应）

## 同角色、新种子再来一局
func restart_run() -> void:
	get_tree().paused = false
	Fx.reset_time()
	GameData.custom_seed = -1
	GameData.new_run()
	get_tree().reload_current_scene()

func _apply_shader_toggle() -> void:
	var on: bool = GameData.toggles.shader and Settings.quality != 2
	_post.visible = on
	_canvas_mod.visible = on
	for l in get_tree().get_nodes_in_group("fancy_light"):
		l.visible = on
	if is_instance_valid(player):
		player.get_node("Light").visible = on
	if is_instance_valid(_moon):
		_moon.visible = on
	for n in get_tree().get_nodes_in_group("enemies"):
		n.visual.refresh_glow()
	if is_instance_valid(player):
		player.visual.refresh_glow()

# ---------------------------------------------------------------- 工具

func cell_center(c: Vector2i) -> Vector2:
	return Vector2(c.x * TILE + TILE * 0.5, c.y * TILE + TILE * 0.5)

func world_to_cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / TILE), floori(p.y / TILE))

func is_solid_world(p: Vector2) -> bool:
	return gen.is_solid(world_to_cell(p))

func line_of_sight(a: Vector2, b: Vector2) -> bool:
	var d := a.distance_to(b)
	var steps := int(d / 10.0) + 1
	for i in range(1, steps):
		if is_solid_world(a.lerp(b, i / float(steps))):
			return false
	return true

## 身体有宽度：沿两侧再各测一条视线，避免擦着柱角卡住
func clear_path(a: Vector2, b: Vector2, r: float) -> bool:
	var n := (b - a).normalized().orthogonal() * r * 0.9
	return line_of_sight(a + n, b + n) and line_of_sight(a - n, b - n)

func find_path(from: Vector2, goal: Vector2i) -> PackedVector2Array:
	var s := world_to_cell(from)
	if gen.is_solid(s) or gen.is_solid(goal):
		return PackedVector2Array()
	return astar.get_point_path(s, goal, true)

func spawn_bolt(pos: Vector2, vel: Vector2, dmg: int, from_player: bool, color: Color, size: float, pierce: int, homing: float) -> Projectile:
	var b := Projectile.new()
	b.game = self
	b.vel = vel
	b.damage = dmg
	b.from_player = from_player
	b.color = color
	b.radius = size
	b.pierce = pierce
	b.homing = homing
	b.position = pos
	level.add_child(b)
	return b

## 房间事件和奖励使用独立用途的子种子。
func _build_events() -> void:
	events.clear()
	for i in gen.events.size():
		var info: Dictionary = gen.events[i]
		var event := RoomEvent.new()
		event.game = self
		event.kind = info.kind
		event.position = cell_center(info.cell)
		event.rng.seed = GameData.sub_seed(floor_n, 5) + i * 7919
		level.add_child(event)
		events.append(event)

func nearby_event() -> RoomEvent:
	if not is_instance_valid(player) or player.dead or over:
		return null
	var nearest: RoomEvent = null
	var distance := 72.0
	for event in events:
		if not is_instance_valid(event) or event.used:
			continue
		var d := player.position.distance_to(event.position)
		if d < distance and line_of_sight(player.position, event.position):
			distance = d
			nearest = event
	return nearest

func drop_coins(pos: Vector2, amount: int) -> RoomEvent:
	var coin := RoomEvent.new()
	coin.game = self
	coin.kind = "coin"
	coin.amount = amount
	coin.position = pos
	level.add_child(coin)
	return coin

func offer_blessings(rng: RandomNumberGenerator) -> void:
	var pool := UPGRADES.duplicate()
	var picks := []
	for i in 3:
		picks.append(pool.pop_at(rng.randi_range(0, pool.size() - 1)))
	get_tree().paused = true
	hud.show_choices(picks, func(u):
		grant_upgrade(u)
		get_tree().paused = false)

func enemy_count(base: int) -> int:
	return int(ceil(base * 1.4)) if GameData.nightmare else base

func elite_chance(n: int) -> float:
	return minf(1.0, [0.05, 0.12, 0.2][n - 1] * (2.0 if GameData.nightmare else 1.0) * (3.0 if GameData.daily_rule() == 0 else 1.0))
