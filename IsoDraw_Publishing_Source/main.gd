extends Control

const Board = preload("res://map_canvas.gd")
const SAVE_PATH: String = "user://tile_layout.json"
const EXPORT_ROOT: String = "user://exports"

var board
var status_label: Label
var map_label: Label
var coord_label: Label
var color_button: ColorPickerButton
var height_input: SpinBox
var width_input: SpinBox
var length_input: SpinBox
var body: BoxContainer
var panel: PanelContainer
var workspace: VBoxContainer
var panel_button: Button
var _layout_portrait: bool = false
var undo_button: Button
var redo_button: Button
var rotation_button: Button
var move_button: Button
var export_button: Button
var tool_buttons: Dictionary = {}
var _last_grid: Vector2i = Vector2i.ZERO
var _exporting: bool = false
var _icons: Dictionary = {}
var _pages: Dictionary = {}
var _tabs: Dictionary = {}
var _swatches: Dictionary = {}
var _brush_grid: GridContainer
var _edit_columns: BoxContainer
var _active_swatch: ColorRect
var _current_mode: Label
var _brush_summary: Label
var _color_summary: Label
var _zoom_label: Label
var _last_zoom_percent: int = -1
var _clear_dialog: ConfirmationDialog
var _export_menu: PopupMenu
var _load_menu: PopupMenu
var _import_dialog: FileDialog
var _export_dialog: FileDialog
var _web_import_callback: JavaScriptObject
var _pending_export_path: String = ""
var _active_tab: String = "edit"
var _selected_tool: String = "paint"

