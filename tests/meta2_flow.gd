extends Node
## 每日、图鉴成就、噩梦流程回归；备份并恢复专用测试存档。

var fails := 0

func check(ok: bool, message: String) -> void:
	print("META2 [%s] %s" % ["OK" if ok else "FAIL", message])
	if not ok:
		fails += 1

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	await get_tree().process_frame
	var existed := FileAccess.file_exists(Progress.path)
	var backup := FileAccess.get_file_as_bytes(Progress.path) if existed else PackedByteArray()
	var real_existed := FileAccess.file_exists("user://progress.cfg")
	var real_backup := FileAccess.get_file_as_bytes("user://progress.cfg") if real_existed else PackedByteArray()
	check(Progress.path == "user://progress_meta2_test.cfg", "专用存档隔离")
	Progress.shards = 0
	Progress.victories = 0
	var game = get_tree().current_scene
	game.player.invuln = 999.0
	var info := GameData.daily_info("2026-12-08")
	check(info == GameData.daily_info("2026-12-08") and info.seed == 20261208, "同一天种子、角色、规则固定")
	var rules := {}
	for day in range(8, 13):
		rules[GameData.daily_info("2026-12-%02d" % day).rule] = true
	check(rules.size() == 5, "可注入日期并逐日轮换五条规则")
	GameData.start_daily("2026-12-08")
	check(GameData.run_seed == 20261208 and GameData.selected_id == info.character, "每日开局覆盖自定义种子和角色")
	check(Progress.record_daily(20261208, 1, 10, 60), "首次成绩记录")
	check(not Progress.record_daily(20261208, 1, 9, 20), "击杀优先于时间")
	check(Progress.record_daily(20261208, 1, 10, 50), "同层同击杀较快成绩刷新")
	check(Progress.record_daily(20261208, 2, 1, 100), "抵达更高层优先")
	GameData.daily_date = 0
	check(not GameData.select_nightmare(true), "未通关不能选噩梦")
	var enemy = game._spawn("grunt", game.player.position + Vector2(120, 0), 1, RandomNumberGenerator.new())
	enemy.take_damage(99999, Vector2.ZERO, "")
	game.grant_upgrade(game.UPGRADES[0])
	Progress.record_kill("grunt", 100)
	check(Progress.archive.enemies.grunt >= 2 and Progress.archive.blessings.has("dmg"), "实际击杀与赐福入口写入图鉴")
	check(Progress.archive.achievements.has("kill") and Progress.archive.achievements.has("blessing") and Progress.archive.achievements.has("hundred") and Progress.shards == 40, "三项成就触发并发放四十碎片")
	Progress.award("hundred")
	check(Progress.shards == 40, "重复达成不重复发奖")
	check(game.hud._achievement_queue.size() >= 3, "HUD 收到成就提示队列")
	Progress.settle(0, 3, 1, true)
	Progress.record_win("arthur", true, false)
	check(GameData.select_nightmare(true), "通关解锁噩梦")
	var nightmare_enemy = game._spawn("grunt", game.player.position + Vector2(200, 0), 1, RandomNumberGenerator.new())
	check(is_equal_approx(nightmare_enemy.speed, 135.0 * 1.15) and nightmare_enemy.kind.dmg == 13, "噩梦移速与伤害倍率")
	check(game.enemy_count(10) == 14 and is_equal_approx(game.elite_chance(1), 0.1), "噩梦数量与精英倍率")
	var child := Enemy.new()
	child.setup(game, nightmare_enemy.kind, 1, RandomNumberGenerator.new())
	check(child.kind.dmg == 13, "分裂子体伤害倍率不重复叠加")
	child.free()
	check(Progress.settle(10, 1, 0, false, 0, 2) == 40, "噩梦结算双倍碎片")
	Progress.load_progress()
	check(Progress.archive.enemies.grunt >= 2 and Progress.archive.blessings.has("dmg") and Progress.archive.wins.arthur == 1 and Progress.archive.daily["20261208"].floor == 2, "全部记录持久化读回")
	GameData.nightmare = false
	for day in range(8, 13):
		GameData.start_daily("2026-12-%02d" % day)
		get_tree().reload_current_scene()
		for i in 3:
			await get_tree().process_frame
		game = get_tree().current_scene
		game.player.invuln = 999.0
		check(GameData.run_seed == 20261200 + day, "每日场景使用日期种子")
		match GameData.daily_rule():
			0:
				check(is_equal_approx(game.elite_chance(1), 0.15), "每日精英概率三倍")
			1:
				check(is_equal_approx(game.player.speed, game.player.data.speed * 1.3), "每日疾风移速生效")
			2:
				check(game.player.max_hp == int(game.player.data.hp / 2), "每日半血生效")
			3:
				check(game.player.blessings.size() == 2, "每日开层自动获得两个不同赐福")
				game.start_floor(2)
				var levels := 0
				for count in game.player.blessings.values():
					levels += count
				check(levels == 4, "每日换层继续获得两个赐福")
			4:
				game.player.invuln = 0.0
				var hp: int = game.player.hp
				var bomb = game._spawn("grunt", game.player.position, 1, RandomNumberGenerator.new())
				bomb.take_damage(99999, Vector2.ZERO, "")
				check(game.player.hp == hp - 12 and game.floor_hurt, "每日死亡爆炸造成实际伤害")
		game._finish(false, "测试")
		check(game.hud._end != null and Progress.archive.daily.has(str(GameData.daily_date)), "每日结算展示并保存当日纪录")
		var balance := Progress.shards
		game._finish(false, "测试")
		check(balance == Progress.shards, "每日结算不重复发奖")
	GameData.daily_date = 0
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
	for i in 4:
		await get_tree().process_frame
	var menu = get_tree().current_scene
	check(menu._daily_hint.text.contains("今日规则") and not menu._difficulty.disabled, "选人每日规则和难度入口")
	menu.open_codex()
	await get_tree().process_frame
	check(is_instance_valid(menu._codex), "图鉴三栏面板可打开")
	if existed:
		var file := FileAccess.open(Progress.path, FileAccess.WRITE)
		file.store_buffer(backup)
		file.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Progress.path))
	check(FileAccess.file_exists("user://progress.cfg") == real_existed and (not real_existed or FileAccess.get_file_as_bytes("user://progress.cfg") == real_backup), "真实存档字节未改变")
	print("META2 completed failures=", fails)
	Sfx.quit_clean(0 if fails == 0 else 1)
