extends Control
## An isometric column editor. Logical positions are independent of camera rotation.

signal map_changed
signal history_changed
signal cell_hovered(cell: Vector2i)

const TILE_W: float = 64.0
const TILE_H: float = 32.0
const STEP_H: float = 16.0
const MAX_HEIGHT: int = 256
const MAX_GRID: int = 128
const NO_CELL = Vector2i(-1, -1)
const MAX_HISTORY: int = 50

var map_width: int = 16
var map_height: int = 16
var cells: Dictionary = {}
var brush_color: Color = Color("74b58a")
var brush_height: int = 1
var brush_size: int = 1
var tool: String = "paint"
var rotation_index: int = 0
var zoom: float = 1.0
var pan: Vector2 = Vector2.ZERO
var show_grid: bool = true
var export_mode: bool = false
var export_origin: Vector2 = Vector2.ZERO
var hover_cell: Vector2i = NO_CELL
var hover_micro: Vector2i = NO_CELL

var _undo: Array = []
var _redo: Array = []
# Small depth-ordered bands retain painter order while allowing incremental rebuilds.
const BAND_DEPTH: int = 8
const EDGE_ZOOM: float = 0.40
var _bands: Dictionary = {}
var _band_bounds: Dictionary = {}
var _dirty_bands: Dictionary = {}
var _cache_detail: bool = false
var _cache_grid: bool = true
var _vertices: PackedVector2Array = PackedVector2Array()
var _colors: PackedColorArray = PackedColorArray()
var camera_mode: bool = false
var _suppress_emulated_mouse: bool = false
var _dragging: bool = false
var _panning: bool = false
var _pan_button: int = 0
var _stroke_saved: bool = false
var _last_cell: Vector2i = NO_CELL
var _touches: Dictionary = {}
var _touch_camera: bool = false
var _touch_started: bool = false
var _touch_start: Vector2 = Vector2.ZERO


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP if not export_mode else Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	mouse_exited.connect(_on_mouse_exited)
	resized.connect(queue_redraw)

func _on_mouse_exited() -> void:
	_set_hover(NO_CELL)

func _set_hover(micro: Vector2i) -> void:
	if hover_micro == micro:
		return
	hover_micro = micro
	hover_cell = _parent(micro) if micro != NO_CELL else NO_CELL
	cell_hovered.emit(hover_cell)
	queue_redraw()

func set_camera_mode(enabled: bool) -> void:
	camera_mode = enabled
	_dragging = false
	_panning = false
	_last_cell = NO_CELL
	_set_hover(NO_CELL)
	mouse_default_cursor_shape = Control.CURSOR_DRAG if enabled else Control.CURSOR_CROSS

func move_camera(delta: Vector2) -> void:
	pan += delta
	_set_hover(NO_CELL)
	queue_redraw()

func _invalidate_all() -> void:
	_bands.clear()
	_band_bounds.clear()
	_dirty_bands.clear()
	queue_redraw()

func _invalidate_cell(p: Vector2i) -> void:
	var v: Vector2i = to_view(p)
	var d: int = v.x + v.y
	_dirty_bands[floori(float(d) / BAND_DEPTH)] = true
	# A changed height also affects the visible sides of the two rear neighbours.
	if d > 0:
		_dirty_bands[floori(float(d - 1) / BAND_DEPTH)] = true

func _origin() -> Vector2:
	if export_mode:
		return export_origin
	return size * Vector2(0.5, 0.48) + pan - Vector2(0, (map_width + map_height - 2) * TILE_H * 0.25 * zoom)

func view_dimensions() -> Vector2i:
	return Vector2i(map_width, map_height) if rotation_index % 2 == 0 else Vector2i(map_height, map_width)

func to_view(p: Vector2i) -> Vector2i:
	match rotation_index:
		1: return Vector2i(map_height - 1 - p.y, p.x)
		2: return Vector2i(map_width - 1 - p.x, map_height - 1 - p.y)
		3: return Vector2i(p.y, map_width - 1 - p.x)
	return p