func _ready() -> void:
	board = Board.new()
	theme = _make_theme()
	var background: ColorRect = ColorRect.new()
	background.color = Color("101722")
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var root: MarginContainer = MarginContainer.new()
	for edge in ["left", "right", "top", "bottom"]:
		root.add_theme_constant_override("margin_" + edge, 8)
	add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var vertical: VBoxContainer = VBoxContainer.new()
	vertical.add_theme_constant_override("separation", 6)
	root.add_child(vertical)
	# Main toolbar: compact groups, recognizable icons, dedicated export action.
	var toolbar: PanelContainer = PanelContainer.new()
	toolbar.add_theme_stylebox_override("panel", _style(Color("1a2431"), Color("303d4d"), 10, 1, 5))
	vertical.add_child(toolbar)
	var bar: HFlowContainer = HFlowContainer.new()
	bar.add_theme_constant_override("h_separation", 4)
	bar.add_theme_constant_override("v_separation", 4)
	toolbar.add_child(bar)
	panel_button = _icon_button(bar, "panel", "Hide tools", _toggle_panel)
	undo_button = _icon_button(bar, "undo", "Undo (Ctrl+Z)", func(): board.undo())
	redo_button = _icon_button(bar, "redo", "Redo (Ctrl+Y)", func(): board.redo())
	_icon_button(bar, "save", "Save map (Ctrl+S)", _save_map)
	_icon_button(bar, "load", "Load or import map", _show_load_menu)
	export_button = _icon_button(bar, "export", "Export options", _show_export_menu)
	export_button.add_theme_stylebox_override("normal", _style(Color("28554e"), Color("538d7d"), 8, 1, 6))
	_icon_button(bar, "folder", "Files", _open_folder)
	move_button = _icon_button(bar, "hand", "Move camera (M): OFF", _toggle_move)
	move_button.toggle_mode = true
	_icon_button(bar, "trash", "Clear map", _request_clear)
	body = BoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 6)
	vertical.add_child(body)
	panel = PanelContainer.new()
	panel.custom_minimum_size.x = 258
	body.add_child(panel)
	var inspector: VBoxContainer = VBoxContainer.new()
	inspector.add_theme_constant_override("separation", 7)
	panel.add_child(inspector)
	var tabs: HBoxContainer = HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 4)
	inspector.add_child(tabs)
	for item in [["edit", "paint", "Edit"], ["colors", "color", "Color"], ["grid", "grid", "Grid"]]:
		var tab: Button = _icon_button(tabs, item[1], item[2] + " settings", _show_tab.bind(item[0]))
		tab.text = item[2]
		tab.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
		tab.add_theme_font_size_override("font_size", 12)
		tab.toggle_mode = true
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_tabs[item[0]] = tab
	# Each section gets its own scroll area; changing tabs never changes the active tool.
	var edit: VBoxContainer = _make_page(inspector, "edit")
	_edit_columns = BoxContainer.new()
	_edit_columns.vertical = true
	_edit_columns.add_theme_constant_override("separation", 8)
	edit.add_child(_edit_columns)
	var edit_tools: VBoxContainer = VBoxContainer.new()
	edit_tools.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit_tools.add_theme_constant_override("separation", 5)
	_edit_columns.add_child(edit_tools)
	var edit_values: VBoxContainer = VBoxContainer.new()
	edit_values.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit_values.add_theme_constant_override("separation", 5)
	_edit_columns.add_child(edit_values)
	edit_tools.add_child(_section("EDIT MODE"))
	var tools: GridContainer = GridContainer.new()
	tools.columns = 4
	tools.add_theme_constant_override("h_separation", 4)
	edit_tools.add_child(tools)
	var group: ButtonGroup = ButtonGroup.new()
	for entry in [["Paint tiles", "paint"], ["Recolor tiles", "color"], ["Change tile height", "height"], ["Erase tiles", "erase"]]:
		var tool_button: Button = _icon_button(tools, entry[1], entry[0], _select_tool.bind(entry[1]))
		tool_button.toggle_mode = true
		tool_button.button_group = group
		tool_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tool_buttons[entry[1]] = tool_button
	tool_buttons["paint"].set_pressed_no_signal(true)
	edit_tools.add_child(_section("BRUSH FOOTPRINT"))
	_brush_grid = GridContainer.new()
	_brush_grid.columns = 3
	_brush_grid.add_theme_constant_override("h_separation", 4)
	_brush_grid.add_theme_constant_override("v_separation", 4)
	edit_tools.add_child(_brush_grid)
	var brush_group: ButtonGroup = ButtonGroup.new()
	for n in [0, 1, 2, 3, 4]:
		var brush: Button = _icon_button(_brush_grid, "quarter" if n == 0 else "brush%d" % n, "Quarter tile" if n == 0 else "%d × %d tiles" % [n, n], _set_brush.bind(n))
		brush.text = "¼" if n == 0 else "%d×%d" % [n, n]
		brush.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
		brush.add_theme_font_size_override("font_size", 13)
		brush.toggle_mode = true
		brush.button_group = brush_group
		brush.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if n == 1:
			brush.set_pressed_no_signal(true)
	edit_values.add_child(_section("ELEVATION"))
	var heights: HBoxContainer = HBoxContainer.new()
	heights.add_theme_constant_override("separation", 4)
	edit_values.add_child(heights)
	_icon_button(heights, "minus", "Decrease height", func(): _set_height(board.brush_height - 1))
	height_input = _number_input(0, Board.MAX_HEIGHT, 1)
	height_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	height_input.value_changed.connect(_set_height)
	height_input.get_line_edit().text_changed.connect(_height_text_changed)
	heights.add_child(height_input)
	_icon_button(heights, "plus", "Increase height", func(): _set_height(board.brush_height + 1))
	edit_values.add_child(_section("BRUSH COLOR"))
	var quick_color: HBoxContainer = HBoxContainer.new()
	edit_values.add_child(quick_color)
	color_button = ColorPickerButton.new()
	color_button.color = board.brush_color
	color_button.edit_alpha = false
	color_button.tooltip_text = "Custom color picker"
	color_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	color_button.custom_minimum_size.y = 44
	color_button.color_changed.connect(_set_color)
	quick_color.add_child(color_button)
	_icon_button(quick_color, "color", "Open 36-color palette", _show_tab.bind("colors"))
	var colors: VBoxContainer = _make_page(inspector, "colors")
	colors.add_child(_section("PRESET PALETTE · 36 COLORS"))
	_color_summary = _label("#74B58A", 14)
	colors.add_child(_color_summary)
	var palette: GridContainer = GridContainer.new()
	palette.columns = 6
	palette.add_theme_constant_override("h_separation", 4)
	palette.add_theme_constant_override("v_separation", 4)
	colors.add_child(palette)
	for hex in [
		"74b58a", "456f4c", "a8d86d", "28b463", "263d2c", "c8dca1",
		"aab2bc", "555e71", "282c34", "a6a5b4", "f2f2ed", "ffffff",
		"ba9368", "d6c69a", "85533d", "665a4a", "f4d7b9", "e2b65e",
		"548bb9", "4974a2", "2478e5", "36c6e5", "b9eced", "dae8ff",
		"9468b8", "7447d1", "c78df2", "80466e", "1c6d73", "21c9ad",
		"cf7678", "e76fa9", "e33e46", "f47a3d", "fbd447", "fbafc2"
	]:
		var swatch: Button = Button.new()
		var c: Color = Color(hex)
		swatch.custom_minimum_size = Vector2(32, 40)
		swatch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		swatch.tooltip_text = "#" + hex.to_upper()
		swatch.focus_mode = Control.FOCUS_NONE
		swatch.toggle_mode = true
		swatch.add_theme_stylebox_override("normal", _style(c, c.darkened(0.25), 6, 1, 3))
		swatch.add_theme_stylebox_override("hover", _style(c.lightened(0.13), Color.WHITE, 6, 2, 3))
		swatch.add_theme_stylebox_override("pressed", _style(c, Color.WHITE, 6, 3, 3))
		swatch.add_theme_stylebox_override("hover_pressed", _style(c, Color.WHITE, 6, 3, 3))
		swatch.pressed.connect(_set_color.bind(c))
		palette.add_child(swatch)
		_swatches[hex] = swatch
	var color_back: Button = _icon_button(colors, "paint", "Return to editing and custom color picker", _show_tab.bind("edit"))
	color_back.text = "Edit / custom color"
	var grid_page: VBoxContainer = _make_page(inspector, "grid")
	grid_page.add_child(_section("MAP DIMENSIONS"))
	var dimensions: GridContainer = GridContainer.new()
	dimensions.columns = 2
	dimensions.add_theme_constant_override("h_separation", 6)
	grid_page.add_child(dimensions)
	for axis in ["Width (X)", "Length (Y)"]:
		dimensions.add_child(_label(axis, 13))
	width_input = _number_input(1, Board.MAX_GRID, 16)
	length_input = _number_input(1, Board.MAX_GRID, 16)
	for field in [width_input, length_input]:
		field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		dimensions.add_child(field)
	var grid_actions: HBoxContainer = HBoxContainer.new()
	grid_page.add_child(grid_actions)
	var apply_grid: Button = _icon_button(grid_actions, "check", "Apply grid size", _apply_grid_size)
	apply_grid.text = "Apply"
	apply_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var grid: Button = _icon_button(grid_actions, "grid", "Show or hide grid", _toggle_grid_button)
	grid.toggle_mode = true
	grid.set_pressed_no_signal(true)
	var grid_hint: Label = _label("1–128 per axis. Cropped tiles can be recovered with Undo.", 12)
	grid_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	grid_page.add_child(grid_hint)
	workspace = VBoxContainer.new()
	workspace.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	workspace.size_flags_vertical = Control.SIZE_EXPAND_FILL
	workspace.add_theme_constant_override("separation", 5)
	body.add_child(workspace)
	var view_bar: HFlowContainer = HFlowContainer.new()
	view_bar.add_theme_constant_override("h_separation", 4)
	view_bar.add_theme_constant_override("v_separation", 3)
	workspace.add_child(view_bar)
	rotation_button = _icon_button(view_bar, "rotate", "Rotate 90° (R)", _rotate)
	rotation_button.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	rotation_button.text = "0°"
	_icon_button(view_bar, "zoom_out", "Zoom out", func(): board.set_zoom(board.zoom / 1.2))
	_zoom_label = _label("100%", 13)
	_zoom_label.custom_minimum_size.x = 44
	_zoom_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	view_bar.add_child(_zoom_label)
	_icon_button(view_bar, "zoom_in", "Zoom in", func(): board.set_zoom(board.zoom * 1.2))
	_icon_button(view_bar, "fit", "Fit map (F)", func(): board.fit_view())
	map_label = _label("16 × 16 | 0 tiles", 13)
	view_bar.add_child(map_label)
	var frame: PanelContainer = PanelContainer.new()
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.add_theme_stylebox_override("panel", _style(Color("101722"), Color("354454"), 8, 1, 1))
	workspace.add_child(frame)
	board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	board.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	board.custom_minimum_size = Vector2(120, 100)
	frame.add_child(board)
	board.map_changed.connect(_update_map_info)
	board.history_changed.connect(_update_history)
	board.cell_hovered.connect(_update_coordinate)
	var info: HBoxContainer = HBoxContainer.new()
	workspace.add_child(info)
	_current_mode = _label("PAINT", 13)
	_current_mode.add_theme_color_override("font_color", Color("8ed4b8"))
	info.add_child(_current_mode)
	_brush_summary = _label("1×1 · H1", 13)
	info.add_child(_brush_summary)
	_active_swatch = ColorRect.new()
	_active_swatch.color = board.brush_color
	_active_swatch.custom_minimum_size = Vector2(15, 15)
	_active_swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_active_swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(_active_swatch)
	coord_label = _label("Tap / drag to edit", 12)
	coord_label.clip_text = true
	coord_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	coord_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	info.add_child(coord_label)
	status_label = _label("Ready · Hand icon switches to camera movement", 13)
	status_label.clip_text = true
	status_label.add_theme_color_override("font_color", Color("a4afbd"))
	vertical.add_child(status_label)
	_clear_dialog = ConfirmationDialog.new()
	_clear_dialog.title = "Clear map?"
	_clear_dialog.dialog_text = "Remove all painted tiles? You can undo this action."
	_clear_dialog.confirmed.connect(_clear_map)
	add_child(_clear_dialog)
	_export_menu = PopupMenu.new()
	_export_menu.add_item("PNG", 0)
	_export_menu.add_item("JSON", 1)
	_export_menu.add_item("PNG + JSON (ZIP)", 2)
	_export_menu.id_pressed.connect(_handle_export_menu)
	add_child(_export_menu)
	_load_menu = PopupMenu.new()
	_load_menu.add_item("Load local save", 0)
	_load_menu.add_item("Import JSON file", 1)
	_load_menu.id_pressed.connect(_handle_load_menu)
	add_child(_load_menu)
	_import_dialog = FileDialog.new()
	_import_dialog.title = "Import map JSON"
	_import_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_import_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_import_dialog.filters = PackedStringArray(["*.json ; IsoDraw map"])
	_import_dialog.use_native_dialog = true
	_import_dialog.file_selected.connect(_import_json_file)
	add_child(_import_dialog)
	_export_dialog = FileDialog.new()
	_export_dialog.title = "Save exported map"
	_export_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_export_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	_export_dialog.use_native_dialog = true
	_export_dialog.file_selected.connect(_copy_export)
	_export_dialog.canceled.connect(func(): _pending_export_path = "")
	add_child(_export_dialog)
	_show_tab("edit")
	_set_color(board.brush_color)
	_update_history()
	_update_map_info()
	_refresh_brush_summary()
	resized.connect(_adapt_layout)
	_adapt_layout()
	await get_tree().process_frame
	board.fit_view()

