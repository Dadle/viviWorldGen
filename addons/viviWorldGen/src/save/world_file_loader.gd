@tool
extends ResourceFormatLoader

class_name vWorldFileLoader
##Lets load() read .vworld files, vWorldFile does the actual reading
#Godot registers loaders with a class_name by itself, nothing to set up


#region public APIs
func _get_recognized_extensions() -> PackedStringArray:
	return PackedStringArray([vWorldFile.EXTENSION])

func _handles_type(type: StringName) -> bool:
	return type == &"Resource" or type == &"vWorldGrid"

#gets asked about every file, non-worlds get an empty answer
func _get_resource_type(path: String) -> String:
	return "Resource" if _is_world_file(path) else ""

func _get_resource_script_class(path: String) -> String:
	return "vWorldGrid" if _is_world_file(path) else ""

func _load(path: String, _original_path: String, _use_sub_threads: bool, _cache_mode: int) -> Variant:
	var grid: vWorldGrid = vWorldFile.load_grid(path)
	
	if grid == null:
		return ERR_FILE_CORRUPT
	
	return grid

#endregion


#region helpers
func _is_world_file(path: String) -> bool:
	return path.get_extension().to_lower() == vWorldFile.EXTENSION

#endregion