func from_view(p: Vector2i) -> Vector2i:
	match rotation_index:
		1: return Vector2i(p.y, map_height - 1 - p.x)
		2: return Vector2i(map_width - 1 - p.x, map_height - 1 - p.y)
		3: return Vector2i(map_width - 1 - p.y, p.x)
	return p

func _inside(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < map_width and p.y < map_height

# Full tiles stay compact; only independently edited tiles store four parts.
# Quarter positions use a 2x logical lattice, not a larger user-visible grid.
func _parent(m: Vector2i) -> Vector2i:
	return Vector2i(m.x >> 1, m.y >> 1)

func _inside_micro(m: Vector2i) -> bool:
	return m.x >= 0 and m.y >= 0 and m.x < map_width * 2 and m.y < map_height * 2

func _part_index(m: Vector2i) -> int:
	return (m.x & 1) + 2 * (m.y & 1)

func part_data(m: Vector2i) -> Variant:
	if not _inside_micro(m):
		return null
	var record: Variant = cells.get(_parent(m))
	if record == null:
		return null
	if record.has("parts"):
		return record["parts"][_part_index(m)]
	return record

func _part_height(m: Vector2i) -> int:
	var record: Variant = part_data(m)
	return int(record["height"]) if record != null else 0

func _height(p: Vector2i) -> int:
	var record: Variant = cells.get(p)
	if record == null:
		return 0
	if not record.has("parts"):
		return int(record["height"])
	var highest: int = 0
	for part in record["parts"]:
		if part != null:
			highest = maxi(highest, int(part["height"]))
	return highest

func _micro_to_view(m: Vector2i) -> Vector2i:
	match rotation_index:
		1: return Vector2i(map_height * 2 - 1 - m.y, m.x)
		2: return Vector2i(map_width * 2 - 1 - m.x, map_height * 2 - 1 - m.y)
		3: return Vector2i(m.y, map_width * 2 - 1 - m.x)
	return m

func _micro_from_view(m: Vector2i) -> Vector2i:
	match rotation_index:
		1: return Vector2i(m.y, map_height * 2 - 1 - m.x)
		2: return Vector2i(map_width * 2 - 1 - m.x, map_height * 2 - 1 - m.y)
		3: return Vector2i(map_width * 2 - 1 - m.y, m.x)
	return m

func _micro_base(m: Vector2i) -> Vector2:
	return Vector2((m.x - m.y) * 16.0, (m.x + m.y) * 8.0 - 8.0)

func _micro_height_view(m: Vector2i) -> int:
	return _part_height(_micro_from_view(m))

func _micro_diamond(c: Vector2) -> PackedVector2Array:
	return PackedVector2Array([c + Vector2(0, -8), c + Vector2(16, 0), c + Vector2(0, 8), c + Vector2(-16, 0)])

func _base(v: Vector2i) -> Vector2:
	return Vector2((v.x - v.y) * TILE_W * 0.5, (v.x + v.y) * TILE_H * 0.5)

func _screen(v: Vector2i, height: int) -> Vector2:
	return _origin() + (_base(v) - Vector2(0, height * STEP_H)) * zoom

func _diamond(c: Vector2) -> PackedVector2Array:
	var dx: float = TILE_W * 0.5 * zoom
	var dy: float = TILE_H * 0.5 * zoom
	return PackedVector2Array([c + Vector2(0, -dy), c + Vector2(dx, 0), c + Vector2(0, dy), c + Vector2(-dx, 0)])

func _outline(poly: PackedVector2Array, color: Color, width: float = 1.0) -> void:
	var closed: PackedVector2Array = poly.duplicate()
	closed.append(poly[0])
	draw_polyline(closed, color, width, true)

func _world_diamond(c: Vector2) -> PackedVector2Array:
	return PackedVector2Array([c + Vector2(0, -16), c + Vector2(32, 0), c + Vector2(0, 16), c + Vector2(-32, 0)])

func _quad(a: Vector2, b: Vector2, c: Vector2, d: Vector2, tint: Color) -> void:
	# Two triangles, vertex colours, one batched mesh per band.
	_vertices.append(a)
	_vertices.append(b)
	_vertices.append(c)
	_vertices.append(a)
	_vertices.append(c)
	_vertices.append(d)
	for i in range(6):
		_colors.append(tint)

func _mesh_face(poly: PackedVector2Array, tint: Color, edge: Color, detail: bool) -> void:
	_quad(poly[0], poly[1], poly[2], poly[3], tint)
	if detail:
		for i in range(4):
			var a: Vector2 = poly[i]
			var b: Vector2 = poly[(i + 1) % 4]
			var n: Vector2 = (b - a).orthogonal().normalized() * 0.40
			_quad(a - n, b - n, b + n, a + n, edge)

func _side(a: Vector2, b: Vector2, h: int, neighbor: int, tint: Color, edge: Color, detail: bool) -> void:
	if h <= neighbor:
		return
	var drop: Vector2 = Vector2(0, (h - neighbor) * STEP_H)
	_mesh_face(PackedVector2Array([a, b, b + drop, a + drop]), tint, edge, detail)

func _render_full(v: Vector2i, data: Dictionary, detail: bool) -> void:
	var h: int = int(data["height"])
	var c: Color = data["color"]
	var top: PackedVector2Array = _world_diamond(_base(v) - Vector2(0, h * STEP_H))
	var edge: Color = c.darkened(0.48)
	var m: Vector2i = v * 2
	# A full tile's two exposed walls may meet neighbors with different quarter heights.
	var r0: int = _micro_height_view(m + Vector2i(2, 0))
	var r1: int = _micro_height_view(m + Vector2i(2, 1))
	var l0: int = _micro_height_view(m + Vector2i(1, 2))
	var l1: int = _micro_height_view(m + Vector2i(0, 2))
	var right: Color = c.darkened(0.27)
	var left: Color = c.darkened(0.43)
	if r0 == r1:
		_side(top[1], top[2], h, r0, right, edge, detail)
	else:
		var mid: Vector2 = (top[1] + top[2]) * 0.5
		_side(top[1], mid, h, r0, right, edge, detail)
		_side(mid, top[2], h, r1, right, edge, detail)
	if l0 == l1:
		_side(top[2], top[3], h, l0, left, edge, detail)
	else:
		var mid: Vector2 = (top[2] + top[3]) * 0.5
		_side(top[2], mid, h, l0, left, edge, detail)
		_side(mid, top[3], h, l1, left, edge, detail)
	_mesh_face(top, c, edge, detail)

func _render_part(m: Vector2i, detail: bool, empty_tint: Color) -> void:
	var record: Variant = part_data(_micro_from_view(m))
	var base: Vector2 = _micro_base(m)
	if record == null:
		if not export_mode and show_grid:
			_mesh_face(_micro_diamond(base), empty_tint, Color("354454"), detail)
		return
	var h: int = int(record["height"])
	var c: Color = record["color"]
	var top: PackedVector2Array = _micro_diamond(base - Vector2(0, h * STEP_H))
	var edge: Color = c.darkened(0.48)
	_side(top[1], top[2], h, _micro_height_view(m + Vector2i(1, 0)), c.darkened(0.27), edge, detail)
	_side(top[2], top[3], h, _micro_height_view(m + Vector2i(0, 1)), c.darkened(0.43), edge, detail)
	_mesh_face(top, c, edge, detail)

func _build_band(band: int, detail: bool) -> void:
	_vertices = PackedVector2Array()
	_colors = PackedColorArray()
	var dims: Vector2i = view_dimensions()
	var first: int = band * BAND_DEPTH
	var last: int = mini(first + BAND_DEPTH, dims.x + dims.y - 1)
	var bounds: Rect2 = Rect2()
	var has_bounds: bool = false
	for diagonal in range(first, last):
		for u in range(maxi(0, diagonal - dims.y + 1), mini(dims.x - 1, diagonal) + 1):
			var v: Vector2i = Vector2i(u, diagonal - u)
			var p: Vector2i = from_view(v)
			var base: Vector2 = _base(v)
			var data: Variant = cells.get(p)
			var tint: Color = Color("1c2936") if (p.x + p.y) % 2 == 0 else Color("202e3d")
			if data == null:
				if export_mode or not show_grid:
					continue
				_mesh_face(_world_diamond(base), tint, Color("354454"), detail)
			elif data.has("parts"):
				for q in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
					_render_part(v * 2 + q, detail, tint)
			else:
				_render_full(v, data, detail)
			var h: int = _height(p)
			var rect: Rect2 = Rect2(base - Vector2(33, 17 + h * STEP_H), Vector2(66, 34 + h * STEP_H))
			bounds = bounds.merge(rect) if has_bounds else rect
			has_bounds = true
	var mesh: ArrayMesh = ArrayMesh.new()
	if not _vertices.is_empty():
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _vertices
		arrays[Mesh.ARRAY_COLOR] = _colors
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_FLAG_USE_2D_VERTICES)
	_bands[band] = mesh
	_band_bounds[band] = bounds
	_dirty_bands.erase(band)
	# The mesh now owns its vertex data; release temporary buffers.
	_vertices = PackedVector2Array()
	_colors = PackedColorArray()

