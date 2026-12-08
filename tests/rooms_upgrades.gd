extends Node
## 房间事件、独立随机数、金币与改变玩法赐福的受控回归。

var game: Node
var p: Player
var failures: Array[String] = []
var checks := 0
var rng := RandomNumberGenerator.new()

func check(ok: bool, label: String) -> void:
	checks += 1
	print("  [%s] %s" % ["OK" if ok else "FAIL", label])
	if not ok:
		failures.append(label)

func upgrade(id: String) -> void:
	for u in game.UPGRADES:
		if u.id == id:
			game.grant_upgrade(u)
			return

func clear() -> void:
	for e in get_tree().get_nodes_in_group("enemies"):
		e.remove_from_group("enemies")
		e.queue_free()
	for b in get_tree().get_nodes_in_group("player_bolts"):
		b.remove_from_group("player_bolts")
		b.queue_free()
	for child in game.level.get_children():
		if child is RoomEvent and child.kind == "coin":
			child.free()
	game.enemies_alive = 0
	game.portal_open = false
	p.blessings.clear()
	p.flames.clear()
	p.swift_t = 0.0
	p._zone_tick = 0.0
	p.data = GameData.get_char("arthur")
	p.dmg_mult = 1.0
	p.crit_chance = 0.0
	p.lifesteal = 0
	p.hp = p.max_hp
	p._dash_t = 0.0
	p.attack_count = 0
	p.aim_dir = Vector2.RIGHT
	p.set_physics_process(false)

func spawn(offset := Vector2(40, 0)) -> Enemy:
	var e: Enemy = game._spawn("grunt", p.position + offset, 1, rng)
	e.set_physics_process(false)
	e.max_hp = 1000
	e.hp = 1000
	return e

func event(kind: String, seed_value := 1) -> RoomEvent:
	var e := RoomEvent.new()
	e.game = game
	e.kind = kind
	e.position = p.position
	e.rng.seed = seed_value
	game.level.add_child(e)
	return e

