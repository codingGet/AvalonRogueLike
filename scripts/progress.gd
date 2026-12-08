extends Node
## 局外成长存档：与设置分开；测试只使用隔离存档。

signal changed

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
var unlocked: Array = DEFAULT_CHARACTERS.duplicate()
var talents := {}
var best_floor := 0
var victories := 0

func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg in ["--autotest", "--uitest", "--touchtest", "--atktest", "--enemyatktest", "--metatest", "--feeltest", "--elitetest", "--roomstest"]:
			path = "user://progress_test.cfg"
	# 回归测试从默认属性开始，避免先前测试买过的天赋影响战斗检查。
	if path == "user://progress.cfg":
		load_progress()

func load_progress() -> void:
	shards = 0
	unlocked = DEFAULT_CHARACTERS.duplicate()
	talents = {}
	best_floor = 0
	victories = 0
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return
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
func settle(normal_kills: int, reached: int, bosses: int, victory: bool, elites: int = 0) -> int:
	var earned := maxi(elites, 0) * 5 + maxi(normal_kills, 0) + maxi(reached, 0) * 10 + maxi(bosses, 0) * 50 + (30 if victory else 0)
	shards += earned
	best_floor = maxi(best_floor, reached)
	if victory:
		victories += 1
	save()
	return earned
