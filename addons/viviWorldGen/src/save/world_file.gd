@tool
extends RefCounted

class_name vWorldFile
##The .vworld format, a vWorldGrid to bytes and back, no code inside
#header first so seed and settings read without unpacking the rest


const EXTENSION: String = "vworld"
const MAGIC: String = "VWLD"
const FORMAT_VERSION: int = 1
const MAX_BODY_SIZE: int = 512 * 1024 * 1024 ##a damaged header can't make us claim more memory than this
const HEADER_FIELDS: Dictionary[String, int] = {
	"generator_version": TYPE_STRING,
	"world_seed": TYPE_INT,
	"settings": TYPE_DICTIONARY,
	"map_size": TYPE_VECTOR2,
	"cell_count": TYPE_INT,
	"body_size": TYPE_INT,
}
#per-cell arrays as they are, under their vWorldGrid names
const CELL_FIELDS: Dictionary[String, int] = {
	"points": TYPE_PACKED_VECTOR2_ARRAY,
	"is_border_cell": TYPE_PACKED_BYTE_ARRAY,
	"height": TYPE_PACKED_FLOAT32_ARRAY,
	"water_level": TYPE_PACKED_FLOAT32_ARRAY,
	"feature_id": TYPE_PACKED_INT32_ARRAY,
	"distance_to_coast": TYPE_PACKED_INT32_ARRAY,
	"temperature": TYPE_PACKED_FLOAT32_ARRAY,
	"precipitation": TYPE_PACKED_FLOAT32_ARRAY,
	"flux": TYPE_PACKED_FLOAT32_ARRAY,
	"river_id": TYPE_PACKED_INT32_ARRAY,
	"flow_target": TYPE_PACKED_INT32_ARRAY,
	"biome_id": TYPE_PACKED_INT32_ARRAY,
}
#nested lists as CSR, list i is values[offsets[i]] up to values[offsets[i + 1]]
#features and rivers go in a column per field
const BODY_FIELDS: Dictionary[String, int] = {
	"cell_spacing": TYPE_FLOAT,
	"neighbor_offsets": TYPE_PACKED_INT32_ARRAY,
	"neighbors": TYPE_PACKED_INT32_ARRAY,
	"polygon_offsets": TYPE_PACKED_INT32_ARRAY,
	"polygon_points": TYPE_PACKED_VECTOR2_ARRAY,
	"feature_ids": TYPE_PACKED_INT32_ARRAY,
	"feature_types": TYPE_PACKED_INT32_ARRAY,
	"feature_water_levels": TYPE_PACKED_FLOAT32_ARRAY,
	"feature_outlets": TYPE_PACKED_INT32_ARRAY,
	"feature_closed": TYPE_PACKED_BYTE_ARRAY,
	"feature_cell_offsets": TYPE_PACKED_INT32_ARRAY,
	"feature_cells": TYPE_PACKED_INT32_ARRAY,
	"river_ids": TYPE_PACKED_INT32_ARRAY,
	"river_parents": TYPE_PACKED_INT32_ARRAY,
	"river_cell_offsets": TYPE_PACKED_INT32_ARRAY,
	"river_cells": TYPE_PACKED_INT32_ARRAY,
	"river_point_offsets": TYPE_PACKED_INT32_ARRAY,
	"river_points": TYPE_PACKED_VECTOR2_ARRAY,
	"river_width_offsets": TYPE_PACKED_INT32_ARRAY,
	"river_widths": TYPE_PACKED_FLOAT32_ARRAY,
}


#region public APIs
##Writes grid to path as a .vworld file, OK or the error
static func save_grid(grid: vWorldGrid, path: String) -> Error:
	var bytes: PackedByteArray = to_bytes(grid)
	
	if bytes.is_empty():
		return ERR_INVALID_DATA
	
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	
	if file == null:
		push_error("can't save the world to %s, %s" % [path, error_string(FileAccess.get_open_error())])
		return FileAccess.get_open_error()
	
	file.store_buffer(bytes)
	var error: Error = file.get_error()
	file.close()
	
	if error != OK:
		push_error("can't save the world to %s, %s" % [path, error_string(error)])
	
	return error

##Reads a .vworld file into a new vWorldGrid, null if the file is bad
static func load_grid(path: String) -> vWorldGrid:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	
	if file == null:
		push_error("can't open %s, %s" % [path, error_string(FileAccess.get_open_error())])
		return null
	
	if file.get_length() > MAX_BODY_SIZE:
		push_error("can't load %s, it's too big to be a world file" % path)
		return null
	
	var grid: vWorldGrid = vWorldGrid.new()
	var problem: String = _read_into(file.get_buffer(file.get_length()), grid)
	
	if not problem.is_empty():
		push_error("can't load %s, %s" % [path, problem])
		return null
	
	return grid

