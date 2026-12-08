class_name Enemy
extends CharacterBody2D
## 敌人（game-ai SKILL）：感知（距离 + 视线，10Hz）→ 状态机决策 → A* 路径 → 转向。
## F1 关掉 AI：只会直线冲向玩家，会被柱子卡住；打开后用 AStarGrid2D 绕柱包抄。
## F5 显示每个敌人的 A* 路径折线。

var game: Node
var kind: Dictionary
var visual: ActorVisual
var color := GameData.EVIL
var max_hp := 30
var hp := 30
var speed := 120.0
var slow_t := 0.0
var freeze_t := 0.0
var radius := 15.0
var dead := false
var is_boss := false
var elite := ""
var shield := 0
var marked := false
var curses := 0
var facing := Vector2.DOWN
var cooldown_mult := 1.0

var state := "idle"
var state_t := 0.0
var aware := false
var can_see := false
var last_seen := Vector2.ZERO
var flank_angle := 0.0
var path := PackedVector2Array()
var path_i := 0
var _repath_t := 0.0
var _sense_t := 0.0
var _goal_cell := Vector2i(-99, -99)
var attack_cd := 0.0
var knock_vel := Vector2.ZERO
var tele_dir := Vector2.ZERO
var _dash_hit := false
var _boss_phase := 0
var _ring_left := 0
var _ring_fired := false
var _sep := Vector2.ZERO   # 平滑后的分离力，避免挤在一起（尤其靠墙）时每帧来回弹

## 词条只应用一次；分裂子体没有词条，不能继续分裂。
func apply_elite(affix: String) -> void:
	if is_boss or elite != "":
		return
	elite = affix
	max_hp = int(round(max_hp * 2.2))
	hp = max_hp
	scale *= 1.15
	match affix:
		"狂暴":
			speed *= 1.35
			cooldown_mult = 0.7
			attack_cd *= cooldown_mult
			color = Color(1.0, 0.15, 0.15)
		"护盾":
			shield = int(round(max_hp * 0.5))
			color = Color(0.2, 0.55, 1.0)
		"分裂": color = Color(0.25, 1.0, 0.4)
		"吸血": color = Color(0.75, 0.3, 1.0)
	visual.mat.set_shader_parameter("outline_color", color)

## 以玩家实际损失的生命吸血，无敌和免死不会产生虚假的治疗。
func damage_player(amount: int, knock: Vector2, cause: String) -> void:
	var before: int = game.player.hp
	game.player.take_damage(amount, knock, cause)
	if elite == "吸血" and not dead:
		hp = mini(max_hp, hp + maxi(0, before - game.player.hp))

func setup(g: Node, k: Dictionary, floor_n: int, rng: RandomNumberGenerator) -> void:
	game = g
	kind = k.duplicate()
	kind["base_damage"] = k.get("base_damage", k.dmg)
	if GameData.nightmare:
		kind.dmg = int(round(kind.base_damage * 1.3))
	is_boss = k.ai == "boss"
	var scale_hp := 1.0 + 0.35 * (floor_n - 1)
	max_hp = int(k.hp * scale_hp)
	hp = max_hp
	speed = k.speed * (1.0 + 0.05 * (floor_n - 1)) * (1.15 if GameData.nightmare else 1.0)
	radius = k.radius
	flank_angle = rng.randf_range(0, TAU)
	attack_cd = rng.randf_range(0.3, 1.2)
	_sense_t = rng.randf_range(0, 0.15)   # 错开感知帧
	add_to_group("enemies")
	collision_layer = 4
	collision_mask = 1 | 4
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	var shape := CollisionShape2D.new()
	var c := CircleShape2D.new()
	c.radius = radius
	shape.shape = c
	add_child(shape)
	visual = ActorVisual.new()
	visual.setup(k.sprite, k.portrait, color, k.height)
	visual.hover = k.get("hover", false)
	add_child(visual)

func hit_center() -> Vector2:
	return global_position + Vector2(0, -kind.height * 0.35)

func _change(s: String) -> void:
	state = s
	state_t = 0.0
	visual.pulse = 1.0 if s in ["windup", "charge_windup", "rage"] else (0.4 if _boss_phase == 1 else 0.0)
	# 攻击动作：蓄力期间停在举起武器的那一帧，前摇结束时挥出
	match s:
		"windup":
			tele_dir = (game.player.global_position - global_position).normalized()
			visual.face(tele_dir)
			visual.play_attack(0.34 if is_boss else 0.26, windup_time())
		"charge_windup":
			if is_boss and visual.has_seq("charge"):
				visual.play_seq("charge", dash_time(), charge_time())
			else:
				visual.play_attack(dash_time(), charge_time())
		"ring":
			_start_ring_anim()