func _draw() -> void:
	if not export_mode:
		draw_rect(Rect2(Vector2.ZERO, size), Color("101722"))
	var detail: bool = show_grid and not export_mode and zoom >= EDGE_ZOOM
	if detail != _cache_detail or show_grid != _cache_grid:
		_bands.clear()
		_band_bounds.clear()
		_dirty_bands.clear()
		_cache_detail = detail
		_cache_grid = show_grid
	var dims: Vector2i = view_dimensions()
	var count: int = ceili(float(dims.x + dims.y - 1) / BAND_DEPTH)
	var origin: Vector2 = _origin()
	var visible_world: Rect2 = Rect2(-origin / zoom, size / zoom).grow(2.0 / zoom)
	var transform: Transform2D = Transform2D(Vector2(zoom, 0), Vector2(0, zoom), origin)
	# Each band is drawn in increasing depth; pan/zoom only change the transform.
	for band in range(count):
		if not _bands.has(band) or _dirty_bands.has(band):
			_build_band(band, detail)
		var mesh: ArrayMesh = _bands[band]
		var bounds: Rect2 = _band_bounds[band]
		if mesh.get_surface_count() > 0 and (export_mode or visible_world.intersects(bounds)):
			draw_mesh(mesh, null, transform)
	# Preview follows the exact quarter footprint, including elevated parts.
	if not export_mode and not camera_mode and _inside_micro(hover_micro):
		if brush_size == 0:
			_preview_part(hover_micro)
		else:
			var offset: int = -floori(float(brush_size - 1) * 0.5)
			for dy in range(offset, offset + brush_size):
				for dx in range(offset, offset + brush_size):
					var p: Vector2i = hover_cell + Vector2i(dx, dy)
					if not _inside(p):
						continue
					if cells.has(p) and cells[p].has("parts"):
						for q in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
							_preview_part(p * 2 + q)
					else:
						_preview_polygon(_diamond(_screen(to_view(p), _height(p))))

