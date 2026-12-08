extends Node
## 局外成长存档：与设置分开；测试只使用隔离存档。

signal changed
signal achievement_earned(title: String, reward: int)

const DEFAULT_CHARACTERS := ["arthur", "merlin", "mordred", "morgana"]
const PRICES := {
	"servant": 60, "minion": 60, "guinevere": 80, "percival": 90,
	"oberon": 90, "gawain": 100, "lancelot_good": 120, "lancelot_evil": 120, "assassin": 150,
}
const TALENTS := {
	"body": {"name": "圣杯之躯", "desc": "最大生命 +8% / 级"},
	"blade": {"name": "王者之刃", "desc": "伤害 +6% / 级"},
	"blessing": {"name": "湖中祝福", "desc": "每层开始回复 15% / 级生命"},
	"dash": {"name": "疾风步", "desc": "冲刺冷却 -8% / 级"},
}
const TALENT_COSTS := [40, 80, 120]
var path := "user://progress.cfg"
var shards := 0
var tutorial_done := false
var unlocked: Array = DEFAULT_CHARACTERS.duplicate()
var talents := {}
var best_floor := 0
var victories := 0
var archive := {"enemies": {}, "blessings": {}, "wins": {}, "achievements": {}, "daily": {}}
const ACHIEVEMENTS := {
	"kill": ["初战告捷", "累计击杀一名敌人", 5],
	"hunter": ["百战猎手", "累计击杀一百名敌人", 20],
	"hundred": ["横扫千军", "单局击杀一百名敌人", 30],
	"blessing": ["湖中馈赠", "获得一个赐福", 5],
	"collector": ["赐福收藏家", "收集全部赐福", 50],
	"win": ["圣杯归来", "首次通关", 30],
	"clean": ["毫发无伤", "无伤清空一层", 20],
	"factions": ["光暗同辉", "两个阵营各通关一次", 40],
	"unlocked": ["圆桌集结", "解锁全部角色", 50],
	"daily": ["每日赴约", "完成每日挑战", 25],
	"nightmare": ["长夜终结", "噩梦通关", 60],
	"veteran": ["圣杯守望者", "累计通关十次", 50],
}

func _ready() -> void:
	if "--meta2test" in OS.get_cmdline_user_args():
		path = "user://progress_meta2_test.cfg"
	for arg in OS.get_cmdline_user_args():
		if arg in ["--autotest", "--uitest", "--touchtest", "--atktest", "--enemyatktest", "--metatest", "--feeltest", "--elitetest", "--roomstest"]:
			path = "user://progress_test.cfg"
	# 回归测试从默认属性开始，避免先前测试买过的天赋影响战斗检查。
	if path == "user://progress.cfg":
		load_progress()

func load_progress() -> void:
	tutorial_done = false
	shards = 0
	unlocked = DEFAULT_CHARACTERS.duplicate()
	talents = {}
	best_floor = 0
	victories = 0
	archive = {"enemies": {}, "blessings": {}, "wins": {}, "achievements": {}, "daily": {}}
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return
	tutorial_done = bool(cfg.get_value("progress", "tutorial_done", false))
	for section in archive:
		archive[section] = cfg.get_value("archive", section, {})
	shards = maxi(0, int(cfg.get_value("progress", "shards", 0)))
	for id in PRICES:
		if cfg.get_value("characters", id, false) == true:
			unlocked.append(id)
	for id in TALENTS:
		talents[id] = clampi(int(cfg.get_value("talents", id, 0)), 0, 3)
	best_floor = clampi(int(cfg.get_value("progress", "best_floor", 0)), 0, 3)
	victories = maxi(0, int(cfg.get_value("progress", "victories", 0)))
	changed.emit()

func save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("progress", "tutorial_done", tutorial_done)
	for section in archive:
		cfg.set_value("archive", section, archive[section])
	cfg.set_value("progress", "shards", shards)
	cfg.set_value("progress", "best_floor", best_floor)
	cfg.set_value("progress", "victories", victories)
	for id in unlocked:
		cfg.set_value("characters", id, true)
	for id in TALENTS:
		cfg.set_value("talents", id, talent_level(id))
	if cfg.save(path) != OK:
		push_error("进度存档保存失败")
	changed.emit()

func is_unlocked(id: String) -> bool:
	return id in unlocked

func unlock(id: String) -> bool:
	if is_unlocked(id) or not PRICES.has(id) or shards < int(PRICES[id]):
		return false
	shards -= int(PRICES[id])
	unlocked.append(id)
	if unlocked.size() == 13:
		award("unlocked")
	save()
	return true

func talent_level(id: String) -> int:
	return int(talents.get(id, 0))

func talent_cost(id: String) -> int:
	return TALENT_COSTS[talent_level(id)] if TALENTS.has(id) and talent_level(id) < 3 else 0

func upgrade(id: String) -> bool:
	var cost := talent_cost(id)
	if cost <= 0 or shards < cost:
		return false
	shards -= cost
	talents[id] = talent_level(id) + 1
	save()
	return true

## 普通击杀与首领奖励分开计算；第一层也计入抵达层数。
func settle(normal_kills: int, reached: int, bosses: int, victory: bool, elites: int = 0, multiplier: int = 1) -> int:
	var earned := maxi(elites, 0) * 5 + maxi(normal_kills, 0) + maxi(reached, 0) * 10 + maxi(bosses, 0) * 50 + (30 if victory else 0)
	earned *= multiplier
	shards += earned
	best_floor = maxi(best_floor, reached)
	if victory:
		victories += 1
	save()
	return earned