func windup_time() -> float:
	return 0.6 if is_boss else (0.32 if kind.ai == "ranged" else 0.38)

func charge_time() -> float:
	return 0.7 if is_boss else 0.55

func dash_time() -> float:
	return 0.5 if is_boss else 0.3

func _physics_process(dt: float) -> void:
	if dead:
		return
	slow_t = maxf(0.0, slow_t - dt)
	freeze_t = maxf(0.0, freeze_t - dt)
	if freeze_t > 0.0 and state != "rage":
		velocity = Vector2.ZERO
		visual.set_motion(Vector2.ZERO)
		return
	# 变身期间原地无敌，不受击退、分离转向或玩家死亡分支影响。
	if state == "rage":
		state_t += dt
		velocity = Vector2.ZERO
		knock_vel = Vector2.ZERO
		visual.set_motion(Vector2.ZERO)
		if state_t >= 1.0:
			attack_cd = maxf(attack_cd, 0.35)
			_change("chase")
		return
	var p = game.player
	if not is_instance_valid(p) or p.dead:
		velocity = knock_vel
		knock_vel = knock_vel.lerp(Vector2.ZERO, 1.0 - exp(-10.0 * dt))
		move_and_slide()
		return
	state_t += dt
	attack_cd -= dt
	_sense(dt, p)
	var desired := Vector2.ZERO
	var d: float = global_position.distance_to(p.global_position)
	var ai_on: bool = GameData.toggles.ai

	match state:
		"idle":
			if aware and state_t > 0.3:   # 反应延迟，避免“秒发现”
				_change("chase")
		"chase":
			desired = _move_dir(p, d, ai_on)
			# 已经贴到玩家身上就站住：继续朝圆心挤会每帧翻转方向，看起来在乱跳
			if kind.ai != "ranged" and d < radius + p.radius + 4.0:
				desired = Vector2.ZERO
			match kind.ai:
				"melee":
					if d <= melee_reach() and attack_cd <= 0.0:
						_change("windup")
				"ranged":
					if can_see and attack_cd <= 0.0 and d < 520.0:
						_change("windup")
				"dasher":
					if can_see and attack_cd <= 0.0 and d < 300.0:
						tele_dir = (p.global_position - global_position).normalized()
						_change("charge_windup")
						Sfx.play_at("warn", global_position, 0.05)
				"boss":
					_boss_think(p, d)
					if state == "rage":
						return
		"windup":
			if state_t >= windup_time():
				_strike(p, d)
				attack_cd = kind.get("cooldown", 1.0) * cooldown_mult
				_change("recover")
		"charge_windup":
			if state_t >= charge_time():
				_dash_hit = false
				_change("dash")
		"dash":
			desired = tele_dir * (2.0 if is_boss else 3.6)
			if not _dash_hit and global_position.distance_to(p.global_position) < radius + p.radius + 8.0:
				_dash_hit = true
				damage_player(int(kind.dmg * (1.4 if is_boss else 1.0)), tele_dir * 420.0, kind.name)
			if state_t >= dash_time() or get_slide_collision_count() > 0 and state_t > 0.1:
				attack_cd = (kind.get("cooldown", 1.0) + (0.5 if is_boss else 1.2)) * cooldown_mult
				_change("recover")
		"ring":
			if state_t >= 0.45 and _ring_left > 0 and not _ring_fired:
				# 专属序列第 3 帧从 0.429 秒开始，放弹落在张臂帧内。
				if visual.has_seq("ring"):
					visual._set_tex(visual.sequences.ring[3])
				_fire_ring(14 if _boss_phase == 0 else 20, state_t * 3.0)
				if not visual.has_seq("ring"):
					visual.play_attack(0.3)
				_ring_left -= 1
				_ring_fired = true
				if not visual.has_seq("ring"):
					state_t = 0.0
					_ring_fired = false
			if visual.has_seq("ring") and state_t >= 0.6 and _ring_left > 0:
				state_t = 0.0
				_start_ring_anim()
			elif _ring_left <= 0 and state_t > (0.6 if visual.has_seq("ring") else 0.5):
				attack_cd = 1.0
				_change("recover")
		"recover":
			if state_t >= (0.35 if is_boss else 0.5):
				_change("chase")

	var sep := Vector2.ZERO
	for o in get_tree().get_nodes_in_group("enemies"):
		if o == self or o.dead:
			continue
		var v: Vector2 = global_position - o.global_position
		var dist := v.length()
		var min_d: float = radius + o.radius + 6.0
		if dist < min_d and dist > 0.01:
			sep += v / dist * (min_d - dist) / min_d
	_sep = _sep.lerp(sep, 1.0 - exp(-6.0 * dt))
	if desired == Vector2.ZERO and _sep.length() < 0.08:
		_sep = Vector2.ZERO   # 站着时微小的推挤不动，不然两个怪会互相蹭着抖
	velocity = (desired * speed + _sep * 120.0) * (0.6 if slow_t > 0.0 else 1.0) + knock_vel
	knock_vel = knock_vel.lerp(Vector2.ZERO, 1.0 - exp(-10.0 * dt))
	move_and_slide()
	visual.set_motion(get_real_velocity())
	if desired.length() > 0.1:
		facing = desired.normalized()
		visual.face(desired)
	elif state in ["windup", "charge_windup"]:
		facing = tele_dir
		visual.face(tele_dir)
	elif is_instance_valid(p):
		facing = (p.global_position - global_position).normalized()
		visual.face(facing)

