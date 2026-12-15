@tool
extends Resource

class_name vWorldGrid
##Generated world data, parallel arrays indexed by cell id
#saves and loads as a .vworld file through ResourceSaver.save() and load()


const SEA_LEVEL: float = 20.0 ##heights run 0-100, locked since everything is tuned around it
#per-hop rates are tuned at this cell count, hop_scale() converts for the rest
const REFERENCE_CELL_COUNT: int = 12000
#pixel lengths are tuned at this size, map_scale() converts for the rest
const TUNED_MAP_SIZE: Vector2 = Vector2(1600.0, 900.0)


#what it was made from, so the same world can be made again
var world_seed: int = 0
var settings: vWorldGenSettings = null ##null if built by hand
var generator_version: String = "" ##empty if built by hand

var map_size: Vector2 = Vector2.ZERO
var cell_count: int = 0
var cell_spacing: float = 0.0 ##distance between neighbors, 0 = unknown

#cell graph
var points: PackedVector2Array = PackedVector2Array()
var neighbors: Array[PackedInt32Array] = []
var cell_polygons: Array[PackedVector2Array] = [] ##cut to the map, empty for frame cells
var is_border_cell: PackedByteArray = PackedByteArray() ##1 for the frame just outside the map

#per-cell fields
var height: PackedFloat32Array = PackedFloat32Array()
var water_level: PackedFloat32Array = PackedFloat32Array() ##SEA_LEVEL outside lakes, cells below it are under water
var feature_id: PackedInt32Array = PackedInt32Array()
var distance_to_coast: PackedInt32Array = PackedInt32Array()
var temperature: PackedFloat32Array = PackedFloat32Array()
var precipitation: PackedFloat32Array = PackedFloat32Array()
var flux: PackedFloat32Array = PackedFloat32Array()
var river_id: PackedInt32Array = PackedInt32Array()
var flow_target: PackedInt32Array = PackedInt32Array() ##next cell downhill, a lake's outlet for its cells, -1 at sea
var biome_id: PackedInt32Array = PackedInt32Array()

var features: Array[vWorldFeature] = []
var rivers: Array[vWorldRiver] = []


#region setup & init
func resize_cell_arrays(new_cell_count: int) -> void:
	cell_count = new_cell_count
	neighbors.resize(new_cell_count)
	cell_polygons.resize(new_cell_count)
	is_border_cell.resize(new_cell_count)
	height.resize(new_cell_count)
	water_level.resize(new_cell_count)
	feature_id.resize(new_cell_count)
	distance_to_coast.resize(new_cell_count)
	temperature.resize(new_cell_count)
	precipitation.resize(new_cell_count)
	flux.resize(new_cell_count)
	river_id.resize(new_cell_count)
	flow_target.resize(new_cell_count)
	biome_id.resize(new_cell_count)
	
	is_border_cell.fill(0)
	height.fill(0.0)
	water_level.fill(SEA_LEVEL)
	feature_id.fill(-1)
	distance_to_coast.fill(0)
	temperature.fill(0.0)
	precipitation.fill(0.0)
	flux.fill(0.0)
	river_id.fill(-1)
	flow_target.fill(-1)
	biome_id.fill(-1)

#endregion


#region public APIs
func is_land(cell: int) -> bool:
	return height[cell] >= water_level[cell]

func is_water(cell: int) -> bool:
	return height[cell] < water_level[cell]

##Height of the ground, or of the water over it
func surface_height(cell: int) -> float:
	return maxf(height[cell], water_level[cell])

##Water not connected to the open sea, after the features stage
func is_lake(cell: int) -> bool:
	var feature: vWorldFeature = feature_of(cell)
	return feature != null and feature.type == vFeatureType.KIND.LAKE

##The cell at position, same space as points, -1 off the map
#it's voronoi, so the closest point wins
func cell_at(position: Vector2) -> int:
	if not Rect2(Vector2.ZERO, map_size).has_point(position):
		return -1
	
	var nearest_cell: int = -1
	var nearest_distance: float = INF
	
	for cell: int in cell_count:
		if is_border_cell[cell] == 1:
			continue
		
		var distance: float = points[cell].distance_squared_to(position)
		
		if distance < nearest_distance:
			nearest_distance = distance
			nearest_cell = cell
	
	return nearest_cell

##The ocean, lake or landmass of cell, null before the features stage
func feature_of(cell: int) -> vWorldFeature:
	var cell_feature: int = feature_id[cell]
	
	if cell_feature < 0 or cell_feature >= features.size():
		return null
	
	return features[cell_feature]

##The river flowing through cell, null when there's none
func river_of(cell: int) -> vWorldRiver:
	var cell_river: int = river_id[cell]
	
	if cell_river < 0 or cell_river >= rivers.size():
		return null
	
	return rivers[cell_river]

##Hop length next to the reference grid's, 2 with a quarter of the cells
func hop_scale() -> float:
	var reference_hop: float = reference_spacing()
	
	if cell_spacing > 0.0 and reference_hop > 0.0:
		return cell_spacing / reference_hop
	
	#hand-built grids might not know their spacing, so we go by cell count
	return sqrt(float(REFERENCE_CELL_COUNT) / maxi(is_border_cell.count(0), 1))

##Neighbor distance on the reference grid for this map size
func reference_spacing() -> float:
	return vGridBuilder.spacing_for(map_size, REFERENCE_CELL_COUNT)

##This map's size next to TUNED_MAP_SIZE, 1 at that size
func map_scale() -> float:
	var scale: float = reference_spacing() / vGridBuilder.spacing_for(TUNED_MAP_SIZE, REFERENCE_CELL_COUNT)
	
	#a grid without a map size gets treated as the tuned size
	if scale <= 0.0:
		return 1.0
	
	return scale

#endregion


#region resource storage
#one storage property with the .vworld bytes, so duplicate() and reloads carry it all
func _get_property_list() -> Array[Dictionary]:
	return [{"name": "world_data", "type": TYPE_PACKED_BYTE_ARRAY, "usage": PROPERTY_USAGE_STORAGE}]

func _get(property: StringName) -> Variant:
	if property == &"world_data":
		return vWorldFile.to_bytes(self)
	
	return null

#bad bytes leave the world as it was, vWorldFile reports what's wrong
func _set(property: StringName, value: Variant) -> bool:
	if property != &"world_data":
		return false
	
	if value is PackedByteArray and not value.is_empty():
		vWorldFile.from_bytes(value, self)
	
	return true

#endregion
