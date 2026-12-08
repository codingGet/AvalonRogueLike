class_name Player
extends CharacterBody2D
## 玩家：WASD 移动、鼠标瞄准、左键主武器、右键技能（双武器）、空格冲刺、Q 自动锁敌。

signal died(cause: String)

const DASH_SPEED := 720.0
const DASH_TIME := 0.16
var dash_cd := 0.85
var floor_heal := 0.0

var game: Node
var data: Dictionary
var color := Color.WHITE
var visual: ActorVisual
var radius := 14.0
var max_hp := 100
var hp := 100
var speed := 220.0
var dead := false

# 局内成长（升级三选一）
var crit_chance := 0.05
var dmg_mult := 1.0
var atk_speed := 1.0
var skill_cd_mult := 1.0
var range_mult := 1.0
var extra_bolts := 0
var lifesteal := 0
var blessings := {}
var dash_charges := 0
var swift_t := 0.0
var attack_count := 0
var orbit_angle := 0.0
var _zone_tick := 0.0
var flames: Array[Dictionary] = []
var blessing_rng := RandomNumberGenerator.new()

var aim_dir := Vector2.DOWN
var cd_primary := 0.0
var cd_secondary := 0.0
var cd_dash := 0.0
var _dash_t := 0.0
var _dash_dir := Vector2.ZERO
var _dash_buffer := 0.0
var _buffer_dir := Vector2.ZERO
var _melee_attack := false
var invuln := 0.0
var guard_t := 0.0
var knock_vel := Vector2.ZERO
var lock_on := false
var lock_target: Node2D = null
var kills := 0
var combo_stacks := 0
var combo_t := 0.0
var sun_t := 0.0
var sun_ready := false
var rose_used := false
var still_t := 0.0
var fury_stacks := 0
var _attack_mult := 1.0
var _dash_hits := {}

var _fx: Array[Dictionary] = []   # 挥砍/突刺/新星的残影

## 换层重置一次性免死和站定计时。
func reset_floor_passive() -> void:
	rose_used = false
	still_t = 0.0
	flames.clear()

func passive_tick(dt: float, moving: bool) -> void:
	combo_t = maxf(0.0, combo_t - dt)
	if combo_t <= 0.0:
		combo_stacks = 0
	still_t = 0.0 if moving else still_t + dt
	if data.id == "gawain" and not sun_ready:
		sun_t += dt
		if sun_t >= 8.0:
			sun_ready = true
			sun_t = 0.0

func effective_atk_speed() -> float:
	return atk_speed * (1.0 + combo_stacks * 0.06 if data.id == "lancelot_good" else 1.0)

## 冲刺轨迹按线段检测，每次冲刺每个敌人只命中一次。
func dash_passive(from: Vector2, to: Vector2) -> void:
	if blessing_level("fire") > 0:
		flames.append({"from": from, "to": to, "life": 1.5})
	if data.id != "lancelot_evil":
		return
	for e in _enemies():
		if not _dash_hits.has(e) and e.global_position.distance_to(Geometry2D.get_closest_point_to_segment(e.global_position, from, to)) < radius + e.radius:
			_dash_hits[e] = true
			deal_hit(e, int(round(24 * dmg_mult)), _dash_dir * 160.0, "")

func setup(g: Node, char_data: Dictionary) -> void:
	game = g
	blessing_rng.seed = GameData.sub_seed(0, 7)
	data = char_data
	color = GameData.faction_color(data.id)
	max_hp = int(round(data.hp * (1.0 + 0.08 * Progress.talent_level("body"))))
	hp = max_hp
	dmg_mult = 1.0 + 0.06 * Progress.talent_level("blade")
	dash_cd = 0.85 * (1.0 - 0.08 * Progress.talent_level("dash"))
	floor_heal = 0.15 * Progress.talent_level("blessing")
	speed = data.speed
	collision_layer = 2
	collision_mask = 1
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = radius
	shape.shape = circle
	add_child(shape)
	visual = ActorVisual.new()
	visual.setup("res://assets/sprites/chars/%s.png" % data.id, data.id, color, 64.0)
	add_child(visual)
	var light := PointLight2D.new()
	light.texture = game.light_texture
	light.color = color
	light.energy = 0.9
	light.texture_scale = 2.2
	light.name = "Light"
	add_child(light)

