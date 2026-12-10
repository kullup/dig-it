extends CanvasLayer

const CONFIG_PATH := "user://settings.cfg"
const BACKDROP_SHADER := preload("res://pause_backdrop.gdshader")
const MENU_PADDING := 56
const WHITE := Color.WHITE
const TRACK := Color(1.0, 1.0, 1.0, 0.28)

var _defaults: Dictionary
var _config := ConfigFile.new()
var _sliders: Dictionary
var _vignette_toggle: CheckButton
var _resume: Button
var _layout: Control

@onready var _camera = $"../Camera"
@onready var _vignette: CanvasLayer = $"../Vignette"
@onready var _base_sensitivity: float = _camera.mouse_sensitivity


func _ready() -> void:
	_defaults = {
		"dof": 25.0,
		"sensitivity": 100.0,
		"render_scale": float(get_viewport().scaling_3d_scale) * 100.0,
		"vignette": _vignette.visible,
	}
	_build_menu()
	if _config.load(CONFIG_PATH) != OK:
		_config.clear()
	for key in _sliders:
		var value: Variant = _config.get_value("settings", key, _defaults[key])
		if (value is float or value is int) and is_finite(float(value)):
			_sliders[key].value = value
	var vignette: Variant = _config.get_value("settings", "vignette", _defaults["vignette"])
	_vignette_toggle.button_pressed = vignette if vignette is bool else _defaults["vignette"]
	_vignette.visible = _vignette_toggle.button_pressed
	hide()


func _input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel") and not event.is_echo():
		get_viewport().set_input_as_handled()
		if visible:
			_close()
		else:
			get_tree().paused = true
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			show()
			_resume.grab_focus()


func _close() -> void:
	for key in _sliders:
		_config.set_value("settings", key, _sliders[key].value)
	_config.set_value("settings", "vignette", _vignette_toggle.button_pressed)
	var error := _config.save(CONFIG_PATH)
	if error != OK:
		push_warning("Could not save settings: %s" % error_string(error))
	hide()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	get_tree().paused = false


func _reset() -> void:
	for key in _sliders:
		_sliders[key].value = _defaults[key]
	_vignette_toggle.button_pressed = _defaults["vignette"]


func _build_menu() -> void:
	var backdrop := ColorRect.new()
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var material := ShaderMaterial.new()
	material.shader = BACKDROP_SHADER
	backdrop.material = material

	_layout = Control.new()
	backdrop.add_child(_layout)
	get_viewport().size_changed.connect(_resize_layout)
	_resize_layout()

	var margin := MarginContainer.new()
	_layout.add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["top", "bottom", "left", "right"]:
		margin.add_theme_constant_override("margin_" + side, MENU_PADDING)
	margin.add_theme_constant_override("margin_left", 2 * MENU_PADDING)

	var menu := VBoxContainer.new()
	menu.add_theme_constant_override("separation", 20)
	margin.add_child(menu)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.follow_focus = true
	menu.add_child(scroll)

	var tabs := TabContainer.new()
	tabs.custom_minimum_size.x = 448
	tabs.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	tabs.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	tabs.add_theme_constant_override("side_margin", 0)
	var tab_body := StyleBoxEmpty.new()
	tab_body.content_margin_top = 22
	tabs.add_theme_stylebox_override("panel", tab_body)
	tabs.add_theme_stylebox_override("tabbar_background", StyleBoxEmpty.new())
	tabs.add_theme_font_size_override("font_size", 28)
	for state in ["font_selected_color", "font_hovered_color", "font_unselected_color"]:
		tabs.add_theme_color_override(state, WHITE)
	for state in ["tab_selected", "tab_hovered", "tab_unselected"]:
		var tab_style := StyleBoxFlat.new()
		tab_style.draw_center = false
		tab_style.border_width_bottom = 2 if state == "tab_selected" else 0
		tab_style.border_color = WHITE
		tab_style.content_margin_left = 0
		tab_style.content_margin_bottom = 8
		tab_style.content_margin_right = 14
		tabs.add_theme_stylebox_override(state, tab_style)
	scroll.add_child(tabs)

	var content := VBoxContainer.new()
	content.name = "Settings"
	content.add_theme_constant_override("separation", 14)
	tabs.add_child(content)
	_add_slider(content, "dof", "Depth of field", 0, 200, 5,
		func(value: float) -> void: _camera.set_depth_of_field(value / 100.0))
	_add_slider(content, "sensitivity", "Mouse sensitivity", 25, 200, 5,
		func(value: float) -> void: _camera.mouse_sensitivity = _base_sensitivity * value / 100.0)
	_add_slider(content, "render_scale", "3D render scale", 25, 100, 5,
		func(value: float) -> void: get_viewport().scaling_3d_scale = value / 100.0)

	_vignette_toggle = CheckButton.new()
	_vignette_toggle.accessibility_name = "Vignette"
	_vignette_toggle.custom_minimum_size.y = 36
	_vignette_toggle.toggled.connect(func(enabled: bool) -> void: _vignette.visible = enabled)
	content.add_child(_vignette_toggle)
	var vignette_label := _label(_vignette_toggle.accessibility_name, 16)
	vignette_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	vignette_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette_toggle.add_child(vignette_label)
	vignette_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 10)
	footer.add_child(_button("Reset defaults", TRACK, _reset))
	_resume = _button("Resume  ·  Esc", WHITE, _close)
	footer.add_child(_resume)
	menu.add_child(footer)