func _make_page(parent: VBoxContainer, key: String) -> VBoxContainer:
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(scroll)
	_pages[key] = scroll
	var content: VBoxContainer = VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 6)
	scroll.add_child(content)
	return content

func _show_tab(key: String) -> void:
	_active_tab = key
	for name_key in _pages:
		_pages[name_key].visible = name_key == key
		_tabs[name_key].set_pressed_no_signal(name_key == key)

func _refresh_brush_summary() -> void:
	if is_instance_valid(_brush_summary):
		var footprint: String = "¼" if board.brush_size == 0 else "%d×%d" % [board.brush_size, board.brush_size]
		_brush_summary.text = "%s · H%d" % [footprint, board.brush_height]

func _process(_delta: float) -> void:
	if not is_instance_valid(_zoom_label):
		return
	var percent: int = roundi(board.zoom * 100.0)
	if percent != _last_zoom_percent:
		_last_zoom_percent = percent
		_zoom_label.text = "%d%%" % percent

func _request_clear() -> void:
	if not board.cells.is_empty():
		_clear_dialog.popup_centered()
	else:
		_status("Map is already empty.")

func _style(bg: Color, border: Color, radius: int = 6, thickness: int = 1, margin: int = 7) -> StyleBoxFlat:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(thickness)
	s.set_corner_radius_all(radius)
	s.content_margin_left = margin
	s.content_margin_right = margin
	s.content_margin_top = margin
	s.content_margin_bottom = margin
	return s

