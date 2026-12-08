extends Node
## 局外成长回归：从选人场景运行，备份并恢复隔离存档，玩家存档始终不写入。

var _fails: Array[String] = []
var _backup := PackedByteArray()
var _existed := false
var _player_backup := PackedByteArray()
var _player_existed := false

func _check(ok: bool, text: String) -> void:
	print("  [%s] %s" % ["OK" if ok else "FAIL", text])
	if not ok:
		_fails.append(text)

func _ready() -> void:
	_existed = FileAccess.file_exists(Progress.path)
	if _existed:
		_backup = FileAccess.get_file_as_bytes(Progress.path)
	_player_existed = FileAccess.file_exists("user://progress.cfg")
	if _player_existed:
		_player_backup = FileAccess.get_file_as_bytes("user://progress.cfg")
	_run()

func _frames() -> void:
	for i in 4:
		await get_tree().process_frame

func _bounds(node: Node) -> void:
	if node is Button and node.is_visible_in_tree():
		var rect: Rect2 = node.get_global_rect()
		_check(rect.size.y >= 44 and get_viewport().get_visible_rect().encloses(rect), "触屏按钮在屏内且高度足够：" + node.name)
	for child in node.get_children():
		_bounds(child)

func _run() -> void:
	await _frames()
	print("METATEST start")
	_check(Progress.path == "user://progress_test.cfg", "测试存档隔离")
	_check(Progress.unlocked.size() == 4, "默认解锁每阵营两个角色")
	var menu = get_tree().current_scene
	GameData.debug_character = false
	menu._select("assassin")
	_check(menu._start.disabled and menu._unlock.disabled and menu._unlock.text.contains("还差 150"), "锁定角色无法开局，碎片不足显示差额")
	_check(not Progress.unlock("assassin") and Progress.shards == 0, "余额不足不能解锁")
	menu._on_start()
	_check(get_tree().current_scene == menu, "锁定角色开始入口受保护")
	GameData.debug_character = true
	menu._select("assassin")
	_check(not menu._start.disabled, "命令行指定角色可绕过锁定")
	GameData.debug_character = false
	_check(Progress.settle(10, 2, 0, false) == 30 and Progress.shards == 30, "死亡表现奖励：普通击杀加抵达层数")
	_check(Progress.settle(20, 3, 1, true) == 130 and Progress.shards == 160, "胜利表现奖励：首领与通关额外奖励")
	_check(Progress.best_floor == 3 and Progress.victories == 1, "历史最佳层数和通关次数")
	menu._unlock.emit_signal("pressed")
	_check(Progress.is_unlocked("assassin") and Progress.shards == 10 and not menu._start.disabled, "解锁按钮扣费并刷新开局状态")
	Progress.load_progress()
	_check(Progress.is_unlocked("assassin") and Progress.shards == 10 and Progress.best_floor == 3 and Progress.victories == 1, "角色与余额、记录重新读档持久化")
	_check(not Progress.unlock("assassin") and Progress.shards == 10, "重复解锁不扣费")
	_check(not Progress.upgrade("blade") and Progress.talent_level("blade") == 0, "余额不足不能升级天赋")
	Progress.shards = 1000
	Progress.save()
	menu.open_talents()
	await _frames()
	menu._talents._buttons["blade"].emit_signal("pressed")
	_check(Progress.shards == 960 and Progress.talent_level("blade") == 1, "天赋按钮升级一级王者之刃扣除 40")
	for id in ["body", "blessing", "dash"]:
		_check(Progress.upgrade(id), "购买天赋：" + id)
	Progress.load_progress()
	_check(Progress.talent_level("blade") == 1 and Progress.shards == 840, "天赋等级和扣费持久化")
	for resolution in [Vector2i(1280, 720), Vector2i(2048, 1536)]:
		get_tree().root.size = resolution
		menu._select("lancelot_evil")
		await _frames()
		_bounds(menu)
		_check(get_viewport().get_visible_rect().encloses(menu._balance.get_global_rect()), "碎片余额在屏内")
	menu._talents.close()
	await _frames()
	menu._select("arthur")
	GameData.new_run()
	get_tree().change_scene_to_file("res://scenes/game.tscn")
	await _frames()
	var game = get_tree().current_scene
	game.player.invuln = 999.0
	_check(is_equal_approx(game.player.dmg_mult, 1.06), "开局王者之刃伤害增加 6%")
	_check(game.player.max_hp == 130 and game.player.hp == 130, "开局圣杯之躯增加 8% 生命并满血")
	_check(is_equal_approx(game.player.dash_cd, 0.85 * 0.92), "疾风步降低冲刺冷却 8%")
	game.player.hp = 10
	game.start_floor(2)
	await _frames()
	_check(game.player.hp == 30 and is_equal_approx(game.player.dmg_mult, 1.06), "换层回复 15% 生命且伤害天赋不重复叠加")
	var enemy = get_tree().get_nodes_in_group("enemies")[0]
	enemy.take_damage(99999, Vector2.ZERO, "")
	var before := Progress.shards
	game._finish(false, "测试")
	_check(game.earned_shards == 21 and Progress.shards == before + 21, "实际死亡结算按普通击杀和抵达层数发放")
	game._finish(false, "测试")
	_check(Progress.shards == before + 21, "重复结束不会重复发奖")
	get_tree().change_scene_to_file("res://scenes/game.tscn")
	await _frames()
	game = get_tree().current_scene
	game.player.invuln = 999.0
	game.start_floor(3)
	await _frames()
	game.boss.take_damage(99999, Vector2.ZERO, "")
	before = Progress.shards
	var previous_rewards := GameData.achievement_rewards()
	game._finish(true, "")
	var achievement_bonus := GameData.achievement_rewards() - previous_rewards
	_check(game.normal_kills == 0 and game.bosses_killed == 1 and game.earned_shards == 110 and Progress.shards == before + 110 + achievement_bonus, "实际胜利结算首领不计入普通击杀，成就奖励单独计入余额")
	_check(game.hud._end.get_child(0).get_child(0).get_child(1).text.contains("本局获得 110 圣杯碎片"), "结算页显示本局奖励和总余额")
	_check(Progress.upgrade("blade") and Progress.shards == before + 30 + achievement_bonus, "二级天赋价格递增至 80")
	_check(Progress.upgrade("blade") and Progress.talent_level("blade") == 3, "三级天赋价格 120")
	before = Progress.shards
	_check(not Progress.upgrade("blade") and Progress.shards == before, "满级不可继续购买")
	_check(FileAccess.file_exists("user://progress.cfg") == _player_existed and (not _player_existed or FileAccess.get_file_as_bytes("user://progress.cfg") == _player_backup), "玩家原存档保持不变")
	if _existed:
		var file := FileAccess.open(Progress.path, FileAccess.WRITE)
		file.store_buffer(_backup)
		file.close()
	else:
		DirAccess.remove_absolute(Progress.path)
	Progress.load_progress()
	print("METATEST ", "PASS" if _fails.is_empty() else "FAIL", " failures=", _fails)
	Sfx.quit_clean(0 if _fails.is_empty() else 1)
