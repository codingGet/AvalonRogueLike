extends Node
## 战斗手感回归：--feeltest，固定步进判定与输入，真实计时验证慢镜头和暂停。

var _fails: Array[String] = []

func _check(cond: bool, what: String) -> void:
	print("  [%s] %s" % ["OK" if cond else "FAIL", what])
	if not cond:
		_fails.append(what)

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout

func _ready() -> void:
	_run()

func _run() -> void:
	await _wait(1.0)
	var game := get_tree().current_scene
	game.hud.auto_pause = false
	if get_tree().paused:
		game.hud.resume()
	for e in get_tree().get_nodes_in_group("enemies"):
		e.set_physics_process(false)
	var p: Player = game.player
	p.set_physics_process(false)
	p.visual.set_process(false)
	var shake: float = Settings.shake
	var feel: bool = GameData.toggles.feel
	GameData.toggles.feel = true
	Settings.shake = 1.0
	var rng := RandomNumberGenerator.new()
	game._spawn("grunt", p.global_position + Vector2(40, 0), 1, rng)
	var e: Enemy = game.level.get_child(game.level.get_child_count() - 1)
	e.set_physics_process(false)
	e.max_hp = 1000
	e.hp = 1000
	p.crit_chance = 0.0
	p.deal_hit(e, 10, Vector2.ZERO, "")
	var normal := Fx.last_hit_duration
	p.deal_hit(e, 30, Vector2.ZERO, "")
	var heavy := Fx.last_hit_duration
	p.deal_hit(e, 10, Vector2(380, 0), "", true)
	_check(Fx.last_hit_duration > normal, "低伤害的重击退武器也使用重击顿帧")
	p.crit_chance = 1.0
	var hp := e.hp
	p.deal_hit(e, 10, Vector2.ZERO, "")
	var critical := Fx.last_hit_duration
	# 亚瑟近距离被动与暴击叠乘，不能把最终伤害写死为无被动时的 16。
	var crit_damage := int(round(10 * 1.12 * 1.6))
	_check(hp - e.hp == crit_damage and critical > heavy and heavy > normal, "暴击伤害乘 1.6，普通、重击、暴击顿帧递增")
	var label_found := false
	for child in game.level.get_children():
		if child is Label and child.text == "暴击 %d！" % crit_damage:
			label_found = child.get_theme_font_size("font_size") == 32 and child.get_theme_color("font_color").g > 0.9
	_check(label_found, "暴击数字更大、更黄并显示暴击字样")
	Settings.shake = 0.0
	Fx.impact()
	_check(is_equal_approx(Fx.last_hit_duration, normal * 0.5), "震屏强度为零时顿帧减半")
	Settings.shake = 1.0
	Fx.reset_time()
	Fx.impact()
	await _wait(0.01)
	_check(Engine.time_scale < 1.0, "普通顿帧实际跨帧生效")
	await _wait(0.06)
	_check(Engine.time_scale == 1.0, "普通顿帧按真实时间结束")
	var alive: int = game.enemies_alive
	game.enemies_alive = 1
	e.take_damage(9999, Vector2.ZERO, "")
	_check(Fx.last_hit_duration > critical, "击杀本层最后敌人的顿帧最长")
	game.enemies_alive = alive - 1
	Fx.reset_time()

	# 冲刺取消覆盖 arc、thrust 的两个后半段帧，以及前半段缓冲和过期。
	for weapon in [GameData.get_char("arthur").primary, GameData.get_char("lancelot_good").primary]:
		for progress in [0.5, 0.85]:
			p._dash_t = 0.0
			p.cd_dash = 0.0
			p._use(weapon, true)
			p.visual._animate(p.visual._atk_dur * progress)
			p.request_dash(Vector2.RIGHT)
			_check(p._dash_t == p.DASH_TIME and not p.visual.attacking() and p.visual.body.texture == p.visual.idle_tex and p.cd_dash == p.dash_cd, "%s 后半段立即冲刺、结束攻击帧并消耗冷却" % weapon.type)
		p._dash_t = 0.0
		p.cd_dash = 0.0
		p._use(weapon, true)
		p.request_dash(Vector2.UP)
		_check(p._dash_t == 0.0 and p._dash_buffer <= 0.15, "前半段冲刺进入短缓冲")
		p.visual._animate(p.visual._atk_dur * 0.46)
		p._update_dash_buffer(0.01)
		_check(p._dash_t > 0.0 and not p.visual.attacking() and p._dash_dir == Vector2.UP, "进入第 2 帧时消费缓冲并取消动作")
		p._dash_t = 0.0
		p.cd_dash = 0.0
		p._use(weapon, true)
		p.request_dash(Vector2.UP)
		p._update_dash_buffer(0.16)
		p.visual._animate(p.visual._atk_dur * 0.5)
		p._update_dash_buffer(0.01)
		_check(p._dash_t == 0.0, "超过 0.15 秒的缓冲不触发冲刺")
	p.cd_dash = 1.0
	p.request_dash(Vector2.RIGHT)
	_check(p._dash_t == 0.0 and p.cd_dash == 1.0, "冲刺冷却期间不能取消攻击")
	p.visual.cancel_attack()
	# 最慢的高文重斩从起手就请求冲刺，也应在缓冲过期前进入可取消帧。
	p._dash_t = 0.0
	p.cd_dash = 0.0
	p._use(GameData.get_char("gawain").primary, true)
	p.request_dash(Vector2.RIGHT)
	for i in 9:
		p.visual._animate(1.0 / 60.0)
		p._update_dash_buffer(1.0 / 60.0)
	_check(p._dash_t > 0.0 and p._dash_buffer == 0.0 and not p.visual.attacking(), "高文重斩起手请求在 0.15 秒缓冲内取消并冲刺")
	p._dash_t = 0.0

	# 玩家换位后，前摇方向与扇区判定保持锁定。
	game._spawn("grunt", p.global_position + Vector2(100, 0), 1, rng)
	e = game.level.get_child(game.level.get_child_count() - 1)
	e.set_physics_process(false)
	var origin := e.global_position
	p.global_position = origin + Vector2(30, 0)
	e._change("windup")
	var locked := e.tele_dir
	p.global_position = origin + Vector2(0, 30)
	e._physics_process(e.windup_time() + 0.01)
	_check(e.tele_dir == locked, "近战前摇方向在开始时锁定")
	p.invuln = 0.0
	hp = p.hp
	e._strike(p, 30.0)
	_check(p.hp == hp, "玩家在扇形外不受伤")
	p.global_position = origin + locked * 30.0
	p.invuln = 0.0
	e._strike(p, 30.0)
	_check(p.hp == hp - int(e.kind.dmg), "玩家在扇形内受到伤害")
	p.invuln = 0.0
	p.global_position = origin + locked * (e.melee_reach() + 1.0)
	hp = p.hp
	e._strike(p, e.melee_reach() + 1.0)
	_check(p.hp == hp, "超出预警半径不受伤")

	game._spawn("boss", origin + Vector2(150, 0), 1, rng)
	var boss: Enemy = game.boss
	boss.set_physics_process(false)
	Fx.reset_time()
	boss.take_damage(boss.max_hp, Vector2.ZERO, "")
	await _wait(0.2)
	_check(Engine.time_scale < 0.3, "Boss 死亡后进入约四分之一速度慢镜头")
	var left := Fx._boss_left
	game.hud.open_pause()
	await _wait(0.25)
	_check(Engine.time_scale == 1.0 and is_equal_approx(Fx._boss_left, left), "暂停菜单正常计时且保留慢镜头进度")
	game.hud.resume()
	_check(Engine.time_scale < 1.0, "关闭暂停后正确恢复慢镜头")
	await _wait(1.5)
	_check(is_equal_approx(Engine.time_scale, 1.0), "Boss 慢镜头缓回正常速度")
	Settings.shake = shake
	GameData.toggles.feel = feel
	Fx.reset_time()
	print("FEELTEST end: %s fails=%s" % ["PASS" if _fails.is_empty() else "FAIL", str(_fails)])
	Sfx.quit_clean(0 if _fails.is_empty() else 1)