func _preview_polygon(top: PackedVector2Array) -> void:
	draw_colored_polygon(top, Color(1, 1, 1, 0.10))
	_outline(top, Color("fce4a1"), 1.6)

func _preview_part(m: Vector2i) -> void:
	var top: PackedVector2Array = _micro_diamond(_micro_base(_micro_to_view(m)) - Vector2(0, _part_height(m) * STEP_H))
	for i in range(top.size()):
		top[i] = _origin() + top[i] * zoom
	_preview_polygon(top)

func pick_at(pos: Vector2) -> Vector2i:
	# Retain the parent-grid narrow search; inspect only the four subcells of candidates.
	var world: Vector2 = (pos - _origin()) / zoom
	var dims: Vector2i = view_dimensions()
	var first: int = maxi(0, ceili((world.y - 16.0) / 16.0))
	var last: int = mini(dims.x + dims.y - 2, floori((world.y + MAX_HEIGHT * STEP_H + 16.0) / 16.0))
	var x_axis: float = world.x / 32.0
	for d in range(last, first - 1, -1):
		var lo: int = maxi(maxi(0, d - dims.y + 1), ceili((d + x_axis - 1.00001) * 0.5))
		var hi: int = mini(mini(dims.x - 1, d), floori((d + x_axis + 1.00001) * 0.5))
		for u in range(hi, lo - 1, -1):
			var v: Vector2i = Vector2i(u, d - u)
			var p: Vector2i = from_view(v)
			if world.y < _base(v).y - 16.0 - _height(p) * STEP_H - 0.0001:
				continue
			for q in [Vector2i(1, 1), Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, 0)]:
				var m: Vector2i = v * 2 + q
				var logical: Vector2i = _micro_from_view(m)
				var h: int = _part_height(logical)
				var delta: Vector2 = world - (_micro_base(m) - Vector2(0, h * STEP_H))
				if absf(delta.x) / 16.0 + absf(delta.y) / 8.0 <= 1.00001:
					return logical
				if h > 0 and absf(delta.x) <= 16.00001:
					var adjacent: Vector2i = Vector2i(1, 0) if delta.x >= 0 else Vector2i(0, 1)
					var neighbor: int = _micro_height_view(m + adjacent)
					if absf(delta.x) < 0.00001:
						neighbor = mini(_micro_height_view(m + Vector2i(1, 0)), _micro_height_view(m + Vector2i(0, 1)))
					var drop: float = (h - neighbor) * STEP_H
					var edge_y: float = 8.0 - absf(delta.x) * 0.5
					if drop > 0.0 and delta.y >= edge_y and delta.y <= edge_y + drop:
						return logical
	return NO_CELL