func hit_center() -> Vector2:
	return global_position + Vector2(0, -22)

func cooldown_ratio(which: String) -> float:
	match which:
		"skill":
			return clampf(cd_secondary / maxf(data.secondary.cooldown * skill_cd_mult, 0.01), 0.0, 1.0)
		"dash":
			return clampf(cd_dash / dash_cd, 0.0, 1.0)
	return 0.0

func _physics_process(dt: float) -> void:
	if dead:
		return
	blessing_tick(dt)
	cd_primary -= dt
	cd_secondary -= dt
	cd_dash -= dt
	invuln -= dt
	guard_t -= dt
	_dash_t -= dt
	for f in _fx:
		f.t += dt
	_fx = _fx.filter(func(f): return f.t < f.dur)

	var move := Input.get_vector("move_left", "move_right", "move_up", "move_down", 0.0 if GameData.touch_mode else -1.0)
	passive_tick(dt, move.length() > 0.1 or _dash_t > 0.0 or knock_vel.length() > 5.0)
	# 瞄准：锁定目标优先，否则跟随鼠标
	if lock_on and (not is_instance_valid(lock_target) or lock_target.dead):
		lock_target = _find_target()
		if lock_target == null:
			lock_on = false
	if GameData.touch_mode and game.hud.touch.aim != Vector2.ZERO:
		_touch_aim(move)
	elif lock_on and lock_target:
		aim_dir = (lock_target.hit_center() - hit_center()).normalized()
	elif GameData.touch_mode:
		_touch_aim(move)
	else:
		var m := get_global_mouse_position() - hit_center()
		if m.length() > 4.0:
			aim_dir = m.normalized()
	if Input.is_action_just_pressed("lock_target"):
		lock_on = not lock_on
		lock_target = _find_target() if lock_on else null
		if lock_on and lock_target == null:
			lock_on = false
			game.hud.flash_message("附近没有可锁定的敌人")
		Sfx.play("lock", 0.0, 0.0, 1.0 if lock_on else 0.8)

	var tc = game.hud.touch if GameData.touch_mode else null
	var touch_dash: bool = tc != null and (cd_dash <= 0.0 or dash_charges > 0) and tc.take_dash()
	_update_dash_buffer(dt)   # 先处理旧请求，新按下的缓冲从下一帧开始计时
	if Input.is_action_just_pressed("dash") or touch_dash:
		var dir := move if move.length() > 0.1 else aim_dir
		if touch_dash and tc.dash_dir != Vector2.ZERO and move.length() <= 0.1:
			dir = tc.dash_dir   # 双击摇杆：保留上一次移动方向
		request_dash(dir)

	if _dash_t > 0.0:
		velocity = _dash_dir.normalized() * DASH_SPEED
	else:
		velocity = move * speed
	velocity += knock_vel
	knock_vel = knock_vel.lerp(Vector2.ZERO, 1.0 - exp(-12.0 * dt))
	var before_move := global_position
	move_and_slide()
	if _dash_t > 0.0:
		dash_passive(before_move, global_position)
	visual.set_motion(get_real_velocity())

	visual.face(aim_dir)
	visual.modulate.a = 0.55 if (_dash_t > 0.0) else 1.0
	game.cam.aim = aim_dir

	if (Input.is_action_pressed("attack") or _auto_fire()) and cd_primary <= 0.0:
		_use(data.primary, true)
	if Input.is_action_pressed("skill") and cd_secondary <= 0.0:
		_use(data.secondary, false)

## 前半段最多缓冲 0.15 秒；后半段立即取消动画并冲刺，冷却照常消耗。
func request_dash(dir: Vector2) -> void:
	if cd_dash > 0.0 and dash_charges <= 0:
		return
	if _melee_attack and visual.attacking() and not visual.can_cancel_attack():
		_dash_buffer = 0.15
		_buffer_dir = dir
		return
	_start_dash(dir)

