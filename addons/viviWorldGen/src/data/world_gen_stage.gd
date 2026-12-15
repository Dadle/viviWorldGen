extends RefCounted

class_name vWorldGenStage
##One pipeline step, its name and the call that runs it


var id: StringName
var run: Callable


#region setup & init
func _init(stage_id: StringName, stage_run: Callable) -> void:
	id = stage_id
	run = stage_run

#endregion