func _input(event: InputEvent) -> void:
	if export_mode or not is_visible_in_tree():
		return
	# Continue a gesture even if the finger or mouse leaves the canvas.
	if event is InputEventScreenDrag or event is InputEventScreenTouch:
		if _touches.has(event.index):
			_handle_touch(make_input_local(event))
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and (_panning or _dragging):
		if event.device != InputEvent.DEVICE_ID_EMULATION or not _suppress_emulated_mouse:
			_handle_mouse_motion(make_input_local(event))
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and not event.pressed:
		if event.device == InputEvent.DEVICE_ID_EMULATION and _suppress_emulated_mouse:
			_suppress_emulated_mouse = false
			get_viewport().set_input_as_handled()
			return
		if (_panning and event.button_index == _pan_button) or (_dragging and event.button_index == MOUSE_BUTTON_LEFT):
			_panning = false
			_dragging = false
			_last_cell = NO_CELL
			get_viewport().set_input_as_handled()

func _gui_input(event: InputEvent) -> void:
	if export_mode:
		return
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		_suppress_emulated_mouse = true
		_handle_touch(event)
		accept_event()
		return
	# Accept emulated mouse input on devices where only mouse events arrive.
	# Suppress it when native touch has already handled the same gesture.
	if event.device == InputEvent.DEVICE_ID_EMULATION and _suppress_emulated_mouse:
		if event is InputEventMouseButton and not event.pressed:
			_suppress_emulated_mouse = false
		accept_event()
		return
	if event is InputEventMouseButton:
		if event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			set_zoom(zoom * 1.15, event.position)
			accept_event()
			return
		if event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			set_zoom(zoom / 1.15, event.position)
			accept_event()
			return
		if event.button_index == MOUSE_BUTTON_MIDDLE or event.button_index == MOUSE_BUTTON_RIGHT or (camera_mode and event.button_index == MOUSE_BUTTON_LEFT):
			if event.pressed:
				_panning = true
				_pan_button = event.button_index
				_dragging = false
				_set_hover(NO_CELL)
			elif event.button_index == _pan_button:
				_panning = false
			accept_event()
			return
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_dragging = true
				_stroke_saved = false
				_last_cell = NO_CELL
				_apply_at(event.position)
			else:
				_dragging = false
				_last_cell = NO_CELL
			accept_event()
	elif event is InputEventMouseMotion:
		_handle_mouse_motion(event)
		accept_event()

