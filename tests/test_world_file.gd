extends "res://tests/support/test_case.gd"
##.vworld files load back exactly as saved, and damaged or hostile ones fail cleanly


const SampleWorlds: GDScript = preload("res://tests/support/sample_worlds.gd")
const SAVE_DIR: String = "user://viviworldgen_tests"


func test_bytes_round_trip() -> void:
	for case_name: String in SampleWorlds.cases():
		var world: vWorldGrid = SampleWorlds.world(case_name)
		var loaded: vWorldGrid = vWorldGrid.new()
		
		if not check(vWorldFile.from_bytes(vWorldFile.to_bytes(world), loaded), "%s didn't read back" % case_name):
			continue
		
		_check_same_world(loaded, world, case_name)

func test_resource_saver_and_loader_round_trip() -> void:
	var world: vWorldGrid = SampleWorlds.world("coarse_relaxed")
	var path: String = _save_path("round_trip.vworld")
	check_equal(ResourceSaver.save(world, path), OK, "ResourceSaver.save()")
	var loaded: Resource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	
	if check(loaded is vWorldGrid, "load() gave %s, not a vWorldGrid" % loaded):
		_check_same_world(loaded, world, "loaded")

func test_duplicate_carries_the_whole_world() -> void:
	var world: vWorldGrid = SampleWorlds.world("coarse_relaxed")
	_check_same_world(world.duplicate(), world, "duplicate")

func test_rejects_files_that_arent_worlds() -> void:
	var grid: vWorldGrid = vWorldGrid.new()
	expect_error("it isn't a world file")
	check(not vWorldFile.from_bytes(PackedByteArray(), grid), "empty bytes read as a world")
	expect_error("it isn't a world file")
	check(not vWorldFile.from_bytes("not a world at all".to_ascii_buffer(), grid), "text read as a world")
	check_equal(grid.cell_count, 0, "cell_count after failed reads")

func test_rejects_newer_formats() -> void:
	var bytes: PackedByteArray = vWorldFile.to_bytes(SampleWorlds.world("coarse_relaxed"))
	bytes.encode_u32(vWorldFile.MAGIC.length(), vWorldFile.FORMAT_VERSION + 1)
	expect_error("world file format %d" % (vWorldFile.FORMAT_VERSION + 1))
	check(not vWorldFile.from_bytes(bytes, vWorldGrid.new()), "a newer format read")

func test_rejects_cut_short_files() -> void:
	var bytes: PackedByteArray = vWorldFile.to_bytes(SampleWorlds.world("coarse_relaxed"))
	
	for keep: float in [0.002, 0.5, 0.999]:
		var grid: vWorldGrid = vWorldGrid.new()
		expect_error("can't read the world")
		check(not vWorldFile.from_bytes(bytes.slice(0, int(bytes.size() * keep)), grid), "%.1f%% of a file read" % (keep * 100.0))
		check_equal(grid.cell_count, 0, "cell_count after reading %.1f%%" % (keep * 100.0))

func test_rejects_headers_claiming_too_much_data() -> void:
	var bytes: PackedByteArray = _repack(vWorldFile.to_bytes(SampleWorlds.world("coarse_relaxed")), func(header: Dictionary, _body: Dictionary) -> void:
		header.body_size = vWorldFile.MAX_BODY_SIZE + 1)
	expect_error("its header claims")
	check(not vWorldFile.from_bytes(bytes, vWorldGrid.new()), "a header asking for too much memory read")

func test_rejects_ids_outside_the_world() -> void:
	var tampering: Dictionary[String, Callable] = {
		"neighbor past the last cell": func(_header: Dictionary, body: Dictionary) -> void:
			body.neighbors[0] = 1 << 30,
		"negative river cell": func(_header: Dictionary, body: Dictionary) -> void:
			body.river_cells[0] = -5,
		"feature cells running past their list": func(_header: Dictionary, body: Dictionary) -> void:
			body.feature_cell_offsets[body.feature_cell_offsets.size() - 1] += 10,
		"a cell array one short": func(_header: Dictionary, body: Dictionary) -> void:
			var heights: PackedFloat32Array = body.height
			heights.resize(heights.size() - 1)
			body.height = heights,
		"a field of the wrong type": func(_header: Dictionary, body: Dictionary) -> void:
			body.river_widths = "wide",
	}
	var original: PackedByteArray = vWorldFile.to_bytes(SampleWorlds.world("coarse_relaxed"))
	
	for name: String in tampering:
		var grid: vWorldGrid = vWorldGrid.new()
		expect_error("its data is damaged")
		check(not vWorldFile.from_bytes(_repack(original, tampering[name]), grid), "a file with a %s read" % name)
		check_equal(grid.cell_count, 0, "cell_count after a file with a " + name)

