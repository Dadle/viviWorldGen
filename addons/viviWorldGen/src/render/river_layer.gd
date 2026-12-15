@tool
extends Node2D

class_name vRiverLayer
##Draws rivers as soft-edged triangle strips that widen downstream
#one triangle array, antialiased engine lines were way slower


var _vertices: PackedVector2Array = PackedVector2Array()
var _colors: PackedColorArray = PackedColorArray()
var _indices: PackedInt32Array = PackedInt32Array()


#region public APIs
##Each river's line and its width per point, feather in the same units
func set_rivers(lines: Array[PackedVector2Array], point_widths: Array[PackedFloat32Array], river_color: Color, feather: float) -> void:
	_vertices.clear()
	_colors.clear()
	_indices.clear()
	
	for river: int in lines.size():
		_add_strip(lines[river], point_widths[river], river_color, feather)
	
	queue_redraw()

#endregion


#region drawing
func _draw() -> void:
	if not _indices.is_empty():
		RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), _indices, _vertices, _colors)

#endregion


#region helpers
#4 vertices per point, faded edge, core, core, faded edge, 3 quads to the next
func _add_strip(line: PackedVector2Array, widths: PackedFloat32Array, river_color: Color, feather: float) -> void:
	var last: int = line.size() - 1
	var faded_color: Color = Color(river_color, 0.0)
	
	for index: int in line.size():
		var first_vertex: int = _vertices.size()
		var across: Vector2 = (line[mini(index + 1, last)] - line[maxi(index - 1, 0)]).orthogonal().normalized()
		var core_half: float = absf(widths[index] - feather) * 0.5
		var outer_half: float = (widths[index] + feather) * 0.5
		var core_color: Color = Color(river_color, river_color.a * minf(widths[index] / feather, 1.0))
		_vertices.append_array(PackedVector2Array([line[index] + across * outer_half, line[index] + across * core_half,
				line[index] - across * core_half, line[index] - across * outer_half]))
		_colors.append_array(PackedColorArray([faded_color, core_color, core_color, faded_color]))
		
		if index == last:
			continue
		
		for band: int in 3:
			var near_vertex: int = first_vertex + band
			var far_vertex: int = near_vertex + 4
			_indices.append_array(PackedInt32Array([near_vertex, near_vertex + 1, far_vertex, near_vertex + 1, far_vertex + 1, far_vertex]))

#endregion
