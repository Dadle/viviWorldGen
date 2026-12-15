extends RefCounted

class_name vHeightmapGenerator
##Shapes the land, heights 0 to 100 with sea level at 20
#blob templates for detail, then a noisy continent mask cuts out the land


#blob decay per reference hop, longer hops compound it
const HILL_POWER: float = 0.97
const RANGE_POWER: float = 0.9
const SPREAD_JITTER_MIN: float = 0.9
const SPREAD_JITTER_MAX: float = 1.1
const RIDGE_WANDER_MIN: float = 0.82
const RIDGE_WANDER_MAX: float = 1.18
const PICK_ATTEMPTS: int = 48
const MAX_HEIGHT: float = 100.0
const MAX_SMOOTHING_BLEND: float = 0.5 ##per pass, above this it stops acting like diffusion

const CONTINENT_LAND_FLOOR: float = 30.0 ##min height inside the mask so interiors clear sea level
#frequencies per TUNED_MAP_SIZE pixel, map_scale() stretches them to fit
const CONTINENT_NOISE_FREQUENCY: float = 0.0016
const CONTINENT_NOISE_OCTAVES: int = 4
const CONTINENT_CENTER_JITTER: float = 0.04 ##of the shorter map side, for a lone continent
const CONTINENT_CENTER_CANDIDATES: int = 24 ##spots tried per continent, farthest from the others wins
const CONTINENT_EDGE_MARGIN: float = 0.65 ##of its extent, kept between its center and the map edge
const CONTINENT_LAND_REACH: float = 0.75 ##of its extent, roughly where the coast ends up
#hills land anywhere, so without this a continent can miss out and sink whole
const CONTINENT_CORE_RISE: float = 10.0 ##at each continent's center, fading to 0 at its edge
const CONTINENT_NEIGHBOR_SHARE: float = 0.55 ##of the way to a neighbor's center a continent may reach
#straits keep sea between neighbors, sizes in shares of the shorter map side
const STRAIT_SHORE_SLOPE: float = 0.12 ##how far the shore takes to rise
const STRAIT_OPEN_WIDTH: float = 0.02 ##always stays sea
const STRAIT_MIN_CELLS: float = 3.0 ##in cell spacings, so coarse grids keep sea in the band
const STRAIT_BEND: float = 0.08 ##how far noise bends it
const STRAIT_BEND_FREQUENCY: float = 0.0012 ##lower than the coastline's, so the bend can't pinch a strait shut
const STRAIT_BEND_OCTAVES: int = 2
#a shallow dip toward each strait, so facing coasts round off on their own like any other coast
#without it they run into the steep shore above and come out ruler-straight
const STRAIT_TRENCH_DEPTH: float = 0.3 ##falloff taken off right at the strait
const STRAIT_TRENCH_REACH: float = 0.3 ##of the gap between the two centers, how far the dip reaches either way
const CONTINENT_RADIUS_MIN: float = 0.44 ##of the shorter map side, at land_amount 0
const CONTINENT_RADIUS_MAX: float = 0.72 ##of the shorter map side, at land_amount 1
#wider than tall for 16:9, kept tight so land area doesn't swing between seeds
const CONTINENT_STRETCH_X: Vector2 = Vector2(1.2, 1.5)
const CONTINENT_STRETCH_Y: Vector2 = Vector2(0.8, 0.92)
const BORDER_MARGIN: float = 0.03 ##ocean frame along the map edge


#region public APIs
##Raises continent_count landmasses, land_amount (0-1) sets how big they get
func generate(grid: vWorldGrid, rng: RandomNumberGenerator, continent_count: int, land_amount: float, coastline_roughness: float) -> void:
	var centers: Array[Vector2] = []
	var extents: Array[Vector2] = []
	
	#lone continent rolls its spot before its size, so existing seeds don't change
	if continent_count <= 1:
		centers.append(_middle_center(grid, rng))
		extents = _continent_extents(grid, 1, land_amount, rng)
	
	else:
		extents = _continent_extents(grid, continent_count, land_amount, rng)
		centers = _spread_continent_centers(grid, extents, rng)
		_fit_continents_between(centers, extents)
	
	add_range(grid, 1, Vector2(50.0, 78.0), rng)
	add_hill(grid, 5, Vector2(22.0, 40.0), Vector2(0.18, 0.82), Vector2(0.18, 0.82), rng)
	add_hill(grid, 14, Vector2(9.0, 20.0), Vector2(0.12, 0.88), Vector2(0.12, 0.88), rng)
	add_range(grid, 2, Vector2(28.0, 46.0), rng)
	smooth(grid, 1, 0.4)
	add_trough(grid, 3, Vector2(12.0, 20.0), rng)
	
	_apply_continental_mask(grid, centers, extents, coastline_roughness, rng)
	
	#pits after the mask so some basins dip below sea level into lakes
	add_pit(grid, 4, Vector2(28.0, 44.0), Vector2(0.25, 0.75), Vector2(0.25, 0.75), rng)
	smooth(grid, 1, 0.2)