## 感知：10Hz，先比距离，再做视线检测；关掉 AI 时不看墙，只看距离。
func _sense(dt: float, p: Node2D) -> void:
	_sense_t -= dt
	if _sense_t > 0.0:
		return
	_sense_t = 0.1
	var d := global_position.distance_to(p.global_position)
	if GameData.toggles.ai:
		can_see = d < kind.sight and game.line_of_sight(hit_center(), p.hit_center())
	else:
		can_see = d < kind.sight
	if can_see:
		if not aware and is_boss:
			game.on_boss_engaged()
		aware = true
		last_seen = p.global_position

func _move_dir(p: Node2D, d: float, ai_on: bool) -> Vector2:
	var target_pos: Vector2 = p.global_position
	if kind.ai == "ranged":
		# 保持距离：太近后退，太远靠近，中间横移
		var to: Vector2 = (p.global_position - global_position).normalized()
		if d < 170.0:
			return -to
		if d < 290.0 and can_see:
			return to.orthogonal() * (1.0 if flank_angle < PI else -1.0)
	if not ai_on:
		return (p.global_position - global_position).normalized()   # 直愣愣冲过去
	if not can_see:
		target_pos = last_seen
	elif d > 90.0:
		# 包抄：每个敌人瞄准玩家身边不同角度的点
		target_pos = p.global_position + Vector2.from_angle(flank_angle) * minf(d * 0.45, 70.0)
	if can_see and game.clear_path(global_position, target_pos, radius):
		path = PackedVector2Array()
		return (target_pos - global_position).normalized()
	_follow_path(target_pos)
	if path_i < path.size():
		return (path[path_i] - global_position).normalized()
	return (target_pos - global_position).normalized()

func _follow_path(target_pos: Vector2) -> void:
	_repath_t -= get_physics_process_delta_time()
	var goal: Vector2i = game.world_to_cell(target_pos)
	if game.gen.is_solid(goal):
		goal = game.world_to_cell(game.player.global_position)
	if _repath_t <= 0.0 or goal.distance_squared_to(_goal_cell) > 2:
		_repath_t = 0.4
		_goal_cell = goal
		path = game.find_path(global_position, goal)
		path_i = 1 if path.size() > 1 else 0
	var adv := maxf(10.0, speed * get_physics_process_delta_time() * 1.5)
	while path_i < path.size() and global_position.distance_to(path[path_i]) < adv:
		path_i += 1

## 地面预警和命中使用同一半径与锁定方向，不额外扩大判定。
func melee_reach() -> float:
	return radius + kind.range

func in_melee_sector(pos: Vector2) -> bool:
	var offset := pos - global_position
	return offset.length() <= melee_reach() and absf(angle_difference(tele_dir.angle(), offset.angle())) <= deg_to_rad(50.0)

