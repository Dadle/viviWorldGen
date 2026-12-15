extends RefCounted

class_name vClimateSimulator
##Fills in temperature and precipitation for every cell
#wind carries sea moisture inland in one upwind-sorted pass, raining three ways


const MAX_MOISTURE: float = 100.0
const BASE_RAIN_RATE: float = 0.06 ##share of the carried moisture that rains out per reference hop
const OROGRAPHIC_RATE: float = 0.5 ##rain per unit of climb, for the windward slopes
#cold air holds little water, so peaks and poles wring the air out
const CAPACITY_COLD: float = 8.0
const CAPACITY_WARM: float = 100.0
const CAPACITY_COLD_TEMPERATURE: float = -2.0
const CAPACITY_WARM_TEMPERATURE: float = 25.0
#high ground rains extra even when flat, so plateaus stay wet
const CONVECTION_MIN_HEIGHT: float = 45.0
const CONVECTION_RATE: float = 0.18 ##rain per unit of height above CONVECTION_MIN_HEIGHT, per reference hop
const EVAPOTRANSPIRATION_RETURN: float = 0.5 ##share of rain plants and soil give back to the air
const LAND_EVAPORATION: float = 0.8 ##moisture the air picks up per reference hop over land
const LAKE_RECHARGE: float = 30.0 ##moisture the air picks up per reference hop across a lake
const ALTITUDE_LAPSE: float = 0.32 ##degrees cooler per unit of height above sea level
#small floor plus slow noise so same-climate regions don't come out flat
const AMBIENT_PRECIPITATION: float = 0.5
const PRECIPITATION_NOISE_AMPLITUDE: float = 1.5
const PRECIPITATION_NOISE_FREQUENCY: float = 0.0045 ##per TUNED_MAP_SIZE pixel


#region public APIs
func simulate(grid: vWorldGrid, temperature_equator: float, temperature_pole: float, equator_position: float, polar_extent: float, wind_direction: Vector2, precipitation_noise_seed: int) -> void:
	_compute_temperature(grid, temperature_equator, temperature_pole, equator_position, polar_extent)
	_compute_precipitation(grid, wind_direction, precipitation_noise_seed)

#endregion


#region private methods
#linear falloff from the equator, then altitude cools it further
#a lake is as cold as its water surface, not its bed
func _compute_temperature(grid: vWorldGrid, temperature_equator: float, temperature_pole: float, equator_position: float, polar_extent: float) -> void:
	for cell: int in grid.cell_count:
		var latitude_ratio: float = clampf(grid.points[cell].y / grid.map_size.y, 0.0, 1.0)
		var equator_distance: float = clampf(absf(latitude_ratio - equator_position) / maxf(absf(polar_extent), 0.001), 0.0, 1.0)
		var base_temperature: float = lerpf(temperature_equator, temperature_pole, equator_distance)
		var altitude: float = grid.surface_height(cell) - vWorldGrid.SEA_LEVEL
		grid.temperature[cell] = base_temperature - altitude * ALTITUDE_LAPSE

