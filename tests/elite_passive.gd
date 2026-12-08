extends Node
## 受控战斗回归：精英属性、分裂计数与十三名角色的被动。

var fails: Array[String] = []
var game: Node
var p: Player
var rng := RandomNumberGenerator.new()

func check(ok: bool, label: String) -> void:
	print("  [%s] %s" % ["OK" if ok else "FAIL", label])
	if not ok:
		fails.append(label)

func spawn(affix := "") -> Enemy:
	var e: Enemy = game._spawn("grunt", p.global_position + Vector2(30, 0), 1, rng)
	e.set_physics_process(false)
	if affix != "":
		e.apply_elite(affix)
	return e

func clear() -> void:
	for e in get_tree().get_nodes_in_group("enemies"):
		e.remove_from_group("enemies")
		e.queue_free()
	for b in get_tree().get_nodes_in_group("player_bolts"):
		b.queue_free()
	game.enemies_alive = 0
	game.portal_open = false
	game.portal.set("active", false)

func character(id: String) -> void:
	p.data = GameData.get_char(id)
	p.max_hp = p.data.hp
	p.hp = p.max_hp
	p.invuln = 0.0
	p.crit_chance = 0.0
	p.dmg_mult = 1.0
	p.knock_vel = Vector2.ZERO
	p._dash_t = 0.0
	p.reset_floor_passive()