func _handle_mouse_motion(event: InputEventMouseMotion) -> void:
	if _panning:
		if (event.button_mask & (1 << (_pan_button - 1))) == 0:
			_panning = false
		else:
			move_camera(event.relative)
		return
	if camera_mode:
		return
	if _dragging and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		_apply_at(event.position)
	else:
		_dragging = false
		_set_hover(pick_at(event.position))

func _handle_touch(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_touches[event.index] = event.position
			if _touches.size() == 1:
				_dragging = false
				_panning = false
				_touch_camera = camera_mode
				_touch_started = false
				_touch_start = event.position
				_stroke_saved = false
				_last_cell = NO_CELL
			elif _touches.size() >= 2:
				_touch_camera = true
				_last_cell = NO_CELL
				_set_hover(NO_CELL)
		else:
			if not _touches.has(event.index):
				return
			if _touches.size() == 1 and not _touch_camera and not _touch_started and not event.canceled:
				_apply_at(event.position)
			_touches.erase(event.index)
			if _touches.is_empty():
				_last_cell = NO_CELL
				_touch_camera = false
				_touch_started = false
	elif event is InputEventScreenDrag:
		if not _touches.has(event.index):
			return
		if _touches.size() >= 2:
			var ids: Array = _touches.keys()
			var a: Vector2 = _touches[ids[0]]
			var b: Vector2 = _touches[ids[1]]
			var old_center: Vector2 = (a + b) * 0.5
			var old_distance: float = a.distance_to(b)
			_touches[event.index] = event.position
			a = _touches[ids[0]]
			b = _touches[ids[1]]
			var new_center: Vector2 = (a + b) * 0.5
			if old_distance > 1.0:
				set_zoom(zoom * a.distance_to(b) / old_distance, old_center)
			move_camera(new_center - old_center)
		else:
			var old_pos: Vector2 = _touches[event.index]
			_touches[event.index] = event.position
			if _touch_camera or camera_mode:
				move_camera(event.position - old_pos)
			else:
				if not _touch_started and event.position.distance_to(_touch_start) >= 5.0:
					_touch_started = true
					_apply_at(_touch_start)
				if _touch_started:
					_apply_at(event.position)

func _apply_at(pos: Vector2) -> void:
	var micro: Vector2i = pick_at(pos)
	if not _inside_micro(micro):
		_last_cell = NO_CELL
		_set_hover(NO_CELL)
		return
	_set_hover(micro)
	var p: Vector2i = micro if brush_size == 0 else _parent(micro)
	if p == _last_cell:
		return
	var start: Vector2i = p if _last_cell == NO_CELL else _last_cell
	var distance: int = maxi(absi(p.x - start.x), absi(p.y - start.y))
	for i in range(distance + 1):
		var t: float = float(i) / float(maxi(1, distance))
		var q: Vector2i = Vector2i(roundi(lerpf(start.x, p.x, t)), roundi(lerpf(start.y, p.y, t)))
		_apply_brush(q)
	_last_cell = p
	cell_hovered.emit(hover_cell)
	map_changed.emit()
	queue_redraw()

func _edited_part(old: Variant) -> Variant:
	match tool:
		"erase": return null
		"color":
			if old != null:
				return {"color": brush_color, "height": old["height"]}
			return null
		"height":
			if old != null:
				return {"color": old["color"], "height": brush_height}
			return null
	return {"color": brush_color, "height": brush_height}

func _expand_parts(old: Variant) -> Array:
	if old != null and old.has("parts"):
		return old["parts"].duplicate()
	return [old, old, old, old]

func _compact(parts: Array) -> Variant:
	if parts[0] == parts[1] and parts[0] == parts[2] and parts[0] == parts[3]:
		return parts[0]
	return {"parts": parts}

func _commit(p: Vector2i, next: Variant) -> void:
	if cells.get(p) == next:
		return
	_save_stroke()
	if next == null:
		cells.erase(p)
	else:
		cells[p] = next
	_invalidate_cell(p)

func _apply_brush(center: Vector2i) -> void:
	if brush_size == 0:
		if _inside_micro(center):
			var p: Vector2i = _parent(center)
			var parts: Array = _expand_parts(cells.get(p))
			var index: int = _part_index(center)
			parts[index] = _edited_part(parts[index])
			_commit(p, _compact(parts))
		return
	var offset: int = -floori(float(brush_size - 1) * 0.5)
	for dy in range(offset, offset + brush_size):
		for dx in range(offset, offset + brush_size):
			var p: Vector2i = center + Vector2i(dx, dy)
			if not _inside(p):
				continue
			var old: Variant = cells.get(p)
			if old != null and old.has("parts") and tool in ["color", "height"]:
				var parts: Array = _expand_parts(old)
				for i in range(4):
					parts[i] = _edited_part(parts[i])
				_commit(p, _compact(parts))
			else:
				_commit(p, _edited_part(old))

func _snapshot() -> Dictionary:
	return {"width": map_width, "height": map_height, "cells": cells.duplicate()}

func _restore(state: Dictionary) -> void:
	var old_size: Vector2i = Vector2i(map_width, map_height)
	map_width = int(state["width"])
	map_height = int(state["height"])
	cells = state["cells"].duplicate()
	_invalidate_all()
	if old_size != Vector2i(map_width, map_height):
		fit_view()
	hover_cell = NO_CELL
	hover_micro = NO_CELL
	map_changed.emit()
	history_changed.emit()
	queue_redraw()

func _remember() -> void:
	_undo.append(_snapshot())
	if _undo.size() > MAX_HISTORY:
		_undo.pop_front()
	_redo.clear()
	history_changed.emit()

func _save_stroke() -> void:
	if not _stroke_saved:
		_remember()
		_stroke_saved = true

func can_undo() -> bool:
	return not _undo.is_empty()

func can_redo() -> bool:
	return not _redo.is_empty()

func undo() -> void:
	if can_undo():
		_redo.append(_snapshot())
		_restore(_undo.pop_back())

func redo() -> void:
	if can_redo():
		_undo.append(_snapshot())
		_restore(_redo.pop_back())

func clear_map() -> void:
	if cells.is_empty():
		return
	_remember()
	cells.clear()
	_invalidate_all()
	map_changed.emit()
	queue_redraw()

func resize_map(w: int, h: int) -> void:
	w = clampi(w, 1, MAX_GRID)
	h = clampi(h, 1, MAX_GRID)
	if w == map_width and h == map_height:
		return
	_remember()
	map_width = w
	map_height = h
	for p in cells.keys():
		if not _inside(p):
			cells.erase(p)
	_invalidate_all()
	fit_view()
	map_changed.emit()
	queue_redraw()

func set_zoom(new_zoom: float, anchor: Vector2 = Vector2(-1, -1)) -> void:
	if anchor.x < 0:
		anchor = size * 0.5
	var before: Vector2 = (anchor - _origin()) / zoom
	zoom = clampf(new_zoom, 0.025, 4.0)
	pan += anchor - (_origin() + before * zoom)
	queue_redraw()

func fit_view() -> void:
	var bounds: Rect2 = map_bounds(true)
	var available: Vector2 = size - Vector2(54, 54)
	zoom = clampf(minf(available.x / maxf(1, bounds.size.x), available.y / maxf(1, bounds.size.y)), 0.025, 2.0)
	pan = Vector2.ZERO
	pan = size * 0.5 - (_origin() + bounds.get_center() * zoom)
	queue_redraw()

func rotate_view() -> void:
	var world: Vector2 = (size * 0.5 - _origin()) / zoom
	var previous_dims: Vector2i = view_dimensions()
	var view_point: Vector2 = Vector2(world.y / 32.0 + world.x / 64.0, world.y / 32.0 - world.x / 64.0)
	# A clockwise view rotation maps (u, v) to (old_height - 1 - v, u).
	var next_point: Vector2 = Vector2(previous_dims.y - 1 - view_point.y, view_point.x)
	rotation_index = (rotation_index + 1) % 4
	var next_world: Vector2 = Vector2((next_point.x - next_point.y) * 32.0, (next_point.x + next_point.y) * 16.0)
	pan += size * 0.5 - (_origin() + next_world * zoom)
	_invalidate_all()
	_set_hover(NO_CELL)

func map_bounds(include_grid: bool = false) -> Rect2:
	var dims: Vector2i = view_dimensions()
	var has_bounds: bool = include_grid
	var result: Rect2 = Rect2(Vector2(-dims.y * 32.0, -16.0), Vector2((dims.x + dims.y) * 32.0, (dims.x + dims.y) * 16.0)) if include_grid else Rect2()
	for key in cells:
		var p: Vector2i = key
		var base: Vector2 = _base(to_view(p))
		var h: int = _height(p)
		var rect: Rect2 = Rect2(base - Vector2(32, 16 + h * STEP_H), Vector2(64, 32 + h * STEP_H))
		result = result.merge(rect) if has_bounds else rect
		has_bounds = true
	return result if has_bounds else Rect2(-32, -16, 64, 32)

func _serialize_part(record: Variant) -> Variant:
	if record == null:
		return null
	var c: Color = record["color"]
	return {"height": record["height"], "color": "#" + c.to_html(false)}

func serialize_map() -> Dictionary:
	var tiles: Array = []
	for y in range(map_height):
		for x in range(map_width):
			var p: Vector2i = Vector2i(x, y)
			if not cells.has(p):
				continue
			var record: Dictionary = cells[p]
			if record.has("parts"):
				var parts: Array = []
				for part in record["parts"]:
					parts.append(_serialize_part(part))
				tiles.append({"x": x, "y": y, "parts": parts})
			else:
				var full: Dictionary = _serialize_part(record)
				full["x"] = x
				full["y"] = y
				tiles.append(full)
	return {"format": "isometric-tile-studio", "version": 2, "width": map_width, "height": map_height, "tile_width": 64, "tile_height": 32, "height_step": 16, "tiles": tiles}

func _decode_part(item: Variant) -> Variant:
	if not item is Dictionary:
		return null
	var h: int = int(item.get("height", -1))
	var raw: String = str(item.get("color", ""))
	if h < 0 or h > MAX_HEIGHT or not Color.html_is_valid(raw):
		return null
	return {"height": h, "color": Color.html(raw)}

func load_map(data: Variant) -> bool:
	if not data is Dictionary:
		return false
	var version: int = int(data.get("version", 0))
	if data.get("format", "") != "isometric-tile-studio" or version not in [1, 2]:
		return false
	var w: int = int(data.get("width", 0))
	var rows: int = int(data.get("height", 0))
	if w < 1 or w > MAX_GRID or rows < 1 or rows > MAX_GRID or not data.get("tiles", null) is Array:
		return false
	var loaded: Dictionary = {}
	for item in data["tiles"]:
		if not item is Dictionary:
			return false
		var p: Vector2i = Vector2i(int(item.get("x", -1)), int(item.get("y", -1)))
		if p.x < 0 or p.y < 0 or p.x >= w or p.y >= rows:
			return false
		if version == 2 and item.has("parts"):
			if not item["parts"] is Array or item["parts"].size() != 4:
				return false
			var parts: Array = []
			for raw_part in item["parts"]:
				var part: Variant = _decode_part(raw_part)
				if raw_part != null and part == null:
					return false
				parts.append(part)
			var merged: Variant = _compact(parts)
			if merged != null:
				loaded[p] = merged
		else:
			var full: Variant = _decode_part(item)
			if full == null:
				return false
			loaded[p] = full
	_remember()
	map_width = w
	map_height = rows
	cells = loaded
	_set_hover(NO_CELL)
	_invalidate_all()
	fit_view()
	map_changed.emit()
	queue_redraw()
	return true
