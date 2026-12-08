class_name DungeonView
extends Node2D
## 把 DungeonGen 的格子画出来：Codex 生成的地面/墙面贴图 + 墙体正面（伪 3/4 视角）+ 霓虹描边 + 石柱。

const TILE := 32
const TEX_SPAN := 192.0   # 一张贴图覆盖 6x6 格

var void_background: ColorRect
var gen: DungeonGen
var accent := GameData.GOOD
var floor_tex: Texture2D
var wall_tex: Texture2D
var pillar_tex: Texture2D
var floor_set: Array[Texture2D] = []   # Codex 画的 16 块独立石板，每格挑一块，拼缝落在砖缝上

func setup(g: DungeonGen, accent_color: Color) -> void:
	void_background = ColorRect.new()
	void_background.name = "VoidBackground"
	void_background.position = Vector2(-4096, -4096)
	void_background.size = Vector2(12288, 12288)
	void_background.z_index = -100
	void_background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/void.gdshader")
	void_background.material = mat
	add_child(void_background)
	Settings.quality_changed.connect(_update_void_quality)
	_update_void_quality()
	gen = g
	accent = accent_color
	floor_tex = _try_load("res://assets/tiles/floor.png")
	wall_tex = _try_load("res://assets/tiles/wall.png")
	pillar_tex = _try_load("res://assets/props/pillar.png")
	for i in 16:
		var t := _try_load("res://assets/tiles/floor_set/floor_%02d.png" % i)
		if t:
			floor_set.append(t)
	queue_redraw()

const DECOR_TILES := [4, 7, 10]   # 剑徽、排水格栅、王冠：稀有装饰砖

## 装饰砖合计约 4%，其余普通石板均匀随机，避免格栅这类醒目图案反复出现
func _pick_floor(h: int) -> Texture2D:
	if floor_set.size() < 16:
		return floor_set[h % floor_set.size()]
	if (h >> 12) % 100 < 4:
		return floor_set[DECOR_TILES[(h >> 4) % DECOR_TILES.size()]]
	var plain: Array[int] = []
	for i in 16:
		if not DECOR_TILES.has(i):
			plain.append(i)
	return floor_set[plain[h % plain.size()]]

func _try_load(p: String) -> Texture2D:
	return load(p) if ResourceLoader.exists(p) else null

func _src(tex: Texture2D, x: int, y: int) -> Rect2:
	var k := tex.get_width() / TEX_SPAN
	var sx := fposmod(x * TILE, TEX_SPAN) * k
	var sy := fposmod(y * TILE, TEX_SPAN) * k
	return Rect2(sx, sy, TILE * k, TILE * k)

func _near_floor(c: Vector2i) -> bool:
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if gen.cell(c + Vector2i(dx, dy)) == DungeonGen.FLOOR:
				return true
	return false

func _draw() -> void:
	if gen == null:
		return
	var W := DungeonGen.W
	var H := DungeonGen.H
	var edge := accent
	edge.a = 0.85
	# 1) 地面
	for y in H:
		for x in W:
			var c := Vector2i(x, y)
			var v := gen.cell(c)
			var r := Rect2(x * TILE, y * TILE, TILE, TILE)
			if v == DungeonGen.WALL and not _near_floor(c):
				continue
			if v != DungeonGen.WALL:   # 地面和柱子底下都铺地砖
				if not floor_set.is_empty():
					var h := absi((x * 73856093) ^ (y * 19349663) ^ 0x5bd1e995)
					var tex := _pick_floor(h)
					var rot := ((h >> 8) % 4) * PI * 0.5
					draw_set_transform(r.get_center(), rot, Vector2.ONE)
					draw_texture_rect(tex, Rect2(-TILE * 0.5, -TILE * 0.5, TILE, TILE), false)
					draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
					draw_rect(r, Color(0.0, 0.0, 0.02, 0.18), false, 0.5)   # 砖缝
				elif floor_tex:
					draw_texture_rect_region(floor_tex, r, _src(floor_tex, x, y))
				else:
					var shade := 0.06 + 0.012 * float((x * 7 + y * 13) % 3)
					draw_rect(r, Color(shade, shade * 1.25, shade * 2.2))
				if (x * 7 + y * 13) % 11 == 0:
					draw_line(r.position + Vector2(4, 0), r.position + Vector2(24, 0), Color(accent, 0.06), 0.5)
	# 2) 墙顶 + 正面 + 描边
	for y in H:
		for x in W:
			var c := Vector2i(x, y)
			if gen.cell(c) != DungeonGen.WALL or not _near_floor(c):
				continue
			var r := Rect2(x * TILE, y * TILE, TILE, TILE)
			if wall_tex:
				draw_texture_rect_region(wall_tex, r, _src(wall_tex, x, y), Color(0.75, 0.78, 0.9))
			else:
				draw_rect(r, Color(0.035, 0.04, 0.08))
			# 下方是地面 → 画墙体正面，制造俯视 3/4 的高度感
			if gen.cell(c + Vector2i(0, 1)) == DungeonGen.FLOOR:
				var face := Rect2(x * TILE, (y + 1) * TILE, TILE, 12)
				draw_rect(face, Color(0.02, 0.025, 0.05, 0.92))
				draw_line(face.position + Vector2(0, face.size.y), face.end, Color(0, 0, 0, 0.5), 3.0)
				draw_line(Vector2(x * TILE, (y + 1) * TILE), Vector2((x + 1) * TILE, (y + 1) * TILE), edge, 2.0)
			if gen.cell(c + Vector2i(0, -1)) == DungeonGen.FLOOR:
				draw_line(Vector2(x * TILE, y * TILE), Vector2((x + 1) * TILE, y * TILE), edge, 2.0)
			if gen.cell(c + Vector2i(1, 0)) == DungeonGen.FLOOR:
				draw_line(Vector2((x + 1) * TILE, y * TILE), Vector2((x + 1) * TILE, (y + 1) * TILE), edge, 2.0)
			if gen.cell(c + Vector2i(-1, 0)) == DungeonGen.FLOOR:
				draw_line(Vector2(x * TILE, y * TILE), Vector2(x * TILE, (y + 1) * TILE), edge, 2.0)
	# 3) 石柱：2x2 块的左上角画一次
	for y in H:
		for x in W:
			var c := Vector2i(x, y)
			if gen.cell(c) != DungeonGen.PILLAR:
				continue
			if gen.cell(c + Vector2i(-1, 0)) == DungeonGen.PILLAR or gen.cell(c + Vector2i(0, -1)) == DungeonGen.PILLAR:
				continue
			var base := Rect2(x * TILE, y * TILE, TILE * 2, TILE * 2)
			draw_set_transform(base.get_center() + Vector2(0, 26), 0.0, Vector2(1.0, 0.4))
			draw_circle(Vector2.ZERO, 34, Color(0, 0, 0, 0.5))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			if pillar_tex:
				var h := TILE * 3.2
				var w := h * pillar_tex.get_width() / float(pillar_tex.get_height())
				draw_texture_rect(pillar_tex, Rect2(base.get_center().x - w * 0.5, base.end.y - h + 6, w, h), false)
			else:
				draw_rect(base.grow(-2), Color(0.05, 0.06, 0.11))
				draw_rect(base.grow(-2), edge, false, 2.0)
				draw_rect(base.grow(-12), Color(accent.r, accent.g, accent.b, 0.25), false, 1.0)

## 低画质保留背景层次，只冻结星点与雾气动画。
func _update_void_quality() -> void:
	(void_background.material as ShaderMaterial).set_shader_parameter("animate", Settings.quality != 2)
