extends RefCounted

class_name vWorldGenerator
##Builds worlds from its settings, in one go or on a worker thread
#same seed and settings always give the same world, sync or async


signal stage_started(stage_id: StringName, stage_index: int, stage_count: int) ##during generate_async(), on the main thread
signal generated(grid: vWorldGrid) ##null if it was cancelled or the settings were bad


const VERSION: String = "0.1.0.0" ##matches plugin.cfg, stamped on every world
const CLIMATE_SEED_OFFSET: int = 7919


var settings: vWorldGenSettings = vWorldGenSettings.new()
var last_stage_timings: Dictionary[StringName, float] = {} ##ms per stage of the last run

var _task_id: int = -1 ##running generate_async() task, -1 when idle
var _task_waited_for: bool = false ##waiting on a task twice is an error
#set from the main thread, read by the worker between stages
var _cancel_requested: bool = false
var _cancel_mutex: Mutex = Mutex.new()


#region public APIs
##Builds the whole world in one go, null if the settings are invalid
func generate(world_seed: int) -> vWorldGrid:
	var grid: vWorldGrid = create_grid()
	last_stage_timings.clear()
	
	if grid == null:
		return null
	
	_run_pipeline(grid, world_seed, last_stage_timings, false)
	return grid

##Same as generate() but on a worker thread, false if it couldn't start
##stage_started and generated both fire on the main thread
#bad settings still get a null generated next frame, so awaits don't hang
func generate_async(world_seed: int) -> bool:
	if is_generating():
		push_error("vWorldGenerator is already generating, wait for generated or call cancel() first")
		return false
	
	var grid: vWorldGrid = create_grid()
	
	if grid == null:
		(func() -> void: generated.emit(null)).call_deferred()
		return false
	
	_set_cancel_requested(false)
	_task_id = WorkerThreadPool.add_task(func() -> void: _generate_in_background(grid, world_seed), false, "vWorldGenerator")
	return true

func is_generating() -> bool:
	return _task_id != -1

##Stops the running build after its current stage, generated fires with null
func cancel() -> void:
	_set_cancel_requested(true)

##Blocks until the running build is done, or its current stage after cancel()
#call before quitting mid-build, Godot 4.6 and older crash on exit otherwise
#generated still fires next frame, is_generating() stays true till then
func wait_to_finish() -> void:
	if _task_id == -1 or _task_waited_for:
		return
	
	WorkerThreadPool.wait_for_task_completion(_task_id)
	_task_waited_for = true

##Empty grid with a copy of the settings, null if they're invalid
#copied so later tweaks don't rewrite what the grid was made from
func create_grid() -> vWorldGrid:
	if settings == null:
		push_error("vWorldGenerator needs settings to generate from")
		return null
	
	if not settings.is_valid():
		return null
	
	var grid: vWorldGrid = vWorldGrid.new()
	grid.settings = settings.duplicate()
	grid.generator_version = VERSION
	grid.map_size = Vector2(settings.map_size)
	return grid

##Every stage in run order, each fills in more of the grid
#new stages only go here, generate() and the step preview both walk it
func build_pipeline(grid: vWorldGrid, rng: RandomNumberGenerator, world_seed: int) -> Array[vWorldGenStage]:
	var recipe: vWorldGenSettings = grid.settings if grid.settings != null else settings
	grid.world_seed = world_seed
	
	return [
		vWorldGenStage.new(&"grid", func() -> void:
			vGridBuilder.new().build(grid, recipe.desired_cell_count, recipe.relaxation_iterations, rng)),
		vWorldGenStage.new(&"heightmap", func() -> void:
			vHeightmapGenerator.new().generate(grid, rng, recipe.continent_count, recipe.land_amount, recipe.coastline_roughness)),
		#before features and climate so both see its lakes and filled basins
		vWorldGenStage.new(&"drainage", func() -> void:
			vDepressionResolver.new().resolve(grid)),
		vWorldGenStage.new(&"features", func() -> void:
			vFeatureClassifier.new().classify(grid)),
		vWorldGenStage.new(&"climate", func() -> void:
			vClimateSimulator.new().simulate(grid, recipe.temperature_equator, recipe.temperature_pole, recipe.equator_position,
					recipe.polar_extent, recipe.wind_direction, world_seed + CLIMATE_SEED_OFFSET)),
		vWorldGenStage.new(&"rivers", func() -> void:
			vRiverGenerator.new().generate(grid, recipe.river_flux_threshold)),
		vWorldGenStage.new(&"biomes", func() -> void:
			vBiomeClassifier.new().classify(grid)),
	]

#endregion


#region private methods
#false if a cancel stopped it partway
func _run_pipeline(grid: vWorldGrid, world_seed: int, timings: Dictionary[StringName, float], in_background: bool) -> bool:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = world_seed
	var stages: Array[vWorldGenStage] = build_pipeline(grid, rng, world_seed)
	
	for stage_index: int in stages.size():
		var stage: vWorldGenStage = stages[stage_index]
		
		if in_background:
			if _is_cancel_requested():
				return false
			
			_announce_stage(stage.id, stage_index, stages.size())
		
		var stage_start_usec: int = Time.get_ticks_usec()
		stage.run.call()
		timings[stage.id] = float(Time.get_ticks_usec() - stage_start_usec) / 1000.0
	
	return true

#worker thread, so everything goes back through call_deferred
#the lambdas keep us alive till they've run, even if the game let go
func _generate_in_background(grid: vWorldGrid, world_seed: int) -> void:
	var timings: Dictionary[StringName, float] = {}
	var finished_grid: vWorldGrid = grid if _run_pipeline(grid, world_seed, timings, true) else null
	(func() -> void: _finish_async(finished_grid, timings)).call_deferred()

func _announce_stage(stage_id: StringName, stage_index: int, stage_count: int) -> void:
	(func() -> void: stage_started.emit(stage_id, stage_index, stage_count)).call_deferred()

#main thread, the worker is done or about to be
func _finish_async(grid: vWorldGrid, timings: Dictionary[StringName, float]) -> void:
	if not _task_waited_for:
		WorkerThreadPool.wait_for_task_completion(_task_id)
	
	_task_id = -1
	_task_waited_for = false
	last_stage_timings = timings
	generated.emit(grid)

func _set_cancel_requested(requested: bool) -> void:
	_cancel_mutex.lock()
	_cancel_requested = requested
	_cancel_mutex.unlock()

func _is_cancel_requested() -> bool:
	_cancel_mutex.lock()
	var requested: bool = _cancel_requested
	_cancel_mutex.unlock()
	return requested

#endregion
