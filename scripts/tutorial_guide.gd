class_name TutorialGuide
extends VBoxContainer
## 首局按实际行动推进；测试默认跳过，可显式开启隔离检查。

var game: Node
var step := 0
var _origin := Vector2.ZERO
var _attacks := 0
var _double_dashes := 0
var _auto := false
var _label: Label

func setup(g: Node, testing := false) -> void:
	game = g
	visible = false
	if Progress.tutorial_done:
		return
	if not testing:
		for arg in OS.get_cmdline_user_args():
			if arg.ends_with("test"):
				return
	position = Vector2(340, 230)
	custom_minimum_size = Vector2(600, 0)
	_label = Label.new()
	_label.add_theme_color_override("font_color", GameData.GOOD)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 6)
	_label.add_theme_font_size_override("font_size", 24)
	add_child(_label)
	var skip := Button.new()
	skip.text = "跳过引导"
	skip.pressed.connect(finish)
	add_child(skip)
	_origin = game.player.global_position
	_attacks = game.player.attack_count
	_double_dashes = game.hud.touch.double_dashes
	_auto = Settings.auto_attack
	visible = true
	_update_text()

func _process(_dt: float) -> void:
	if not visible or not is_instance_valid(game) or get_tree().paused:
		return
	if Progress.tutorial_done:
		visible = false
		return
	if game.over or game.floor_n != 1:
		visible = false
		return
	_update_text()
	var p = game.player
	match step:
		0:
			if p.global_position.distance_to(_origin) > 36:
				advance()
		1:
			if p.attack_count > _attacks:
				advance()
		2:
			if p._dash_t > 0:
				advance()
		3:
			if not GameData.touch_mode or (game.hud.touch.double_dashes > _double_dashes and p._dash_t > 0):
				advance()
		4:
			if not GameData.touch_mode or Settings.auto_attack != _auto:
				advance()

func _update_text() -> void:
	var hints := ["按 WASD 移动", "按鼠标左键攻击", "按空格冲刺"]
	if GameData.touch_mode:
		hints = ["拖动左半屏摇杆移动", "按右下攻击键攻击", "按冲刺键冲刺", "在摇杆区域双击冲刺", "点右上「自动」切换自动攻击"]
	_label.text = "新手引导 %d/%d\n%s" % [step + 1, hints.size(), hints[mini(step, hints.size() - 1)]]

func advance() -> void:
	step += 1
	_attacks = game.player.attack_count
	if step == 3:
		_double_dashes = game.hud.touch.double_dashes
	if step == 4:
		_auto = Settings.auto_attack
	if step >= (5 if GameData.touch_mode else 3):
		finish()
	else:
		_update_text()

func finish() -> void:
	visible = false
	Progress.tutorial_done = true
	Progress.save()
