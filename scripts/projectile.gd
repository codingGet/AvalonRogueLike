class_name Projectile
extends Node2D
## 霓虹弹道。玩家弹打敌人，敌弹打玩家；敌弹可以被近战挥砍“弹反”成玩家弹。

var game: Node
var vel := Vector2.ZERO
var damage := 10
var pierce := 0
var homing := 0.0
var radius := 8.0
var color := Color.WHITE
var from_player := true
var life := 2.2
var knock := 120.0
var source_enemy: Enemy
var bounced := false
var _hit := {}
var _trail: Array[Vector2] = []

func _ready() -> void:
	add_to_group("player_bolts" if from_player else "enemy_bolts")
	if GameData.toggles.shader:
		var m := CanvasItemMaterial.new()
		m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		material = m

func reflect(new_dir: Vector2, dmg_mult: float) -> void:
	remove_from_group("enemy_bolts")
	add_to_group("player_bolts")
	from_player = true
	vel = new_dir.normalized() * vel.length() * 1.3
	damage = int(damage * 2.0 * dmg_mult * pow(2.0, game.player.blessing_level("parry")))
	if game.player.blessing_level("parry") > 0:
		homing = 8.0
	color = GameData.faction_color(GameData.selected_id)
	life = 1.6
	_hit.clear()

func _physics_process(dt: float) -> void:
	life -= dt
	if life <= 0.0:
		queue_free()
		return
	if homing > 0.0 and from_player:
		var t := _nearest_enemy(320.0)
		if t:
			var want := (t.global_position + Vector2(0, -20) - global_position).normalized() * vel.length()
			vel = vel.lerp(want, clampf(homing * dt, 0.0, 1.0))
	_trail.push_front(global_position)
	if _trail.size() > 7:
		_trail.pop_back()
	global_position += vel * dt
	rotation = vel.angle()
	if game.is_solid_world(global_position):
		Fx.burst(get_parent(), global_position, color, 5, 140.0)
		Sfx.play_at("fizzle", global_position, 0.2)
		queue_free()
		return
	if from_player:
		for e in get_tree().get_nodes_in_group("enemies"):
			if _hit.has(e) or not is_instance_valid(e) or e.dead:
				continue
			if global_position.distance_to(e.hit_center()) < radius + e.radius:
				_hit[e] = true
				game.player.deal_hit(e, damage, vel.normalized() * knock, "medium")
				if bounce_from(e):
					return
				if pierce <= 0:
					queue_free()
					return
				pierce -= 1
	else:
		var p = game.player
		if is_instance_valid(p) and not p.dead and global_position.distance_to(p.hit_center()) < radius + p.radius:
			if is_instance_valid(source_enemy):
				source_enemy.damage_player(damage, vel.normalized() * knock, "敌方飞弹")
			else:
				p.take_damage(damage, vel.normalized() * knock, "敌方飞弹")
			queue_free()

## 梅林的飞弹只弹射一次，沿新方向飞向可见且未命中的目标。
func bounce_from(enemy: Enemy) -> bool:
	if bounced or game.player.data.id != "merlin":
		return false
	var target: Enemy = null
	var distance := 240.0
	for other in get_tree().get_nodes_in_group("enemies"):
		if other == enemy or other.dead or _hit.has(other):
			continue
		var d: float = global_position.distance_to(other.hit_center())
		if d < distance and game.line_of_sight(global_position, other.hit_center()):
			distance = d
			target = other
	if target == null:
		return false
	bounced = true
	_hit[enemy] = true
	damage = maxi(1, int(round(damage * 0.6)))
	vel = (target.hit_center() - global_position).normalized() * vel.length()
	homing = 0.0
	pierce = 0
	life = maxf(life, 0.8)
	return true

func _nearest_enemy(max_d: float) -> Node2D:
	var best: Node2D = null
	var bd := max_d
	for e in get_tree().get_nodes_in_group("enemies"):
		if e.dead:
			continue
		var d := global_position.distance_to(e.global_position)
		if d < bd:
			bd = d
			best = e
	return best

func _process(_dt: float) -> void:
	queue_redraw()

func _draw() -> void:
	var inv := get_global_transform().affine_inverse()
	for i in _trail.size():
		var a := 1.0 - float(i) / _trail.size()
		var c := color
		c.a = 0.35 * a
		draw_circle(inv * _trail[i], radius * (0.9 - i * 0.08), c)
	draw_circle(Vector2.ZERO, radius * 1.5, Color(color.r, color.g, color.b, 0.25))
	draw_circle(Vector2.ZERO, radius, color)
	draw_circle(Vector2.ZERO, radius * 0.5, Color(1, 1, 1, 0.95))
