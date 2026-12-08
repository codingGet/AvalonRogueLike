extends Node2D
## 传送门：Codex 生成的符文法阵贴图；未开启时暗淡，开启后旋转发光。

var active := false
var _t := 0.0
var _tex: Texture2D

func _ready() -> void:
	if ResourceLoader.exists("res://assets/props/portal.png"):
		_tex = load("res://assets/props/portal.png")

func _process(dt: float) -> void:
	_t += dt
	queue_redraw()

func _draw() -> void:
	var c := GameData.GOOD
	var a := 1.0 if active else 0.35
	var size := 92.0
	if _tex:
		draw_set_transform(Vector2.ZERO, _t * 0.6 if active else 0.0, Vector2(1.0, 0.55))
		draw_texture_rect(_tex, Rect2(-size * 0.5, -size * 0.5, size, size), false, Color(1, 1, 1, a))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	else:
		draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.55))
		draw_arc(Vector2.ZERO, 40, 0, TAU, 40, Color(c.r, c.g, c.b, a), 3.0)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if active:
		for i in 6:
			var k := fmod(_t * 0.7 + i / 6.0, 1.0)
			draw_line(Vector2(-30 + i * 12, -k * 70), Vector2(-30 + i * 12, -k * 70 - 10), Color(c.r, c.g, c.b, 1.0 - k), 2.0)