func _compute_precipitation(grid: vWorldGrid, wind_direction: Vector2, precipitation_noise_seed: int) -> void:
	var wind: Vector2 = wind_direction.normalized()
	
	if wind == Vector2.ZERO:
		wind = Vector2.RIGHT
	
	var precipitation_noise: FastNoiseLite = FastNoiseLite.new()
	precipitation_noise.seed = precipitation_noise_seed
	precipitation_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	precipitation_noise.frequency = PRECIPITATION_NOISE_FREQUENCY / grid.map_scale()
	
	var hop_scale: float = grid.hop_scale()
	#compounded, so one long hop sheds as much as the short hops it spans
	var ambient_rate: float = 1.0 - pow(1.0 - BASE_RAIN_RATE, hop_scale)
	var projections: PackedFloat32Array = PackedFloat32Array()
	projections.resize(grid.cell_count)
	
	for cell: int in grid.cell_count:
		projections[cell] = grid.points[cell].dot(wind)
	
	var carried_moisture: PackedFloat32Array = PackedFloat32Array()
	carried_moisture.resize(grid.cell_count)
	carried_moisture.fill(0.0)
	
	for cell: int in _upwind_order(projections):
		var capacity: float = _moisture_capacity(grid.temperature[cell])
		var incoming_moisture: float = 0.0
		var upwind_height: float = 0.0
		var upwind_count: int = 0
		
		for neighbor: int in grid.neighbors[cell]:
			if projections[neighbor] < projections[cell]:
				incoming_moisture += carried_moisture[neighbor]
				upwind_height += grid.height[neighbor]
				upwind_count += 1
		
		if upwind_count > 0:
			incoming_moisture /= float(upwind_count)
			upwind_height /= float(upwind_count)
		
		else:
			incoming_moisture = capacity * 0.5 #upwind edge of the map, the air arrives half full
			upwind_height = grid.height[cell]
		
		#open sea and the frame top the air up to capacity, anything over rains out
		if grid.is_water(cell) and (grid.is_border_cell[cell] == 1 or not grid.is_lake(cell)):
			carried_moisture[cell] = capacity
			grid.precipitation[cell] = (capacity * ambient_rate + maxf(incoming_moisture - capacity, 0.0)) / hop_scale
			continue
		
		#lakes only top the air up partway
		if grid.is_water(cell):
			var recharged: float = minf(incoming_moisture + LAKE_RECHARGE * hop_scale, capacity)
			carried_moisture[cell] = recharged
			grid.precipitation[cell] = recharged * ambient_rate / hop_scale
			continue
		
		var rainfall: float = _land_rainfall(grid, cell, incoming_moisture, upwind_height, capacity, ambient_rate, hop_scale)
		var retained: float = incoming_moisture - rainfall + rainfall * EVAPOTRANSPIRATION_RETURN + LAND_EVAPORATION * hop_scale
		carried_moisture[cell] = clampf(retained, 0.0, capacity)
		var noise_offset: float = precipitation_noise.get_noise_2d(grid.points[cell].x, grid.points[cell].y) * PRECIPITATION_NOISE_AMPLITUDE
		grid.precipitation[cell] = maxf(rainfall / hop_scale + AMBIENT_PRECIPITATION + noise_offset, 0.0)

#overflow + ambient share + slope lift + convection, over this one hop
func _land_rainfall(grid: vWorldGrid, cell: int, incoming_moisture: float, upwind_height: float, capacity: float, ambient_rate: float, hop_scale: float) -> float:
	var moisture_factor: float = sqrt(incoming_moisture / MAX_MOISTURE)
	var forced_rain: float = maxf(incoming_moisture - capacity, 0.0)
	var ambient_rain: float = incoming_moisture * ambient_rate
	var height_gain: float = maxf(grid.height[cell] - upwind_height, 0.0)
	var orographic_rain: float = height_gain * OROGRAPHIC_RATE * moisture_factor
	var convection_rain: float = maxf(grid.height[cell] - CONVECTION_MIN_HEIGHT, 0.0) * CONVECTION_RATE * moisture_factor * hop_scale
	return minf(forced_rain + ambient_rain + orographic_rain + convection_rain, incoming_moisture)

#sorted by how far downwind, ties can't feed each other so order doesn't matter
func _upwind_order(projections: PackedFloat32Array) -> PackedInt32Array:
	var entries: Array[Array] = []
	entries.resize(projections.size())
	
	for cell: int in projections.size():
		entries[cell] = [projections[cell], cell]
	
	entries.sort()
	var order: PackedInt32Array = PackedInt32Array()
	order.resize(entries.size())
	
	for index: int in entries.size():
		order[index] = entries[index][1]
	
	return order

#endregion


#region helpers
func _moisture_capacity(temperature: float) -> float:
	var warmth: float = clampf((temperature - CAPACITY_COLD_TEMPERATURE) / (CAPACITY_WARM_TEMPERATURE - CAPACITY_COLD_TEMPERATURE), 0.0, 1.0)
	return lerpf(CAPACITY_COLD, CAPACITY_WARM, warmth)

#endregion