func test_flipped_bytes_never_half_load() -> void:
	var original: PackedByteArray = vWorldFile.to_bytes(SampleWorlds.world("coarse_relaxed"))
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 2024
	
	#either a clean refusal or a whole world, never a crash or something in between
	for attempt: int in 40:
		var bytes: PackedByteArray = original.duplicate()
		var at: int = rng.randi_range(0, bytes.size() - 1)
		bytes[at] = bytes[at] ^ (1 << rng.randi_range(0, 7))
		var grid: vWorldGrid = vWorldGrid.new()
		
		if _error_watch != null:
			_error_watch.take_errors() #refusals are expected here, whichever reason they give
		
		if vWorldFile.from_bytes(bytes, grid):
			check_equal(grid.points.size(), grid.cell_count, "points after flipping byte %d" % at)
		
		else:
			check_equal(grid.cell_count, 0, "cell_count after flipping byte %d" % at)
	
	if _error_watch != null:
		_error_watch.take_errors()


#region private methods
func _check_same_world(actual: vWorldGrid, expected: vWorldGrid, label: String) -> void:
	var expected_print: Dictionary = SampleWorlds.fingerprint(expected)
	var actual_print: Dictionary = SampleWorlds.fingerprint(actual)
	
	for field: String in expected_print:
		check(actual_print[field] == expected_print[field], "%s: %s differs from the original" % [label, field])
	
	check_equal(actual.world_seed, expected.world_seed, label + " world_seed")
	check_equal(actual.generator_version, expected.generator_version, label + " generator_version")
	check_equal(actual.map_size, expected.map_size, label + " map_size")
	check(actual.settings != null and actual.settings.to_dictionary() == expected.settings.to_dictionary(), label + " settings differ")

func _save_path(file_name: String) -> String:
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	return SAVE_DIR.path_join(file_name)

#unpacks a file, lets edit change it, and packs it again the way vWorldFile does
#so the tampering gets past the checksumless framing and reaches the real checks
func _repack(bytes: PackedByteArray, edit: Callable) -> PackedByteArray:
	var header_start: int = vWorldFile.MAGIC.length() + 4
	var header_size: int = bytes.decode_u32(header_start)
	var header: Dictionary = bytes_to_var(bytes.slice(header_start + 4, header_start + 4 + header_size))
	var body_start: int = header_start + 4 + header_size
	var packed_size: int = bytes.decode_u32(body_start)
	var body: Dictionary = bytes_to_var(bytes.slice(body_start + 4, body_start + 4 + packed_size).decompress(header.body_size, FileAccess.COMPRESSION_ZSTD))
	edit.call(header, body)
	var body_bytes: PackedByteArray = var_to_bytes(body)
	
	if header.body_size <= vWorldFile.MAX_BODY_SIZE:
		header.body_size = body_bytes.size()
	
	var header_bytes: PackedByteArray = var_to_bytes(header)
	var packed_body: PackedByteArray = body_bytes.compress(FileAccess.COMPRESSION_ZSTD)
	var repacked: PackedByteArray = bytes.slice(0, header_start)
	repacked.append_array(_u32(header_bytes.size()))
	repacked.append_array(header_bytes)
	repacked.append_array(_u32(packed_body.size()))
	repacked.append_array(packed_body)
	return repacked

#endregion


#region helpers
func _u32(value: int) -> PackedByteArray:
	var bytes: PackedByteArray = PackedByteArray()
	bytes.resize(4)
	bytes.encode_u32(0, value)
	return bytes

#endregion
