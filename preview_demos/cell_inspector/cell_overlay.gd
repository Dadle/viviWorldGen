extends Node2D

class_name cellOverlay
##Highlights one cell over the map, optionally its neighbors, river and feature
#the inspector keeps one for the hovered cell and one for the pick


const NEIGHBOR_OUTLINE: Color = Color(1.0, 1.0, 1.0, 0.5)
const NEIGHBOR_OUTLINE_WIDTH: float = 1.0
const RIVER_COLOR: Color = Color(0.55, 0.9, 1.0, 0.95)
const RIVER_WIDTH: float = 3.0
const FEATURE_FILL: Color = Color(1.0, 0.92, 0.55, 0.15)


@export var cell_fill: Color = Color(1.0, 1.0, 1.0, 0.0)
@export var cell_outline: Color = Color(1.0, 1.0, 1.0, 0.8)
@export var outline_width: float = 1.5
@export var show_neighbors: bool = false
@export var show_river: bool = false
@export var show_feature: bool = false ##tints the ocean, lake or landmass the cell is part of

var _grid: vWorldGrid = null
var _cell: int = -1


#region public APIs
##Draws cell from the next frame on, -1 or a null grid clears it
func show_cell(grid: vWorldGrid, cell: int) -> void:
	_grid = grid
	_cell = cell
	queue_redraw()

#endregion


#region drawing
func _draw() -> void:
	if _grid == null or _cell < 0:
		return
	
	if show_feature:
		_draw_feature()
	
	if show_river:
		_draw_river()
	
	if show_neighbors:
		for neighbor: int in _grid.neighbors[_cell]:
			_draw_outline(_grid.cell_polygons[neighbor], NEIGHBOR_OUTLINE, NEIGHBOR_OUTLINE_WIDTH)
	
	var polygon: PackedVector2Array = _grid.cell_polygons[_cell]
	
	if cell_fill.a > 0.0 and polygon.size() >= 3:
		draw_colored_polygon(polygon, cell_fill)
	
	_draw_outline(polygon, cell_outline, outline_width)

func _draw_feature() -> void:
	var feature: vWorldFeature = _grid.feature_of(_cell)
	
	if feature == null:
		return
	
	for cell: int in feature.cells:
		var polygon: PackedVector2Array = _grid.cell_polygons[cell]
		
		if polygon.size() >= 3:
			draw_colored_polygon(polygon, FEATURE_FILL)

#the renderer's line at one width so it stands out
func _draw_river() -> void:
	var river: vWorldRiver = _grid.river_of(_cell)
	
	if river == null:
		return
	
	draw_polyline(river.smoothed_points, RIVER_COLOR, RIVER_WIDTH, true)

#frame cells have no polygon, so they get no outline
func _draw_outline(polygon: PackedVector2Array, color: Color, width: float) -> void:
	if polygon.size() < 3:
		return
	
	var closed_polygon: PackedVector2Array = polygon.duplicate()
	closed_polygon.append(polygon[0])
	draw_polyline(closed_polygon, color, width, true)

#endregion