func _make_theme() -> Theme:
	var t: Theme = Theme.new()
	t.default_font_size = 14
	t.set_stylebox("panel", "PanelContainer", _style(Color("1a2431"), Color("354454"), 10, 1, 8))
	for type in ["Button", "OptionButton", "ColorPickerButton"]:
		t.set_stylebox("normal", type, _style(Color("232f3e"), Color("394959"), 8, 1, 4))
		t.set_stylebox("hover", type, _style(Color("304456"), Color("6c94a6"), 8, 1, 4))
		t.set_stylebox("pressed", type, _style(Color("386961"), Color("8ed4b8"), 8, 2, 4))
		t.set_stylebox("hover_pressed", type, _style(Color("386961"), Color("8ed4b8"), 8, 2, 4))
		t.set_stylebox("disabled", type, _style(Color("202a35"), Color("2d3946"), 8, 1, 4))
		t.set_stylebox("focus", type, _style(Color(0, 0, 0, 0), Color("8ed4b8"), 6, 1, 0))
		t.set_color("font_color", type, Color("e5edf4"))
		t.set_color("font_disabled_color", type, Color("77828f"))
		t.set_color("icon_disabled_color", type, Color(1, 1, 1, 0.35))
		t.set_constant("icon_max_width", type, 22)
		t.set_constant("h_separation", type, 4)
	t.set_color("font_color", "Label", Color("e5edf4"))
	t.set_stylebox("normal", "LineEdit", _style(Color("111a26"), Color("43546a"), 7, 1, 6))
	t.set_stylebox("focus", "LineEdit", _style(Color(0, 0, 0, 0), Color("8ed4b8"), 7, 2, 0))
	t.set_color("font_color", "LineEdit", Color("e5edf4"))
	return t

func _label(value: String, font_size: int) -> Label:
	var l: Label = Label.new()
	l.text = value
	l.add_theme_font_size_override("font_size", font_size)
	return l

func _section(value: String) -> Label:
	var l: Label = _label(value, 13)
	l.add_theme_color_override("font_color", Color("a5c8c2"))
	return l

