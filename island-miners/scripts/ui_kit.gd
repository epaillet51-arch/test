class_name UIKit
## Shared look for the start screen, HUD and dialogs.

const PANEL := Color(0.04, 0.13, 0.2, 0.78)
const ACCENT := Color("ffc23a")
const TEXT := Color("f4f8fa")
const MUTED := Color("b3c7d1")


static func box(color: Color, radius := 14, margin := 14) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(margin)
	return s


static func theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 24
	t.set_color("font_color", "Label", TEXT)
	t.set_stylebox("panel", "PanelContainer", box(PANEL))
	style_button_type(t, "Button", Color("1f6f94"), TEXT)
	t.set_stylebox("normal", "LineEdit", box(Color(0.02, 0.08, 0.13, 0.9)))
	t.set_stylebox("focus", "LineEdit", box(Color(0.1, 0.35, 0.47, 0.6)))
	return t


static func style_button_type(t: Theme, type: String, color: Color, text: Color) -> void:
	t.set_stylebox("normal", type, box(color))
	t.set_stylebox("hover", type, box(color.lightened(0.08)))
	t.set_stylebox("pressed", type, box(color.darkened(0.2)))
	t.set_stylebox("hover_pressed", type, box(color.darkened(0.2)))
	t.set_stylebox("disabled", type, box(Color(0.12, 0.2, 0.26, 0.8)))
	t.set_stylebox("focus", type, StyleBoxEmpty.new())
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		t.set_color(c, type, text)


static func label(text: String, size := 24, color := TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


## Runs the action when the button is pressed, with a click sound.
static func on_press(b: BaseButton, action: Callable) -> void:
	b.pressed.connect(func() -> void:
		Sound.play(&"click", -8.0)
		action.call())


static func button(text: String, width := 220.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(width, 76)
	return b


static func text_field(text: String, hint: String, max_length: int) -> LineEdit:
	var e := LineEdit.new()
	e.text = text
	e.placeholder_text = hint
	e.max_length = max_length
	e.custom_minimum_size = Vector2(280, 64)
	return e


## A row of numbers of which one is chosen. The action gets that number.
static func number_row(from: int, to: int, selected: int, action: Callable) -> HBoxContainer:
	var texts: Array[String] = []
	for i in range(from, to + 1):
		texts.append(str(i))
	return option_row(texts, selected - from, func(i: int) -> void: action.call(from + i), 84.0, 32)


## A row of buttons of which one is chosen. The action gets its index.
static func option_row(texts: Array[String], selected: int, action: Callable, width := 130.0, font_size := 24) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	var group := ButtonGroup.new()
	for i in texts.size():
		var b := Button.new()
		b.text = texts[i]
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = i == selected
		b.custom_minimum_size = Vector2(width, 76)
		b.add_theme_font_size_override("font_size", font_size)
		b.add_theme_stylebox_override("pressed", box(ACCENT))
		b.add_theme_stylebox_override("hover_pressed", box(ACCENT))
		b.add_theme_color_override("font_pressed_color", Color("1b2a33"))
		b.add_theme_color_override("font_hover_pressed_color", Color("1b2a33"))
		on_press(b, action.bind(i))
		row.add_child(b)
	return row


## Full-screen page with one centred panel. Returns the column to fill.
static func page(layer: CanvasLayer) -> VBoxContainer:
	var root := MarginContainer.new()
	root.theme = theme()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(root)
	apply_safe_area(root)
	var center := CenterContainer.new()
	root.add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", box(PANEL, 24, 28))
	center.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	panel.add_child(col)
	return col


static func centered(parent: Control, text: String, size := 24, color := TEXT) -> Label:
	var l := label(text, size, color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	parent.add_child(l)
	return l


static func sound_button() -> Button:
	var b := button("Sound on" if Settings.sound_on else "Sound off")
	b.pressed.connect(func() -> void:
		Settings.set_sound(not Settings.sound_on)
		b.text = "Sound on" if Settings.sound_on else "Sound off"
		Sound.play(&"click", -8.0))
	return b


static func primary_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(300, 84)
	b.add_theme_font_size_override("font_size", 30)
	b.add_theme_stylebox_override("normal", box(ACCENT))
	b.add_theme_stylebox_override("hover", box(ACCENT.lightened(0.15)))
	b.add_theme_stylebox_override("pressed", box(ACCENT.darkened(0.15)))
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(c, Color("1b2a33"))
	return b


## Margins that keep the interface clear of notches and rounded corners.
static func apply_safe_area(m: MarginContainer, base := 16) -> void:
	var win := Vector2(DisplayServer.window_get_size())
	var view := m.get_viewport().get_visible_rect().size
	var safe := Rect2(Vector2.ZERO, win)
	if OS.has_feature("mobile"):
		safe = Rect2(DisplayServer.get_display_safe_area()).intersection(Rect2(Vector2.ZERO, win))
	if win.x <= 0.0 or win.y <= 0.0 or not safe.has_area():
		safe = Rect2(Vector2.ZERO, win)
	var k := view / win if win.x > 0.0 and win.y > 0.0 else Vector2.ONE
	m.add_theme_constant_override("margin_left", base + int(safe.position.x * k.x))
	m.add_theme_constant_override("margin_top", base + int(safe.position.y * k.y))
	m.add_theme_constant_override("margin_right", base + int((win.x - safe.end.x) * k.x))
	m.add_theme_constant_override("margin_bottom", base + int((win.y - safe.end.y) * k.y))