func add_hill(grid: vWorldGrid, count: int, height_range: Vector2, x_range: Vector2, y_range: Vector2, rng: RandomNumberGenerator) -> void:
	for index: int in count:
		var start_cell: int = _pick_cell_in_region(grid, x_range, y_range, rng)
		
		if start_cell < 0:
			continue
		
		var base_height: float = rng.randf_range(height_range.x, height_range.y)
		var seeds: Array[int] = [start_cell]
		var seed_values: Dictionary[int, float] = {start_cell: base_height}
		_spread_from_seeds(grid, seeds, seed_values, HILL_POWER, rng, 1.0)

func add_pit(grid: vWorldGrid, count: int, depth_range: Vector2, x_range: Vector2, y_range: Vector2, rng: RandomNumberGenerator) -> void:
	for index: int in count:
		var start_cell: int = _pick_cell_in_region(grid, x_range, y_range, rng)
		
		if start_cell < 0:
			continue
		
		var base_depth: float = rng.randf_range(depth_range.x, depth_range.y)
		var seeds: Array[int] = [start_cell]
		var seed_values: Dictionary[int, float] = {start_cell: base_depth}
		_spread_from_seeds(grid, seeds, seed_values, HILL_POWER, rng, -1.0)

func add_range(grid: vWorldGrid, count: int, height_range: Vector2, rng: RandomNumberGenerator) -> void:
	_add_linear_feature(grid, count, height_range, rng, 1.0)

func add_trough(grid: vWorldGrid, count: int, depth_range: Vector2, rng: RandomNumberGenerator) -> void:
	_add_linear_feature(grid, count, depth_range, rng, -1.0)

##Blends every interior cell toward the average of itself and its neighbors
##blend_factor is tuned on the reference grid, other cell counts get scaled to match
func smooth(grid: vWorldGrid, iterations: int, blend_factor: float) -> void:
	#diffusion, so half the spacing needs four times the blend to reach as far
	var scaled_blend: float = blend_factor / pow(grid.hop_scale(), 2.0)
	var passes_per_iteration: int = ceili(scaled_blend / MAX_SMOOTHING_BLEND)
	var blend_per_pass: float = scaled_blend / passes_per_iteration
	
	for pass_index: int in iterations * passes_per_iteration:
		_smooth_pass(grid, blend_per_pass)

#endregion


#region private methods
func _middle_center(grid: vWorldGrid, rng: RandomNumberGenerator) -> Vector2:
	var center_jitter: float = minf(grid.map_size.x, grid.map_size.y) * CONTINENT_CENTER_JITTER
	var jitter_offset: Vector2 = Vector2(rng.randf_range(-center_jitter, center_jitter), rng.randf_range(-center_jitter, center_jitter))
	return grid.map_size * 0.5 + jitter_offset

#best of a few random spots, farthest from the ones placed so far
func _spread_continent_centers(grid: vWorldGrid, extents: Array[Vector2], rng: RandomNumberGenerator) -> Array[Vector2]:
	var centers: Array[Vector2] = []
	
	for extent: Vector2 in extents:
		var best_center: Vector2 = _random_center_within(grid, extent, rng)
		var best_distance: float = _distance_to_nearest(best_center, centers)
		
		for attempt: int in CONTINENT_CENTER_CANDIDATES - 1:
			var candidate: Vector2 = _random_center_within(grid, extent, rng)
			var distance: float = _distance_to_nearest(candidate, centers)
			
			if distance > best_distance:
				best_distance = distance
				best_center = candidate
		
		centers.append(best_center)
	
	return centers