func _update_dash_buffer(dt: float) -> void:
	if _dash_buffer <= 0.0:
		return
	if (cd_dash <= 0.0 or dash_charges > 0) and (not visual.attacking() or visual.can_cancel_attack()):
		_start_dash(_buffer_dir)
	else:
		_dash_buffer = maxf(0.0, _dash_buffer - dt)

func _start_dash(dir: Vector2) -> void:
	_dash_buffer = 0.0
	if _melee_attack and visual.attacking():
		visual.cancel_attack()
		_fx = _fx.filter(func(f): return f.type not in ["arc", "thrust"])
	_melee_attack = false
	_dash_hits.clear()
	_dash_dir = dir
	_dash_t = DASH_TIME
	if cd_dash > 0.0 and dash_charges > 0:
		dash_charges -= 1
	else:
		cd_dash = dash_cd
	swift_t = 1.0 + DASH_TIME
	invuln = maxf(invuln, DASH_TIME + 0.06)
	Sfx.play("dash", 0.1)
	Fx.vibrate(10, 0.35)
	Fx.burst(get_parent(), global_position, color, 8, 160.0)

## 暴击在实际命中时独立掷骰，近战、范围技能、飞弹共用。
func deal_hit(enemy: Enemy, amount: int, knock: Vector2, tier: String, heavy := false) -> void:
	if enemy.dead or enemy.state == "rage":
		return
	var mult := 1.0 + (0.3 * blessing_level("swift") if swift_t > 0.0 else 0.0)
	match data.id:
		"arthur":
			if global_position.distance_to(enemy.global_position) <= 140.0:
				mult *= 1.12
		"mordred":
			if hp < max_hp * 0.4:
				mult *= 1.25
		"assassin":
			if enemy.facing.dot((global_position - enemy.global_position).normalized()) < -0.5:
				mult *= 1.5
		"lancelot_good":
			combo_stacks = mini(5, combo_stacks + 1)
			combo_t = 2.0
		"oberon":
			if tier != "":
				enemy.marked = true
	if blessing_level("frost") > 0 and blessing_rng.randf() < 0.2:
		enemy.apply_frost(2.0 * blessing_level("frost"), false)
	var critical := randf() < crit_chance
	enemy.take_damage(int(round(amount * mult * (1.6 if critical else 1.0))), knock, tier, critical, heavy)
	if data.id == "morgana":
		enemy.curses += 1
		if enemy.curses >= 3:
			enemy.curses = 0
			Fx.burst(get_parent(), enemy.hit_center(), Color(0.7, 0.2, 1.0), 20, 200.0)
			for other in _enemies():
				if other.global_position.distance_to(enemy.global_position) <= 95.0:
					other.take_damage(int(round(22 * dmg_mult)), Vector2.ZERO, "诅咒")


## 触屏「自动攻击」：开着时，最近的可见敌人进入主武器射程就自动出招（近战看挥砍距离，远程 520）
var touch_target: Node2D = null
var _auto_target: Node2D = null
var _auto_scan := 0.0

func _auto_fire() -> bool:
	if not (GameData.touch_mode and Settings.auto_attack):
		return false
	_auto_scan -= get_physics_process_delta_time()
	if _auto_scan <= 0.0 or not is_instance_valid(_auto_target) or _auto_target.dead:
		_auto_scan = 0.1
		_auto_target = _find_target()
	if _auto_target == null or not is_instance_valid(_auto_target):
		return false
	var reach: float = 520.0 if data.primary.type == "bolt" else data.primary.get("range", 80) + 70.0
	return hit_center().distance_to(_auto_target.hit_center()) <= reach

## 触屏瞄准：按钮上拖动 = 手动方向；按住不拖 = 自动瞄准最近的可见敌人；都没有就朝移动方向
func _touch_aim(move: Vector2) -> void:
	touch_target = null
	var tc = game.hud.touch
	if tc and tc.aim != Vector2.ZERO:
		aim_dir = tc.aim
		return
	if Input.is_action_pressed("attack") or Input.is_action_pressed("skill") or _auto_fire():
		var t := _find_target()
		if t:
			touch_target = t
			aim_dir = (t.hit_center() - hit_center()).normalized()
			return
	if move.length() > 0.2:
		aim_dir = move.normalized()