##The world as .vworld bytes, empty with an error if grid doesn't hold together
static func to_bytes(grid: vWorldGrid) -> PackedByteArray:
	if grid == null:
		push_error("can't pack a world, there's no grid")
		return PackedByteArray()
	
	var body: Dictionary = _pack_body(grid)
	var problem: String = _body_problem(grid.cell_count, body)
	
	if not problem.is_empty():
		push_error("can't pack the world, " + problem)
		return PackedByteArray()
	
	var body_bytes: PackedByteArray = var_to_bytes(body)
	
	if body_bytes.size() > MAX_BODY_SIZE:
		push_error("can't pack the world, it's %d bytes and a world file holds up to %d" % [body_bytes.size(), MAX_BODY_SIZE])
		return PackedByteArray()
	
	var header_bytes: PackedByteArray = var_to_bytes(_pack_header(grid, body_bytes.size()))
	var packed_body: PackedByteArray = body_bytes.compress(FileAccess.COMPRESSION_ZSTD)
	var bytes: PackedByteArray = MAGIC.to_ascii_buffer()
	bytes.append_array(_u32_bytes(FORMAT_VERSION))
	bytes.append_array(_u32_bytes(header_bytes.size()))
	bytes.append_array(header_bytes)
	bytes.append_array(_u32_bytes(packed_body.size()))
	bytes.append_array(packed_body)
	return bytes

##Fills grid from to_bytes() output, false and no changes if the bytes are bad
static func from_bytes(bytes: PackedByteArray, grid: vWorldGrid) -> bool:
	var problem: String = _read_into(bytes, grid)
	
	if not problem.is_empty():
		push_error("can't read the world, " + problem)
		return false
	
	return true

#endregion


#region private methods
static func _pack_header(grid: vWorldGrid, body_size: int) -> Dictionary:
	return {
		"generator_version": grid.generator_version,
		"world_seed": grid.world_seed,
		"settings": grid.settings.to_dictionary() if grid.settings != null else {},
		"map_size": grid.map_size,
		"cell_count": grid.cell_count,
		"body_size": body_size,
	}

static func _pack_body(grid: vWorldGrid) -> Dictionary:
	var body: Dictionary = {"cell_spacing": grid.cell_spacing}
	
	for field: String in CELL_FIELDS:
		body[field] = grid.get(field)
	
	_put_lists(body, "neighbor_offsets", "neighbors", grid.neighbors, PackedInt32Array())
	_put_lists(body, "polygon_offsets", "polygon_points", grid.cell_polygons, PackedVector2Array())
	_pack_features(body, grid.features)
	_pack_rivers(body, grid.rivers)
	return body

static func _pack_features(body: Dictionary, features: Array[vWorldFeature]) -> void:
	var ids: PackedInt32Array = PackedInt32Array()
	var types: PackedInt32Array = PackedInt32Array()
	var water_levels: PackedFloat32Array = PackedFloat32Array()
	var outlets: PackedInt32Array = PackedInt32Array()
	var closed: PackedByteArray = PackedByteArray()
	var cell_lists: Array[PackedInt32Array] = []
	
	for feature: vWorldFeature in features:
		ids.append(feature.feature_id)
		types.append(feature.type)
		water_levels.append(feature.water_level)
		outlets.append(feature.outlet_cell)
		closed.append(1 if feature.is_closed_lake else 0)
		cell_lists.append(feature.cells)
	
	body["feature_ids"] = ids
	body["feature_types"] = types
	body["feature_water_levels"] = water_levels
	body["feature_outlets"] = outlets
	body["feature_closed"] = closed
	_put_lists(body, "feature_cell_offsets", "feature_cells", cell_lists, PackedInt32Array())

static func _pack_rivers(body: Dictionary, rivers: Array[vWorldRiver]) -> void:
	var ids: PackedInt32Array = PackedInt32Array()
	var parents: PackedInt32Array = PackedInt32Array()
	var cell_lists: Array[PackedInt32Array] = []
	var point_lists: Array[PackedVector2Array] = []
	var width_lists: Array[PackedFloat32Array] = []
	
	for river: vWorldRiver in rivers:
		ids.append(river.river_id)
		parents.append(river.parent_river_id)
		cell_lists.append(river.cell_path)
		point_lists.append(river.smoothed_points)
		width_lists.append(river.point_widths)
	
	body["river_ids"] = ids
	body["river_parents"] = parents
	_put_lists(body, "river_cell_offsets", "river_cells", cell_lists, PackedInt32Array())
	_put_lists(body, "river_point_offsets", "river_points", point_lists, PackedVector2Array())
	_put_lists(body, "river_width_offsets", "river_widths", width_lists, PackedFloat32Array())

