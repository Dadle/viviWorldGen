extends RefCounted

class_name vWorldRiver
##One river, its cells in order plus a smoothed line to draw


var river_id: int = -1 ##its index in vWorldGrid.rivers
var parent_river_id: int = -1 ##the river it feeds, directly or through a lake, -1 at the sea
var cell_path: PackedInt32Array = PackedInt32Array() ##from its head down to where it ends
var smoothed_points: PackedVector2Array = PackedVector2Array() ##through each cell's middle, out onto the shore at the end
var point_widths: PackedFloat32Array = PackedFloat32Array() ##width at each smoothed point, in map units
