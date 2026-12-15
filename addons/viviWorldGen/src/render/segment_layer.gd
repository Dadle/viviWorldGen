@tool
extends Node2D

class_name vSegmentLayer
##Draws a batch of loose line segments, used for the coastlines


var _segments: PackedVector2Array = PackedVector2Array() ##two points per segment
var _line_color: Color = Color.BLACK
var _line_width: float = 1.0


#region public APIs
func set_segments(segments: PackedVector2Array, line_color: Color, line_width: float) -> void:
	_segments = segments
	_line_color = line_color
	_line_width = line_width
	queue_redraw()

#endregion


#region drawing
func _draw() -> void:
	if _segments.size() >= 2:
		draw_multiline(_segments, _line_color, _line_width)

#endregion
