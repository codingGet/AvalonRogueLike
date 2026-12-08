extends Camera2D
## 俯视角镜头（camera-systems SKILL）：指数平滑跟随 + 死区 + 朝瞄准方向前瞻 + 关卡边界；
## 震屏（game-feel SKILL）只写 offset，叠加在平滑跟随之上，用真实时间衰减。

@export var follow_rate := 9.0
@export var deadzone := Vector2(26, 18)
@export var look_ahead := 70.0
@export var decay := 1.4
@export var max_offset := Vector2(14, 10)
@export var max_roll := 0.05

var target: Node2D = null
var aim := Vector2.ZERO
var trauma := 0.0
var _focus := Vector2.ZERO
var _lead := Vector2.ZERO
var _t := 0.0

func _ready() -> void:
	top_level = true
	ignore_rotation = false
	zoom = Vector2(1.25, 1.25)
	make_current()
	Fx.camera = self

func snap_to(p: Vector2) -> void:
	_focus = p
	_lead = Vector2.ZERO
	global_position = p
	reset_smoothing()

func set_bounds(r: Rect2) -> void:
	limit_left = int(r.position.x)
	limit_top = int(r.position.y)
	limit_right = int(r.end.x)
	limit_bottom = int(r.end.y)

func add_trauma(amount: float) -> void:
	trauma = clampf(trauma + amount, 0.0, 1.0)

func _process(dt: float) -> void:
	var real_dt := dt / maxf(Engine.time_scale, 0.0001)
	if is_instance_valid(target):
		var to := target.global_position - _focus
		_focus.x += maxf(absf(to.x) - deadzone.x, 0.0) * signf(to.x)
		_focus.y += maxf(absf(to.y) - deadzone.y, 0.0) * signf(to.y)
		var lead_goal := aim.limit_length(1.0) * look_ahead
		_lead = _lead.lerp(lead_goal, 1.0 - exp(-4.0 * real_dt))
		var goal := _focus + _lead
		global_position = global_position.lerp(goal, 1.0 - exp(-follow_rate * real_dt))
	# 震屏
	if trauma > 0.0:
		trauma = maxf(trauma - decay * real_dt, 0.0)
		var s := trauma * trauma
		_t += real_dt * 32.0
		offset = Vector2(max_offset.x * s * sin(_t * 1.7), max_offset.y * s * sin(_t * 2.3 + 1.0))
		rotation = max_roll * s * sin(_t * 1.1)
		if trauma == 0.0:
			offset = Vector2.ZERO
			rotation = 0.0
