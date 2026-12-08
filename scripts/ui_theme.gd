class_name UiTheme
extends RefCounted
## 全局赛博圆桌主题；纹理只在构建时生成一次，沿用已配置的中文字体。

const CYAN := Color("22e6ef")
const INK := Color(0.02, 0.04, 0.09, 0.96)
const TEXT := Color(0.85, 0.94, 1.0)
const MUTED := Color(0.48, 0.59, 0.69)

static func box(border: Color = CYAN, background: Color = INK, width := 1, glow := 4) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = background
	s.border_color = border
	s.set_border_width_all(width)
	s.set_corner_radius_all(6)
	s.shadow_color = Color(border, 0.18)
	s.shadow_size = glow
	s.content_margin_left = 12
	s.content_margin_right = 12
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	return s

## 抗锯齿圆形滑块与方框勾选图标，不依赖平台默认灰色素材。
static func _icon(kind: String, active := false, color: Color = CYAN) -> ImageTexture:
	var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	for y in 32:
		for x in 32:
			var p := Vector2(x + 0.5, y + 0.5)
			var a := 0.0
			if kind == "circle":
				var d := p.distance_to(Vector2(16, 16))
				a = clampf(11.0 - d, 0.0, 1.0) + clampf(1.0 - d / 16.0, 0.0, 1.0) * 0.2
			else:
				var d := maxf(absf(p.x - 16), absf(p.y - 16))
				a = clampf(12.0 - d, 0.0, 1.0) * clampf(d - 9.0, 0.0, 1.0)
				if active:
					var q := Geometry2D.get_closest_point_to_segment(p, Vector2(9, 16), Vector2(14, 21))
					var r := Geometry2D.get_closest_point_to_segment(p, Vector2(14, 21), Vector2(24, 10))
					a = maxf(a, clampf(2.2 - minf(p.distance_to(q), p.distance_to(r)), 0.0, 1.0))
			img.set_pixel(x, y, Color(color, minf(a, 1.0)))
	return ImageTexture.create_from_image(img)

static func build() -> Theme:
	var t := Theme.new()
	t.default_font = ThemeDB.fallback_font
	t.default_font_size = 18
	t.set_color("font_color", "Label", TEXT)
	for type in ["Button", "OptionButton"]:
		t.set_stylebox("normal", type, box(Color(CYAN, 0.65)))
		t.set_stylebox("hover", type, box(CYAN, Color(0.04, 0.10, 0.17, 0.98), 2, 8))
		var pressed := box(CYAN.lightened(0.3), Color(0.015, 0.04, 0.08), 2, 2)
		pressed.content_margin_top = 10
		pressed.content_margin_bottom = 6
		t.set_stylebox("pressed", type, pressed)
		t.set_stylebox("disabled", type, box(Color(0.2, 0.27, 0.32), Color(0.04, 0.05, 0.07, 0.85), 1, 0))
		t.set_stylebox("focus", type, box(Color(1.0, 0.78, 0.35, 0.8), Color.TRANSPARENT, 1, 3))
		t.set_color("font_color", type, TEXT)
		t.set_color("font_hover_color", type, Color.WHITE)
		t.set_color("font_pressed_color", type, CYAN.lightened(0.5))
		t.set_color("font_disabled_color", type, MUTED)
	for type in ["Panel", "PanelContainer", "PopupMenu", "TooltipPanel", "TabContainer"]:
		t.set_stylebox("panel", type, box(Color(CYAN, 0.45), INK, 1, 8))
	t.set_stylebox("hover", "PopupMenu", box(Color(CYAN, 0.3), Color(0.04, 0.15, 0.21), 1))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_color", "TooltipLabel", TEXT)
	for type in ["LineEdit", "TextEdit"]:
		t.set_stylebox("normal", type, box(Color(CYAN, 0.35), Color(0.01, 0.02, 0.05), 1, 0))
		t.set_stylebox("focus", type, box(CYAN, Color.TRANSPARENT, 1))
		t.set_stylebox("read_only", type, box(Color(CYAN, 0.2), INK, 1, 0))
		t.set_color("font_color", type, TEXT)
		t.set_color("caret_color", type, CYAN)
		t.set_color("selection_color", type, Color(CYAN, 0.25))
	var track := box(Color.TRANSPARENT, Color(0.06, 0.10, 0.16), 0, 0)
	track.set_content_margin_all(2)
	t.set_stylebox("slider", "HSlider", track)
	var fill := box(Color.TRANSPARENT, CYAN.darkened(0.3), 0, 0)
	fill.set_content_margin_all(2)
	t.set_stylebox("grabber_area", "HSlider", fill)
	var bright_fill := box(Color.TRANSPARENT, CYAN, 0, 3)
	bright_fill.set_content_margin_all(2)
	t.set_stylebox("grabber_area_highlight", "HSlider", bright_fill)
	t.set_icon("grabber", "HSlider", _icon("circle"))
	t.set_icon("grabber_highlight", "HSlider", _icon("circle", true, CYAN.lightened(0.4)))
	t.set_icon("grabber_disabled", "HSlider", _icon("circle", false, MUTED))
	for type in ["CheckBox", "CheckButton"]:
		for state in ["checked", "unchecked", "checked_disabled", "unchecked_disabled"]:
			t.set_icon(state, type, _icon("check", state.begins_with("checked"), MUTED if state.ends_with("disabled") else CYAN))
		# CheckButton 在部分方向布局下使用镜像图标。
		t.set_icon("checked_mirrored", type, _icon("check", true))
		t.set_icon("unchecked_mirrored", type, _icon("check"))
		t.set_color("font_color", type, TEXT)
		t.set_color("font_hover_color", type, Color.WHITE)
	for type in ["HScrollBar", "VScrollBar"]:
		t.set_stylebox("scroll", type, track)
		for state in ["grabber", "grabber_highlight", "grabber_pressed"]:
			var handle := box(Color.TRANSPARENT, Color(CYAN, 0.5 if state == "grabber" else 0.9), 0, 0)
			handle.set_content_margin_all(4)
			t.set_stylebox(state, type, handle)
		var empty := ImageTexture.create_from_image(Image.create(1, 1, false, Image.FORMAT_RGBA8))
		for name in ["increment", "decrement", "increment_highlight", "decrement_highlight", "increment_pressed", "decrement_pressed"]:
			t.set_icon(name, type, empty)
	for state in ["tab_selected", "tab_hovered", "tab_unselected", "tab_disabled"]:
		t.set_stylebox(state, "TabContainer", box(Color(CYAN, 0.7 if state == "tab_selected" else 0.2)))
	return t
