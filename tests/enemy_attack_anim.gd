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
		e.queue_free()
		await get_tree().process_frame
	print("ENEMYATK end: %s fails=%s" % ["PASS" if _fails.is_empty() else "FAIL", str(_fails)])
	Sfx.quit_clean(0 if _fails.is_empty() else 1)
