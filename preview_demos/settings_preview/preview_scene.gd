extends Node2D

##Settings preview, generates a world from the knobs below and draws it
#1-8 switch layers, R regenerates, N rolls a new seed


@onready var world_renderer: vWorldRenderer = $world_renderer
@onready var camera: Camera2D = $camera
@onready var settings_menu: settingsMenu = $settings_menu


const LAND_FRAME_PADDING: float = 1.18 ##around the land when framing it, 1 = the land touches the screen edges
#deepest drawn ocean, so the map edge blends into the background
const DEEP_OCEAN_COLOR: Color = Color(0.06, 0.135, 0.225)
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


#copied onto the generator each run, the sliders write into these by name
@export var world_seed: int = 1
@export var map_size: Vector2i = Vector2i(1600, 900)
@export var desired_cell_count: int = 12000
@export var relaxation_iterations: int = 0
@export var continent_count: int = 1
@export var land_amount: float = 0.64
@export var coastline_roughness: float = 0.25
@export var temperature_equator: float = 28.0
@export var temperature_pole: float = 6.0
@export var equator_position: float = 1.0
@export var polar_extent: float = 1.0
@export var wind_direction: Vector2 = Vector2(1.0, 0.15)
@export var river_flux_threshold: float = 10.0
@export var active_layer: vRenderLayer.KIND = vRenderLayer.KIND.STYLIZED
@export var print_stats: bool = true

#the wind slider works in degrees, clockwise from east since y points down
var wind_angle: float:
	get:
		return fposmod(rad_to_deg(wind_direction.angle()), 360.0)
	set(value):
		wind_direction = Vector2.from_angle(deg_to_rad(value))

var _grid: vWorldGrid = null
#picked once per world, dragging the menu edge reframes every step
var _view_rect: Rect2 = Rect2()
var _view_padding: float = 1.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _generate_queued: bool = false
var _camera_tween: Tween = null


#region setup & init
func _ready() -> void:
	RenderingServer.set_default_clear_color(DEEP_OCEAN_COLOR)
	settings_menu.setup(self)
	settings_menu.show_seed(world_seed)
	settings_menu.show_layer(active_layer)
	settings_menu.setting_committed.connect(_on_setting_committed)
	settings_menu.seed_committed.connect(_on_seed_committed)
	settings_menu.new_seed_requested.connect(_roll_new_seed)
	settings_menu.regenerate_requested.connect(_generate_after_next_frame)
	settings_menu.layer_selected.connect(set_active_layer)
	settings_menu.covered_width_changed.connect(_frame_view)
	generate()

#endregion


#region public APIs
func generate() -> void:
	var generator: vWorldGenerator = vWorldGenerator.new()
	generator.settings.map_size = map_size
	generator.settings.desired_cell_count = desired_cell_count
	generator.settings.relaxation_iterations = relaxation_iterations
	generator.settings.continent_count = continent_count
	generator.settings.land_amount = land_amount
	generator.settings.coastline_roughness = coastline_roughness
	generator.settings.temperature_equator = temperature_equator
	generator.settings.temperature_pole = temperature_pole
	generator.settings.equator_position = equator_position
	generator.settings.polar_extent = polar_extent
	generator.settings.wind_direction = wind_direction
	generator.settings.river_flux_threshold = river_flux_threshold
	
	_grid = generator.generate(world_seed)
	
	if _grid == null:
		settings_menu.show_stats("")
		return #the generator already said what's wrong
	
	world_renderer.render_grid(_grid, active_layer)
	_pick_view_rect()
	_frame_view()
	_refresh_readouts()

func set_active_layer(layer: vRenderLayer.KIND) -> void:
	active_layer = layer
	settings_menu.show_layer(layer)
	
	if _grid != null:
		world_renderer.render_grid(_grid, active_layer)
		_refresh_readouts()

#endregion


#region input handling
func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	
	var key_event: InputEventKey = event
	
	if not key_event.pressed or key_event.echo:
		return
	
	if LAYER_KEYS.has(key_event.keycode):
		set_active_layer(LAYER_KEYS[key_event.keycode])
	
	elif key_event.keycode == KEY_R:
		_generate_after_next_frame()
	
	elif key_event.keycode == KEY_N:
		_roll_new_seed()

#endregion


#region signal handling
#the sliders hand over floats, the whole-number settings want them rounded back
func _on_setting_committed(setting_name: StringName, value: float) -> void:
	var current_value: Variant = get(setting_name)
	
	if current_value is int:
		set(setting_name, roundi(value))
	
	else:
		set(setting_name, value)
	
	_generate_after_next_frame()

func _on_seed_committed(new_seed: int) -> void:
	world_seed = new_seed
	_generate_after_next_frame()

#endregion


#region private methods
func _roll_new_seed() -> void:
	world_seed = _rng.randi()
	settings_menu.show_seed(world_seed)
	_generate_after_next_frame()

#generate() blocks, so we let one frame show the generating note first
#requests while one is queued just join it
func _generate_after_next_frame() -> void:
	if _generate_queued:
		return
	
	_generate_queued = true
	settings_menu.show_generating()
	await RenderingServer.frame_post_draw
	_generate_queued = false
	generate()

func _refresh_readouts() -> void:
	var stats_text: String = _build_stats_text()
	
	if print_stats:
		print(stats_text)
	
	settings_menu.show_stats(stats_text)