#the trench rounds off a coast that comes close to a neighbor, but well past halfway it can't, so we shrink it to stop short
func _fit_continents_between(centers: Array[Vector2], extents: Array[Vector2]) -> void:
	for index: int in centers.size():
		var fit_scale: float = 1.0
		
		for other: int in centers.size():
			var gap: Vector2 = centers[other] - centers[index]
			
			if other == index or gap.is_zero_approx():
				continue
			
			var direction: Vector2 = gap.normalized()
			var stretched: Vector2 = Vector2(direction.x / maxf(extents[index].x, 1.0), direction.y / maxf(extents[index].y, 1.0))
			var reach: float = CONTINENT_LAND_REACH / stretched.length()
			fit_scale = minf(fit_scale, gap.length() * CONTINENT_NEIGHBOR_SHARE / reach)
		
		extents[index] *= fit_scale

#far enough from the edge that most of the continent fits
func _random_center_within(grid: vWorldGrid, extent: Vector2, rng: RandomNumberGenerator) -> Vector2:
	var margin: Vector2 = (extent * CONTINENT_EDGE_MARGIN).min(grid.map_size * 0.5)
	return Vector2(
			rng.randf_range(margin.x, grid.map_size.x - margin.x),
			rng.randf_range(margin.y, grid.map_size.y - margin.y))

func _continent_extents(grid: vWorldGrid, count: int, land_amount: float, rng: RandomNumberGenerator) -> Array[Vector2]:
	var min_dimension: float = minf(grid.map_size.x, grid.map_size.y)
	var size_factor: float = lerpf(CONTINENT_RADIUS_MIN, CONTINENT_RADIUS_MAX, clampf(land_amount, 0.0, 1.0))
	var base_radius: float = min_dimension * size_factor / sqrt(float(maxi(count, 1))) #more continents share the same land
	var extents: Array[Vector2] = []
	
	for index: int in count:
		extents.append(Vector2(
				base_radius * rng.randf_range(CONTINENT_STRETCH_X.x, CONTINENT_STRETCH_X.y),
				base_radius * rng.randf_range(CONTINENT_STRETCH_Y.x, CONTINENT_STRETCH_Y.y)))
	
	return extents

#heights times a 0-1 mask, the nearest continent's falloff plus noise
func _apply_continental_mask(grid: vWorldGrid, centers: Array[Vector2], extents: Array[Vector2], roughness: float, rng: RandomNumberGenerator) -> void:
	var map_scale: float = grid.map_scale()
	var warp: FastNoiseLite = _continent_noise(rng.randi(), CONTINENT_NOISE_FREQUENCY / map_scale, CONTINENT_NOISE_OCTAVES)
	#seeded off the coastline noise, pulling from rng would change every old seed
	var bend_x: FastNoiseLite = _continent_noise(warp.seed + 1, STRAIT_BEND_FREQUENCY / map_scale, STRAIT_BEND_OCTAVES)
	var bend_y: FastNoiseLite = _continent_noise(warp.seed + 2, STRAIT_BEND_FREQUENCY / map_scale, STRAIT_BEND_OCTAVES)
	var short_side: float = minf(grid.map_size.x, grid.map_size.y)
	var bend_distance: float = short_side * STRAIT_BEND
	var shore_slope: float = short_side * STRAIT_SHORE_SLOPE
	var open_half_width: float = _strait_open_half_width(grid)
	
	for cell: int in grid.cell_count:
		if grid.is_border_cell[cell] == 1:
			continue
		
		var point: Vector2 = grid.points[cell]
		var falloff: float = _nearest_continent_falloff(point, centers, extents)
		var land_height: float = maxf(grid.height[cell], CONTINENT_LAND_FLOOR)
		var strait_distance: float = INF
		
		if centers.size() > 1:
			land_height += CONTINENT_CORE_RISE * maxf(falloff, 0.0)
			var bent_point: Vector2 = point + bend_distance * Vector2(bend_x.get_noise_2d(point.x, point.y), bend_y.get_noise_2d(point.x, point.y))
			var split: Vector2 = _nearest_split(bent_point, centers)
			strait_distance = split.x
			var trench_reach: float = maxf(split.y * STRAIT_TRENCH_REACH, 1.0)
			falloff -= STRAIT_TRENCH_DEPTH * maxf(0.0, 1.0 - strait_distance / trench_reach)
			falloff = minf(falloff, (strait_distance - open_half_width) / shore_slope)
		
		var distortion: float = warp.get_noise_2d(point.x, point.y) * roughness
		var mask: float = smoothstep(0.0, 0.5, falloff + distortion) * _ocean_frame(grid, point)
		
		#noise could still push a shore across, so the strait's middle stays sea regardless
		if centers.size() > 1:
			mask *= smoothstep(open_half_width, open_half_width * 2.0, strait_distance)
		
		grid.height[cell] = minf(land_height * mask, MAX_HEIGHT)

