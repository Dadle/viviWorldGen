@tool
extends Node2D

class_name vWorldMap
##Drop-in node that builds a world off the main thread and draws it
#without a world_renderer child it just builds the data


signal stage_started(stage_id: StringName, stage_index: int, stage_count: int) ##while a world is being built, for progress bars
signal generated(grid: vWorldGrid) ##new world once it's drawn, null if none came out


#what happens to the world a running build hands over
enum WHEN_BUILT {
	SHOW,
	DROP, ##show_world() came in mid-build, keep what it showed
	BUILD_AGAIN, ##generate() came in mid-build, start over with the new settings
}


@onready var world_renderer: vWorldRenderer = get_node_or_null(^"world_renderer") as vWorldRenderer


@export var settings: vWorldGenSettings ##the defaults when empty
@export var world_seed: int = 1
@export var layer: vRenderLayer.KIND = vRenderLayer.KIND.STYLIZED:
	set(value):
		layer = value
		_draw_world()
@export var generate_on_ready: bool = true
@export_tool_button("Generate") var generate_button: Callable = generate
@export_tool_button("New seed") var new_seed_button: Callable = generate_new_seed
@export_group("Saving")
@export var saved_world: vWorldGrid: ##shown instead of building one, a new build clears it
	set(value):
		saved_world = value
		
		if value != null and is_node_ready():
			show_world(value)
@export_custom(PROPERTY_HINT_SAVE_FILE, "*.vworld") var save_path: String = "" ##for Save world
@export_tool_button("Save world") var save_button: Callable = _save_from_inspector

var grid: vWorldGrid = null ##the world on show, null until there is one

var _generator: vWorldGenerator = vWorldGenerator.new()
var _when_built: WHEN_BUILT = WHEN_BUILT.SHOW


#region setup & init
func _init() -> void:
	_generator.stage_started.connect(_on_stage_started)
	_generator.generated.connect(_on_generated)

func _ready() -> void:
	if saved_world != null:
		show_world(saved_world)
	
	elif generate_on_ready:
		generate()

#wait out the current stage, on 4.6 and older quitting mid-build crashes otherwise
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_generator.cancel()
		_generator.wait_to_finish()

#endregion


#region public APIs
##Builds a world from settings and world_seed off the main thread
##false if it can't start, generated then fires with null
#mid-build it cancels and starts over with the new settings
#drops saved_world, or the editor and the game would show different worlds
func generate() -> bool:
	if saved_world != null:
		saved_world = null
		_mark_scene_unsaved()
	
	if _generator.is_generating():
		_when_built = WHEN_BUILT.BUILD_AGAIN
		_generator.cancel()
		return true
	
	_generator.settings = settings if settings != null else vWorldGenSettings.new()
	return _generator.generate_async(world_seed)

##generate() with a random seed
func generate_new_seed() -> bool:
	world_seed = randi()
	_mark_scene_unsaved()
	return generate()

func is_generating() -> bool:
	return _generator.is_generating()

##Shows a world right away, like one load() read from a .vworld file
#cancels a running build so it can't land on top, its generated gets null
func show_world(world: vWorldGrid) -> void:
	if world == null or world.cell_count == 0:
		push_error("show_world() got an empty world")
		return
	
	if _generator.is_generating():
		_when_built = WHEN_BUILT.DROP
		_generator.cancel()
	
	grid = world
	_draw_world()

##Saves the world on show as a .vworld file, OK or the error
func save_world(path: String) -> Error:
	if grid == null:
		push_error("no world to save yet")
		return ERR_UNCONFIGURED
	
	if path.get_extension().to_lower() != vWorldFile.EXTENSION:
		push_error("can't save the world to %s, world files end in .%s" % [path, vWorldFile.EXTENSION])
		return ERR_FILE_BAD_PATH
	
	return ResourceSaver.save(grid, path)

#endregion


#region signal handling
func _on_stage_started(stage_id: StringName, stage_index: int, stage_count: int) -> void:
	stage_started.emit(stage_id, stage_index, stage_count)

#every build ends in one generated, so nothing awaiting it hangs
func _on_generated(new_grid: vWorldGrid) -> void:
	#late null from a failed start, the build running now answers instead
	if new_grid == null and _generator.is_generating():
		return
	
	var when_built: WHEN_BUILT = _when_built
	_when_built = WHEN_BUILT.SHOW
	
	if when_built == WHEN_BUILT.BUILD_AGAIN:
		generate()
		return
	
	#no world, or show_world() put one up meanwhile, so keep what's on show
	if when_built == WHEN_BUILT.DROP or new_grid == null:
		generated.emit(null)
		return
	
	grid = new_grid
	_draw_world()
	generated.emit(grid)

#endregion


#region private methods
func _draw_world() -> void:
	if world_renderer == null or grid == null:
		return
	
	world_renderer.render_grid(grid, layer)

#Save world button, the file becomes saved_world so the scene opens with it
#read back from disk so the editor shows what the game will load
func _save_from_inspector() -> void:
	if save_path.is_empty():
		push_error("pick a save_path first")
		return
	
	if save_world(save_path) != OK:
		return
	
	saved_world = ResourceLoader.load(save_path, "", ResourceLoader.CACHE_MODE_REPLACE) as vWorldGrid
	_mark_scene_unsaved()

#code changes don't flag the scene unsaved, closing it would lose them
#by name since exported games don't have EditorInterface
func _mark_scene_unsaved() -> void:
	if Engine.is_editor_hint() and Engine.has_singleton(&"EditorInterface"):
		Engine.get_singleton(&"EditorInterface").call(&"mark_scene_as_unsaved")

#endregion