func _find_target() -> Node2D:
	var best: Node2D = null
	var bd := 520.0
	for e in get_tree().get_nodes_in_group("enemies"):
		if e.dead:
			continue
		var d := hit_center().distance_to(e.hit_center())
		if d < bd and game.line_of_sight(hit_center(), e.hit_center()):
			bd = d
			best = e
	return best

func _dmg(w: Dictionary) -> int:
	return int(round(w.get("damage", 0) * dmg_mult * _attack_mult))

func _use(w: Dictionary, primary: bool) -> void:
	if _dash_t > 0.0 and w.type in ["arc", "thrust"]:
		return
	_attack_mult = 1.0
	if w.has("damage"):
		if data.id == "gawain" and sun_ready:
			_attack_mult *= 2.0
			sun_ready = false
			_fx.append({"type": "nova", "radius": 90.0, "t": 0.0, "dur": 0.4, "color": Color(1.0, 0.8, 0.15)})
		if data.id == "minion":
			_attack_mult *= 1.0 + fury_stacks * 0.15
			fury_stacks = 0
	if primary:
		cd_primary = w.cooldown / effective_atk_speed()
	else:
		cd_secondary = w.cooldown * skill_cd_mult
	if w.has("damage"):
		attack_count += 1
		if blessing_level("thunder") > 0 and attack_count % 5 == 0:
			call_thunder()
	var origin := hit_center()
	var hits := 0
	if w.type == "arc" or w.type == "thrust":
		_melee_attack = true
		visual.face(aim_dir)
		# 第 2 帧在动作的 45% 处；最长前摇需短于 0.15 秒冲刺缓冲。
		visual.play_attack(clampf(w.cooldown / (effective_atk_speed() if primary else 1.0) * 0.9, 0.16, 0.32))
	match w.type:
		"arc":
			var rng: float = w.range * range_mult
			var half := deg_to_rad(w.arc) * 0.5
			for e in _enemies():
				var v: Vector2 = e.hit_center() - origin
				if v.length() < rng + e.radius and absf(angle_difference(aim_dir.angle(), v.angle())) < half + 0.15:
					deal_hit(e, _dmg(w), v.normalized() * w.knock, "", w.knock >= 300.0)
					hits += 1
			# 剑气弹反：挥砍范围内的敌方飞弹反弹回去
			for b in get_tree().get_nodes_in_group("enemy_bolts"):
				var bv: Vector2 = b.global_position - origin
				if bv.length() < rng + 14.0 and absf(angle_difference(aim_dir.angle(), bv.angle())) < half + 0.3:
					b.reflect(aim_dir, dmg_mult)
					Sfx.play("reflect", 0.05)
					Fx.feedback("medium", get_parent(), b.global_position, Color.WHITE)
					game.hud.flash_message("弹反！")
			Sfx.play("swing", 0.12)
			_fx.append({"type": "arc", "dir": aim_dir, "range": rng, "half": half, "t": 0.0, "dur": 0.16})
		"thrust":
			var rng2: float = w.range * range_mult * (1.35 if data.id == "percival" else 1.0)
			for e in _enemies():
				var v2: Vector2 = e.hit_center() - origin
				var along := v2.dot(aim_dir)
				var perp := absf(v2.cross(aim_dir))
				if along > -8.0 and along < rng2 + e.radius and perp < w.width * 0.5 + e.radius:
					deal_hit(e, _dmg(w), aim_dir * w.knock, "", w.knock >= 300.0)
					hits += 1
			Sfx.play("thrust", 0.1, 0.0, 0.85 if w.range > 150 else 1.0)
			_fx.append({"type": "thrust", "dir": aim_dir, "range": rng2, "width": w.width, "t": 0.0, "dur": 0.14})
			knock_vel += aim_dir * 140.0
		"bolt":
			_melee_attack = false
			# 连发保留上一轮施法的进度，避免聚气帧反复重播。
			if not visual.attacking():
				visual.face(aim_dir)
				visual.play_attack(clampf((cd_primary if primary else cd_secondary) * 0.9, 0.16, 0.3))
			var n: int = w.count + extra_bolts + blessing_level("sword")
			var spread := deg_to_rad(maxf(w.spread, 8.0 * (n - 1)))
			for i in n:
				var a := aim_dir.angle()
				if n > 1:
					a += -spread * 0.5 + spread * i / float(n - 1)
				game.spawn_bolt(origin + aim_dir * 18.0, Vector2.from_angle(a) * w.speed, _dmg(w), true,
					color.lightened(0.2), w["size"], w.pierce, w.homing)
			Fx.shake(0.06)
			Sfx.play("bolt", 0.1, 0.0, clampf(12.0 / float(w["size"]), 0.7, 1.4))
		"nova":
			_nova(origin, w.radius * range_mult, _dmg(w), w.knock)
			hits = -1
		"guard":
			Sfx.play("guard", 0.04)
			invuln = maxf(invuln, w.duration)
			guard_t = w.duration
			_nova(origin, w.radius, _dmg(w), w.knock)
			hits = -1
		"heal":
			Sfx.play("heal", 0.0)
			var amount := int(max_hp * w.amount)
			heal(amount)
			_fx.append({"type": "nova", "radius": 60.0, "t": 0.0, "dur": 0.4, "color": Color(0.4, 1.0, 0.7)})
	if w.type in ["arc", "thrust"]:
		for i in blessing_level("sword"):
			var dir := aim_dir.rotated((i - (blessing_level("sword") - 1) * 0.5) * 0.12)
			game.spawn_bolt(origin + dir * 18.0, dir * 520.0, _dmg(w), true, Color.CYAN, 7.0, 99 if blessing_level("parry") > 0 else 0, 0.0)
	_attack_mult = 1.0
	if hits > 0:
		Sfx.play("hit", 0.1, 0.0, 0.9 if primary else 0.75)
		Fx.shake(0.35)

