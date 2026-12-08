class_name ActorVisual
extends Node2D
## 角色外观：优先使用 Codex 生成的俯视角精灵（assets/sprites/...png），
## 没有就退回“霓虹棋子”（圆形头像）。脚下画阴影和阵营色光圈。

var color := Color.WHITE
var height := 64.0
var mat: ShaderMaterial
var body: Sprite2D
var is_token := false
var _base_scale := Vector2.ONE
var _t := 0.0
var pulse := 0.0 : set = set_pulse
var idle_tex: Texture2D
var walk_frames: Array[Texture2D] = []   # Codex 画的 4 帧走路序列（*_walk_0..3.png）
var attack_frames: Array[Texture2D] = [] # Codex 画的 4 帧近战攻击（*_atk_0..3.png）：蓄力、挥出、送出、收招
var sequences := {}                       # 只加载完整四帧序列
var _seq_frames: Array[Texture2D] = []
var _dying := false
var _hurt_t := 0.0
var _atk_t := 0.0
var _atk_dur := 0.0
var _atk_hold := 0.0                      # 敌人蓄力：先停在第 0 帧这么久，再播挥出/送出/收招
var hover := false                        # 无人机这类没有腿的：上下浮动代替走路
var _move_speed := 0.0
var _anim_t := 0.0
var _body_y := 0.0

static var _sprite_shader: Shader = preload("res://shaders/sprite.gdshader")
static var _token_shader: Shader = preload("res://shaders/token.gdshader")

func setup(sprite_path: String, portrait_id: String, c: Color, h: float) -> void:
	color = c
	height = h
	body = Sprite2D.new()
	# 256px 精灵缩到约 60px 显示：用 mipmap 采样，否则缩小时出现闪烁噪点
	body.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	mat = ShaderMaterial.new()
	var tex: Texture2D = null
	if sprite_path != "" and ResourceLoader.exists(sprite_path):
		tex = load(sprite_path)
	if tex:
		mat.shader = _sprite_shader
		mat.set_shader_parameter("outline_color", c)
		body.texture = tex
		var s := h / float(tex.get_height())
		_base_scale = Vector2(s, s)
		body.offset = Vector2(0, -tex.get_height() * 0.5)   # 脚底对齐节点原点
		body.position = Vector2(0, 6)
		idle_tex = tex
		for seq_name in ["walk", "atk", "die", "charge", "ring", "rage"]:
			sequences[seq_name] = _load_frames(sprite_path, seq_name)
		walk_frames = sequences.walk
		attack_frames = sequences.atk
	else:
		is_token = true
		mat.shader = _token_shader
		mat.set_shader_parameter("ring_color", c)
		tex = GameData.portrait(portrait_id)
		body.texture = tex
		var s2 := h * 0.8 / float(tex.get_width())
		_base_scale = Vector2(s2, s2)
		body.position = Vector2(0, -h * 0.25)
	body.material = mat
	body.scale = _base_scale
	_body_y = body.position.y
	add_child(body)
	refresh_glow()
	Settings.quality_changed.connect(refresh_glow)

## 缺任何一帧就不启用该序列。
func _load_frames(sprite_path: String, seq_name: String) -> Array[Texture2D]:
	var frames: Array[Texture2D] = []
	for i in 4:
		var fp := sprite_path.replace(".png", "_%s_%d.png" % [seq_name, i])
		if not ResourceLoader.exists(fp):
			frames.clear()
			return frames
		frames.append(load(fp))
	return frames

func has_seq(seq_name: String) -> bool:
	return sequences.has(seq_name) and sequences[seq_name].size() == 4

func refresh_glow() -> void:
	if mat:
		body.material = null if Settings.quality == 2 else mat
		mat.set_shader_parameter("glow", 1.0 if GameData.toggles.shader else 0.0)

func set_pulse(v: float) -> void:
	pulse = v
	if mat:
		mat.set_shader_parameter("pulse", v)

func face(dir: Vector2) -> void:
	if not is_token and absf(dir.x) > 0.15:
		body.flip_h = dir.x < 0.0

## 每帧由角色传入当前速度；走路帧播放速度随移速变化，停下回到站立图
func set_motion(v: Vector2) -> void:
	_move_speed = v.length()

