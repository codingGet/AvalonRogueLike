extends Node
## 回归：玩家站着不动时，小怪不应该在原地来回乱跳（逐帧方向反复翻转）。

var fails: Array[String] = []
var game: Node
var last := {}
var lastv := {}
var flips := {}
var frames := 0

func check(ok: bool, label: String) -> void:
	print("  [%s] %s" % ["OK" if ok else "FAIL", label])
	if not ok:
		fails.append(label)

func _ready() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	game = get_tree().current_scene
	game.hud.auto_pause = false
	game.hud.resume()
	game.player.invuln = 9999.0
	game.player.set_physics_process(false)

func _physics_process(_dt: float) -> void:
	if game == null:
		return
	game.player.invuln = 9999.0
	frames += 1
	for e in get_tree().get_nodes_in_group("enemies"):
		if e.dead:
			continue
		var id := e.get_instance_id()
		var pos: Vector2 = e.global_position
		if last.has(id):
			var v: Vector2 = pos - last[id]
			if lastv.has(id) and v.length() > 1.0 and lastv[id].length() > 1.0 and v.dot(lastv[id]) < 0.0:
				flips[id] = flips.get(id, 0) + 1
			lastv[id] = v
		last[id] = pos
	if frames == 60 * 8:
		var worst := 0
		for e in get_tree().get_nodes_in_group("enemies"):
			var n: int = flips.get(e.get_instance_id(), 0)
			if n > 6:
				print("  jitter %s ai=%s state=%s flips=%d aware=%s see=%s d=%.0f" % [e.kind.name, e.kind.ai, e.state, n, e.aware, e.can_see, e.global_position.distance_to(game.player.global_position)])
			worst = maxi(worst, n)
		var inside := 0
		for e in get_tree().get_nodes_in_group("enemies"):
			if game.gen.is_solid(game.world_to_cell(e.global_position)):
				inside += 1
		check(inside == 0, "没有小怪卡在墙里（%d 只）" % inside)
		check(worst <= 6, "8 秒内没有小怪原地来回抖动（最多翻转 %d 次）" % worst)
		print("JITTER %s" % ("PASS" if fails.is_empty() else "FAIL"))
		get_tree().quit(0 if fails.is_empty() else 1)