# Self-contained vector icons: no font glyphs, plugins or external image files.
func _icon(key: String) -> Texture2D:
	if _icons.has(key):
		return _icons[key]
	var shapes: Dictionary = {
		"quarter": '<rect x="4" y="4" width="20" height="20" rx="1"/><path d="M14 4v20M4 14h20"/><rect x="5.5" y="5.5" width="7" height="7" fill="#e5edf4" stroke="none"/>',
		"panel": '<rect x="3" y="4" width="22" height="20" rx="3"/><path d="M10 4v20M5.5 9h2m-2 5h2m-2 5h2"/>',
		"panel_closed": '<rect x="3" y="4" width="22" height="20" rx="3"/><path d="M7 9h14M7 14h14M7 19h14"/>',
		"undo": '<path d="M10 5 4 11l6 6M4 11h12a7 7 0 0 1 0 14"/>',
		"redo": '<path d="m18 5 6 6-6 6m6-6H12a7 7 0 0 0 0 14"/>',
		"save": '<path d="M5 3h15l5 5v17H3V3z"/><path d="M8 3v8h11V3M8 25V16h12v9"/>',
		"load": '<path d="M4 7h8l3 3h10v14H3V7zM14 3v14m-5-5 5 5 5-5"/>',
		"export": '<path d="M5 16v8h18v-8M14 4v14m-5-5 5 5 5-5"/>',
		"image": '<rect x="3" y="4" width="22" height="20" rx="3"/><circle cx="9" cy="10" r="2"/><path d="m4 21 6-6 4 4 5-8 6 9"/>',
		"folder": '<path d="M3 8V5h9l3 4h10v15H3z"/>',
		"hand": '<path d="M8 15V8a2 2 0 0 1 4 0v5-8a2 2 0 0 1 4 0v8-5a2 2 0 0 1 4 0v7-3a2 2 0 0 1 4 0v6c0 5-3 8-8 8h-2c-3 0-5-2-7-5l-3-4a2 2 0 0 1 3-3l3 3"/>',
		"trash": '<path d="M4 7h20M10 7V4h8v3M7 7l1 18h12l1-18M12 11v10m4-10v10"/>',
		"paint": '<path d="m11 17 12-13 3 3-13 13zM11 17c-5-1-6 2-6 5l-2 3c5 1 10-1 10-5"/>',
		"color": '<path d="M24 13c0-6-5-10-11-10S3 8 3 14s5 11 11 11c3 0 4-2 3-4s1-3 3-3c3 0 4-2 4-5z"/><circle cx="8" cy="13" r="1"/><circle cx="12" cy="8" r="1"/><circle cx="18" cy="9" r="1"/><circle cx="7" cy="18" r="1"/>',
		"height": '<path d="m3 9 11-6 11 6-11 6zM3 14l11 6 11-6M3 19l11 6 11-6"/>',
		"erase": '<path d="m4 16 12-12 9 9-12 12H10zM10 10l9 9M13 25h12"/>',
		"minus": '<path d="M5 14h18"/>',
		"plus": '<path d="M5 14h18M14 5v18"/>',
		"check": '<path d="m5 14 6 6L23 8"/>',
		"grid": '<rect x="4" y="4" width="20" height="20" rx="1"/><path d="M4 11h20M4 18h20M11 4v20M18 4v20"/>',
		"rotate": '<path d="M23 9A10 10 0 1 0 24 17M23 3v7h-7"/>',
		"zoom_out": '<circle cx="12" cy="12" r="8"/><path d="m18 18 7 7M8 12h8"/>',
		"zoom_in": '<circle cx="12" cy="12" r="8"/><path d="m18 18 7 7M8 12h8m-4-4v8"/>',
		"fit": '<path d="M11 4H4v7m13-7h7v7M4 17v7h7m13-7v7h-7"/><rect x="10" y="10" width="8" height="8" rx="1"/>'
	}
	var shape: String = shapes.get(key, "")
	if key.begins_with("brush"):
		var n: int = int(key.trim_prefix("brush"))
		var step: float = 20.0 / float(n)
		for y in range(n):
			for x in range(n):
				shape += '<rect x="%s" y="%s" width="%s" height="%s" rx="0.7"/>' % [4 + x * step, 4 + y * step, step - 1.4, step - 1.4]
	var svg: String = '<svg xmlns="http://www.w3.org/2000/svg" width="28" height="28" viewBox="0 0 28 28"><g fill="none" stroke="#e5edf4" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">' + shape + '</g></svg>'
	var img: Image = Image.new()
	img.load_svg_from_string(svg)
	var tex: Texture2D = ImageTexture.create_from_image(img)
	_icons[key] = tex
	return tex

func _icon_button(parent: Container, key: String, hint: String, callback: Callable) -> Button:
	var b: Button = Button.new()
	b.icon = _icon(key)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.tooltip_text = hint
	b.custom_minimum_size = Vector2(44, 44)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(callback)
	parent.add_child(b)
	return b

func _toggle_move() -> void:
	_camera_mode(move_button.button_pressed)

func _toggle_grid_button() -> void:
	board.show_grid = not board.show_grid
	board.queue_redraw()

func _select_tool(value: String) -> void:
	move_button.set_pressed_no_signal(false)
	_camera_mode(false)
	board.tool = value
	_selected_tool = value
	_current_mode.text = value.to_upper()
	tool_buttons[value].set_pressed_no_signal(true)
	var hints: Dictionary = {
		"paint": "Paint · Color + height",
		"color": "Color · Keep height",
		"height": "Height · Keep color",
		"erase": "Erase · Remove tiles"
	}
	_status(hints[value])
	board.queue_redraw()

func _camera_mode(on: bool) -> void:
	board.set_camera_mode(on)
	_current_mode.text = "MOVE" if on else _selected_tool.to_upper()
	for key in tool_buttons:
		tool_buttons[key].set_pressed_no_signal(not on and key == _selected_tool)
	move_button.tooltip_text = "Move camera (M): ON" if on else "Move camera (M): OFF"
	coord_label.text = "Move · Drag map" if on else "Tap / drag to edit"
	_status("Move ON · Drag map" if on else "Move OFF · Edit tiles")

