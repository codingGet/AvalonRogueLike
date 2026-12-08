class_name DungeonGen
extends RefCounted
## 随机地牢（procedural-gen SKILL）：房间放置 + 最近房间连通 + 额外回路 + 2x2 石柱。
## 纯数据输出，和渲染分离，可以无头测试。同一个种子永远得到同一张图。

const W := 72
const H := 52
const WALL := 0
const FLOOR := 1
const PILLAR := 2

var grid := PackedByteArray()
var rooms: Array[Rect2i] = []
var events: Array[Dictionary] = []
var start_room := 0
var exit_room := 0
var lamps: Array[Vector2i] = []
var dist := PackedInt32Array()     # 从起点出发的 BFS 步数，-1 = 不可达

func idx(x: int, y: int) -> int:
	return y * W + x

func in_bounds(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < W and c.y < H

func cell(c: Vector2i) -> int:
	if not in_bounds(c):
		return WALL
	return grid[idx(c.x, c.y)]

func is_solid(c: Vector2i) -> bool:
	return cell(c) != FLOOR

## 生成并校验；校验失败就用派生种子重试，保证结果仍可复现。
func generate(seed_value: int, floor_n: int) -> int:
	for attempt in 50:
		if _try(seed_value + attempt * 7777, floor_n):
			_mark_events(seed_value, floor_n)
			return attempt
	push_error("DungeonGen: 50 次都没生成出合格地图, seed=%d" % seed_value)
	return -1

func _try(seed_value: int, floor_n: int) -> bool:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	grid = PackedByteArray()
	grid.resize(W * H)
	grid.fill(WALL)
	rooms.clear()
	lamps.clear()

	var target := rng.randi_range(8, 10) + floor_n
	for i in 400:
		if rooms.size() >= target:
			break
		var rw := rng.randi_range(8, 14)
		var rh := rng.randi_range(7, 11)
		var r := Rect2i(rng.randi_range(2, W - rw - 3), rng.randi_range(2, H - rh - 3), rw, rh)
		var ok := true
		for o in rooms:
			if o.grow(3).intersects(r):
				ok = false
				break
		if ok:
			rooms.append(r)
	if rooms.size() < 6:
		return false

	for r in rooms:
		_carve_rect(r)
	# 每个新房间连到它之前最近的房间 → 一棵生成树，全图连通
	for i in range(1, rooms.size()):
		var best := 0
		var best_d := INF
		for j in i:
			var d := Vector2(rooms[i].get_center()).distance_squared_to(Vector2(rooms[j].get_center()))
			if d < best_d:
				best_d = d
				best = j
		_corridor(rooms[i].get_center(), rooms[best].get_center(), rng)
	# 再加两条回路，避免一条路走到黑，也给 A* 包抄留出绕路空间
	for k in 2:
		var a := rng.randi_range(0, rooms.size() - 1)
		var b := rng.randi_range(0, rooms.size() - 1)
		if a != b:
			_corridor(rooms[a].get_center(), rooms[b].get_center(), rng)

	start_room = 0
	# 石柱：大房间里放 2-4 根 2x2 柱子，离墙至少 2 格，起始房间不放
	for ri in rooms.size():
		var r := rooms[ri]
		if ri == start_room or r.size.x < 10 or r.size.y < 8:
			continue
		var n := rng.randi_range(2, 4)
		for p in n:
			var px := rng.randi_range(r.position.x + 2, r.end.x - 4)
			var py := rng.randi_range(r.position.y + 2, r.end.y - 4)
			for dy in 2:
				for dx in 2:
					grid[idx(px + dx, py + dy)] = PILLAR
	# 石灯：每个房间两角各一盏（只是装饰点位）
	for r in rooms:
		lamps.append(r.position + Vector2i(1, 1))
		lamps.append(r.end - Vector2i(2, 2))

	_bfs(rooms[start_room].get_center())
	# 校验 1：所有地面格都能从起点走到（柱子没有堵死任何区域）
	for i in grid.size():
		if grid[i] == FLOOR and dist[i] < 0:
			return false
	# 出口 = 离起点最远的房间
	var far := -1
	for ri in rooms.size():
		var c := rooms[ri].get_center()
		var d := dist[idx(c.x, c.y)]
		if d > far:
			far = d
			exit_room = ri
	# 校验 2：出口离起点足够远，校验 3：房间中心不是柱子
	if far < 25:
		return false
	for r in rooms:
		var c := r.get_center()
		if grid[idx(c.x, c.y)] != FLOOR:
			return false
	return true

func _carve_rect(r: Rect2i) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			grid[idx(x, y)] = FLOOR

func _corridor(a: Vector2i, b: Vector2i, rng: RandomNumberGenerator) -> void:
	# L 形走廊，宽 2 格
	var horizontal_first := rng.randf() < 0.5
	var corner := Vector2i(b.x, a.y) if horizontal_first else Vector2i(a.x, b.y)
	_line(a, corner)
	_line(corner, b)

func _line(a: Vector2i, b: Vector2i) -> void:
	var x0 := mini(a.x, b.x)
	var x1 := maxi(a.x, b.x)
	var y0 := mini(a.y, b.y)
	var y1 := maxi(a.y, b.y)
	for y in range(y0, y1 + 2):
		for x in range(x0, x1 + 2):
			if x > 0 and y > 0 and x < W - 1 and y < H - 1:
				grid[idx(x, y)] = FLOOR

func _bfs(from: Vector2i) -> void:
	dist = PackedInt32Array()
	dist.resize(W * H)
	dist.fill(-1)
	var q: Array[Vector2i] = [from]
	dist[idx(from.x, from.y)] = 0
	var head := 0
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	while head < q.size():
		var c: Vector2i = q[head]
		head += 1
		var d := dist[idx(c.x, c.y)]
		for dv in dirs:
			var n: Vector2i = c + dv
			if in_bounds(n) and grid[idx(n.x, n.y)] == FLOOR and dist[idx(n.x, n.y)] < 0:
				dist[idx(n.x, n.y)] = d + 1
				q.append(n)

func room_floor_cells(ri: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var r := rooms[ri]
	for y in range(r.position.y + 1, r.end.y - 1):
		for x in range(r.position.x + 1, r.end.x - 1):
			if grid[idx(x, y)] == FLOOR:
				out.append(Vector2i(x, y))
	return out

func grid_hash() -> int:
	return hash(grid) ^ (start_room * 31 + exit_room * 131)

## 事件只读完成的地图，独立随机数不推进地图或刷怪序列。
func _mark_events(seed_value: int, floor_n: int) -> void:
	events.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = posmod(seed_value * 31 + floor_n * 104729 + 6971, 2147483647)
	var candidates: Array[int] = []
	for ri in rooms.size():
		if ri != start_room and ri != exit_room:
			candidates.append(ri)
	for i in rng.randi_range(2, 3):
		var ri: int = candidates.pop_at(rng.randi_range(0, candidates.size() - 1))
		events.append({"room": ri, "kind": ["chest", "altar", "shop", "spring"][rng.randi_range(0, 3)], "cell": rooms[ri].get_center()})
