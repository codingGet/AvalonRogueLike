extends SceneTree
## 无头测试：godot --headless --path . --script res://tests/test_dungeon.gd
## 1) 同一种子两次生成哈希一致  2) 500 个种子全部通过校验，打印重试率

func _init() -> void:
	var fails := 0
	var retries := 0
	var n := 500
	for s in n:
		for floor_n in [1, 3]:
			var g := DungeonGen.new()
			var attempt := g.generate(s * 31 + 5, floor_n)
			if attempt < 0:
				fails += 1
				continue
			retries += attempt
			var g2 := DungeonGen.new()
			g2.generate(s * 31 + 5, floor_n)
			if g.grid_hash() != g2.grid_hash():
				print("FAIL determinism seed=", s)
				fails += 1
	print("dungeon seeds=%d floors=2 fails=%d avg_retries=%.2f" % [n, fails, retries / float(n * 2)])
	print("RESULT: ", "PASS" if fails == 0 else "FAIL")
	quit(1 if fails else 0)
