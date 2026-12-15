extends CanvasLayer

class_name cellInfoPanel
##Panel on the right edge listing what a vWorldGrid holds for one cell
#rows are named after the grid fields they read, like grid.height[cell]


@onready var dock: Control = $dock
@onready var seed_label: Label = %seed_label
@onready var hint_label: Label = %hint_label
@onready var field_list: VBoxContainer = %field_list
@onready var cell_label: Label = %cell_label
@onready var points_value: Label = %points_value
@onready var neighbors_value: Label = %neighbors_value
@onready var feature_id_value: Label = %feature_id_value
@onready var height_value: Label = %height_value
@onready var water_level_value: Label = %water_level_value
@onready var distance_to_coast_value: Label = %distance_to_coast_value
@onready var biome_id_value: Label = %biome_id_value
@onready var temperature_value: Label = %temperature_value
@onready var precipitation_value: Label = %precipitation_value
@onready var flux_value: Label = %flux_value
@onready var flow_target_value: Label = %flow_target_value
@onready var river_id_value: Label = %river_id_value


#region public APIs
func show_seed(world_seed: int) -> void:
	seed_label.text = "seed %d" % world_seed

func show_generating() -> void:
	seed_label.text = "generating..."

##Fills every row from grid for cell, -1 or a null grid shows the hint
func show_cell(grid: vWorldGrid, cell: int) -> void:
	var has_cell: bool = grid != null and cell >= 0
	hint_label.visible = not has_cell
	field_list.visible = has_cell
	
	if not has_cell:
		return
	
	cell_label.text = "cell %d" % cell
	points_value.text = "(%d, %d)" % [grid.points[cell].x, grid.points[cell].y]
	neighbors_value.text = "%d cells" % grid.neighbors[cell].size()
	feature_id_value.text = _feature_text(grid, cell)
	height_value.text = "%.1f, %s" % [grid.height[cell], "land" if grid.is_land(cell) else "water"]
	water_level_value.text = _water_text(grid, cell)
	distance_to_coast_value.text = _coast_text(grid.distance_to_coast[cell])
	biome_id_value.text = "%d, %s" % [grid.biome_id[cell], vBiomeType.display_name(grid.biome_id[cell])]
	temperature_value.text = "%.1f °C" % grid.temperature[cell]
	precipitation_value.text = "%.1f" % grid.precipitation[cell]
	flux_value.text = "%.1f" % grid.flux[cell]
	flow_target_value.text = "none" if grid.flow_target[cell] < 0 else "cell %d" % grid.flow_target[cell]
	river_id_value.text = _river_text(grid, cell)

##Screen width the panel takes from the map
func covered_width() -> float:
	return dock.size.x if visible else 0.0

func covers(screen_position: Vector2) -> bool:
	return visible and dock.get_global_rect().has_point(screen_position)

#endregion


#region helpers
func _feature_text(grid: vWorldGrid, cell: int) -> String:
	var feature: vWorldFeature = grid.feature_of(cell)
	
	if feature == null:
		return "none"
	
	var type_name: String = String(vFeatureType.KIND.find_key(feature.type)).to_lower()
	var text: String = "%d, %s of %d cells" % [feature.feature_id, type_name, feature.cells.size()]
	
	if feature.type != vFeatureType.KIND.LAKE:
		return text
	
	if feature.is_closed_lake:
		return text + ", closed, nothing flows out"
	
	return text + ", spills into cell %d" % feature.outlet_cell

#water depth over water cells, sea level everywhere else
func _water_text(grid: vWorldGrid, cell: int) -> String:
	if grid.is_land(cell):
		return "%.1f" % grid.water_level[cell]
	
	return "%.1f, %.1f deep" % [grid.water_level[cell], grid.water_level[cell] - grid.height[cell]]

#in cells, plus on land and minus out on the water
func _coast_text(coast_distance: int) -> String:
	if coast_distance > 0:
		return "%d, inland" % coast_distance
	
	elif coast_distance < 0:
		return "%d, offshore" % coast_distance
	
	return "0"

func _river_text(grid: vWorldGrid, cell: int) -> String:
	var river: vWorldRiver = grid.river_of(cell)
	
	if river == null:
		return "none"
	
	if river.parent_river_id >= 0:
		return "%d, %d cells long, flows into %d" % [river.river_id, river.cell_path.size(), river.parent_river_id]
	
	return "%d, %d cells long" % [river.river_id, river.cell_path.size()]

#endregion