func _nova(origin: Vector2, r: float, dmg: int, knock: float) -> void:
	var any := false
	for e in _enemies():
		var v: Vector2 = e.hit_center() - origin
		if v.length() < r + e.radius:
			deal_hit(e, dmg, v.normalized() * knock, "", knock >= 300.0)
			any = true
	for b in get_tree().get_nodes_in_group("enemy_bolts"):
		if b.global_position.distance_to(origin) < r:
			b.queue_free()
	_fx.append({"type": "nova", "radius": r, "t": 0.0, "dur": 0.3, "color": color})
	Sfx.play("nova", 0.05)
	Fx.shake(0.8 if any else 0.15)
	Fx.burst(get_parent(), origin, color, 28 if any else 4, 340.0)

func _enemies() -> Array:
	return get_tree().get_nodes_in_group("enemies").filter(func(e): return not e.dead)

func heal(amount: int) -> void:
	hp = mini(max_hp, hp + amount)
	Fx.damage_number(get_parent(), global_position, amount, Color(0.4, 1.0, 0.6))

func on_kill() -> void:
	kills += 1
	var amount := lifesteal + 3 * blessing_level("blood")
	if amount > 0:
		heal(amount)

func take_damage(amount: int, knock: Vector2, cause: String) -> void:
	if dead or invuln > 0.0:
		return
	if data.id == "servant" and still_t >= 0.8:
		amount = maxi(1, int(round(amount * 0.7)))
	if data.id == "minion":
		fury_stacks = mini(3, fury_stacks + 1)
	if data.id == "guinevere" and not rose_used and amount >= hp:
		amount = maxi(0, hp - 1)
		rose_used = true
		_fx.append({"type": "nova", "radius": 60.0, "t": 0.0, "dur": 0.5, "color": Color(1.0, 0.4, 0.7)})
	if amount > 0:
		game.floor_hurt = true
	hp -= amount
	Fx.vibrate(40, 0.7)
	invuln = 0.55
	knock_vel += knock * 0.8
	visual.hit_flash()
	visual.play_hurt()
	Sfx.play("hurt", 0.08)
	Fx.damage_number(get_parent(), global_position, amount, Color(1.0, 0.35, 0.35), true)
	Fx.shake(0.55)
	Fx.hit_stop(0.07)
	if hp <= 0:
		hp = 0
		dead = true
		Fx.vibrate(80)
		if visual.has_seq("die"):
			visual.modulate = Color.WHITE
			visual.play_death(0.45)
		else:
			visual.modulate = Color(1, 1, 1, 0.35)
		Fx.burst(get_parent(), global_position, color, 40, 360.0)
		died.emit(cause)

