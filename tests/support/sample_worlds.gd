extends RefCounted
##The worlds the tests share, built once per run, plus a fingerprint of each
#cases cover one and many continents, relaxation, coarse and fine grids, and a square map


const GOLDEN_PATH: String = "res://tests/golden/worlds.json"
const FINGERPRINT_LENGTH: int = 16 ##hex characters of sha256 kept per field

static var _built: Dictionary[String, vWorldGrid] = {}


#region public APIs
##Every case by name, a seed and the settings to build it from
static func cases() -> Dictionary[String, Dictionary]:
	var default_settings: vWorldGenSettings = vWorldGenSettings.new()
	
	var continents: vWorldGenSettings = load("res://addons/viviWorldGen/presets/continents.tres").duplicate()
	
	var coarse: vWorldGenSettings = vWorldGenSettings.new()
	coarse.desired_cell_count = 3000
	coarse.continent_count = 4
	coarse.relaxation_iterations = 2
	coarse.land_amount = 0.5
	coarse.coastline_roughness = 0.6
	coarse.wind_direction = Vector2(-0.4, 1.0)
	
	var square: vWorldGenSettings = vWorldGenSettings.new()
	square.map_size = Vector2i(1000, 1000)
	square.desired_cell_count = 6000
	square.equator_position = 0.5
	square.temperature_equator = 34.0
	square.temperature_pole = -20.0
	square.river_flux_threshold = 4.0
	
	return {
		"default": {"seed": 1234, "settings": default_settings},
		"continents": {"seed": 42, "settings": continents},
		"coarse_relaxed": {"seed": 7, "settings": coarse},
		"square_cold": {"seed": 99, "settings": square},
	}

##The case's world, generated on first use and shared after, don't change it
static func world(case_name: String) -> vWorldGrid:
	if not _built.has(case_name):
		_built[case_name] = generate(case_name)
	
	return _built[case_name]

##A fresh build of the case, for tests that change the world or compare two builds
static func generate(case_name: String) -> vWorldGrid:
	var case: Dictionary = cases()[case_name]
	var generator: vWorldGenerator = vWorldGenerator.new()
	generator.settings = case.settings
	return generator.generate(case.seed)

##Short hash of every field the generator fills, equal fingerprints mean equal worlds
static func fingerprint(grid: vWorldGrid) -> Dictionary:
	var fields: Dictionary = {
		"cell_count": hash_bytes(PackedInt32Array([grid.cell_count]).to_byte_array()),
		"cell_spacing": hash_bytes(PackedFloat64Array([grid.cell_spacing]).to_byte_array()),
		"points": hash_bytes(grid.points.to_byte_array()),
		"is_border_cell": hash_bytes(grid.is_border_cell),
		"neighbors": hash_bytes(_flatten_int_lists(grid.neighbors)),
		"cell_polygons": hash_bytes(_flatten_point_lists(grid.cell_polygons)),
		"height": hash_bytes(grid.height.to_byte_array()),
		"water_level": hash_bytes(grid.water_level.to_byte_array()),
		"feature_id": hash_bytes(grid.feature_id.to_byte_array()),
		"distance_to_coast": hash_bytes(grid.distance_to_coast.to_byte_array()),
		"temperature": hash_bytes(grid.temperature.to_byte_array()),
		"precipitation": hash_bytes(grid.precipitation.to_byte_array()),
		"flux": hash_bytes(grid.flux.to_byte_array()),
		"river_id": hash_bytes(grid.river_id.to_byte_array()),
		"flow_target": hash_bytes(grid.flow_target.to_byte_array()),
		"biome_id": hash_bytes(grid.biome_id.to_byte_array()),
		"features": hash_bytes(_features_bytes(grid.features)),
		"rivers": hash_bytes(_rivers_bytes(grid.rivers)),
	}
	return fields

static func load_golden() -> Dictionary:
	if not FileAccess.file_exists(GOLDEN_PATH):
		return {}
	
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(GOLDEN_PATH))
	return parsed if parsed is Dictionary else {}

static func save_golden(golden: Dictionary) -> Error:
	DirAccess.make_dir_recursive_absolute(GOLDEN_PATH.get_base_dir())
	var file: FileAccess = FileAccess.open(GOLDEN_PATH, FileAccess.WRITE)
	
	if file == null:
		return FileAccess.get_open_error()
	
	file.store_string(JSON.stringify(golden, "\t", true) + "\n")
	return file.get_error()

##Short sha256 of bytes, how every fingerprint field is written
static func hash_bytes(bytes: PackedByteArray) -> String:
	if bytes.is_empty():
		return "empty" #HashingContext refuses empty input
	
	var context: HashingContext = HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(bytes)
	return context.finish().hex_encode().left(FINGERPRINT_LENGTH)

#endregion


#region helpers
#sizes go in too, so moving a value from one list to the next still shows
static func _flatten_int_lists(lists: Array[PackedInt32Array]) -> PackedByteArray:
	var flat: PackedInt32Array = PackedInt32Array()
	
	for list: PackedInt32Array in lists:
		flat.append(list.size())
		flat.append_array(list)
	
	return flat.to_byte_array()

static func _flatten_point_lists(lists: Array[PackedVector2Array]) -> PackedByteArray:
	var bytes: PackedByteArray = PackedByteArray()
	
	for list: PackedVector2Array in lists:
		bytes.append_array(PackedInt32Array([list.size()]).to_byte_array())
		bytes.append_array(list.to_byte_array())
	
	return bytes

static func _features_bytes(features: Array[vWorldFeature]) -> PackedByteArray:
	var bytes: PackedByteArray = PackedByteArray()
	
	for feature: vWorldFeature in features:
		bytes.append_array(PackedInt32Array([feature.feature_id, feature.type, feature.outlet_cell, int(feature.is_closed_lake), feature.cells.size()]).to_byte_array())
		bytes.append_array(PackedFloat64Array([feature.water_level]).to_byte_array())
		bytes.append_array(feature.cells.to_byte_array())
	
	return bytes

static func _rivers_bytes(rivers: Array[vWorldRiver]) -> PackedByteArray:
	var bytes: PackedByteArray = PackedByteArray()
	
	for river: vWorldRiver in rivers:
		bytes.append_array(PackedInt32Array([river.river_id, river.parent_river_id, river.cell_path.size(), river.smoothed_points.size()]).to_byte_array())
		bytes.append_array(river.cell_path.to_byte_array())
		bytes.append_array(river.smoothed_points.to_byte_array())
		bytes.append_array(river.point_widths.to_byte_array())
	
	return bytes

#endregion
