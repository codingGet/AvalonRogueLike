extends Node
## 近战攻击动作测试：挥剑时切到 Codex 画的攻击帧，结束后回到站立/走路帧。
##   godot --path . res://scenes/game.tscn -- --char=arthur --seed=42 --atktest [--atkshot=out.png]
## 带 --atkshot 时（需要窗口模式）在挥出那一帧截图。

const MELEE := ["arthur", "gawain", "lancelot_good", "percival", "mordred", "lancelot_evil", "servant", "minion", "assassin"]
const RANGED := ["merlin", "guinevere", "oberon", "morgana"]

var _fails: Array[String] = []
var shot := ""

func _check(cond: bool, what: String) -> void:
	print("  [%s] %s" % ["OK" if cond else "FAIL", what])
	if not cond:
		_fails.append(what)

func _wait(sec: float) -> void:
	await get_tree().create_timer(sec, true, false, true).timeout

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--atkshot="):
			shot = a.substr(10)
	_run()

func _run() -> void:
	await _wait(1.0)
	var game := get_tree().current_scene
	game.hud.auto_pause = false
	if get_tree().paused:
		game.hud.resume()
	for e in get_tree().get_nodes_in_group("enemies"):
		e.set_physics_process(false)
	var p = game.player
	p.invuln = 999.0
	p.set_physics_process(false)   # 停掉鼠标/AI 每帧改写瞄准方向，只看动画本身
	var v: ActorVisual = p.visual
	var id: String = p.data.id
	print("ATKTEST start ", id)
	var melee := MELEE.has(id)
	for ranged_id in RANGED:
		await _check_ranged(game, ranged_id)
	if not melee:
		_finish()
		return
	_check(v.attack_frames.size() == 4, "近战角色有 4 帧攻击动作（%d）" % v.attack_frames.size())
	# 让玩家朝右挥一刀
	p.aim_dir = Vector2.RIGHT
	p.cd_primary = 0.0
	p._use(p.data.primary, true)
	# 出招同步设置第 0 帧；先记录，再等待，避免无显示设备的粗帧间隔漏采蓄力。
	var seen := {}
	seen[v.attack_frames.find(v.body.texture)] = true
	_check(v.body.texture == v.attack_frames[0], "挥砍从蓄力第 0 帧开始")
	await _wait(0.02)
	_check(v.attacking() and v.attack_frames.has(v.body.texture), "出招后显示攻击帧")
	_check(not v.body.flip_h, "朝右挥砍时不翻转")
	var tex: Texture2D = v.body.texture
	_check(is_equal_approx(v.body.offset.y, -tex.get_height() * 0.5), "攻击帧底边对齐脚底")
	# 无显示设备时三十帧可能不足一次挥剑；按真实时间设上限，仍检查完整帧序列。
	var deadline := Time.get_ticks_msec() + 2000
	while Time.get_ticks_msec() < deadline:
		seen[v.attack_frames.find(v.body.texture)] = true
		if shot != "" and v.body.texture == v.attack_frames[2] and not seen.has("shot"):
			seen["shot"] = true
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(shot)
			print("  shot saved ", shot)
		await get_tree().process_frame
		if not v.attacking():
			break
	_check(seen.has(0) and seen.has(2), "一次挥砍里依次播放了蓄力和送出帧 %s" % str(seen.keys()))
	await _wait(0.1)
	_check(not v.attacking() and not v.attack_frames.has(v.body.texture), "动作结束后回到站立/走路帧")
	# 朝左挥：整组攻击帧水平翻转
	p.aim_dir = Vector2.LEFT
	p.cd_primary = 0.0
	p._use(p.data.primary, true)
	await _wait(0.03)
	_check(v.body.flip_h and v.attacking(), "朝左挥砍时攻击帧水平翻转")
	_finish()

## 在同一轮测试覆盖四种施法角色，以及高攻速连发时的进度保持。
func _check_ranged(game: Node, id: String) -> void:
	var p := Player.new()
	p.setup(game, GameData.get_char(id))
	game.level.add_child(p)
	p.global_position = game.player.global_position
	p.set_physics_process(false)
	var v := p.visual
	v.set_process(false)
	_check(v.attack_frames.size() == 4, "%s 有四帧施法动作" % id)
	p.aim_dir = Vector2.RIGHT
	p._use(p.data.primary, true)
	_check(v.attacking() and v.body.texture == v.attack_frames[0], "%s 开火播放聚气帧" % id)
	_check(is_equal_approx(v._atk_dur, clampf(p.data.primary.cooldown * 0.9, 0.16, 0.3)), "%s 施法时长跟随冷却" % id)
	v._animate(v._atk_dur * 0.5)
	var progress := v._atk_t
	var tex := v.body.texture
	p._use(p.data.primary, true)
	_check(is_equal_approx(v._atk_t, progress) and v.body.texture == tex and tex == v.attack_frames[2], "%s 连发不重置施法进度" % id)
	v._animate(v._atk_dur)
	v._animate(0.01)
	_check(not v.attacking() and v.body.texture == v.idle_tex, "%s 施法结束恢复站立" % id)
	p.aim_dir = Vector2.LEFT
	p._use(p.data.primary, true)
	_check(v.attacking() and v.body.flip_h and v.body.texture == v.attack_frames[0], "%s 下次施法正常重新开始并翻转" % id)
	_check(is_equal_approx(v.body.offset.y, -v.body.texture.get_height() * 0.5), "%s 施法帧脚底对齐" % id)
	if v.has_seq("die"):
		v._animate(1.0)
		v._animate(0.01)
		p.take_damage(1, Vector2.ZERO, "测试")
		_check(v.body.texture == v.sequences.die[0], "%s 玩家受伤显示后仰帧" % id)
		v._animate(0.13)
		_check(v.body.texture == v.idle_tex, "%s 玩家受伤后恢复" % id)
		p.invuln = 0.0
		# 测试替身不触发主玩家的结算信号。
		p.take_damage(p.max_hp, Vector2.ZERO, "测试")
		_check(p.dead and v.body.texture == v.sequences.die[0], "%s 玩家死亡从第 0 帧开始" % id)
		for i in range(1, 4):
			v._animate(0.12)
			_check(v.body.texture == v.sequences.die[i], "%s 玩家死亡第 %d 帧" % [id, i])
		v._animate(1.0)
		_check(v.body.texture == v.sequences.die[3], "%s 玩家死亡停在躺地帧" % id)
	p.queue_free()
	await get_tree().process_frame

func _finish() -> void:
	print("ATKTEST end: %s fails=%s" % ["PASS" if _fails.is_empty() else "FAIL", str(_fails)])
	Sfx.quit_clean(0 if _fails.is_empty() else 1)