#1 at a continent's center, 0 on its ellipse, negative outside it
func _nearest_continent_falloff(point: Vector2, centers: Array[Vector2], extents: Array[Vector2]) -> float:
	var falloff: float = -2.0
	
	for index: int in centers.size():
		var delta: Vector2 = point - centers[index]
		var normalized: Vector2 = Vector2(delta.x / maxf(extents[index].x, 1.0), delta.y / maxf(extents[index].y, 1.0))
		falloff = maxf(falloff, 1.0 - normalized.length())
	
	return falloff

#x is the distance to the edge of the nearest center's voronoi cell, the halfway line, y how far apart the two centers it splits are
#INF and 0 when every other center sits on the same spot
func _nearest_split(point: Vector2, centers: Array[Vector2]) -> Vector2:
	var nearest_index: int = 0
	
	for index: int in centers.size():
		if point.distance_squared_to(centers[index]) < point.distance_squared_to(centers[nearest_index]):
			nearest_index = index
	
	var nearest_center: Vector2 = centers[nearest_index]
	var split_distance: float = INF
	var split_gap: float = 0.0
	
	for index: int in centers.size():
		var center_gap: float = nearest_center.distance_to(centers[index])
		
		#two centers on the same spot have no line between them, they just merge
		if index == nearest_index or center_gap <= 0.0:
			continue
		
		var distance_to_line: float = (point.distance_squared_to(centers[index]) - point.distance_squared_to(nearest_center)) / (2.0 * center_gap)
		
		if distance_to_line < split_distance:
			split_distance = distance_to_line
			split_gap = center_gap
	
	return Vector2(split_distance, split_gap)

#0 right on the map edge, 1 once we're past BORDER_MARGIN
func _ocean_frame(grid: vWorldGrid, point: Vector2) -> float:
	var edge_x: float = minf(point.x, grid.map_size.x - point.x) / grid.map_size.x
	var edge_y: float = minf(point.y, grid.map_size.y - point.y) / grid.map_size.y
	return smoothstep(0.0, BORDER_MARGIN, minf(edge_x, edge_y))

func _add_linear_feature(grid: vWorldGrid, count: int, magnitude_range: Vector2, rng: RandomNumberGenerator, height_sign: float) -> void:
	for index: int in count:
		var start_cell: int = _pick_interior_cell(grid, rng)
		var end_cell: int = _pick_interior_cell(grid, rng)
		
		if start_cell < 0 or end_cell < 0:
			continue
		
		var ridge: PackedInt32Array = _trace_ridge(grid, start_cell, end_cell, rng)
		var magnitude: float = rng.randf_range(magnitude_range.x, magnitude_range.y)
		var seeds: Array[int] = []
		var seed_values: Dictionary[int, float] = {}
		
		for cell: int in ridge:
			seeds.append(cell)
			seed_values[cell] = magnitude * rng.randf_range(SPREAD_JITTER_MIN, SPREAD_JITTER_MAX)
		
		_spread_from_seeds(grid, seeds, seed_values, RANGE_POWER, rng, height_sign)

#flood out from the seeds, weaker each step, times height_sign
func _spread_from_seeds(grid: vWorldGrid, seeds: Array[int], seed_values: Dictionary[int, float], decay_power: float, rng: RandomNumberGenerator, height_sign: float) -> void:
	var change: PackedFloat32Array = PackedFloat32Array()
	change.resize(grid.cell_count)
	change.fill(-1.0) #untouched, a real spread never drops below 1
	var queue: PackedInt32Array = PackedInt32Array()
	
	for seed_cell: int in seeds:
		#negative magnitude = NaN out of pow() and the flood never ends, so clamp to 0
		change[seed_cell] = maxf(seed_values[seed_cell], 0.0)
		queue.append(seed_cell)
	
	var all_neighbors: Array[PackedInt32Array] = grid.neighbors
	var border_flags: PackedByteArray = grid.is_border_cell
	var hop_decay_power: float = pow(decay_power, grid.hop_scale())
	var head: int = 0
	
	while head < queue.size():
		var current: int = queue[head]
		head += 1
		var decayed_change: float = pow(change[current], hop_decay_power)
		
		for neighbor: int in all_neighbors[current]:
			if border_flags[neighbor] == 1 or change[neighbor] >= 0.0:
				continue
			
			var spread: float = decayed_change * rng.randf_range(SPREAD_JITTER_MIN, SPREAD_JITTER_MAX)
			
			if spread < 1.0:
				continue
			
			change[neighbor] = spread
			queue.append(neighbor)
	
	for cell: int in grid.cell_count:
		if change[cell] >= 0.0:
			grid.height[cell] = clampf(grid.height[cell] + height_sign * change[cell], 0.0, MAX_HEIGHT)

