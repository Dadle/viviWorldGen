extends RefCounted

class_name vWorldFeature
##One ocean, lake or landmass, a connected patch of water or land


var feature_id: int = -1
var type: vFeatureType.KIND = vFeatureType.KIND.OCEAN
var cells: PackedInt32Array = PackedInt32Array()

#lakes only, the rest keep the defaults
var water_level: float = vWorldGrid.SEA_LEVEL ##water surface, every lake cell sits below it
var outlet_cell: int = -1 ##the cell the lake spills into, -1 when nothing flows out
var is_closed_lake: bool = false ##evaporation takes all its inflow, so it never spills
