class_name TouchUi
extends RefCounted
## 触屏共用布局：安全区从窗口像素换算到拉伸后的画布坐标。

static var safe_override := Rect2()   # 测试模拟设备的安全区

static func safe_rect(viewport: Viewport) -> Rect2:
	var full := viewport.get_visible_rect()
	if safe_override.has_area():
		return safe_override.intersection(full)
	if not GameData.touch_mode:
		return full
	if OS.has_feature("web"):
		var values = JavaScriptBridge.eval("JSON.stringify(window.avalonSafeArea ? window.avalonSafeArea() : [0,0,0,0])")
		var insets = JSON.parse_string(str(values))
		if insets is Array and insets.size() == 4:
			var pixels := Vector2(DisplayServer.window_get_size())
			var scale := full.size / pixels.max(Vector2.ONE)
			return Rect2(Vector2(insets[0], insets[1]) * scale, full.size - Vector2(insets[0] + insets[2], insets[1] + insets[3]) * scale)
	if DisplayServer.get_name() == "headless" or not DisplayServer.is_touchscreen_available():
		return full
	var safe := Rect2(DisplayServer.get_display_safe_area())
	var window := Rect2(Vector2(DisplayServer.window_get_position()), Vector2(DisplayServer.window_get_size()))
	var clipped := safe.intersection(window)
	if not clipped.has_area():
		return full
	var inverse := viewport.get_screen_transform().affine_inverse()
	return Rect2(inverse * (clipped.position - window.position), clipped.size / viewport.get_screen_transform().get_scale()).intersection(full)

## 原生 ScrollContainer 处理触摸拖动；子控件允许事件向上传递。
static func prepare(root: Node) -> void:
	if root is BaseButton or root is Range or root is LineEdit:
		root.custom_minimum_size.y = maxf(root.custom_minimum_size.y, 48.0)
	if root is BaseButton:
		root.mouse_filter = Control.MOUSE_FILTER_PASS
	if root is ScrollContainer:
		root.scroll_deadzone = 12
	elif root is Label or root is TextureRect or root is RichTextLabel:
		root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in root.get_children():
		prepare(child)

static func font_scale(viewport: Viewport) -> float:
	return 1.15 if GameData.touch_mode and viewport.get_visible_rect().size.y <= 760.0 else 1.0
