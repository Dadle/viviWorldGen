extends Node2D

##Plays the pipeline one stage at a time, pausing on each
#holds on the finished map until N rolls a new seed or R replays it


@onready var world_renderer: vWorldRenderer = $world_renderer
@onready var camera: Camera2D = $camera
@onready var caption_box: PanelContainer = $caption_layer/caption_box
@onready var caption: Label = $caption_layer/caption_box/caption
@onready var prompt_list: VBoxContainer = $caption_layer/prompt_list


const DEEP_OCEAN_COLOR: Color = Color(0.06, 0.135, 0.225)
#how each stage of the pipeline gets shown, %d is the cell count
#stages left out still run, drainage lakes show up in the features beat
const STAGE_BEATS: Dictionary[StringName, Dictionary] = {
	&"grid": {"caption": "%d voronoi cells", "layer": vRenderLayer.KIND.CELLS},
	&"heightmap": {"caption": "heightmap", "layer": vRenderLayer.KIND.HEIGHT},
	&"features": {"caption": "coastlines, islands, lakes", "layer": vRenderLayer.KIND.FEATURES},
	&"climate": {"caption": "climate - warm equator, cold poles and peaks", "layer": vRenderLayer.KIND.TEMPERATURE},
	&"rivers": {"caption": "rivers", "layer": vRenderLayer.KIND.HEIGHT},
	&"biomes": {"caption": "biomes", "layer": vRenderLayer.KIND.BIOME},
}
#a second look at a stage, climate does rain in the same pass as temperature
const FOLLOW_UP_BEATS: Dictionary[StringName, Dictionary] = {
	&"climate": {"caption": "precipitation", "layer": vRenderLayer.KIND.PRECIPITATION},
}


#copied onto the generator each run, same knobs as the settings preview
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
@export var step_seconds: float = 1.4
@export var prompt_delay_seconds: float = 3.0 ##after the stylized map shows up

var _grid: vWorldGrid = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _run_id: int = 0


#region setup & init
func _ready() -> void:
	RenderingServer.set_default_clear_color(DEEP_OCEAN_COLOR)
	_fit_map_camera()
	_start_run()

func _fit_map_camera() -> void:
	camera.position = Vector2(map_size) * 0.5
	var viewport_size: Vector2 = get_viewport_rect().size
	var fit_zoom: float = minf(viewport_size.x / float(map_size.x), viewport_size.y / float(map_size.y))
	camera.zoom = Vector2(fit_zoom, fit_zoom)

#endregion


#region input handling
func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	
	var key_event: InputEventKey = event
	
	if not key_event.pressed or key_event.echo:
		return
	
	match key_event.keycode:
		KEY_N:
			world_seed = _rng.randi()
			_start_run()
		KEY_R:
			_start_run()

#endregion


#region private methods
func _start_run() -> void:
	_run_id += 1
	prompt_list.hide()
	_play(_run_id)

#walks the same stage list as generate(), pausing on the beats
#the list comes from the addon, so only the beats live here
func _play(run_id: int) -> void:
	_rng.seed = world_seed
	var generator: vWorldGenerator = _make_generator()
	_grid = generator.create_grid()
	
	if _grid == null:
		return #the generator already said what's wrong
	
	for stage: vWorldGenStage in generator.build_pipeline(_grid, _rng, world_seed):
		stage.run.call()
		
		if not STAGE_BEATS.has(stage.id):
			continue
		
		var beat: Dictionary = STAGE_BEATS[stage.id]
		
		if not await _show(run_id, _format_caption(beat["caption"]), beat["layer"]):
			return
		
		if FOLLOW_UP_BEATS.has(stage.id):
			var follow_up: Dictionary = FOLLOW_UP_BEATS[stage.id]
			
			if not await _show(run_id, follow_up["caption"], follow_up["layer"]):
				return
	
	#finished map stays up until N or R
	world_renderer.render_grid(_grid, vRenderLayer.KIND.STYLIZED)
	_set_caption("stylized")
	await get_tree().create_timer(prompt_delay_seconds).timeout
	
	if run_id == _run_id:
		prompt_list.show()

func _make_generator() -> vWorldGenerator:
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
	return generator

#draw, caption, wait, false if N or R started a newer run meanwhile
#so the stale run stops and doesn't fight the new one
func _show(run_id: int, caption_text: String, layer: vRenderLayer.KIND) -> bool:
	world_renderer.render_grid(_grid, layer)
	_set_caption(caption_text)
	await get_tree().create_timer(step_seconds).timeout
	return run_id == _run_id

#the box only ever grows, so we shrink it to the new text each time
func _set_caption(caption_text: String) -> void:
	caption.text = caption_text
	caption_box.visible = not caption_text.is_empty()
	caption_box.reset_size()

#endregion


#region helpers
func _format_caption(template: String) -> String:
	if template.contains("%d"):
		return template % _grid.cell_count
	
	return template

#endregion
