extends Node
## 敌人攻击动作测试：每种敌人在玩家身边生成一只，强制出招，检查
##   蓄力期间停在第 0 帧（举起武器）→ 前摇结束切到挥出/送出帧 → 结束回到站立图，并朝向玩家。
##   godot --path . res://scenes/game.tscn -- --char=arthur --seed=42 --enemyatktest [--atkshot=dir]
## 带 --atkshot（需要窗口模式）时每种敌人在蓄力帧和挥出帧各截一张图。

const KINDS := ["grunt", "drone", "dasher", "caster", "tank", "boss"]

var _fails: Array[String] = []
var shot_dir := ""

func _check(cond: bool, what: String) -> void:
	print("  [%s] %s" % ["OK" if cond else "FAIL", what])
	if not cond:
		_fails.append(what)

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout

## 死亡停留和淡出按游戏时间计时，Boss 慢镜头期间也保持相同断言边界。
func _wait_game(sec: float) -> void:
	var elapsed := 0.0
	while elapsed < sec:
		await get_tree().process_frame
		elapsed += get_process_delta_time()

func _shot(name: String) -> void:
	if shot_dir == "":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [shot_dir, name])
	print("  shot saved ", name)

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--atkshot="):
			shot_dir = a.substr(10)
	_run()

func _run() -> void:
	await _wait(1.0)
	var game := get_tree().current_scene
	game.hud.auto_pause = false
	if get_tree().paused:
		game.hud.resume()
	var p = game.player
	p.invuln = 9999.0
	p.set_physics_process(false)
	# 场上原有的敌人全部冻结，只看测试生成的那一只
	for o in get_tree().get_nodes_in_group("enemies"):
		o.set_physics_process(false)
		o.visible = false
	var rng := RandomNumberGenerator.new()
	for id in KINDS:
		var k: Dictionary = game.ENEMY_KINDS[id]
		var dist: float = 40.0 + k.radius + p.radius
		game._spawn(id, p.global_position + Vector2(dist, 0), 1, rng)
		var e: Enemy = game.boss if id == "boss" else game.level.get_child(game.level.get_child_count() - 1)
		var v := e.visual
		await get_tree().process_frame
		print("ENEMYATK ", id)
		_check(v.attack_frames.size() == 4, "%s 有 4 帧攻击动作（%d）" % [id, v.attack_frames.size()])
		if v.attack_frames.size() != 4:
			e.queue_free()
			continue
		e.aware = true
		e.attack_cd = 99.0
		var st := "charge_windup" if k.ai == "dasher" else "windup"
		e.tele_dir = (p.global_position - e.global_position).normalized()
		e._change(st)
		var hold: float = e.charge_time() if st == "charge_windup" else e.windup_time()
		await _wait(hold * 0.5)
		_check(v.attacking() and v.body.texture == v.attack_frames[0], "%s 蓄力时停在第 0 帧" % id)
		_check(v.body.flip_h, "%s 蓄力时朝向左边的玩家（翻转）" % id)
		await _shot(id + "_windup")
		var seen := {}
		var t := 0.0
		while t < hold * 0.5 + 0.6 and (v.attacking() or t < hold * 0.5):
			var f := v.attack_frames.find(v.body.texture)
			if f >= 1 and not seen.has(f):
				seen[f] = true
				if f == 2:
					await _shot(id + "_strike")
			await get_tree().process_frame
			t += get_process_delta_time()
		_check(seen.has(1) and seen.has(2), "%s 前摇结束后播放挥出和送出帧 %s" % [id, str(seen.keys())])
		await _wait(0.1)
		_check(not v.attacking() and not v.attack_frames.has(v.body.texture), "%s 动作结束回到站立图" % id)
		e.set_physics_process(false)
		if e.is_boss:
			_check_boss(e, p)
		await _check_hurt_death(e, id)
		await get_tree().process_frame
	# 玩家选择莫德雷德时，复测替换 Boss 的全部专属招式和死亡素材。
	var selected: String = GameData.selected_id
	GameData.selected_id = "mordred"
	game._spawn("boss", p.global_position + Vector2(120, 0), 1, rng)
	GameData.selected_id = selected
	var alternate: Enemy = game.boss
	alternate.set_physics_process(false)
	_check(alternate.kind.portrait == "lancelot_evil", "替换 Boss 使用堕落兰斯洛特")
	_check_boss(alternate, p)
	await _check_hurt_death(alternate, "替换 Boss")
	print("ENEMYATK end: %s fails=%s" % ["PASS" if _fails.is_empty() else "FAIL", str(_fails)])
	Sfx.quit_clean(0 if _fails.is_empty() else 1)