#check everything before grid gets touched, bad files from strangers fail here
static func _read_into(bytes: PackedByteArray, grid: vWorldGrid) -> String:
	if bytes.size() < MAGIC.length() + 4 or bytes.slice(0, MAGIC.length()).get_string_from_ascii() != MAGIC:
		return "it isn't a world file"
	
	var format_version: int = bytes.decode_u32(MAGIC.length())
	
	if format_version < 1 or format_version > FORMAT_VERSION:
		return "it's world file format %d and this version of the addon reads 1 to %d" % [format_version, FORMAT_VERSION]
	
	var header_start: int = MAGIC.length() + 4
	var header_bytes: PackedByteArray = _block_at(bytes, header_start)
	var packed_body: PackedByteArray = _block_at(bytes, header_start + 4 + header_bytes.size())
	
	if header_bytes.is_empty() or packed_body.is_empty():
		return "it's cut short"
	
	var header: Variant = bytes_to_var(header_bytes)
	var problem: String = _fields_problem(header, HEADER_FIELDS)
	
	if not problem.is_empty():
		return "its header is damaged, " + problem
	
	var body_size: int = header["body_size"]
	
	if body_size <= 0 or body_size > MAX_BODY_SIZE:
		return "its header claims %d bytes of data" % body_size
	
	var body_bytes: PackedByteArray = packed_body.decompress(body_size, FileAccess.COMPRESSION_ZSTD)
	
	if body_bytes.size() != body_size:
		return "its data doesn't unpack"
	
	var body: Variant = bytes_to_var(body_bytes)
	problem = _body_problem(header["cell_count"], body)
	
	if not problem.is_empty():
		return "its data is damaged, " + problem
	
	_unpack(header, body, grid)
	return ""

#sizes first, so the range checks after them can index safely
static func _body_problem(cell_count: int, body: Variant) -> String:
	var problem: String = _fields_problem(body, BODY_FIELDS)
	
	if problem.is_empty():
		problem = _fields_problem(body, CELL_FIELDS)
	
	if not problem.is_empty():
		return problem
	
	var feature_count: int = body["feature_ids"].size()
	var river_count: int = body["river_ids"].size()
	
	for field: String in CELL_FIELDS:
		if body[field].size() != cell_count:
			return "%s doesn't have a value for every cell" % field
	
	for field: String in ["feature_types", "feature_water_levels", "feature_outlets", "feature_closed"]:
		if body[field].size() != feature_count:
			return "%s doesn't have a value for every feature" % field
	
	if body["river_parents"].size() != river_count:
		return "river_parents doesn't have a value for every river"
	
	var lists: Array[Array] = [
		["neighbor_offsets", "neighbors", cell_count],
		["polygon_offsets", "polygon_points", cell_count],
		["feature_cell_offsets", "feature_cells", feature_count],
		["river_cell_offsets", "river_cells", river_count],
		["river_point_offsets", "river_points", river_count],
		["river_width_offsets", "river_widths", river_count],
	]
	
	for list: Array in lists:
		if not _offsets_fit(body[list[0]], list[2], body[list[1]].size()):
			return "%s don't match %s" % [list[0], list[1]]
	
	if body["river_width_offsets"] != body["river_point_offsets"]:
		return "river_widths don't line up with river_points"
	
	#every index has to land inside what it points at, -1 where allowed
	var ranges: Array[Array] = [
		["neighbors", 0, cell_count],
		["feature_cells", 0, cell_count],
		["river_cells", 0, cell_count],
		["flow_target", -1, cell_count],
		["feature_outlets", -1, cell_count],
		["feature_id", -1, feature_count],
		["river_id", -1, river_count],
		["river_parents", -1, river_count],
		["feature_types", 0, vFeatureType.KIND.size()],
	]
	
	for checked: Array in ranges:
		if not _all_within(body[checked[0]], checked[1], checked[2]):
			return "%s points outside the world" % checked[0]
	
	return ""

