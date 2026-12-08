extends Node
## 近战攻击动作测试：挥剑时切到 Codex 画的攻击帧，结束后回到站立/走路帧。
##   godot --path . res://scenes/game.tscn -- --char=arthur --seed=42 --atktest [--atkshot=out.png]
## 带 --atkshot 时（需要窗口模式）在挥出那一帧截图。

const MELEE := ["arthur", "gawain", "lancelot_good", "percival", "mordred", "lancelot_evil", "servant", "minion", "assassin"]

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
	var p = game.player
	p.invuln = 999.0
	p.set_physics_process(false)   # 停掉鼠标/AI 每帧改写瞄准方向，只看动画本身
	var v: ActorVisual = p.visual
	var id: String = p.data.id
	print("ATKTEST start ", id)
	var melee := MELEE.has(id)
	if not melee:
		# 远程角色玩家开火时不播攻击帧（莫甘娜的施法帧只给敌人「莫甘娜的幻影」用）
		print("  远程角色，攻击帧 %d 张，玩家开火不播放" % v.attack_frames.size())
		_finish()
		return
	_check(v.attack_frames.size() == 4, "近战角色有 4 帧攻击动作（%d）" % v.attack_frames.size())
	# 让玩家朝右挥一刀
	p.aim_dir = Vector2.RIGHT
	p.cd_primary = 0.0
	p._use(p.data.primary, true)
	await _wait(0.02)
	_check(v.attacking() and v.attack_frames.has(v.body.texture), "出招后显示攻击帧")
	_check(not v.body.flip_h, "朝右挥砍时不翻转")
	var tex: Texture2D = v.body.texture
	_check(is_equal_approx(v.body.offset.y, -tex.get_height() * 0.5), "攻击帧底边对齐脚底")
	var seen := {}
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

func _finish() -> void:
	print("ATKTEST end: %s fails=%s" % ["PASS" if _fails.is_empty() else "FAIL", str(_fails)])
	Sfx.quit_clean(0 if _fails.is_empty() else 1)
