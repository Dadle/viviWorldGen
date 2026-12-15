@tool
extends ResourceFormatSaver

class_name vWorldFileSaver
##Lets ResourceSaver.save() write .vworld files, vWorldFile does the actual writing
#same as the loader, Godot registers it through class_name


#region public APIs
func _recognize(resource: Resource) -> bool:
	return resource is vWorldGrid

func _get_recognized_extensions(resource: Resource) -> PackedStringArray:
	if resource is vWorldGrid:
		return PackedStringArray([vWorldFile.EXTENSION])
	
	return PackedStringArray()

func _save(resource: Resource, path: String, _flags: int) -> Error:
	return vWorldFile.save_grid(resource as vWorldGrid, path)

#endregion
