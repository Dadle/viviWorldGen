extends "res://tests/support/test_case.gd"
##Same seed and settings, same world: across runs, threads, versions and platforms
#the golden fingerprints only change on purpose, rerun with -- --update-golden and say why in the commit


const SampleWorlds: GDScript = preload("res://tests/support/sample_worlds.gd")


func test_matches_golden_worlds() -> void:
	var golden: Dictionary = SampleWorlds.load_golden()
	var current: Dictionary = {}
	
	for case_name: String in SampleWorlds.cases():
		current[case_name] = SampleWorlds.fingerprint(SampleWorlds.world(case_name))
	
	if context.get("update_golden", false):
		check_equal(SampleWorlds.save_golden(current), OK, "writing " + SampleWorlds.GOLDEN_PATH)
		print("        wrote %s" % SampleWorlds.GOLDEN_PATH)
		return
	
	if not check(not golden.is_empty(), "no golden worlds at %s, run with -- --update-golden" % SampleWorlds.GOLDEN_PATH):
		return
	
	for case_name: String in current:
		if not check(golden.has(case_name), "%s has no golden fingerprint" % case_name):
			continue
		
		var expected: Dictionary = golden[case_name]
		var actual: Dictionary = current[case_name]
		
		#field by field, the first one off points at the stage that changed
		for field: String in actual:
			check(expected.get(field, "") == actual[field], "%s.%s changed, %s now, %s in golden" % [case_name, field, actual[field], expected.get(field, "nothing")])

func test_same_seed_twice_gives_same_world() -> void:
	for case_name: String in SampleWorlds.cases():
		var first: Dictionary = SampleWorlds.fingerprint(SampleWorlds.world(case_name))
		var second: Dictionary = SampleWorlds.fingerprint(SampleWorlds.generate(case_name))
		check(first == second, "%s came out different on a second build: %s" % [case_name, _differing_fields(first, second)])

func test_async_matches_sync() -> void:
	var case: Dictionary = SampleWorlds.cases()["coarse_relaxed"]
	var generator: vWorldGenerator = vWorldGenerator.new()
	generator.settings = case.settings
	var stages_seen: Array[StringName] = []
	generator.stage_started.connect(func(stage_id: StringName, _index: int, _count: int) -> void: stages_seen.append(stage_id))
	
	check(generator.generate_async(case.seed), "generate_async() didn't start")
	var world: vWorldGrid = await generator.generated
	
	if not check(world != null, "generate_async() gave null"):
		return
	
	var expected: Dictionary = SampleWorlds.fingerprint(SampleWorlds.world("coarse_relaxed"))
	var actual: Dictionary = SampleWorlds.fingerprint(world)
	check(expected == actual, "async build differs from sync: %s" % _differing_fields(expected, actual))
	check_equal(stages_seen, [&"grid", &"heightmap", &"drainage", &"features", &"climate", &"rivers", &"biomes"] as Array[StringName], "stages announced")
	check(not generator.is_generating(), "still generating after generated fired")

func test_different_seeds_give_different_worlds() -> void:
	var generator: vWorldGenerator = vWorldGenerator.new()
	generator.settings = SampleWorlds.cases()["coarse_relaxed"].settings
	var first: Dictionary = SampleWorlds.fingerprint(generator.generate(1))
	var second: Dictionary = SampleWorlds.fingerprint(generator.generate(2))
	check(first.height != second.height, "seeds 1 and 2 gave the same heights")

func test_world_remembers_how_it_was_made() -> void:
	var world: vWorldGrid = SampleWorlds.world("continents")
	check_equal(world.world_seed, 42, "world_seed")
	check_equal(world.generator_version, vWorldGenerator.VERSION, "generator_version")
	check_equal(world.settings.to_dictionary(), SampleWorlds.cases()["continents"].settings.to_dictionary(), "settings")


#region helpers
func _differing_fields(first: Dictionary, second: Dictionary) -> PackedStringArray:
	var fields: PackedStringArray = PackedStringArray()
	
	for field: String in first:
		if first[field] != second.get(field):
			fields.append(field)
	
	return fields

#endregion
