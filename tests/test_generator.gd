extends "res://tests/support/test_case.gd"
##vWorldGenerator and vWorldGenSettings: bad settings, cancelling, presets, settings as data


const SampleWorlds: GDScript = preload("res://tests/support/sample_worlds.gd")
const PRESET_DIR: String = "res://addons/viviWorldGen/presets"


func test_invalid_settings_give_null() -> void:
	var broken: Dictionary[String, Callable] = {
		"zero map": func(settings: vWorldGenSettings) -> void: settings.map_size = Vector2i(0, 900),
		"no cells": func(settings: vWorldGenSettings) -> void: settings.desired_cell_count = 0,
		"too many cells": func(settings: vWorldGenSettings) -> void: settings.desired_cell_count = vWorldGenSettings.MAX_CELL_COUNT + 1,
		"no continents": func(settings: vWorldGenSettings) -> void: settings.continent_count = 0,
		"too many continents": func(settings: vWorldGenSettings) -> void: settings.continent_count = vWorldGenSettings.MAX_CONTINENT_COUNT + 1,
	}
	var expected_error: Dictionary[String, String] = {
		"zero map": "map_size", "no cells": "desired_cell_count", "too many cells": "desired_cell_count",
		"no continents": "continent_count", "too many continents": "continent_count",
	}
	
	for name: String in broken:
		var generator: vWorldGenerator = vWorldGenerator.new()
		broken[name].call(generator.settings)
		expect_error(expected_error[name])
		check(generator.generate(1) == null, "%s still generated a world" % name)

func test_null_settings_give_null() -> void:
	var generator: vWorldGenerator = vWorldGenerator.new()
	generator.settings = null
	expect_error("needs settings")
	check(generator.generate(1) == null, "null settings still generated a world")

func test_generate_async_with_bad_settings_still_fires() -> void:
	var generator: vWorldGenerator = vWorldGenerator.new()
	generator.settings.desired_cell_count = 0
	expect_error("desired_cell_count")
	check(not generator.generate_async(1), "generate_async() started with bad settings")
	var world: vWorldGrid = await generator.generated
	check(world == null, "generated gave a world for bad settings")
	check(not generator.is_generating(), "still generating after a refused start")

func test_cancel_gives_null() -> void:
	var generator: vWorldGenerator = vWorldGenerator.new()
	generator.settings = SampleWorlds.cases()["default"].settings
	check(generator.generate_async(5), "generate_async() didn't start")
	generator.cancel()
	var world: vWorldGrid = await generator.generated
	check(world == null, "a cancelled build still gave a world")
	check(not generator.is_generating(), "still generating after cancel")
	
	#and the generator works normally after
	generator.settings = SampleWorlds.cases()["coarse_relaxed"].settings
	check(generator.generate_async(7), "generate_async() didn't start after a cancel")
	world = await generator.generated
	check(world != null and SampleWorlds.fingerprint(world) == SampleWorlds.fingerprint(SampleWorlds.world("coarse_relaxed")), "the build after a cancel isn't the normal world")

func test_second_async_start_is_refused() -> void:
	var generator: vWorldGenerator = vWorldGenerator.new()
	generator.settings = SampleWorlds.cases()["coarse_relaxed"].settings
	check(generator.generate_async(1), "first generate_async() didn't start")
	expect_error("already generating")
	check(not generator.generate_async(2), "second generate_async() started while the first ran")
	generator.wait_to_finish()
	var world: vWorldGrid = await generator.generated
	check(world != null and world.world_seed == 1, "the first build didn't finish normally")

func test_later_settings_changes_dont_touch_the_world() -> void:
	var generator: vWorldGenerator = vWorldGenerator.new()
	generator.settings.desired_cell_count = 2000
	var world: vWorldGrid = generator.generate(3)
	generator.settings.desired_cell_count = 5000
	check_equal(world.settings.desired_cell_count, 2000, "the world's own settings after changing the generator's")

func test_stage_timings_cover_every_stage() -> void:
	var generator: vWorldGenerator = vWorldGenerator.new()
	generator.settings.desired_cell_count = 2000
	generator.generate(3)
	var stage_ids: Array[StringName] = []
	
	for stage: vWorldGenStage in generator.build_pipeline(vWorldGrid.new(), RandomNumberGenerator.new(), 0):
		stage_ids.append(stage.id)
	
	check_equal(generator.last_stage_timings.keys(), stage_ids as Array, "stages timed")

func test_presets_load_and_build() -> void:
	var presets: PackedStringArray = Array(DirAccess.get_files_at(PRESET_DIR)).filter(func(file: String) -> bool: return file.get_extension() == "tres")
	check(presets.size() >= 2, "only %d presets found" % presets.size())
	
	for file: String in presets:
		var settings: Resource = load(PRESET_DIR.path_join(file))
		
		if not check(settings is vWorldGenSettings, "%s isn't a vWorldGenSettings" % file):
			continue
		
		check(settings.is_valid(), "%s isn't valid" % file)

func test_settings_round_trip_as_a_dictionary() -> void:
	var settings: vWorldGenSettings = SampleWorlds.cases()["square_cold"].settings
	var copy: vWorldGenSettings = vWorldGenSettings.new()
	copy.set_from_dictionary(settings.to_dictionary())
	check_equal(copy.to_dictionary(), settings.to_dictionary(), "settings after a round trip")
	check(settings.to_dictionary().has("river_flux_threshold"), "to_dictionary() is missing settings")

func test_settings_skip_unknown_and_mistyped_values() -> void:
	var settings: vWorldGenSettings = vWorldGenSettings.new()
	settings.set_from_dictionary({"desired_cell_count": "lots", "land_amount": 0.3, "made_up_setting": 5})
	check_equal(settings.desired_cell_count, vWorldGenSettings.new().desired_cell_count, "a string for desired_cell_count")
	check_equal(settings.land_amount, 0.3, "land_amount")
	check(settings.get("made_up_setting") == null, "an unknown setting was added")