func _set_color(c: Color) -> void:
	c.a = 1.0
	board.brush_color = c
	color_button.color = c
	var hex: String = c.to_html(false)
	_color_summary.text = "Selected · #" + hex.to_upper()
	if is_instance_valid(_active_swatch):
		_active_swatch.color = c
	_color_summary.add_theme_color_override("font_color", Color("e5edf4"))
	for key in _swatches:
		_swatches[key].set_pressed_no_signal(key == hex)

func _number_input(minimum: int, maximum: int, initial: int) -> SpinBox:
	var field: SpinBox = SpinBox.new()
	field.min_value = minimum
	field.max_value = maximum
	field.step = 1
	field.value = initial
	field.custom_minimum_size = Vector2(82, 44)
	field.get_line_edit().virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	field.get_line_edit().select_all_on_focus = true
	return field

func _height_text_changed(value: String) -> void:
	if value.is_valid_int() and is_instance_valid(board):
		board.brush_height = clampi(int(value), 0, Board.MAX_HEIGHT)
		_refresh_brush_summary()

func _set_height(value: float) -> void:
	var h: int = clampi(roundi(value), 0, Board.MAX_HEIGHT)
	board.brush_height = h
	height_input.set_value_no_signal(h)
	_refresh_brush_summary()

func _set_brush(n: int) -> void:
	board.brush_size = n
	_refresh_brush_summary()
	board.queue_redraw()
	_status("Quarter tile · each section has independent color and height" if n == 0 else "%d × %d brush" % [n, n])

func _apply_grid_size() -> void:
	# Commit the numeric text even when the soft keyboard has not submitted it.
	width_input.apply()
	length_input.apply()
	board.resize_map(int(width_input.value), int(length_input.value))
	_status("Grid resized. Undo restores cropped tiles.")

func _toggle_panel() -> void:
	panel.visible = not panel.visible
	panel_button.icon = _icon("panel" if panel.visible else "panel_closed")
	panel_button.tooltip_text = "Hide tools" if panel.visible else "Show tools"

func _adapt_layout() -> void:
	var portrait: bool = size.x < 700.0
	if portrait != _layout_portrait or body.vertical != portrait:
		_layout_portrait = portrait
		body.vertical = portrait
		if portrait:
			body.move_child(panel, 1)
		else:
			body.move_child(panel, 0)
	if portrait:
		panel.custom_minimum_size = Vector2(0, clampf(size.y * 0.36, 190.0, 262.0))
		_edit_columns.vertical = size.x < 500.0
		_brush_grid.columns = 3
	else:
		panel.custom_minimum_size = Vector2(258, 0)
		_edit_columns.vertical = true
		_brush_grid.columns = 3

func _update_history() -> void:
	undo_button.disabled = not board.can_undo()
	redo_button.disabled = not board.can_redo()

func _update_map_info() -> void:
	map_label.text = "%d × %d | %d tiles" % [board.map_width, board.map_height, board.cells.size()]
	# Do not overwrite dimensions the user is currently entering while painting.
	if Vector2i(board.map_width, board.map_height) != _last_grid:
		_last_grid = Vector2i(board.map_width, board.map_height)
		width_input.set_value_no_signal(board.map_width)
		length_input.set_value_no_signal(board.map_height)

func _update_coordinate(p: Vector2i) -> void:
	if p == Board.NO_CELL:
		coord_label.text = "Move · Drag map" if board.camera_mode else "Tap / drag to edit"
		return
	var micro: Vector2i = board.hover_micro
	var part: Variant = board.part_data(micro)
	var location: String = "X %d   Y %d" % [p.x, p.y]
	if board.brush_size == 0 or (board.cells.has(p) and board.cells[p].has("parts")):
		location += " · Q%d" % (1 + (micro.x & 1) + 2 * (micro.y & 1))
	if part != null:
		var c: Color = part["color"]
		coord_label.text = location + "   |   H%d   |   #%s" % [part["height"], c.to_html(false)]
	else:
		coord_label.text = location + "   |   Empty"

func _status(value: String) -> void:
	status_label.text = value
	status_label.tooltip_text = value

func _rotate() -> void:
	board.rotate_view()
	rotation_button.text = "%d°" % (board.rotation_index * 90)

func _clear_map() -> void:
	board.clear_map()
	_status("Map cleared. Undo restores it.")

func _save_map() -> void:
	var file: FileAccess = FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		_status("Could not save: error %d" % FileAccess.get_open_error())
		return
	file.store_string(JSON.stringify(board.serialize_map(), "\t"))
	file.close()
	if OS.has_feature("web"):
		_status("Saved in this browser. Export JSON for a backup." if OS.is_userfs_persistent() else "Browser storage is not persistent. Export JSON for a backup.")
	else:
		_status("Saved: " + ProjectSettings.globalize_path(SAVE_PATH))

func _load_map() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		_status("No saved map yet. Use Save first.")
		return
	var file: FileAccess = FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		_status("Cannot read saved map.")
		return
	var data: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if board.load_map(data):
		_status("Saved map loaded. Undo restores the previous map.")
	else:
		_status("Invalid or unsupported map JSON. Current map unchanged.")

func _show_load_menu() -> void:
	_load_menu.popup_centered()