func _strike(p: Node2D, _d: float) -> void:
	match kind.ai:
		"melee", "boss":
			Sfx.play_at("enemy_swing", global_position, 0.12, 2.0 if is_boss else 0.0, 0.7 if is_boss else 1.0)
			if in_melee_sector(p.global_position):
				damage_player(kind.dmg, tele_dir * 360.0, kind.name)
			Fx.burst(get_parent(), global_position + tele_dir * radius, color, 6, 160.0)
		"ranged":
			Sfx.play_at("enemy_bolt", global_position, 0.12)
			var n: int = kind.get("count", 1)
			var base := tele_dir.angle()
			var spread := deg_to_rad(kind.get("spread", 0.0))
			for i in n:
				var a := base
				if n > 1:
					a += -spread * 0.5 + spread * i / float(n - 1)
				game.spawn_bolt(hit_center(), Vector2.from_angle(a) * kind.bolt_speed, kind.dmg, false, color, 8.0, 0, 0.0).source_enemy = self

func _boss_think(p: Node2D, d: float) -> void:
	if _boss_phase == 0 and hp < max_hp * 0.5:
		_boss_phase = 1
		speed *= 1.25
		game.hud.flash_message("%s进入狂暴！" % kind.name)
		Sfx.play_at("roar", global_position, 0.0, 2.0, 0.85)
		Fx.feedback("large", get_parent(), global_position, color)
		visual.mat.set_shader_parameter("outline_color", color.lightened(0.45))
		if visual.has_seq("rage"):
			_change("rage")
			velocity = Vector2.ZERO
			knock_vel = Vector2.ZERO
			visual.set_motion(Vector2.ZERO)
			visual.play_seq("rage", 1.0)
			return
	if attack_cd > 0.0:
		return
	var roll := randf()
	if d <= melee_reach():
		_change("windup")
	elif roll < 0.45 and can_see:
		tele_dir = (p.global_position - global_position).normalized()
		_change("charge_windup")
		Sfx.play_at("warn", global_position, 0.0, 3.0, 0.7)
	elif roll < 0.8:
		_ring_left = 2 if _boss_phase == 0 else 3
		_change("ring")
	else:
		attack_cd = 0.6

func _start_ring_anim() -> void:
	_ring_fired = false
	visual.play_seq("ring", 0.55)

func _fire_ring(n: int, offset: float) -> void:
	for i in n:
		var a := offset + TAU * i / n
		game.spawn_bolt(hit_center(), Vector2.from_angle(a) * 240.0, int(kind.dmg * 0.6), false, color, 9.0, 0, 0.0)
	Fx.shake(0.2)
	Sfx.play_at("enemy_bolt", global_position, 0.05, 4.0, 0.6)

func take_damage(amount: int, knock: Vector2, tier: String, critical := false, heavy := false) -> void:
	if dead or state == "rage":
		return
	if marked:
		amount = int(round(amount * 1.2))
	var shielded := shield > 0
	var absorbed := mini(shield, amount)
	shield -= absorbed
	hp -= amount - absorbed
	Fx.vibrate(15, 0.45)
	aware = true
	last_seen = game.player.global_position
	knock_vel += knock * (0.25 if is_boss else 1.0)
	visual.mat.set_shader_parameter("flash_color", Color(0.2, 0.6, 1.0) if shielded else Color.WHITE)
	visual.hit_flash()
	visual.play_hurt()
	Fx.damage_number(get_parent(), global_position, amount, Color(1.0, 0.95, 0.05) if critical else (Color.WHITE if amount < 30 else Color(1.0, 0.85, 0.3)), amount >= 30 or critical, critical)
	Fx.impact(heavy or amount >= 30, critical)
	Fx.burst(get_parent(), hit_center(), color, 10, 220.0)
	if tier != "":
		Sfx.play_at("hit", global_position, 0.15, -3.0, 1.1)   # 飞弹命中（近战命中音由玩家攻击统一播放一次）
		Fx.shake(0.35)
	if state == "idle":
		_change("chase")
	if hp <= 0:
		_die()

func _die() -> void:
	if is_boss:
		Fx.vibrate(120)
	dead = true
	remove_from_group("enemies")
	collision_layer = 0
	collision_mask = 0
	velocity = Vector2.ZERO
	visual.set_motion(Vector2.ZERO)
	Fx.feedback("large" if is_boss else "small", get_parent(), hit_center(), color)
	if game.enemies_alive <= 1:
		Fx.impact(false, false, true)
	if is_boss:
		Fx.boss_slow_motion()
	Sfx.play_at("boss_die" if is_boss else "enemy_die", global_position, 0.0 if is_boss else 0.15, 3.0 if is_boss else 0.0)
	Fx.burst(get_parent(), hit_center(), color, 30 if is_boss else 14, 300.0)
	game.on_enemy_died(self)
	var tw := create_tween()
	if visual.has_seq("die"):
		visual.play_death(0.45)
		tw.tween_interval(1.05)   # 播完死亡后躺地停留 0.6 秒
	tw.tween_property(self, "modulate:a", 0.0, 0.25)
	tw.tween_callback(queue_free)

