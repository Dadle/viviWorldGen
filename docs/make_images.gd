extends SceneTree
##Draws the README's pictures with the addon itself, so they show real output
#needs a window for the gpu, so not headless: godot --path . --script res://docs/make_images.gd
#docs/.gdignore keeps Godot from importing the pictures, the script still runs from here


const OUT_DIR: String = "res://docs/images"
const RENDERER_SCENE: String = "res://addons/viviWorldGen/src/render/world_renderer.tscn"
const MAP_SIZE: Vector2i = Vector2i(1600, 900) ##the default map, drawn at the top left of the window
const FULL_WIDTH: int = 1600
const TILE_WIDTH: int = 800
const WEBP_QUALITY: float = 0.86
const SETTLE_FRAMES: int = 3 ##frames to wait so the gpu has drawn the new mesh

const HERO_SEED: int = 11 ##default settings otherwise, it's what a new user gets
const CELLS_ZOOM: float = 4.0 ##the bare grid, close enough to see the cells


var _renderer: vWorldRenderer = null


#region setup & init
func _initialize() -> void:
	_run.call_deferred()

#endregion


#region private methods
func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	_renderer = load(RENDERER_SCENE).instantiate()
	root.add_child(_renderer)
	
	await _hero_and_stages()
	await _gallery()
	await _detail()
	
	print("pictures written to ", ProjectSettings.globalize_path(OUT_DIR))
	quit()

#the default world, finished, then as it looks after each stage
func _hero_and_stages() -> void:
	var generator: vWorldGenerator = vWorldGenerator.new()
	var grid: vWorldGrid = generator.create_grid()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = HERO_SEED
	var stage_layers: Dictionary[StringName, Array] = {
		&"heightmap": [["2_height", vRenderLayer.KIND.HEIGHT]],
		&"features": [["3_features", vRenderLayer.KIND.FEATURES]],
		&"climate": [["4_temperature", vRenderLayer.KIND.TEMPERATURE], ["5_precipitation", vRenderLayer.KIND.PRECIPITATION]],
		&"biomes": [["6_biomes", vRenderLayer.KIND.BIOME]],
	}
	
	for stage: vWorldGenStage in generator.build_pipeline(grid, rng, HERO_SEED):
		stage.run.call()
		
		if stage.id == &"grid":
			_set_view(CELLS_ZOOM, Vector2(MAP_SIZE) * 0.5)
			await _shoot(grid, vRenderLayer.KIND.CELLS, "stage_1_cells", TILE_WIDTH)
			_set_view(1.0, Vector2(MAP_SIZE) * 0.5)
		
		for shot: Array in stage_layers.get(stage.id, []):
			await _shoot(grid, shot[1], "stage_" + shot[0], TILE_WIDTH)
	
	await _shoot(grid, vRenderLayer.KIND.STYLIZED, "hero", FULL_WIDTH)

func _gallery() -> void:
	var continents: vWorldGenSettings = load("res://addons/viviWorldGen/presets/continents.tres").duplicate()
	await _shoot(_generate(continents, 5), vRenderLayer.KIND.STYLIZED, "gallery_continents", TILE_WIDTH)
	
	var islands: vWorldGenSettings = vWorldGenSettings.new()
	islands.continent_count = 8
	islands.land_amount = 0.45
	await _shoot(_generate(islands, 9), vRenderLayer.KIND.STYLIZED, "gallery_islands", TILE_WIDTH)
	
	#equator off the bottom edge and a freezing pole, ice up top and forest further south
	var cold: vWorldGenSettings = vWorldGenSettings.new()
	cold.temperature_pole = -22.0
	cold.temperature_equator = 22.0
	await _shoot(_generate(cold, 58), vRenderLayer.KIND.STYLIZED, "gallery_cold", TILE_WIDTH)

#a close look at coasts and rivers on a fine grid
func _detail() -> void:
	var fine: vWorldGenSettings = vWorldGenSettings.new()
	fine.desired_cell_count = 48000
	var grid: vWorldGrid = _generate(fine, HERO_SEED)
	_renderer.render_grid(grid, vRenderLayer.KIND.STYLIZED)
	_set_view(2.5, _busiest_river_mouth(grid))
	await _save_screen("detail", TILE_WIDTH)
	_set_view(1.0, Vector2(MAP_SIZE) * 0.5)

#zoomed in around focus, which lands in the middle of the picture
func _set_view(zoom: float, focus: Vector2) -> void:
	_renderer.scale = Vector2(zoom, zoom)
	_renderer.position = Vector2(MAP_SIZE) * 0.5 - focus * zoom

func _shoot(grid: vWorldGrid, layer: vRenderLayer.KIND, file_name: String, width: int) -> void:
	_renderer.render_grid(grid, layer)
	await _save_screen(file_name, width)

func _save_screen(file_name: String, width: int) -> void:
	for frame: int in SETTLE_FRAMES:
		await process_frame
	
	var image: Image = root.get_texture().get_image().get_region(Rect2i(Vector2i.ZERO, MAP_SIZE))
	
	if width != MAP_SIZE.x:
		image.resize(width, roundi(float(MAP_SIZE.y) * width / MAP_SIZE.x), Image.INTERPOLATE_LANCZOS)
	
	var path: String = OUT_DIR.path_join(file_name + ".webp")
	image.save_webp(path, true, WEBP_QUALITY)
	print("  ", path)

func _generate(settings: vWorldGenSettings, world_seed: int) -> vWorldGrid:
	var generator: vWorldGenerator = vWorldGenerator.new()
	generator.settings = settings
	return generator.generate(world_seed)

#where the river carrying the most water reaches the sea, kept away from the map edge
func _busiest_river_mouth(grid: vWorldGrid) -> Vector2:
	var best: Vector2 = Vector2(MAP_SIZE) * 0.5
	var best_flux: float = -1.0
	var margin: Vector2 = Vector2(MAP_SIZE) * 0.2
	var inner: Rect2 = Rect2(margin, Vector2(MAP_SIZE) - margin * 2.0)
	
	for river: vWorldRiver in grid.rivers:
		var last: int = river.cell_path[river.cell_path.size() - 1]
		var before: int = river.cell_path[river.cell_path.size() - 2]
		
		if grid.is_lake(last) or not inner.has_point(grid.points[last]) or grid.flux[before] <= best_flux:
			continue
		
		best_flux = grid.flux[before]
		best = grid.points[last]
	
	return best

#endregion