func _process(_dt: float) -> void:
	queue_redraw()

## 世界里的辅助标记只在有效战斗输入时显示，和实际瞄准目标共用引用。
func touch_feedback_target() -> Node2D:
	if not GameData.touch_mode or not game.hud.touch.active() or game.hud.touch.aim != Vector2.ZERO:
		return null
	var target: Node2D = lock_target if lock_on else touch_target
	return target if is_instance_valid(target) and not target.dead else null

func touch_aim_line() -> PackedVector2Array:
	var tc = game.hud.touch
	if not GameData.touch_mode or not tc.active() or tc.aim == Vector2.ZERO:
		return PackedVector2Array()
	var w: Dictionary = data.secondary if tc.aiming_skill else data.primary
	var reach: float = w.get("speed", 0.0) * 2.2 + 18.0 if w.type == "bolt" else w.get("range", w.get("radius", 80.0)) * range_mult
	if w.type == "thrust" and data.id == "percival":
		reach *= 1.35
	return PackedVector2Array([hit_center(), hit_center() + tc.aim * reach])

func _draw() -> void:
	if dead:
		return
	var o := Vector2(0, -22)
	var target := touch_feedback_target()
	if target:
		draw_arc(to_local(target.global_position), target.radius + 6.0, 0, TAU, 32, Color(0.4, 1.0, 0.9, 0.9), 2.5)
	var line := touch_aim_line()
	if not line.is_empty():
		draw_line(to_local(line[0]), to_local(line[1]), Color(0.5, 1.0, 1.0, 0.75), 2.5, true)
	# 光球与火焰用世界坐标转换，移动后轨迹仍留在地面。
	for flame in flames:
		draw_line(to_local(flame.from), to_local(flame.to), Color(1.0, 0.28, 0.05, flame.life / 1.5 * 0.5), 34.0)
	if blessing_level("orbit") > 0:
		for i in 2:
			var orb := o + Vector2.from_angle(orbit_angle + i * PI) * 58.0
			draw_circle(orb, 13.0, Color(0.3, 0.8, 1.0, 0.25))
			draw_circle(orb, 7.0, Color(0.7, 0.95, 1.0))
	# 瞄准指示
	var tip := o + aim_dir * 38.0
	var side := aim_dir.orthogonal() * 6.0
	draw_colored_polygon(PackedVector2Array([tip, tip - aim_dir * 10.0 + side, tip - aim_dir * 10.0 - side]), Color(color.r, color.g, color.b, 0.8))
	# 锁定准星
	if lock_on and is_instance_valid(lock_target):
		var p := to_local(lock_target.hit_center())
		var c := Color(1.0, 0.9, 0.3, 0.9)
		var r: float = lock_target.radius + 10.0
		draw_arc(p, r, 0, TAU, 32, c, 2.0)
		for k in 4:
			var d := Vector2.from_angle(k * PI / 2.0 + Time.get_ticks_msec() * 0.002)
			draw_line(p + d * (r - 4), p + d * (r + 8), c, 2.0)
	# 格挡护盾
	if guard_t > 0.0:
		draw_arc(o, 34.0, 0, TAU, 40, Color(color.r, color.g, color.b, 0.8), 3.0)
		draw_circle(o, 34.0, Color(color.r, color.g, color.b, 0.12))
	# 攻击残影
	for f in _fx:
		var k: float = 1.0 - f.t / f.dur
		match f.type:
			"arc":
				var pts := PackedVector2Array([o])
				var base: float = f.dir.angle()
				for i in 17:
					var a: float = base - f.half + f.half * 2.0 * i / 16.0
					pts.append(o + Vector2.from_angle(a) * f.range)
				draw_colored_polygon(pts, Color(color.r, color.g, color.b, 0.28 * k))
				draw_arc(o, f.range, base - f.half, base + f.half, 24, Color(1, 1, 1, 0.9 * k), 3.0)
			"thrust":
				var d: Vector2 = f.dir
				var w: float = f.width * 0.5 * k
				var n := d.orthogonal() * w
				draw_colored_polygon(PackedVector2Array([o + n, o + d * f.range, o - n]), Color(color.r, color.g, color.b, 0.5 * k))
				draw_line(o, o + d * f.range, Color(1, 1, 1, 0.9 * k), 2.0)
			"nova":
				var rr: float = f.radius * (1.0 - k * 0.6)
				var cc: Color = f.color
				draw_arc(o, rr, 0, TAU, 48, Color(cc.r, cc.g, cc.b, k), 4.0)
				draw_circle(o, rr, Color(cc.r, cc.g, cc.b, 0.12 * k))