func _handle_load_menu(id: int) -> void:
	if id == 0:
		_load_map()
	elif OS.has_feature("web"):
		# Read only the file chosen by the user, entirely within the browser.
		_web_import_callback = JavaScriptBridge.create_callback(_web_import_received)
		var window: JavaScriptObject = JavaScriptBridge.get_interface("window")
		JavaScriptBridge.eval("""window.isoDrawChooseMap = function(done) {
			const input = document.createElement('input');
			input.type = 'file'; input.accept = '.json,application/json';
			input.onchange = async () => {
				const f = input.files[0];
				if (!f) return;
				if (f.size > 16777216) { done(''); return; }
				try { done(await f.text()); } catch (_) { done(''); }
			};
			input.click();
		};""", true)
		window.isoDrawChooseMap(_web_import_callback)
	else:
		_import_dialog.popup_centered_ratio(0.85)

func _web_import_received(args: Array) -> void:
	if args.size() > 0:
		_import_json_text(str(args[0]))

func _import_json_file(path: String) -> void:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		_status("Could not open JSON file.")
		return
	if file.get_length() > 16777216:
		file.close()
		_status("JSON exceeds 16 MB import limit.")
		return
	var contents: String = file.get_as_text()
	file.close()
	_import_json_text(contents)

func _import_json_text(contents: String) -> void:
	var data: Variant = JSON.parse_string(contents)
	if board.load_map(data):
		_status("Imported map. Save to keep it as your local save.")
	else:
		_status("Invalid or unsupported JSON. Current map unchanged.")

func _open_folder() -> void:
	if OS.has_feature("web"):
		_status("Use Export to download files. Saves stay in this browser.")
		return
	var path: String = ProjectSettings.globalize_path("user://")
	if OS.has_feature("android") or OS.has_feature("ios"):
		_status("Use Export to save a copy in your chosen folder.")
	else:
		var err: Error = OS.shell_open(path)
		_status("Files: " + path if err == OK else "Could not open folder: " + path)

func _deliver_export(path: String, mime: String) -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.download_buffer(FileAccess.get_file_as_bytes(path), path.get_file(), mime)
		_status("Download requested: " + path.get_file())
	elif OS.has_feature("android") or OS.has_feature("ios"):
		_pending_export_path = path
		_export_dialog.filters = PackedStringArray(["*." + path.get_extension()])
		_export_dialog.current_file = path.get_file()
		_export_dialog.popup_centered_ratio(0.85)
	else:
		_status("Exported: " + ProjectSettings.globalize_path(path))

func _copy_export(destination: String) -> void:
	if _pending_export_path.is_empty():
		return
	var data: PackedByteArray = FileAccess.get_file_as_bytes(_pending_export_path)
	_pending_export_path = ""
	var file: FileAccess = FileAccess.open(destination, FileAccess.WRITE)
	if file == null:
		_status("Could not write selected destination. Local export retained.")
		return
	file.store_buffer(data)
	file.flush()
	var err: Error = file.get_error()
	file.close()
	_status("Export saved." if err == OK else "Export copy failed. Local export retained.")

func _show_export_menu() -> void:
	if _exporting:
		return
	_export_menu.popup_centered()

func _handle_export_menu(id: int) -> void:
	match id:
		0:
			_export_map("png")
		1:
			_export_map("json")
		2:
			_export_map("zip")

func _make_export_folder() -> Dictionary:
	var stamp: String = Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
	var folder: String = EXPORT_ROOT.path_join(stamp)
	var suffix: int = 1
	while DirAccess.dir_exists_absolute(folder):
		folder = EXPORT_ROOT.path_join(stamp + "_%d" % suffix)
		suffix += 1
	var dir_error: Error = DirAccess.make_dir_recursive_absolute(folder)
	if dir_error != OK:
		return {"ok": false, "error": dir_error, "folder": folder}
	return {"ok": true, "folder": folder}

func _export_json_to_path(path: String) -> Error:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	var data: Dictionary = board.serialize_map()
	data["export_rotation_degrees"] = board.rotation_index * 90
	file.store_string(JSON.stringify(data, "	"))
	file.flush()
	var json_error: Error = file.get_error()
	file.close()
	return json_error

func _export_png_to_path(path: String) -> Dictionary:
	if board.cells.is_empty():
		return {"ok": false, "reason": "empty", "error": OK}
	var bounds: Rect2 = board.map_bounds(false)
	var margin: Vector2 = Vector2(8, 8)
	var dimensions: Vector2i = Vector2i(ceili(bounds.size.x + margin.x * 2), ceili(bounds.size.y + margin.y * 2))
	if dimensions.x > 4096 or dimensions.y > 4096:
		return {"ok": false, "reason": "size_limit", "error": ERR_INVALID_PARAMETER}
	_exporting = true
	export_button.disabled = true
	var viewport: SubViewport = SubViewport.new()
	viewport.size = dimensions
	viewport.transparent_bg = true
	viewport.disable_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	var render_board = Board.new()
	render_board.export_mode = true
	render_board.map_width = board.map_width
	render_board.map_height = board.map_height
	render_board.cells = board.cells.duplicate(true)
	render_board.rotation_index = board.rotation_index
	render_board.zoom = 1.0
	render_board.show_grid = false
	render_board.export_origin = margin - bounds.position
	viewport.add_child(render_board)
	render_board.size = Vector2(dimensions)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var image: Image = viewport.get_texture().get_image()
	var err: Error = image.save_png(path) if image != null and not image.is_empty() else ERR_CANT_CREATE
	viewport.queue_free()
	_exporting = false
	export_button.disabled = false
	return {"ok": err == OK, "reason": "" if err == OK else "png_failed", "error": err}