## 成就只发一次奖，信号供 HUD 队列展示。
func award(id: String) -> void:
	if archive.achievements.has(id):
		return
	archive.achievements[id] = true
	shards += ACHIEVEMENTS[id][2]
	save()
	achievement_earned.emit(ACHIEVEMENTS[id][0], ACHIEVEMENTS[id][2])

func record_kill(id: String, run_kills: int) -> void:
	archive.enemies[id] = int(archive.enemies.get(id, 0)) + 1
	award("kill")
	var total := 0
	for count in archive.enemies.values():
		total += int(count)
	if total >= 100:
		award("hunter")
	if run_kills >= 100:
		award("hundred")
	save()

func record_blessing(id: String) -> void:
	archive.blessings[id] = true
	award("blessing")
	if archive.blessings.size() >= 15:
		award("collector")
	save()

func record_win(id: String, daily: bool, nightmare: bool) -> void:
	archive.wins[id] = int(archive.wins.get(id, 0)) + 1
	award("win")
	var factions := {}
	for character in archive.wins:
		factions[GameData.get_char(character).faction] = true
	if factions.size() == 2:
		award("factions")
	if daily:
		award("daily")
	if nightmare:
		award("nightmare")
	if victories >= 10:
		award("veteran")
	save()

## 依次比较层数、击杀、较短用时；日期以开局为准。
func record_daily(date: int, reached: int, kills: int, seconds: float) -> bool:
	var key := str(date)
	var old: Dictionary = archive.daily.get(key, {})
	var better: bool = old.is_empty() or reached > old.floor or (reached == old.floor and (kills > old.kills or (kills == old.kills and seconds < old.time)))
	if better:
		archive.daily[key] = {"floor": reached, "kills": kills, "time": seconds}
		save()
	return better

func daily_best(date: int) -> String:
	var best: Dictionary = archive.daily.get(str(date), {})
	return "暂无成绩" if best.is_empty() else "第 %d 层 · %d 击杀 · %d 秒" % [best.floor, best.kills, int(best.time)]

## 可迁移的局外进度，不包含正在进行的一局。
func snapshot() -> Dictionary:
	return {"shards": shards, "unlocked": unlocked.duplicate(), "talents": talents.duplicate(true), "best_floor": best_floor, "victories": victories, "archive": archive.duplicate(true), "tutorial_done": tutorial_done}

func valid_snapshot(value: Dictionary) -> bool:
	for key in ["shards", "victories", "best_floor"]:
		if not (value.get(key) is float or value.get(key) is int):
			return false
		if not is_finite(float(value[key])) or value[key] < 0 or value[key] > 2147483647 or float(value[key]) != floorf(float(value[key])):
			return false
	if value.best_floor > 3 or not value.get("tutorial_done") is bool or not value.get("unlocked") is Array or not value.get("talents") is Dictionary or not value.get("archive") is Dictionary:
		return false
	for id in DEFAULT_CHARACTERS:
		if id not in value.unlocked:
			return false
	for id in value.unlocked:
		if id not in DEFAULT_CHARACTERS and not PRICES.has(id):
			return false
	if value.unlocked.size() != value.unlocked.reduce(func(seen: Dictionary, id):
		seen[id] = true
		return seen, {}).size() or value.archive.size() != 5:
		return false
	for id in value.talents:
		if not TALENTS.has(id) or not (value.talents[id] is float or value.talents[id] is int):
			return false
		if not is_finite(float(value.talents[id])) or value.talents[id] < 0 or value.talents[id] > 3 or float(value.talents[id]) != floorf(float(value.talents[id])):
			return false
	for section in archive:
		if not value.archive.get(section) is Dictionary:
			return false
		for id in value.archive[section]:
			var item = value.archive[section][id]
			match section:
				"enemies", "wins":
					if not (item is float or item is int) or not is_finite(float(item)) or item < 0 or item > 2147483647 or float(item) != floorf(float(item)):
						return false
					if section == "wins" and id not in DEFAULT_CHARACTERS and not PRICES.has(id):
						return false
				"achievements":
					if not ACHIEVEMENTS.has(id) or not item is bool:
						return false
				"blessings":
					if not item is bool:
						return false
				"daily":
					if not item is Dictionary:
						return false
					for field in ["floor", "kills", "time"]:
						if not (item.get(field) is float or item.get(field) is int) or not is_finite(float(item[field])) or item[field] < 0:
							return false
	return true

func restore_snapshot(value: Dictionary) -> void:
	for key in ["shards", "best_floor", "victories"]:
		set(key, int(value[key]))
	unlocked = value.unlocked.duplicate()
	talents = value.talents.duplicate(true)
	for id in talents:
		talents[id] = int(talents[id])
	archive = value.archive.duplicate(true)
	for section in ["enemies", "wins"]:
		for id in archive[section]:
			archive[section][id] = int(archive[section][id])
	for date in archive.daily:
		for field in ["floor", "kills"]:
			archive.daily[date][field] = int(archive.daily[date][field])
	tutorial_done = value.tutorial_done
	changed.emit()