func _process(_dt: float) -> void:
	queue_redraw()

func _draw() -> void:
	if dead:
		return
	# 血条（精英始终显示，普通敌人受伤后显示）
	if (hp < max_hp or elite != "") and not is_boss:
		var w := radius * 2.4
		var y: float = -kind.height - 8.0
		draw_rect(Rect2(-w * 0.5, y, w, 4), Color(0, 0, 0, 0.7))
		draw_rect(Rect2(-w * 0.5, y, w * hp / float(max_hp), 4), color)
	if elite != "":
		draw_string(ThemeDB.fallback_font, Vector2(-18, -kind.height - 14), elite, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, color)
	if shield > 0:
		draw_arc(Vector2(0, -kind.height * 0.4), radius + 5, 0, TAU, 32, Color(0.2, 0.6, 1.0), 2.0)
	if marked:
		draw_circle(Vector2(0, -kind.height - 25), 4, Color(1.0, 0.4, 0.2))
	# 地面预警：外缘向中心填充，无周期闪烁，减少闪光时同样稳定。
	var warn := color.lerp(Color(1.0, 0.1, 0.2), 0.7)
	warn.a = 0.14
	var fill := Color(warn.r, warn.g, warn.b, 0.38)
	if state == "charge_windup":
		var k := clampf(state_t / charge_time(), 0.0, 1.0)
		var n := tele_dir.orthogonal() * radius
		var far := tele_dir * (360.0 if is_boss else 260.0)
		draw_colored_polygon(PackedVector2Array([n, n + far, -n + far, -n]), warn)
		if k > 0.0:
			var edge := far * (1.0 - k)
			draw_colored_polygon(PackedVector2Array([n + edge, n + far, -n + far, -n + edge]), fill)
	elif state == "windup":
		if kind.ai == "ranged":
			draw_line(Vector2.ZERO, tele_dir * 520.0, fill, 1.5)
		else:
			var k := clampf(state_t / windup_time(), 0.0, 1.0)
			_draw_warning_sector(melee_reach(), 0.0, tele_dir.angle(), deg_to_rad(50.0), warn)
			if k > 0.0:
				_draw_warning_sector(melee_reach(), melee_reach() * (1.0 - k), tele_dir.angle(), deg_to_rad(50.0), fill)
	elif state == "ring" and not _ring_fired:
		var k := clampf(state_t / 0.45, 0.0, 1.0)
		draw_circle(Vector2.ZERO, 110.0, warn)
		draw_arc(Vector2.ZERO, 110.0, 0, TAU, 64, fill, 2.0)
		if k > 0.0:
			_draw_warning_sector(110.0, 110.0 * (1.0 - k), 0.0, PI, fill)
	# F5：A* 路径与状态
	if GameData.toggles.debug_path:
		if path.size() > 1:
			var prev := Vector2.ZERO
			for i in range(path_i, path.size()):
				var q := to_local(path[i])
				draw_line(prev, q, Color(1.0, 0.85, 0.2, 0.9), 2.0)
				draw_circle(q, 3.0, Color(1.0, 0.85, 0.2))
				prev = q
		var f := ThemeDB.fallback_font
		draw_string(f, Vector2(-30, -kind.height - 14), state + (" ·看见" if can_see else ""), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 0.6))

## 用四边形条带填充环形扇区，避免凹多边形在整圆时退化。
func _draw_warning_sector(outer: float, inner: float, direction: float, half: float, tint: Color) -> void:
	for i in 48:
		var a := Vector2.from_angle(direction - half + half * 2.0 * i / 48.0)
		var b := Vector2.from_angle(direction - half + half * 2.0 * (i + 1) / 48.0)
		if inner <= 0.001:
			draw_colored_polygon(PackedVector2Array([Vector2.ZERO, a * outer, b * outer]), tint)
		else:
			draw_colored_polygon(PackedVector2Array([a * inner, a * outer, b * outer, b * inner]), tint)

## 减速不永久修改基础移速；冻结同时停止动作计时。
func apply_frost(duration: float, frozen: bool) -> void:
	slow_t = maxf(slow_t, duration)
	if frozen:
		freeze_t = maxf(freeze_t, duration)
	visual.hit_flash()