func _zip_files(zip_path: String, sources: Dictionary) -> Error:
	var zipper := ZIPPacker.new()
	var err: Error = zipper.open(zip_path)
	if err != OK:
		return err
	for entry_name in sources.keys():
		var file_path: String = sources[entry_name]
		var source := FileAccess.open(file_path, FileAccess.READ)
		if source == null:
			zipper.close()
			return FileAccess.get_open_error()
		err = zipper.start_file(entry_name)
		if err != OK:
			source.close()
			zipper.close()
			return err
		err = zipper.write_file(source.get_buffer(source.get_length()))
		source.close()
		if err != OK:
			zipper.close_file()
			zipper.close()
			return err
		err = zipper.close_file()
		if err != OK:
			zipper.close()
			return err
	return zipper.close()

func _export_map(mode: String = "zip") -> void:
	if _exporting:
		return
	var info: Dictionary = _make_export_folder()
	if not bool(info.get("ok", false)):
		_status("Export folder creation failed: %d" % int(info.get("error", ERR_CANT_CREATE)))
		return
	var folder: String = String(info["folder"])
	var json_path: String = folder.path_join("tile_layout.json")
	var png_path: String = folder.path_join("tile_layout.png")
	var zip_path: String = folder.path_join("tile_layout_export.zip")
	var display_path: String = ProjectSettings.globalize_path(folder)
	if mode == "json":
		var json_only_error: Error = _export_json_to_path(json_path)
		if json_only_error == OK:
			_deliver_export(json_path, "application/json")
		else:
			_status("JSON export failed: %d" % json_only_error)
		return
	if mode == "png":
		if board.cells.is_empty():
			_status("Map is empty. PNG export needs at least one painted tile.")
			return
		_status("Exporting PNG…")
		var png_only: Dictionary = await _export_png_to_path(png_path)
		if bool(png_only.get("ok", false)):
			_deliver_export(png_path, "image/png")
		elif String(png_only.get("reason", "")) == "size_limit":
			_status("PNG export failed: exceeds 4096 px limit.")
		else:
			_status("PNG export failed: %d" % int(png_only.get("error", ERR_CANT_CREATE)))
		return
	# ZIP mode writes both files, then packs them together.
	var json_error: Error = _export_json_to_path(json_path)
	if json_error != OK:
		_status("JSON export failed: %d" % json_error)
		return
	if board.cells.is_empty():
		_status("Empty map: choose JSON export instead.")
		return
	_status("Exporting PNG + JSON ZIP…")
	var png_result: Dictionary = await _export_png_to_path(png_path)
	if not bool(png_result.get("ok", false)):
		var reason: String = String(png_result.get("reason", ""))
		if reason == "size_limit":
			_status("PNG exceeds 4096 px limit. Choose JSON export instead.")
		else:
			_status("JSON exported; ZIP not created because PNG failed (%d): %s" % [int(png_result.get("error", ERR_CANT_CREATE)), display_path])
		return
	var zip_error: Error = _zip_files(zip_path, {"tile_layout.png": png_path, "tile_layout.json": json_path})
	if zip_error == OK:
		DirAccess.remove_absolute(json_path)
		DirAccess.remove_absolute(png_path)
		_deliver_export(zip_path, "application/zip")
	else:
		_status("PNG and JSON exported, but ZIP failed: %d" % zip_error)


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		if not event.ctrl_pressed and event.keycode in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_A, KEY_D, KEY_W, KEY_S]:
			var directions: Dictionary = {KEY_LEFT: Vector2.RIGHT, KEY_A: Vector2.RIGHT, KEY_RIGHT: Vector2.LEFT, KEY_D: Vector2.LEFT, KEY_UP: Vector2.DOWN, KEY_W: Vector2.DOWN, KEY_DOWN: Vector2.UP, KEY_S: Vector2.UP}
			board.move_camera(directions[event.keycode] * 36.0)
		elif event.echo:
			return
		elif event.ctrl_pressed and event.keycode == KEY_Z:
			if event.shift_pressed:
				board.redo()
			else:
				board.undo()
		elif event.ctrl_pressed and event.keycode == KEY_Y:
			board.redo()
		elif event.ctrl_pressed and event.keycode == KEY_S:
			_save_map()
		elif event.keycode == KEY_M:
			move_button.set_pressed_no_signal(not move_button.button_pressed)
			_toggle_move()
		elif event.keycode == KEY_R:
			_rotate()
		elif event.keycode == KEY_F:
			board.fit_view()
		else:
			return
		get_viewport().set_input_as_handled()