## 赐福等级与联动使用同一判定，卡片可以预览新获得的组合。
func blessing_level(id: String) -> int:
	return int(blessings.get(id, 0))

func synergies(extra := "") -> Array[String]:
	var out: Array[String] = []
	if (blessing_level("fire") > 0 or extra == "fire") and (blessing_level("swift") > 0 or extra == "swift"):
		out.append("烈焰疾行")
	if (blessing_level("thunder") > 0 or extra == "thunder") and (blessing_level("frost") > 0 or extra == "frost"):
		out.append("极寒雷霆")
	if (blessing_level("sword") > 0 or extra == "sword") and (blessing_level("parry") > 0 or extra == "parry"):
		out.append("贯穿剑气")
	return out

func flame_damage() -> int:
	return int(round(4 * blessing_level("fire") * dmg_mult * (2.0 if blessing_level("swift") > 0 else 1.0)))

func blessing_tick(dt: float) -> void:
	swift_t = maxf(0.0, swift_t - dt)
	orbit_angle += dt * 3.0
	for flame in flames:
		flame.life -= dt
	flames = flames.filter(func(f): return f.life > 0.0)
	_zone_tick -= dt
	if _zone_tick > 0.0:
		return
	_zone_tick = 0.25
	for enemy in _enemies():
		# 同一敌人站在重叠火焰里每次只受一次伤害。
		for flame in flames:
			if enemy.position.distance_to(Geometry2D.get_closest_point_to_segment(enemy.position, flame.from, flame.to)) < 22.0 + enemy.radius and game.line_of_sight(enemy.position, flame.to):
				deal_hit(enemy, flame_damage(), Vector2.ZERO, "")
				break
		if blessing_level("orbit") > 0:
			for i in 2:
				var orb := hit_center() + Vector2.from_angle(orbit_angle + i * PI) * 58.0
				if orb.distance_to(enemy.hit_center()) < 12.0 + enemy.radius and game.line_of_sight(hit_center(), enemy.hit_center()):
					deal_hit(enemy, int(round(8 * blessing_level("orbit") * dmg_mult)), Vector2.ZERO, "")
					break

func call_thunder() -> void:
	var target := _find_target()
	if target == null:
		return
	var pos: Vector2 = target.hit_center()
	for enemy in _enemies():
		if enemy.hit_center().distance_to(pos) < 85.0 and game.line_of_sight(pos, enemy.hit_center()):
			if blessing_level("frost") > 0:
				enemy.apply_frost(2.0 * blessing_level("frost"), true)
			deal_hit(enemy, int(round(30 * blessing_level("thunder") * dmg_mult)), Vector2.ZERO, "雷霆", true)
	var bolt := Line2D.new()
	bolt.points = PackedVector2Array([pos + Vector2(0, -180), pos + Vector2(-18, -90), pos + Vector2(16, -95), pos])
	bolt.width = 5.0
	bolt.default_color = Color(0.6, 0.9, 1.0)
	get_parent().add_child(bolt)
	var tween := bolt.create_tween()
	tween.tween_property(bolt, "modulate:a", 0.0, 0.3)
	tween.tween_callback(bolt.queue_free)
