extends Node2D
## 冷月光柱：每个房间从左上斜照下来一道淡淡的光（加色混合，缓慢呼吸）。F3 关闭时隐藏。

var rooms: Array[Rect2i] = []
var tint := Color(0.7, 0.85, 1.0)
var _t := 0.0

func _ready() -> void:
	var m := CanvasItemMaterial.new()
	m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	material = m
	z_index = 5

func _process(dt: float) -> void:
	_t += dt
	queue_redraw()

func _draw() -> void:
	var T := 32.0
	for i in rooms.size():
		var r := rooms[i]
		var a := 0.05 + 0.025 * sin(_t * 0.8 + i)
		var cx := (r.position.x + r.size.x * 0.4) * T
		var top := r.position.y * T
		var bot := r.end.y * T
		var w := r.size.x * T * 0.22
		var slant := (bot - top) * 0.35
		var c := Color(tint.r, tint.g, tint.b, a)
		var c0 := Color(tint.r, tint.g, tint.b, 0.0)
		var pts := PackedVector2Array([Vector2(cx - w, top), Vector2(cx + w, top), Vector2(cx + w + slant, bot), Vector2(cx - w + slant, bot)])
		draw_polygon(pts, PackedColorArray([c0, c0, c, c]))
		# 落地光斑
		draw_set_transform(Vector2(cx + slant, bot - T * 1.5), 0.0, Vector2(1.0, 0.4))
		draw_circle(Vector2.ZERO, w * 1.1, Color(tint.r, tint.g, tint.b, a * 0.8))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
