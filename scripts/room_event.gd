class_name RoomEvent
extends Node2D
## 事件与金币使用底部对齐的精灵；奖励随机数由自己的子种子驱动。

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
	_refresh_visual()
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

var sprite: Sprite2D
var name_label: Label
var _time := 0.0
var _was_used := false
var _glow := Color.WHITE

func _ready() -> void:
	_glow = {"chest": Color.GOLD, "altar": GameData.EVIL, "shop": UiTheme.CYAN, "spring": UiTheme.CYAN, "coin": Color.GOLD}[kind]
	sprite = Sprite2D.new()
	sprite.texture = load("res://assets/props/%s.png" % kind)
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var height := 22.0 if kind == "coin" else 70.0
	sprite.scale = Vector2.ONE * height / sprite.texture.get_height()
	# 画布下边缘即脚底；不会影响父节点交互和拾取坐标。
	sprite.offset.y = -sprite.texture.get_height() * 0.5
	add_child(sprite)
	name_label = Label.new()
	name_label.theme = get_tree().root.theme
	name_label.add_theme_font_size_override("font_size", 16)
	name_label.add_theme_color_override("font_color", _glow.lightened(0.3))
	name_label.add_theme_color_override("font_outline_color", Color(0.01, 0.02, 0.04))
	name_label.add_theme_constant_override("outline_size", 5)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.position = Vector2(-120, -96)
	name_label.size = Vector2(240, 26)
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_label.modulate.a = 0.0
	add_child(name_label)
	_refresh_visual()

func _refresh_visual() -> void:
	if not is_instance_valid(sprite):
		return
	_was_used = used
	sprite.modulate = Color(0.36, 0.4, 0.45) if used else Color.WHITE
	if kind == "chest":
		sprite.texture = load("res://assets/props/chest_open.png" if used else "res://assets/props/chest.png")
	name_label.text = NAMES[kind] + ("（已使用）" if used else "")

func _process(dt: float) -> void:
	if used != _was_used:
		_refresh_visual()
	if not is_instance_valid(game) or not is_instance_valid(game.player):
		return
	var near: bool = kind != "coin" and position.distance_to(game.player.position) <= 100.0 and game.line_of_sight(position, game.player.position)
	name_label.modulate.a = move_toward(name_label.modulate.a, 1.0 if near else 0.0, dt * 4.0)
	if kind == "coin" and not used:
		_time += dt if Settings.quality != 2 else 0.0
		sprite.position.y = -3.0 + sin(_time * 2.0) * 2.0
		sprite.modulate = Color.WHITE * (0.88 + 0.12 * sin(_time * 1.7))
		sprite.modulate.a = 1.0

func _draw() -> void:
	if used:
		return
	# 多层低透明椭圆营造柔光，静态绘制，不在每帧生成纹理。
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.35))
	var radius := 12.0 if kind == "coin" else 30.0
	for i in range(4, 0, -1):
		draw_circle(Vector2.ZERO, radius * i / 4.0, Color(_glow, 0.035))
	draw_arc(Vector2.ZERO, radius * 0.8, 0, TAU, 40, Color(_glow, 0.24), 1.0, true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)