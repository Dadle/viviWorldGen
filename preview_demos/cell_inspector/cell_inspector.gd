extends Node2D

##Click a cell to see what the world knows about it
#wheel zooms, middle drag pans, 1-8 layers, R regenerates, N new seed


@onready var world_renderer: vWorldRenderer = $world_renderer
@onready var pick_overlay: cellOverlay = $pick_overlay
@onready var hover_overlay: cellOverlay = $hover_overlay
@onready var camera: Camera2D = $camera
@onready var info_panel: cellInfoPanel = $info_panel


const DEEP_OCEAN_COLOR: Color = Color(0.06, 0.135, 0.225)
const MAP_FRAME_PADDING: float = 1.04 ##around the whole map, 1 = touching the edges
const NO_PICK: Vector2 = Vector2(-1.0, -1.0) ##off the map, so cell_at finds nothing there
const ZOOM_STEP: float = 1.2 ##per wheel notch
const MAX_ZOOM_IN: float = 10.0 ##times the zoom that fits the whole map
const LAYER_KEYS: Dictionary[Key, vRenderLayer.KIND] = {
	KEY_1: vRenderLayer.KIND.STYLIZED,
	KEY_2: vRenderLayer.KIND.DEFAULT,
	KEY_3: vRenderLayer.KIND.HEIGHT,
	KEY_4: vRenderLayer.KIND.BIOME,
	KEY_5: vRenderLayer.KIND.TEMPERATURE,
	KEY_6: vRenderLayer.KIND.PRECIPITATION,
	KEY_7: vRenderLayer.KIND.CELLS,
	KEY_8: vRenderLayer.KIND.FEATURES,
}


#copied onto the generator each run, the rest stay at their defaults
@export var world_seed: int = 1
@export var map_size: Vector2i = Vector2i(1600, 900)
@export var desired_cell_count: int = 12000
@export var active_layer: vRenderLayer.KIND = vRenderLayer.KIND.STYLIZED

var _grid: vWorldGrid = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _generate_queued: bool = false
var _fit_zoom: float = 1.0
var _panning: bool = false
var _hovered_cell: int = -1
#a map spot and not a cell id, so the pick survives regenerating
var _picked_position: Vector2 = NO_PICK


#region setup & init
func _ready() -> void:
	RenderingServer.set_default_clear_color(DEEP_OCEAN_COLOR)
	get_viewport().size_changed.connect(_frame_map)
	_frame_map()
	generate()

#endregion


#region public APIs
func generate() -> void:
	var generator: vWorldGenerator = vWorldGenerator.new()
	generator.settings.map_size = map_size
	generator.settings.desired_cell_count = desired_cell_count
	_grid = generator.generate(world_seed)
	info_panel.show_seed(world_seed)
	_hover(NO_PICK)
	
	if _grid != null:
		world_renderer.render_grid(_grid, active_layer)
	
	_pick(_picked_position)

func set_active_layer(layer: vRenderLayer.KIND) -> void:
	active_layer = layer
	
	if _grid != null:
		world_renderer.render_grid(_grid, active_layer)

#endregion


#region input handling
#hover goes through _input or the panel swallows the motion
func _input(event: InputEvent) -> void:
	if not (event is InputEventMouseMotion):
		return
	
	var motion_event: InputEventMouseMotion = event
	_hover(NO_PICK if info_panel.covers(motion_event.position) else _map_position(motion_event))

#clicks, drags and keys come after the panel has had its turn
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		_handle_mouse_button(event as InputEventMouseButton)
	
	elif event is InputEventMouseMotion and _panning:
		var motion_event: InputEventMouseMotion = event
		camera.position -= motion_event.relative / camera.zoom.x
	
	elif event is InputEventKey:
		_handle_key(event as InputEventKey)

func _handle_mouse_button(button_event: InputEventMouseButton) -> void:
	if button_event.button_index == MOUSE_BUTTON_MIDDLE:
		_panning = button_event.pressed
		return
	
	if not button_event.pressed:
		return
	
	match button_event.button_index:
		MOUSE_BUTTON_LEFT:
			_pick(_map_position(button_event))
		MOUSE_BUTTON_RIGHT:
			_pick(NO_PICK)
		MOUSE_BUTTON_WHEEL_UP:
			_zoom_at(button_event.position, ZOOM_STEP)
		MOUSE_BUTTON_WHEEL_DOWN:
			_zoom_at(button_event.position, 1.0 / ZOOM_STEP)

func _handle_key(key_event: InputEventKey) -> void:
	if not key_event.pressed or key_event.echo:
		return
	
	if LAYER_KEYS.has(key_event.keycode):
		set_active_layer(LAYER_KEYS[key_event.keycode])
	
	elif key_event.keycode == KEY_R:
		_generate_after_next_frame()
	
	elif key_event.keycode == KEY_N:
		world_seed = _rng.randi()
		_generate_after_next_frame()

#endregion


#region private methods
#the grid works in the same space the renderer draws in
func _map_position(mouse_event: InputEventMouse) -> Vector2:
	var local_event: InputEventMouse = world_renderer.make_input_local(mouse_event)
	return local_event.position

func _hover(map_position: Vector2) -> void:
	var cell: int = _grid.cell_at(map_position) if _grid != null else -1
	
	if cell == _hovered_cell:
		return
	
	_hovered_cell = cell
	hover_overlay.show_cell(_grid, cell)

func _pick(map_position: Vector2) -> void:
	_picked_position = map_position
	var cell: int = _grid.cell_at(map_position) if _grid != null else -1
	pick_overlay.show_cell(_grid, cell)
	info_panel.show_cell(_grid, cell)

#generate() blocks, so we let one frame show the generating note first
func _generate_after_next_frame() -> void:
	if _generate_queued:
		return
	
	_generate_queued = true
	info_panel.show_generating()
	await RenderingServer.frame_post_draw
	_generate_queued = false
	generate()

#fit the whole map in the space the panel leaves free
func _frame_map() -> void:
	var covered_width: float = info_panel.covered_width()
	var viewport_size: Vector2 = get_viewport_rect().size
	var free_size: Vector2 = Vector2(maxf(viewport_size.x - covered_width, 1.0), viewport_size.y)
	_fit_zoom = minf(free_size.x / (map_size.x * MAP_FRAME_PADDING), free_size.y / (map_size.y * MAP_FRAME_PADDING))
	camera.zoom = Vector2(_fit_zoom, _fit_zoom)
	#shift right by half the panel so the map centers in the free space
	camera.position = Vector2(map_size) * 0.5 + Vector2(covered_width * 0.5 / _fit_zoom, 0.0)

#the map spot under the mouse stays under it
func _zoom_at(screen_position: Vector2, zoom_factor: float) -> void:
	var new_zoom: float = clampf(camera.zoom.x * zoom_factor, _fit_zoom, _fit_zoom * MAX_ZOOM_IN)
	
	if is_equal_approx(new_zoom, _fit_zoom):
		_frame_map()
		return
	
	var from_screen_center: Vector2 = screen_position - get_viewport_rect().size * 0.5
	var map_point: Vector2 = camera.position + from_screen_center / camera.zoom.x
	camera.zoom = Vector2(new_zoom, new_zoom)
	camera.position = map_point - from_screen_center / new_zoom

#endregion