#replaces everything so nothing of an old world is left behind
static func _unpack(header: Dictionary, body: Dictionary, grid: vWorldGrid) -> void:
	grid.generator_version = header["generator_version"]
	grid.world_seed = header["world_seed"]
	grid.map_size = header["map_size"]
	grid.cell_count = header["cell_count"]
	grid.cell_spacing = body["cell_spacing"]
	grid.settings = null
	
	if not header["settings"].is_empty():
		grid.settings = vWorldGenSettings.new()
		grid.settings.set_from_dictionary(header["settings"])
	
	for field: String in CELL_FIELDS:
		grid.set(field, body[field])
	
	grid.neighbors.assign(_split(body["neighbor_offsets"], body["neighbors"]))
	grid.cell_polygons.assign(_split(body["polygon_offsets"], body["polygon_points"]))
	grid.features = _unpack_features(body)
	grid.rivers = _unpack_rivers(body)

static func _unpack_features(body: Dictionary) -> Array[vWorldFeature]:
	var features: Array[vWorldFeature] = []
	var cell_lists: Array = _split(body["feature_cell_offsets"], body["feature_cells"])
	
	for index: int in cell_lists.size():
		var feature: vWorldFeature = vWorldFeature.new()
		feature.feature_id = body["feature_ids"][index]
		feature.type = body["feature_types"][index] as vFeatureType.KIND
		feature.water_level = body["feature_water_levels"][index]
		feature.outlet_cell = body["feature_outlets"][index]
		feature.is_closed_lake = body["feature_closed"][index] == 1
		feature.cells = cell_lists[index]
		features.append(feature)
	
	return features

static func _unpack_rivers(body: Dictionary) -> Array[vWorldRiver]:
	var rivers: Array[vWorldRiver] = []
	var cell_lists: Array = _split(body["river_cell_offsets"], body["river_cells"])
	var point_lists: Array = _split(body["river_point_offsets"], body["river_points"])
	var width_lists: Array = _split(body["river_width_offsets"], body["river_widths"])
	
	for index: int in cell_lists.size():
		var river: vWorldRiver = vWorldRiver.new()
		river.river_id = body["river_ids"][index]
		river.parent_river_id = body["river_parents"][index]
		river.cell_path = cell_lists[index]
		river.smoothed_points = point_lists[index]
		river.point_widths = width_lists[index]
		rivers.append(river)
	
	return rivers

#endregion


#region helpers
#values back to back plus where each list ends, any packed array type
static func _put_lists(body: Dictionary, offsets_field: String, values_field: String, lists: Array, values: Variant) -> void:
	var offsets: PackedInt32Array = PackedInt32Array([0])
	
	for list: Variant in lists:
		values.append_array(list)
		offsets.append(values.size())
	
	body[offsets_field] = offsets
	body[values_field] = values

#the lists _put_lists() flattened, each a slice of the values
static func _split(offsets: PackedInt32Array, values: Variant) -> Array:
	var lists: Array = []
	
	for index: int in offsets.size() - 1:
		lists.append(values.slice(offsets[index], offsets[index + 1]))
	
	return lists

#length then that many bytes, empty if it runs past the end
static func _block_at(bytes: PackedByteArray, offset: int) -> PackedByteArray:
	if offset + 4 > bytes.size():
		return PackedByteArray()
	
	var size: int = bytes.decode_u32(offset)
	
	if size > bytes.size() - offset - 4:
		return PackedByteArray()
	
	return bytes.slice(offset + 4, offset + 4 + size)

#little endian, like FileAccess.store_32()
static func _u32_bytes(value: int) -> PackedByteArray:
	var bytes: PackedByteArray = PackedByteArray()
	bytes.resize(4)
	bytes.encode_u32(0, value)
	return bytes

static func _fields_problem(data: Variant, fields: Dictionary[String, int]) -> String:
	if typeof(data) != TYPE_DICTIONARY:
		return "it isn't a dictionary"
	
	for field: String in fields:
		if not data.has(field):
			return "%s is missing" % field
		
		if typeof(data[field]) != fields[field]:
			return "%s has the wrong type" % field
	
	return ""

static func _offsets_fit(offsets: PackedInt32Array, list_count: int, value_count: int) -> bool:
	if offsets.size() != list_count + 1 or offsets[0] != 0 or offsets[list_count] != value_count:
		return false
	
	for index: int in list_count:
		if offsets[index + 1] < offsets[index]:
			return false
	
	return true

static func _all_within(values: PackedInt32Array, lowest: int, past_highest: int) -> bool:
	for value: int in values:
		if value < lowest or value >= past_highest:
			return false
	
	return true

#endregion