func _resize_layout() -> void:
	var viewport_size := get_viewport().get_visible_rect().size
	var ui_scale := maxf(1.0, minf(viewport_size.x / 1100.0, viewport_size.y / 720.0))
	_layout.scale = Vector2.ONE * ui_scale
	_layout.size = viewport_size / ui_scale


func _add_slider(parent: VBoxContainer, key: String, title: String, minimum: float,
		maximum: float, increment: float, apply: Callable) -> void:
	var group := VBoxContainer.new()
	group.add_theme_constant_override("separation", 3)
	parent.add_child(group)

	var row := HBoxContainer.new()
	row.add_child(_label(title, 16))
	var readout := _label("", 14)
	readout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(readout)
	group.add_child(row)

	var slider := HSlider.new()
	slider.accessibility_name = title
	slider.min_value = minimum
	slider.max_value = maximum
	slider.step = increment
	slider.custom_minimum_size.y = 24
	slider.add_theme_stylebox_override("slider", _track_style(TRACK))
	slider.add_theme_stylebox_override("grabber_area", _track_style(WHITE))
	slider.add_theme_stylebox_override("grabber_area_highlight", _track_style(WHITE))
	group.add_child(slider)
	_sliders[key] = slider
	var update := func(value: float) -> void:
		readout.text = "Off" if value == 0.0 else "%d%%" % roundi(value)
		apply.call(value)
	slider.value_changed.connect(update)
	slider.set_value_no_signal(_defaults[key])
	update.call(slider.value)


func _button(title: String, outline: Color, action: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.custom_minimum_size = Vector2(142, 43)
	button.add_theme_stylebox_override("normal", _button_style(Color.TRANSPARENT, outline))
	button.add_theme_stylebox_override("hover", _button_style(Color(1.0, 1.0, 1.0, 0.12), outline))
	button.add_theme_stylebox_override("pressed", _button_style(TRACK, outline))
	var focus := _button_style(Color.TRANSPARENT, WHITE)
	focus.set_expand_margin_all(3)
	button.add_theme_stylebox_override("focus", focus)
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(state, WHITE)
	button.pressed.connect(action)
	return button


func _label(title: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = title
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", WHITE)
	return label


func _track_style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(2)
	style.content_margin_top = 2
	style.content_margin_bottom = 2
	return style


func _button_style(fill: Color, outline: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = outline
	style.set_border_width_all(1)
	style.set_corner_radius_all(7)
	return style
