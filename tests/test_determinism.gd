extends "res://tests/support/test_case.gd"
##Same seed and settings, same world: across runs, threads, versions and platforms
#seed policy: what a seed generates only changes with a new major version, the first number
#so the golden worlds can only be rewritten (-- --update-golden) once VERSION's major number is up


const SampleWorlds: GDScript = preload("res://tests/support/sample_worlds.gd")
const PLUGIN_CFG: String = "res://addons/viviWorldGen/plugin.cfg"
const POLICY_HINT: String = "changing what a seed generates needs a new major version, see Seeds and versions in the README"


func test_matches_golden_worlds() -> void:
	var golden: Dictionary = SampleWorlds.load_golden()
	var golden_worlds: Dictionary = golden.get("worlds", {})
	var current: Dictionary = {}
	
	for case_name: String in SampleWorlds.cases():
		current[case_name] = SampleWorlds.fingerprint(SampleWorlds.world(case_name))
	
	if context.get("update_golden", false):
		_update_golden(golden, current)
		return
	
	if not check(not golden_worlds.is_empty(), "no golden worlds at %s, run with -- --update-golden" % SampleWorlds.GOLDEN_PATH):
		return
	
	var changed: bool = false
	
	for case_name: String in current:
		if not check(golden_worlds.has(case_name), "%s has no golden fingerprint" % case_name):
			continue
		
		var expected: Dictionary = golden_worlds[case_name]
		var actual: Dictionary = current[case_name]
		
		#field by field, the first one off points at the stage that changed
		for field: String in actual:
			if not check(expected.get(field, "") == actual[field], "%s.%s changed, %s now, %s in golden" % [case_name, field, actual[field], expected.get(field, "nothing")]):
				changed = true
	
	if changed:
		check(false, POLICY_HINT)

#a new major version may rewrite the worlds, anything else may only record the same worlds again
func test_golden_worlds_belong_to_this_major_version() -> void:
	var golden_version: String = SampleWorlds.load_golden().get("generator_version", "")
	check_equal(_major(golden_version), _major(vWorldGenerator.VERSION), "major version the golden worlds were made with")

func test_version_matches_plugin_cfg() -> void:
	var config: ConfigFile = ConfigFile.new()
	check_equal(config.load(PLUGIN_CFG), OK, "loading plugin.cfg")
	check_equal(config.get_value("plugin", "version", ""), vWorldGenerator.VERSION, "plugin.cfg version against vWorldGenerator.VERSION")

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
#first number of a version like 1.2.0.0, -1 if there isn't one
func _major(version: String) -> int:
	var first: String = version.get_slice(".", 0)
	return first.to_int() if first.is_valid_int() else -1

#refuses to rewrite worlds within one major version, so a seed change can't slip in as a refresh
func _update_golden(golden: Dictionary, current: Dictionary) -> void:
	var same_major: bool = _major(golden.get("generator_version", "")) == _major(vWorldGenerator.VERSION)
	
	if same_major and not golden.get("worlds", {}).is_empty() and golden.worlds != current:
		check(false, "not rewriting %s, the worlds changed but the major version is still %d. %s" % [SampleWorlds.GOLDEN_PATH, _major(vWorldGenerator.VERSION), POLICY_HINT])
		return
	
	var updated: Dictionary = {"generator_version": vWorldGenerator.VERSION, "worlds": current}
	check_equal(SampleWorlds.save_golden(updated), OK, "writing " + SampleWorlds.GOLDEN_PATH)
	print("        wrote %s" % SampleWorlds.GOLDEN_PATH)

func _differing_fields(first: Dictionary, second: Dictionary) -> PackedStringArray:
	var fields: PackedStringArray = PackedStringArray()
	
	for field: String in first:
		if first[field] != second.get(field):
			fields.append(field)
	
	return fields

#endregion
