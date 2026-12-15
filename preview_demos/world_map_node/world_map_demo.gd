extends Node2D

##Quick test of the vWorldMap node, frames keep coming while it builds
#N new seed, R rebuild, 1-8 layers, S saves the world and L loads it back


@onready var world_map: vWorldMap = $world_map
@onready var camera: Camera2D = $camera
@onready var status_label: Label = $ui/status_panel/status_label


const DEEP_OCEAN_COLOR: Color = Color(0.06, 0.135, 0.225)
const MAP_FRAME_PADDING: float = 1.04 ##around the whole map, 1 = touching the edges
const SAVE_PATH: String = "user://world_map_demo.vworld"
const KEYS_HELP: String = "N new seed, R rebuild, S save, L load, 1-8 layers"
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

var _build_start_msec: int = 0
var _stage_text: String = ""
var _is_building: bool = false ##our own flag, a build L cancelled still runs out its stage


#region setup & init
func _ready() -> void:
	RenderingServer.set_default_clear_color(DEEP_OCEAN_COLOR)
	world_map.stage_started.connect(_on_stage_started)
	world_map.generated.connect(_on_generated)
	get_viewport().size_changed.connect(_frame_map)
	_frame_map()
	#the map's _ready already started a build, children ready first
	_build_start_msec = Time.get_ticks_msec()
	_is_building = world_map.is_generating()

#endregion


#region frame update
func _process(_delta: float) -> void:
	if _is_building:
		status_label.text = "%s, %.1f s" % [_stage_text, float(Time.get_ticks_msec() - _build_start_msec) / 1000.0]

#endregion


#region input handling
func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	
	var key_event: InputEventKey = event
	
	if not key_event.pressed or key_event.echo:
		return
	
	if LAYER_KEYS.has(key_event.keycode):
		world_map.layer = LAYER_KEYS[key_event.keycode]
	
	elif key_event.keycode == KEY_N:
		_start_build()
		world_map.generate_new_seed()
	
	elif key_event.keycode == KEY_R:
		_start_build()
		world_map.generate()
	
	elif key_event.keycode == KEY_S:
		_save_world()
	
	elif key_event.keycode == KEY_L:
		_load_world()

#endregion


#region signal handling
func _on_stage_started(stage_id: StringName, stage_index: int, stage_count: int) -> void:
	_stage_text = "building %s (%d of %d)" % [stage_id, stage_index + 1, stage_count]

func _on_generated(grid: vWorldGrid) -> void:
	_is_building = false
	
	#null when L cut the build short, the loaded world stays up
	if grid == null:
		return
	
	var build_seconds: float = float(Time.get_ticks_msec() - _build_start_msec) / 1000.0
	status_label.text = "seed %d, built in %.2f s\n%s" % [grid.world_seed, build_seconds, KEYS_HELP]
	_frame_map()

#endregion


#region private methods
func _start_build() -> void:
	_build_start_msec = Time.get_ticks_msec()
	_is_building = true

func _save_world() -> void:
	var error: Error = world_map.save_world(SAVE_PATH)
	
	if error != OK:
		status_label.text = "couldn't save, %s\n%s" % [error_string(error), KEYS_HELP]
		return
	
	status_label.text = "saved seed %d to %s\n%s" % [world_map.grid.world_seed, ProjectSettings.globalize_path(SAVE_PATH), KEYS_HELP]

#CACHE_MODE_IGNORE so a world saved over the old file shows up
func _load_world() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		status_label.text = "nothing saved yet, S saves the world on show\n" + KEYS_HELP
		return
	
	var load_start_usec: int = Time.get_ticks_usec()
	var loaded: vWorldGrid = ResourceLoader.load(SAVE_PATH, "", ResourceLoader.CACHE_MODE_IGNORE) as vWorldGrid
	
	if loaded == null:
		status_label.text = "couldn't load %s\n%s" % [SAVE_PATH, KEYS_HELP]
		return
	
	var load_msec: float = float(Time.get_ticks_usec() - load_start_usec) / 1000.0
	_is_building = false
	world_map.show_world(loaded)
	status_label.text = "loaded seed %d in %.0f ms\n%s" % [loaded.world_seed, load_msec, KEYS_HELP]
	_frame_map()

func _frame_map() -> void:
	var map_size: Vector2 = _map_size()
	var viewport_size: Vector2 = get_viewport_rect().size
	var fit_zoom: float = minf(viewport_size.x / (map_size.x * MAP_FRAME_PADDING), viewport_size.y / (map_size.y * MAP_FRAME_PADDING))
	camera.zoom = Vector2(fit_zoom, fit_zoom)
	camera.position = map_size * 0.5

#settings' size until the first world is in, so the camera's already in place
func _map_size() -> Vector2:
	if world_map.grid != null:
		return world_map.grid.map_size
	
	var settings: vWorldGenSettings = world_map.settings if world_map.settings != null else vWorldGenSettings.new()
	return Vector2(settings.map_size)

#endregion