#frame the world in the space the menu leaves free
func _frame_view(slide_seconds: float = 0.0) -> void:
	if _grid == null:
		return
	
	_frame_rect(_view_rect, _view_padding, slide_seconds)

#the continent_count largest landmasses, the whole map if there's no land
#stray islets are left out so they don't pull the frame wide
#the cell loop is too slow to redo on every drag step
func _pick_view_rect() -> void:
	var framed_islands: Array[vWorldFeature] = _largest_islands(continent_count)
	
	if framed_islands.is_empty():
		_view_rect = Rect2(Vector2.ZERO, Vector2(map_size))
		_view_padding = 1.0
		return
	
	var min_point: Vector2 = Vector2(INF, INF)
	var max_point: Vector2 = Vector2(-INF, -INF)
	
	for island: vWorldFeature in framed_islands:
		for cell: int in island.cells:
			min_point = min_point.min(_grid.points[cell])
			max_point = max_point.max(_grid.points[cell])
	
	_view_rect = Rect2(min_point, max_point - min_point)
	_view_padding = LAND_FRAME_PADDING

#the whole map, for full-map screenshots
func _fit_camera() -> void:
	_frame_rect(Rect2(Vector2.ZERO, Vector2(map_size)), 1.0, 0.0)

func _frame_rect(world_rect: Rect2, padding: float, slide_seconds: float) -> void:
	var covered_width: float = settings_menu.covered_width()
	var viewport_size: Vector2 = get_viewport_rect().size
	var free_size: Vector2 = Vector2(maxf(viewport_size.x - covered_width, 1.0), viewport_size.y)
	var fit_zoom: float = minf(free_size.x / maxf(world_rect.size.x * padding, 1.0), free_size.y / maxf(world_rect.size.y * padding, 1.0))
	#shift left by half the menu so the rect centers in the free space
	var target_position: Vector2 = world_rect.get_center() - Vector2(covered_width * 0.5 / fit_zoom, 0.0)
	
	if _camera_tween != null:
		_camera_tween.kill()
	
	if slide_seconds <= 0.0:
		camera.position = target_position
		camera.zoom = Vector2(fit_zoom, fit_zoom)
		return
	
	#slides along with the drawer
	_camera_tween = create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_camera_tween.tween_property(camera, "position", target_position, slide_seconds)
	_camera_tween.tween_property(camera, "zoom", Vector2(fit_zoom, fit_zoom), slide_seconds)

#biggest first, fewer than count when the world has fewer landmasses
func _largest_islands(count: int) -> Array[vWorldFeature]:
	var islands: Array[vWorldFeature] = []
	
	for feature: vWorldFeature in _grid.features:
		if feature.type == vFeatureType.KIND.ISLAND:
			islands.append(feature)
	
	islands.sort_custom(func(first: vWorldFeature, second: vWorldFeature) -> bool: return first.cells.size() > second.cells.size())
	return islands.slice(0, maxi(count, 1))

func _build_stats_text() -> String:
	var interior_cells: int = 0
	var land_cells: int = 0
	var min_height: float = 1000.0
	var max_height: float = -1000.0
	var min_temperature: float = 1000.0
	var max_temperature: float = -1000.0
	var max_precipitation: float = 0.0
	var river_cell_total: int = 0
	
	for cell: int in _grid.cell_count:
		if _grid.is_border_cell[cell] == 1:
			continue
		
		interior_cells += 1
		
		if _grid.is_land(cell):
			land_cells += 1
		
		min_height = minf(min_height, _grid.height[cell])
		max_height = maxf(max_height, _grid.height[cell])
		min_temperature = minf(min_temperature, _grid.temperature[cell])
		max_temperature = maxf(max_temperature, _grid.temperature[cell])
		max_precipitation = maxf(max_precipitation, _grid.precipitation[cell])
		
		if _grid.river_id[cell] != -1:
			river_cell_total += 1
	
	var land_fraction: float = float(land_cells) / float(maxi(interior_cells, 1))
	var classifier: vFeatureClassifier = vFeatureClassifier.new()
	var island_count: int = classifier.count_features_of_type(_grid, vFeatureType.KIND.ISLAND)
	var lake_count: int = classifier.count_features_of_type(_grid, vFeatureType.KIND.LAKE)
	
	var lines: Array[String] = []
	lines.append("[worldgen] seed=%d cells=%d land=%.1f%% height=[%.1f..%.1f]" % [world_seed, _grid.cell_count, land_fraction * 100.0, min_height, max_height])
	lines.append("islands=%d lakes=%d rivers=%d (%d river cells)" % [island_count, lake_count, _grid.rivers.size(), river_cell_total])
	lines.append("temp=[%.1f..%.1f]C maxPrecip=%.1f" % [min_temperature, max_temperature, max_precipitation])
	lines.append("biomes: " + _build_biome_summary())
	return "\n".join(lines)

#land cells per biome, in the order the biomes first show up
func _build_biome_summary() -> String:
	var biome_counts: Dictionary[int, int] = {}
	
	for cell: int in _grid.cell_count:
		if _grid.is_border_cell[cell] == 1 or _grid.is_water(cell):
			continue
		
		var biome: int = _grid.biome_id[cell]
		biome_counts[biome] = biome_counts.get(biome, 0) + 1
	
	var summary: String = ""
	
	for biome: int in biome_counts:
		summary += "%s:%d  " % [vBiomeType.display_name(biome), biome_counts[biome]]
	
	return summary

#endregion