func _smooth_pass(grid: vWorldGrid, blend_factor: float) -> void:
	var smoothed: PackedFloat32Array = grid.height.duplicate()
	
	for cell: int in grid.cell_count:
		if grid.is_border_cell[cell] == 1:
			continue
		
		var total: float = grid.height[cell]
		var sample_count: int = 1
		
		for neighbor: int in grid.neighbors[cell]:
			total += grid.height[neighbor]
			sample_count += 1
		
		var local_average: float = total / float(sample_count)
		smoothed[cell] = lerpf(grid.height[cell], local_average, blend_factor)
	
	grid.height = smoothed

#walk toward end_cell, the wander keeps ridges from running dead straight
func _trace_ridge(grid: vWorldGrid, start_cell: int, end_cell: int, rng: RandomNumberGenerator) -> PackedInt32Array:
	var ridge: PackedInt32Array = PackedInt32Array([start_cell])
	var current: int = start_cell
	var target: Vector2 = grid.points[end_cell]
	var steps_left: int = grid.cell_count #the wander can circle the target, so we cap the walk
	
	while current != end_cell and steps_left > 0:
		steps_left -= 1
		var best_cell: int = -1
		var best_distance: float = INF
		
		for neighbor: int in grid.neighbors[current]:
			if grid.is_border_cell[neighbor] == 1:
				continue
			
			var wander: float = rng.randf_range(RIDGE_WANDER_MIN, RIDGE_WANDER_MAX)
			var distance: float = grid.points[neighbor].distance_squared_to(target) * wander
			
			if distance < best_distance:
				best_distance = distance
				best_cell = neighbor
		
		if best_cell < 0:
			break
		
		current = best_cell
		ridge.append(current)
	
	return ridge

#INF with no centers yet, so any spot does for the first one
func _distance_to_nearest(point: Vector2, centers: Array[Vector2]) -> float:
	var nearest: float = INF
	
	for center: Vector2 in centers:
		nearest = minf(nearest, center.distance_to(point))
	
	return nearest

#endregion


#region helpers
func _continent_noise(noise_seed: int, frequency: float, octaves: int) -> FastNoiseLite:
	var noise: FastNoiseLite = FastNoiseLite.new()
	noise.seed = noise_seed
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = frequency
	noise.fractal_octaves = octaves
	return noise

#half the band a strait always keeps open, never under STRAIT_MIN_CELLS cells across
func _strait_open_half_width(grid: vWorldGrid) -> float:
	var map_width: float = minf(grid.map_size.x, grid.map_size.y) * STRAIT_OPEN_WIDTH
	var cell_width: float = grid.cell_spacing * STRAIT_MIN_CELLS
	return maxf(map_width, cell_width) * 0.5

#random interior cell in the normalized x/y ranges, any one if we keep missing
func _pick_cell_in_region(grid: vWorldGrid, x_range: Vector2, y_range: Vector2, rng: RandomNumberGenerator) -> int:
	for attempt: int in PICK_ATTEMPTS:
		var cell: int = rng.randi_range(0, grid.cell_count - 1)
		
		if grid.is_border_cell[cell] == 1:
			continue
		
		var normalized_x: float = grid.points[cell].x / grid.map_size.x
		var normalized_y: float = grid.points[cell].y / grid.map_size.y
		
		if normalized_x >= x_range.x and normalized_x <= x_range.y and normalized_y >= y_range.x and normalized_y <= y_range.y:
			return cell
	
	return _pick_interior_cell(grid, rng)

#-1 if every pick lands on the border, the callers skip that feature
func _pick_interior_cell(grid: vWorldGrid, rng: RandomNumberGenerator) -> int:
	for attempt: int in PICK_ATTEMPTS:
		var cell: int = rng.randi_range(0, grid.cell_count - 1)
		
		if grid.is_border_cell[cell] == 0:
			return cell
	
	return -1

#endregion