## 固定步进验证招式与状态机的时间关系，不依赖无窗口模式的渲染帧率。
func _check_boss(e: Enemy, p: Player) -> void:
	var v := e.visual
	v.set_process(false)
	_check(v.has_seq("charge") and v.has_seq("ring") and v.has_seq("rage"), "%s 专属序列完整" % e.kind.name)
	e._change("charge_windup")
	v._animate(e.charge_time() * 0.5)
	_check(v.body.texture == v.sequences.charge[0], "Boss 冲锋蓄力停在 charge 第 0 帧")
	v._animate(e.charge_time() * 0.5 + 0.01)
	e._physics_process(e.charge_time() + 0.01)
	_check(e.state == "dash" and v.body.texture == v.sequences.charge[1], "Boss 冲刺从 charge 第 1 帧开始")
	v._animate(e.dash_time() * 0.4)
	_check(v.body.texture == v.sequences.charge[2], "Boss 冲锋突刺显示 charge 第 2 帧")
	v._animate(e.dash_time() * 0.4)
	_check(v.body.texture == v.sequences.charge[3], "Boss 急停显示 charge 第 3 帧")
	e._ring_left = 2
	e._change("ring")
	for round_i in 2:
		_check(v.body.texture == v.sequences.ring[0], "第 %d 轮环弹先举枪" % (round_i + 1))
		v._animate(0.25)
		_check(v.sequences.ring.has(v.body.texture), "环弹播放 ring 序列")
		var before: int = get_tree().get_nodes_in_group("enemy_bolts").size()
		e._physics_process(0.45)
		_check(v.body.texture == v.sequences.ring[3] and get_tree().get_nodes_in_group("enemy_bolts").size() == before + 14, "环弹第 3 帧对齐放弹")
		e._physics_process(0.16)
	e.hp = int(e.max_hp * 0.5) - 1
	e.attack_cd = 0.0
	e._change("chase")
	e._boss_think(p, 100.0)
	var pos := e.global_position
	var hp_before := e.hp
	var player_hp := p.hp
	var bolts_before: int = get_tree().get_nodes_in_group("enemy_bolts").size()
	_check(e.state == "rage" and v.body.texture == v.sequences.rage[0], "半血触发 rage 变身")
	for i in 4:
		e.take_damage(9999, Vector2(500, 0), "")
		e._physics_process(0.24)
		v._animate(0.1 if i == 0 else 0.25)
		_check(v.body.texture == v.sequences.rage[i], "变身依次显示 rage 第 %d 帧" % i)
	_check(e.hp == hp_before and e.global_position == pos and p.hp == player_hp and get_tree().get_nodes_in_group("enemy_bolts").size() == bolts_before, "变身期间无敌、原地停留且不攻击")
	_check(e.state == "rage", "变身持续约 1 秒")
	e._physics_process(0.05)
	v._animate(0.1)
	_check(e.state == "chase" and e._boss_phase == 1, "变身结束进入二阶段")
	var outline: Color = v.mat.get_shader_parameter("outline_color")
	_check(outline.g > e.color.g and v.pulse > 0.0, "二阶段描边更亮并持续脉动")
	e.take_damage(1, Vector2.ZERO, "")
	_check(e.hp == hp_before - 1, "变身结束恢复受伤")
	v._animate(0.2)
	Fx.reset_time()   # 固定步进已完成变身，清除反馈留下的真实时间顿帧
	v.set_process(true)

func _check_hurt_death(e: Enemy, id: String) -> void:
	var v := e.visual
	_check(v.has_seq("die"), "%s 有完整死亡序列" % id)
	if not v.has_seq("die"):
		return
	# 动画按游戏时间推进；真实时间等待会受顿帧、Boss 慢镜头和帧调度影响。
	# 固定步进直接检查 0.12 秒边界，避免把慢镜头误判为动画卡住。
	v.set_process(false)
	v.set_motion(Vector2.ZERO)
	e.take_damage(1, Vector2.ZERO, "")
	_check(v.body.texture == v.sequences.die[0], "%s 受击显示 die 第 0 帧" % id)
	v._animate(0.119)
	_check(v.body.texture == v.sequences.die[0], "%s 受击后仰保持到 0.12 秒前" % id)
	v._animate(0.002)
	_check(not v.sequences.die.has(v.body.texture), "%s 受击后恢复原动画" % id)
	v.play_attack(0.3, 0.2)
	e.take_damage(1, Vector2.ZERO, "")
	_check(v.body.texture == v.attack_frames[0], "%s 受击不打断攻击前摇" % id)
	v.set_process(true)
	var alive_before: int = e.game.enemies_alive
	e.take_damage(e.max_hp, Vector2.ZERO, "")
	_check(e.dead and not e.is_in_group("enemies") and e.collision_layer == 0 and e.collision_mask == 0 and e.game.enemies_alive == alive_before - 1, "%s 死亡立即移除碰撞和清怪计数" % id)
	var order: Array[int] = [0]
	var deadline := Time.get_ticks_msec() + 3000   # Boss 死亡先经过真实时间慢镜头
	while v.body.texture != v.sequences.die[3] and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		var frame: int = v.sequences.die.find(v.body.texture)
		if frame != order.back():
			order.append(frame)
	_check(order == [0, 1, 2, 3], "%s 死亡依次显示四帧 %s" % [id, str(order)])
	await _wait_game(0.6)
	_check(is_instance_valid(e) and v.body.texture == v.sequences.die[3] and is_equal_approx(e.modulate.a, 1.0), "%s 躺地停留约 0.6 秒" % id)
	await _wait_game(0.4)
	_check(not is_instance_valid(e), "%s 停留后淡出并移除" % id)
