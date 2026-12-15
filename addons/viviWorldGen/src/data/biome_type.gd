extends RefCounted

class_name vBiomeType
##Biome kinds with their map colors and display names


enum KIND {
	OCEAN,
	LAKE,
	GLACIER,
	TUNDRA,
	TAIGA,
	TEMPERATE_GRASSLAND,
	TEMPERATE_FOREST,
	TEMPERATE_RAINFOREST,
	SAVANNA,
	DESERT,
	TROPICAL_FOREST,
	TROPICAL_RAINFOREST,
	WETLAND,
	MOUNTAIN,
}


#both lists follow the KIND order
const COLORS: Array[Color] = [
	Color(0.12, 0.27, 0.45), #OCEAN
	Color(0.25, 0.46, 0.62), #LAKE
	Color(0.92, 0.95, 0.97), #GLACIER
	Color(0.62, 0.66, 0.61), #TUNDRA
	Color(0.22, 0.39, 0.30), #TAIGA
	Color(0.71, 0.74, 0.43), #TEMPERATE_GRASSLAND
	Color(0.31, 0.52, 0.27), #TEMPERATE_FOREST
	Color(0.18, 0.43, 0.31), #TEMPERATE_RAINFOREST
	Color(0.79, 0.72, 0.37), #SAVANNA
	Color(0.85, 0.78, 0.51), #DESERT
	Color(0.32, 0.55, 0.23), #TROPICAL_FOREST
	Color(0.16, 0.45, 0.21), #TROPICAL_RAINFOREST
	Color(0.34, 0.50, 0.43), #WETLAND
	Color(0.52, 0.47, 0.44), #MOUNTAIN
]

const NAMES: Array[String] = [
	"Ocean", "Lake", "Glacier", "Tundra", "Taiga",
	"Grassland", "Temperate Forest", "Temperate Rainforest",
	"Savanna", "Desert", "Tropical Forest", "Tropical Rainforest",
	"Wetland", "Mountain",
]


#region public APIs
##Map color for kind, magenta outside KIND so bad ids stand out
static func color(kind: int) -> Color:
	if kind < 0 or kind >= COLORS.size():
		return Color.MAGENTA
	
	return COLORS[kind]

##Display name for kind, "Unknown" outside KIND
static func display_name(kind: int) -> String:
	if kind < 0 or kind >= NAMES.size():
		return "Unknown"
	
	return NAMES[kind]

#endregion
