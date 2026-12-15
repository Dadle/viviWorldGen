extends RefCounted

class_name vBiomeClassifier
##Picks each cell's biome from temperature and rain, after the special cases


const MOUNTAIN_HEIGHT: float = 60.0
const GLACIER_TEMPERATURE: float = -7.0
#wetlands are where big rivers get close to the sea
const WETLAND_FLUX: float = 35.0 ##per reference hop of cell width
const WETLAND_COAST_BAND: float = 4.0 ##in reference hops inland from the first coastal cell


#region public APIs
func classify(grid: vWorldGrid) -> void:
	for cell: int in grid.cell_count:
		grid.biome_id[cell] = _biome_for_cell(grid, cell)

#endregion


#region private methods
func _biome_for_cell(grid: vWorldGrid, cell: int) -> int:
	if grid.is_water(cell):
		return vBiomeType.KIND.LAKE if grid.is_lake(cell) else vBiomeType.KIND.OCEAN
	
	var temperature: float = grid.temperature[cell]
	
	if temperature < GLACIER_TEMPERATURE:
		return vBiomeType.KIND.GLACIER
	
	if grid.height[cell] >= MOUNTAIN_HEIGHT:
		return vBiomeType.KIND.MOUNTAIN
	
	if _is_wetland(grid, cell):
		return vBiomeType.KIND.WETLAND
	
	return _matrix_biome(temperature, grid.precipitation[cell])

#no sea = distance_to_coast 0 everywhere, so 0 can't count as coastal
func _is_wetland(grid: vWorldGrid, cell: int) -> bool:
	var hop_scale: float = grid.hop_scale()
	var coast_distance: int = grid.distance_to_coast[cell]
	var is_near_coast: bool = coast_distance >= 1 and (coast_distance - 1) * hop_scale < WETLAND_COAST_BAND
	return grid.flux[cell] / hop_scale >= WETLAND_FLUX and is_near_coast

#thresholds fit the simulated rain, most land gets 1.5-5, wet coasts 5-10
func _matrix_biome(temperature: float, precipitation: float) -> int:
	if temperature < 0.0:
		return vBiomeType.KIND.TUNDRA if precipitation < 2.5 else vBiomeType.KIND.TAIGA
	
	if temperature < 12.0:
		if precipitation < 2.2:
			return vBiomeType.KIND.TEMPERATE_GRASSLAND
		
		if precipitation < 6.0:
			return vBiomeType.KIND.TAIGA
		
		return vBiomeType.KIND.TEMPERATE_FOREST
	
	if temperature < 21.0:
		if precipitation < 2.2:
			return vBiomeType.KIND.TEMPERATE_GRASSLAND
		
		if precipitation < 7.0:
			return vBiomeType.KIND.TEMPERATE_FOREST
		
		return vBiomeType.KIND.TEMPERATE_RAINFOREST
	
	#deserts only show up in warm rain shadows and deep warm interiors
	if precipitation < 1.6:
		return vBiomeType.KIND.DESERT
	
	if precipitation < 4.2:
		return vBiomeType.KIND.SAVANNA
	
	if precipitation < 8.0:
		return vBiomeType.KIND.TROPICAL_FOREST
	
	return vBiomeType.KIND.TROPICAL_RAINFOREST

#endregion
