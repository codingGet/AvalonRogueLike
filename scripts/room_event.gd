class_name RoomEvent
extends Node2D
## 事件与金币共用霓虹绘制；奖励随机数由自己的子种子驱动。

const NAMES := {"chest": "宝箱", "altar": "诅咒祭坛", "shop": "商店", "spring": "圣杯泉", "coin": "金币"}
var game: Node
var kind := "chest"
var used := false
var amount := 1
var rng := RandomNumberGenerator.new()
var sold := {}

func _physics_process(dt: float) -> void:
	if kind != "coin" or used or game.over or game.player.dead:
		return
	var target: Vector2 = game.player.global_position
	if position.distance_to(target) < 180.0 and game.line_of_sight(position, target):
		position = position.move_toward(target, 440.0 * dt)
		if position.distance_to(target) < 22.0:
			game.coins += amount
			used = true
			queue_free()

func interact() -> void:
	if used or game.over or game.player.dead or game.hud.choosing() or position.distance_to(game.player.position) > 72.0 or not game.line_of_sight(position, game.player.position):
		return
	match kind:
		"chest":
			used = true
			game.drop_coins(position, rng.randi_range(8, 14) + game.floor_n * 2)
			if rng.randf() < 0.3:
				game.offer_blessings(rng)
		"altar":
			used = true
			# 献祭绕过受击无敌，按当前生命向下取整。
			game.player.hp -= int(game.player.hp * 0.2)
			game.grant_upgrade(game.UPGRADES[rng.randi_range(7, game.UPGRADES.size() - 1)])
		"spring":
			used = true
			game.player.heal(int(round(game.player.max_hp * 0.4)))
		"shop":
			game.hud.show_shop(self)
	queue_redraw()

func price(item: int) -> int:
	return [10, 22, 8][item] + (game.floor_n - 1) * [5, 10, 4][item]

func buy(item: int) -> bool:
	if item < 0 or item > 2 or sold.has(item) or game.coins < price(item):
		return false
	game.coins -= price(item)
	sold[item] = true
	match item:
		0: game.player.heal(int(round(game.player.max_hp * 0.4)))
		1: game.grant_upgrade(game.UPGRADES[rng.randi_range(0, game.UPGRADES.size() - 1)])
		2: game.player.dash_charges += 1
	return true

func _draw() -> void:
	var c: Color = {"chest": Color.GOLD, "altar": Color.MAGENTA, "shop": Color.CYAN, "spring": Color.LIME_GREEN, "coin": Color.GOLD}[kind]
	if used:
		c = c.darkened(0.7)
	if kind == "coin":
		draw_circle(Vector2(0, -6), 7, c)
		draw_arc(Vector2(0, -6), 10, 0, TAU, 20, Color(c, 0.4), 2)
		return
	draw_circle(Vector2.ZERO, 28, Color(c, 0.12))
	draw_arc(Vector2.ZERO, 28, 0, TAU, 32, c, 2)
	match kind:
		"chest":
			draw_rect(Rect2(-19, -30, 38, 26), c, false, 3)
			draw_line(Vector2(-19, -18), Vector2(19, -18), c, 2)
		"altar":
			draw_polyline(PackedVector2Array([Vector2(0, -44), Vector2(20, -14), Vector2(-20, -14), Vector2(0, -44)]), c, 3)
		"shop":
			draw_rect(Rect2(-20, -32, 40, 26), c, false, 3)
			draw_line(Vector2(-25, -34), Vector2(25, -34), c, 5)
		"spring":
			draw_arc(Vector2(0, -25), 17, 0, PI, 24, c, 3)
			draw_line(Vector2(0, -9), Vector2(0, -1), c, 3)
	var text: String = NAMES[kind] + ("（已使用）" if used else "")
	var f := ThemeDB.fallback_font
	var width := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
	draw_string(f, Vector2(-width * 0.5, -52), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, c)