func _ready() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	game = get_tree().current_scene
	game.hud.auto_pause = false
	game.hud.resume()
	game.set_physics_process(false)
	p = game.player
	GameData.toggles.feel = false
	rng.seed = 123
	clear()
	check(Progress.path == "user://progress_test.cfg", "测试存档隔离")
	check_event_art()
	check(InputMap.action_get_events("interact")[0].physical_keycode == KEY_E, "交互动作绑定 E")
	for floor_id in range(1, 4):
		var a := DungeonGen.new()
		var b := DungeonGen.new()
		a.generate(GameData.sub_seed(floor_id, 1), floor_id)
		b.generate(GameData.sub_seed(floor_id, 1), floor_id)
		check(a.events == b.events and a.grid_hash() == b.grid_hash(), "第 %d 层同种子事件和地图一致" % floor_id)
		check(a.events.size() >= 2 and a.events.size() <= 3, "每层二至三个事件")
		var seen := {}
		for info in a.events:
			check(not seen.has(info.room) and info.room != a.start_room and info.room != a.exit_room and a.cell(info.cell) == DungeonGen.FLOOR, "事件房间独立且位置可达")
			seen[info.room] = true
		var old_hash := a.grid_hash()
		a._mark_events(999, floor_id)
		check(old_hash == a.grid_hash(), "更换事件种子不修改地图")
	# 楼层重建前后，同一子种子生成的敌人属性和位置一致。
	game.start_floor(1)
	var before := snapshot()
	game.start_floor(1)
	check(snapshot() == before, "事件生成不推进刷怪随机数")
	await get_tree().process_frame
	clear()
	var spring := event("spring")
	p.hp = 10
	spring.interact()
	var healed := p.hp
	spring.interact()
	check(healed == mini(p.max_hp, 10 + int(round(p.max_hp * 0.4))) and p.hp == healed and spring.used, "圣杯泉恢复四成且仅一次")
	var altar := event("altar")
	p.hp = 75
	altar.interact()
	check(p.hp == 60 and p.blessings.size() == 1 and p.blessings.keys()[0] in ["sword", "fire", "blood", "thunder", "frost", "orbit", "parry", "swift"], "祭坛扣当前生命两成并授予新稀有赐福")
	altar.interact()
	check(p.hp == 60, "祭坛不可重复献祭")
	clear()
	# 搜索奖励子种子，覆盖宝箱概率的两个分支。
	var found_choice := false
	var found_plain := false
	for seed_value in range(1, 40):
		var chest := event("chest", seed_value)
		chest.interact()
		check(chest.used, "宝箱开启")
		var coins_before: int = game.coins
		for child in game.level.get_children():
			if child is RoomEvent and child.kind == "coin":
				child._physics_process(0.1)
		check(game.coins > coins_before, "宝箱金币自动拾取")
		if game.hud.choosing():
			found_choice = true
			check(get_tree().paused, "宝箱赐福暂停战斗")
			var floor_before: int = game.floor_n
			game.hud._choice.get_child(0).get_child(0).get_child(1).get_child(0).emit_signal("pressed")
			check(game.hud.choosing() and get_tree().paused and p.blessings.is_empty(), "宝箱三选一保护期内不误选")
			# 保护按真实时间计时，暂停战斗时也应到期。
			while Time.get_ticks_msec() - game.hud._choice_opened_ms < 350:
				await get_tree().process_frame
			game.hud._choice.get_child(0).get_child(0).get_child(1).get_child(0).emit_signal("pressed")
			check(game.floor_n == floor_before and not get_tree().paused and not p.blessings.is_empty(), "宝箱三选一可选且不会换层")
		else:
			found_plain = true
		chest.interact()
		check(not game.hud.choosing(), "宝箱不能重复获取")
		if found_choice and found_plain:
			break
	check(found_choice and found_plain, "宝箱覆盖三成赐福和普通奖励分支")
	clear()
	var shop := event("shop")
	game.coins = 0
	check(not shop.buy(1), "金币不足不扣款")
	game.coins = 100
	p.hp = 10
	shop.interact()
	check(game.hud.choosing() and get_tree().paused, "商店展示三个商品并暂停")
	game.hud._clear_choice()
	get_tree().paused = false
	check(shop.buy(0) and p.hp == 10 + int(round(p.max_hp * 0.4)), "商店回血")
	var money: int = game.coins
	check(not shop.buy(0) and game.coins == money, "已购买商品不可重复购买")
	check(shop.buy(1) and p.blessings.size() == 1 and game.floor_n == 1, "商店随机赐福不换层")
	var charges := p.dash_charges
	check(shop.buy(2) and p.dash_charges == charges + 1 and game.coins == 60, "商店充能和三件商品准确扣费")
	var cost := shop.price(1)
	game.floor_n = 2
	check(shop.price(1) > cost, "价格随层数上涨")
	game.floor_n = 1
	p.cd_dash = 0.5
	p._melee_attack = false
	p.request_dash(Vector2.RIGHT)
	check(p.dash_charges == charges and p._dash_t > 0.0, "备用充能在冷却中可冲刺")
	clear()
	var e := spawn()
	e.take_damage(99999, Vector2.ZERO, "")
	var coin: RoomEvent
	for child in game.level.get_children():
		if child is RoomEvent and child.kind == "coin":
			coin = child
	check(coin != null and coin.amount in [1, 2], "普通敌人掉一至二金币")
	coin.position = p.position + Vector2(80, 0)
	var start_money: int = game.coins
	coin._physics_process(0.1)
	check(coin.position.distance_to(p.position) < 80 and game.coins == start_money, "金币靠近后吸附")
	coin._physics_process(0.2)
	check(game.coins == start_money + coin.amount, "吸附拾取后增加局内金币")
	clear()
	e = spawn()
	e.apply_elite("狂暴")
	e.take_damage(99999, Vector2.ZERO, "")
	for child in game.level.get_children():
		if child is RoomEvent and child.kind == "coin":
			check(child.amount == 5, "精英掉五金币")
	clear()
	upgrade("sword")
	p._use(p.data.primary, true)
	check(get_tree().get_nodes_in_group("player_bolts").size() == 1, "剑气挥砍产生飞弹")
	upgrade("parry")
	p._use(p.data.primary, true)
	var bolts := get_tree().get_nodes_in_group("player_bolts")
	check(bolts[-1].pierce > 0 and "贯穿剑气" in p.synergies(), "剑气与弹反联动穿透")
	check(game.hud._msg.text.contains("贯穿剑气"), "获得联动显示提示")
	var reflected: Projectile = game.spawn_bolt(p.hit_center(), Vector2.RIGHT * 100, 10, false, Color.RED, 5, 0, 0)
	reflected.reflect(Vector2.LEFT, 1.0)
	check(reflected.damage == 40 and reflected.homing > 0 and reflected.from_player, "弹反强化额外双倍并追踪")
	clear()
	p.data = GameData.get_char("merlin")
	upgrade("sword")
	p._use(p.data.primary, true)
	check(get_tree().get_nodes_in_group("player_bolts").size() == p.data.primary.count + 1, "远程剑气增加一枚飞弹")
	clear()
	upgrade("blood")
	p.hp = 20
	p.on_kill()
	check(p.hp == 23, "嗜血击杀回复三生命")
	upgrade("blood")
	p.on_kill()
	check(p.hp == 29, "嗜血叠加每级增加三生命")
	clear()
	upgrade("fire")
	p._start_dash(Vector2.RIGHT)
	p.dash_passive(p.position, p.position + Vector2(60, 0))
	e = spawn()
	p.blessing_tick(0.25)
	check(e.hp < 1000 and p.flames.size() == 1, "冲刺留下火焰持续伤害")
	var damage := p.flame_damage()
	upgrade("swift")
	check(p.flame_damage() == damage * 2 and "烈焰疾行" in p.synergies(), "火焰疾行联动使火焰伤害翻倍")
	p.flames.clear()
	var old_hp := e.hp
	p.swift_t = 1
	p.deal_hit(e, 100, Vector2.ZERO, "")
	check(old_hp - e.hp == 146, "疾行冲刺窗口增加百分之三十伤害并叠加角色被动")
	p.blessing_tick(1.1)
	check(p.swift_t == 0, "疾行一秒后结束")
	p.dash_passive(p.position, p.position + Vector2(60, 0))
	p.blessing_tick(1.5)
	check(p.flames.is_empty(), "火焰一点五秒后消失")
	clear()
	upgrade("thunder")
	e = spawn(Vector2(150, 0))
	for i in 4:
		p._use(p.data.primary, true)
	check(e.hp == 1000, "雷霆前四次攻击不触发")
	p._use(p.data.primary, true)
	check(e.hp == 970, "雷霆第五次攻击造成落雷伤害")
	upgrade("frost")
	p.call_thunder()
	check(e.freeze_t == 2.0 and "极寒雷霆" in p.synergies(), "雷霆冰霜联动必定冻结")
	e.set_physics_process(false)
	e._physics_process(0.5)
	check(e.velocity == Vector2.ZERO and e.freeze_t > 0, "冻结停止敌人动作")
	e.freeze_t = 0
	e.slow_t = 0
	for i in 100:
		p.deal_hit(e, 0, Vector2.ZERO, "")
	check(e.slow_t == 2.0, "冰霜命中概率触发两秒减速")
	e.position = p.position + Vector2(160, 0)
	e._change("chase")
	e.knock_vel = Vector2.ZERO
	e._physics_process(0.0)
	check(e.velocity.length() <= e.speed * 0.6 + 0.01, "减速实际降低移动速度四成")
	e._physics_process(2.1)
	check(e.slow_t == 0, "冰霜状态到期恢复")
	clear()
	upgrade("orbit")
	e = spawn(Vector2(58, 0))
	p.blessing_tick(0)
	check(e.hp < 1000, "回旋光球接触造成伤害")
	var previous := p.orbit_angle
	p.blessing_tick(0.1)
	check(p.orbit_angle > previous, "光球随时间旋转")
	check(p.synergies("fire").is_empty(), "单项赐福不会错误触发联动")
	game.hud.show_choices([game.UPGRADES[7], game.UPGRADES[8], game.UPGRADES[9]], func(_u): pass)
	var card: Button = game.hud._choice.get_child(0).get_child(0).get_child(1).get_child(0)
	check(card.get_node("CardTitle").get_theme_font_size("font_size") > card.get_theme_font_size("font_size"), "赐福卡片标题大于正文且沿用阵营色")
	check(card.text.contains("等级 1") and card.text.contains("稀有") and card.text.contains("联动"), "卡片显示等级稀有度与联动")
	game.hud._clear_choice()
	# 触屏仅在接近事件时提供交互按钮，远处无命中区域。
	game.events.clear()
	var near := event("spring")
	game.events.append(near)
	GameData.set_touch_mode(true)
	var touch: TouchControls = game.hud.touch
	touch._layout()
	check(touch._buttons.has("interact"), "靠近事件出现触屏交互按钮")
	p.hp = 10
	touch._press_button(8, "interact", touch._buttons.interact.pos)
	check(near.used and p.hp > 10, "触屏交互执行事件")
	touch._layout()
	check(not touch._buttons.has("interact"), "使用后隐藏触屏交互按钮")
	print("ROOMSTEST checks=", checks, " failures=", failures)
	Sfx.quit_clean(0 if failures.is_empty() else 1)