func _ready() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	game = get_tree().current_scene
	game.hud.auto_pause = false
	game.hud.resume()
	game.set_physics_process(false)
	p = game.player
	p.set_physics_process(false)
	GameData.toggles.feel = false
	clear()
	character("merlin")
	var e := spawn("狂暴")
	check(e.max_hp == 84 and is_equal_approx(e.scale.x, 1.15), "精英生命与体型")
	check(is_equal_approx(e.speed, 135 * 1.35) and is_equal_approx(e.cooldown_mult, 0.7), "狂暴移速与冷却")
	p.invuln = 99.0
	e._change("windup")
	e.state_t = e.windup_time()
	e._physics_process(0.0)
	check(is_equal_approx(e.attack_cd, 0.7), "狂暴实际出招后的冷却缩短")
	clear()
	e = spawn("护盾")
	e.take_damage(10, Vector2.ZERO, "")
	check(e.hp == e.max_hp and e.shield == 32, "护盾先承受伤害")
	check(e.visual.mat.get_shader_parameter("flash_color") == Color(0.2, 0.6, 1.0), "护盾受击蓝光")
	e.take_damage(40, Vector2.ZERO, "")
	check(e.shield == 0 and e.hp == e.max_hp - 8, "护盾溢出伤害扣生命")
	clear()
	e = spawn("吸血")
	p.invuln = 0.0
	e.hp -= 25
	e.damage_player(10, Vector2.ZERO, "测试")
	check(e.hp == e.max_hp - 15, "吸血回复实际造成的伤害")
	e.damage_player(10, Vector2.ZERO, "测试")
	check(e.hp == e.max_hp - 15, "玩家无敌时不吸血")
	clear()
	var elites_before: int = game.elite_kills
	e = spawn("分裂")
	e.take_damage(9999, Vector2.ZERO, "")
	check(game.enemies_alive == 2 and not game.portal_open, "分裂子体计入剩余数量且不提前开门")
	for child in get_tree().get_nodes_in_group("enemies"):
		child.set_physics_process(false)
		check(child.elite == "" and child.max_hp == 29 and is_equal_approx(child.scale.x, 0.7), "子体生命体型与禁止再分裂")
		child.take_damage(9999, Vector2.ZERO, "")
	check(game.enemies_alive == 0 and game.portal_open, "清完子体才开门")
	check(game.elite_kills == elites_before + 1, "子体不重复计精英奖励")
	check(Progress.settle(0, 0, 0, false, 1) == 5, "精英额外五碎片接入存档结算")
	clear()
	var boss: Enemy = game._spawn("boss", p.global_position, 1, rng)
	boss.set_physics_process(false)
	boss.apply_elite("分裂")
	check(boss.elite == "" and boss.max_hp == 950, "首领不会变成精英")
	clear()
	character("arthur")
	e = spawn()
	p.deal_hit(e, 25, Vector2.ZERO, "")
	check(e.hp == 10, "亚瑟近距离光环加伤")
	e.hp = e.max_hp
	e.global_position = p.global_position + Vector2(150, 0)
	p.deal_hit(e, 25, Vector2.ZERO, "")
	check(e.hp == 13, "光环范围外不加伤")
	clear()
	character("mordred")
	p.hp = 20
	e = spawn()
	p.deal_hit(e, 20, Vector2.ZERO, "")
	check(e.hp == 13, "莫德雷德低血加伤")
	clear()
	character("assassin")
	e = spawn()
	e.facing = Vector2.RIGHT
	p.deal_hit(e, 20, Vector2.ZERO, "")
	check(e.hp == 8, "刺客背刺加伤")
	e.hp = e.max_hp
	e.facing = Vector2.LEFT
	p.deal_hit(e, 20, Vector2.ZERO, "")
	check(e.hp == 18, "正面不触发背刺")
	clear()
	character("guinevere")
	p.take_damage(999, Vector2.ZERO, "测试")
	check(p.hp == 1 and not p.dead and p.rose_used, "桂妮薇儿每层免死")
	p.reset_floor_passive()
	check(not p.rose_used, "换层重置玫瑰庇护")
	clear()
	character("merlin")
	e = spawn()
	e.global_position = p.global_position
	var target := spawn()
	target.global_position = p.global_position + Vector2(30, 0)
	var bolt: Projectile = game.spawn_bolt(e.hit_center(), Vector2.RIGHT * 430, 20, true, Color.WHITE, 2, 0, 0)
	bolt.set_physics_process(false)
	bolt._physics_process(0.0)
	check(bolt.bounced and e.hp == 18 and bolt.damage == 12, "梅林实际弹道命中后弹射六成伤害")
	bolt.global_position = target.hit_center()
	bolt._physics_process(0.0)
	check(target.hp == 26 and bolt.is_queued_for_deletion(), "弹射命中第二目标且不会再次弹射")
	clear()
	character("lancelot_good")
	e = spawn()
	for i in 6:
		p.deal_hit(e, 1, Vector2.ZERO, "")
	check(p.combo_stacks == 5 and is_equal_approx(p.effective_atk_speed(), 1.3), "连击五层攻速上限")
	p.passive_tick(2.1, false)
	check(p.combo_stacks == 0, "两秒断连清空")
	clear()
	character("servant")
	p.passive_tick(0.8, false)
	p.take_damage(10, Vector2.ZERO, "测试")
	check(p.hp == p.max_hp - 7, "忠臣站定减伤")
	p.passive_tick(0.01, true)
	check(p.still_t == 0, "移动清除坚守")
	clear()
	character("gawain")
	p.passive_tick(8.0, false)
	e = spawn()
	e.max_hp = 200
	e.hp = 200
	p.aim_dir = Vector2.RIGHT
	p._use(p.data.primary, true)
	check(e.hp == 136 and not p.sun_ready and not p._fx.is_empty(), "高文蓄能攻击翻倍并生成特效")
	clear()
	character("percival")
	e = spawn()
	e.global_position = p.global_position + Vector2(145, 0)
	p._use(p.data.primary, true)
	check(e.hp == 14, "帕西瓦尔突刺延伸命中原射程外目标")
	clear()
	character("morgana")
	e = spawn()
	e.hp = 100
	for i in 3:
		p.deal_hit(e, 1, Vector2.ZERO, "medium")
	check(e.hp == 75 and e.curses == 0, "莫甘娜三层诅咒爆炸")
	clear()
	character("oberon")
	e = spawn()
	p.deal_hit(e, 10, Vector2.ZERO, "medium")
	check(e.marked and e.hp == 26, "奥伯伦弩箭标记增伤")
	clear()
	character("lancelot_evil")
	e = spawn()
	p._dash_hits.clear()
	p.dash_passive(p.global_position, p.global_position + Vector2(60, 0))
	p.dash_passive(p.global_position, p.global_position + Vector2(60, 0))
	check(e.hp == 14, "黑暗冲锋沿路径命中且单次不重复")
	clear()
	character("minion")
	for i in 4:
		p.invuln = 0.0
		p.take_damage(1, Vector2.ZERO, "测试")
	e = spawn()
	p._use(p.data.primary, true)
	check(e.hp == 3 and p.fury_stacks == 0, "爪牙三层怒火由下一次攻击消耗")
	check(GameData.CHARACTERS.all(func(c): return c.has("passive") and c.passive.has("name") and c.passive.has("desc")), "十三名角色都有被动说明")
	clear()
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
	for i in 4:
		await get_tree().process_frame
	var menu = get_tree().current_scene
	for resolution in [Vector2i(1280, 720), Vector2i(2048, 1536)]:
		get_tree().root.size = resolution
		for c in GameData.CHARACTERS:
			menu._select(c.id)
			for i in 4:
				await get_tree().process_frame
			var screen := get_viewport().get_visible_rect()
			check(menu._weapons.text.contains(c.passive.name) and menu._weapons.text.contains(c.passive.desc), "选人显示被动：" + c.name)
			check(screen.encloses(menu._weapons.get_global_rect()) and screen.encloses(menu._start.get_global_rect()), "详情与开始按钮在屏内：%s %s" % [c.name, resolution])
	print("ELITETEST end: failures=", fails.size())
	Sfx.quit_clean(0 if fails.is_empty() else 1)
