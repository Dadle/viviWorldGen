@tool
extends Resource

class_name vWorldGenSettings
##Every knob vWorldGenerator reads, saved as a .tres preset
#inspector ranges are the sensible ones, is_valid() only refuses what can't build


const MAX_CELL_COUNT: int = 100000 ##grid build time grows with the cell count squared
const MAX_CONTINENT_COUNT: int = 32


@export_group("Map")
@export var map_size: Vector2i = Vector2i(1600, 900)
@export_range(1, MAX_CELL_COUNT) var desired_cell_count: int = 12000
@export_range(0, 10) var relaxation_iterations: int = 0 ##lloyd passes, the hex lattice is pretty even already

@export_group("Land")
@export_range(1, MAX_CONTINENT_COUNT) var continent_count: int = 1
@export_range(0.0, 1.0, 0.01) var land_amount: float = 0.64 ##continent size, 0.64 gives about 38% land
@export_range(0.0, 1.0, 0.01, "or_greater") var coastline_roughness: float = 0.25

@export_group("Climate")
@export_range(-30.0, 50.0, 0.5, "or_less", "or_greater") var temperature_equator: float = 28.0
@export_range(-30.0, 50.0, 0.5, "or_less", "or_greater") var temperature_pole: float = 6.0
@export_range(0.0, 1.0, 0.01, "or_less", "or_greater") var equator_position: float = 1.0 ##0 = top edge, 1 = bottom edge, outside 0-1 puts it off the map
@export_range(0.05, 2.0, 0.05, "or_greater") var polar_extent: float = 1.0 ##distance in map heights to reach temperature_pole
@export var wind_direction: Vector2 = Vector2(1.0, 0.15)

@export_group("Rivers")
@export_range(0.0, 40.0, 0.5, "or_greater") var river_flux_threshold: float = 10.0 ##water a cell has to carry before it counts as a river


#region public APIs
##False if a setting can't build a world, with an error saying which
#better an error here than a hang or a half-built world
func is_valid() -> bool:
	var valid: bool = true
	
	if map_size.x < 1 or map_size.y < 1:
		push_error("map_size needs to be at least 1x1, got %s" % map_size)
		valid = false
	
	if desired_cell_count < 1 or desired_cell_count > MAX_CELL_COUNT:
		push_error("desired_cell_count needs to be 1 to %d, got %d" % [MAX_CELL_COUNT, desired_cell_count])
		valid = false
	
	if continent_count < 1 or continent_count > MAX_CONTINENT_COUNT:
		push_error("continent_count needs to be 1 to %d, got %d" % [MAX_CONTINENT_COUNT, continent_count])
		valid = false
	
	return valid

##Plain values by name, for places resources can't go like world files
func to_dictionary() -> Dictionary:
	var values: Dictionary = {}
	
	for property: Dictionary in _setting_properties():
		values[property.name] = get(property.name)
	
	return values

##Reads to_dictionary() values back, skipping unknown names and wrong types
#so older and newer files still load, defaults fill the gaps
func set_from_dictionary(values: Dictionary) -> void:
	for property: Dictionary in _setting_properties():
		if values.has(property.name) and typeof(values[property.name]) == property.type:
			set(property.name, values[property.name])

#endregion


#region helpers
#exported knobs only, group headers have no storage flag so they drop out
func _setting_properties() -> Array[Dictionary]:
	var properties: Array[Dictionary] = []
	
	for property: Dictionary in get_property_list():
		if property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and property.usage & PROPERTY_USAGE_STORAGE:
			properties.append(property)
	
	return properties

#endregion