func snapshot() -> Array:
	var out := []
	for e in get_tree().get_nodes_in_group("enemies"):
		if e.get_parent() == game.level:
			out.append([e.position, e.hp, e.elite, e.kind.name])
	return out

## 精灵替换不改变事件父节点和公开交互方法。
func check_event_art() -> void:
	for kind in RoomEvent.NAMES:
		var prop := event(kind)
		var height: float = prop.sprite.texture.get_height() * prop.sprite.scale.y
		check(prop.sprite is Sprite2D and prop.sprite.texture_filter == CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS, "%s 使用线性 mipmap 精灵" % kind)
		check(is_equal_approx(height, 22.0 if kind == "coin" else 70.0) and is_equal_approx(prop.sprite.offset.y + prop.sprite.texture.get_height() * 0.5, 0.0), "道具显示尺寸与底部对齐")
		check(prop.name_label.get_theme_font("font") == get_tree().root.theme.default_font and prop.name_label.get_theme_font_size("font_size") == 16, "事件标签使用中文 UI 字体与十六像素字号")
		check(is_zero_approx(prop.name_label.modulate.a), "远处标签默认透明")
		if kind != "coin":
			prop._process(0.25)
			check(prop.name_label.modulate.a > 0.0, "玩家靠近标签淡入")
			prop.position += Vector2(200, 0)
			prop._process(0.25)
			check(is_zero_approx(prop.name_label.modulate.a), "远离标签淡出")
		prop.used = true
		prop._refresh_visual()
		check(prop.sprite.modulate.r < 0.5, "已使用道具变暗")
		if kind == "chest":
			check(prop.sprite.texture == load("res://assets/props/chest_open.png"), "已用宝箱切换开盖精灵")
		prop.free()