func _animate(dt: float) -> void:
	if body == null:
		return
	var moving := _move_speed > 25.0
	if moving:
		_anim_t += dt * clampf(_move_speed / 180.0, 0.6, 1.8)
	else:
		_anim_t = 0.0
	if _dying:
		_atk_t += dt
		_set_tex(_seq_frames[mini(int(_atk_t / _atk_dur * 4.0), 3)])
		body.position.y = _body_y
		return
	if attacking():
		_atk_t += dt
		# 蓄力帧短、挥出和送出帧占大头，最后收招
		var f := 0
		if _atk_hold > 0.0:
			var k2 := (_atk_t - _atk_hold) / _atk_dur
			f = 0 if k2 < 0.0 else (1 if k2 < 0.35 else (2 if k2 < 0.75 else 3))
		else:
			var k := _atk_t / _atk_dur
			f = 0 if k < 0.18 else (1 if k < 0.45 else (2 if k < 0.78 else 3))
		_set_tex(_seq_frames[f])
		body.position.y = _body_y - (4.0 if hover else 0.0)
	elif _hurt_t > 0.0:
		_hurt_t = maxf(0.0, _hurt_t - dt)
		_set_tex(sequences.die[0] if _hurt_t > 0.0 else idle_tex)
		body.position.y = _body_y
	elif not walk_frames.is_empty():
		_set_tex(walk_frames[int(_anim_t * 9.0) % 4] if moving else idle_tex)
		body.position.y = _body_y
	elif not attack_frames.is_empty():
		_set_tex(idle_tex)
	elif hover:
		body.position.y = _body_y - 4.0 + sin(_t * 4.0) * 3.0
	else:
		# 没有走路帧的：用轻微上下颠动表示在走
		body.position.y = _body_y - (absf(sin(_anim_t * 9.0)) * 3.0 if moving else 0.0)

## 播放一次攻击动作（武器跟着挥动）；没有攻击帧的角色什么也不做。
## hold > 0 时先停在蓄力帧 hold 秒（敌人出招前摇，给玩家看清楚该闪了），再用 dur 秒播完其余三帧
func play_attack(dur: float, hold := 0.0) -> void:
	play_seq("atk", dur, hold)

## 通用出招序列：先停在第 0 帧 hold 秒，再用 dur 秒播完其余三帧。
func play_seq(seq_name: String, dur: float, hold := 0.0) -> void:
	if _dying or not has_seq(seq_name):
		return
	_seq_frames = sequences[seq_name]
	_atk_dur = maxf(dur, 0.001)
	_atk_hold = hold
	_atk_t = 0.0
	_hurt_t = 0.0
	_set_tex(_seq_frames[0])

## 受击不打断攻击或特殊招式，保留出招节奏和玩家闪避提示。
func play_hurt() -> void:
	if _dying or attacking() or not has_seq("die"):
		return
	_hurt_t = 0.12
	_set_tex(sequences.die[0])

## 死亡覆盖所有动作，最后停在躺地帧，由角色决定何时淡出。
func play_death(dur: float) -> void:
	if not has_seq("die"):
		return
	_seq_frames = sequences.die
	_atk_t = 0.0
	_atk_dur = maxf(dur, 0.001)
	_atk_hold = 0.0
	_hurt_t = 0.0
	_dying = true
	_set_tex(_seq_frames[0])

func attacking() -> bool:
	return not _dying and _atk_dur > 0.0 and _atk_t < _atk_hold + _atk_dur

## 玩家攻击的第 2、3 帧（从 0 计数）允许冲刺取消。
func can_cancel_attack() -> bool:
	return attacking() and _atk_hold == 0.0 and _atk_t / _atk_dur >= 0.45

func cancel_attack() -> void:
	if _dying:
		return
	_atk_dur = 0.0
	_atk_hold = 0.0
	_hurt_t = 0.0
	_set_tex(idle_tex)
	body.position.y = _body_y

func _set_tex(t: Texture2D) -> void:
	if body.texture != t:
		body.texture = t
		body.offset = Vector2(0, -t.get_height() * 0.5)   # 攻击帧画布更大：始终让画布底边对齐脚底

func hit_flash() -> void:
	Fx.flash(mat)
	Fx.pop(body, _base_scale)

func _process(dt: float) -> void:
	_t += dt
	_animate(dt)
	queue_redraw()

func _draw() -> void:
	var r := height * 0.32
	draw_set_transform(Vector2(0, 4), 0.0, Vector2(1.0, 0.45))
	draw_circle(Vector2.ZERO, r, Color(0, 0, 0, 0.45))
	if GameData.toggles.shader:
		var c := color
		c.a = 0.35 + 0.25 * sin(_t * 3.0) + pulse * 0.4
		draw_arc(Vector2.ZERO, r * 1.05, 0, TAU, 40, c, 2.5 + pulse * 2.0)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
