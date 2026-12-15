extends "res://tests/support/test_case.gd"
##What has to hold in every generated world, whatever the seed
#each check stops at its first few bad cells, so a broken stage doesn't flood the output


const SampleWorlds: GDScript = preload("res://tests/support/sample_worlds.gd")
const MAX_REPORTS: int = 3 ##bad cells reported per check per world


func test_cell_arrays_cover_every_cell() -> void:
	for case_name: String in SampleWorlds.cases():
		var world: vWorldGrid = SampleWorlds.world(case_name)
		check(world.cell_count > 0, "%s has no cells" % case_name)
		
		for field: String in ["points", "neighbors", "cell_polygons", "is_border_cell", "height", "water_level", "feature_id",
				"distance_to_coast", "temperature", "precipitation", "flux", "river_id", "flow_target", "biome_id"]:
			check_equal(world.get(field).size(), world.cell_count, "%s.%s size" % [case_name, field])

func test_neighbors_are_mutual() -> void:
	for case_name: String in SampleWorlds.cases():
		var world: vWorldGrid = SampleWorlds.world(case_name)
		var reports: int = 0
		
		for cell: int in world.cell_count:
			for neighbor: int in world.neighbors[cell]:
				var ok: bool = neighbor >= 0 and neighbor < world.cell_count and neighbor != cell and world.neighbors[neighbor].has(cell)
				
				if not ok and reports < MAX_REPORTS:
					reports += 1
					check(false, "%s: cell %d lists %d as a neighbor, but not the other way round" % [case_name, cell, neighbor])
		
		check(reports == 0, "%s: neighbors aren't mutual" % case_name)

func test_interior_cells_have_outlines_inside_the_map() -> void:
	for case_name: String in SampleWorlds.cases():
		var world: vWorldGrid = SampleWorlds.world(case_name)
		var map_rect: Rect2 = Rect2(Vector2.ZERO, world.map_size).grow(0.001)
		var bad_cells: PackedInt32Array = PackedInt32Array()
		var outline_area: float = 0.0
		
		for cell: int in world.cell_count:
			var polygon: PackedVector2Array = world.cell_polygons[cell]
			
			if world.is_border_cell[cell] == 1:
				if not polygon.is_empty():
					bad_cells.append(cell)
				
				continue
			
			var inside: bool = polygon.size() >= 3 and map_rect.has_point(world.points[cell])
			
			for vertex: Vector2 in polygon:
				inside = inside and map_rect.has_point(vertex)
			
			if not inside:
				bad_cells.append(cell)
			
			outline_area += absf(_signed_area(polygon))
		
		check(bad_cells.is_empty(), "%s: %d cells with a bad outline, like %s" % [case_name, bad_cells.size(), bad_cells.slice(0, MAX_REPORTS)])
		#outlines tile the map, no gaps and no overlaps
		var map_area: float = world.map_size.x * world.map_size.y
		check(absf(outline_area - map_area) < map_area * 0.0001, "%s: outlines cover %.1f of the map's %.1f" % [case_name, outline_area, map_area])

func test_values_stay_in_range() -> void:
	for case_name: String in SampleWorlds.cases():
		var world: vWorldGrid = SampleWorlds.world(case_name)
		var bad: Dictionary[String, int] = {}
		
		for cell: int in world.cell_count:
			if world.height[cell] < 0.0 or world.height[cell] > vHeightmapGenerator.MAX_HEIGHT or is_nan(world.height[cell]):
				bad["height"] = cell
			
			if world.water_level[cell] < vWorldGrid.SEA_LEVEL or is_nan(world.water_level[cell]):
				bad["water_level"] = cell
			
			if not is_finite(world.temperature[cell]):
				bad["temperature"] = cell
			
			if world.precipitation[cell] < 0.0 or not is_finite(world.precipitation[cell]):
				bad["precipitation"] = cell
			
			if world.flux[cell] < 0.0 or not is_finite(world.flux[cell]):
				bad["flux"] = cell
			
			if world.biome_id[cell] < 0 or world.biome_id[cell] >= vBiomeType.KIND.size():
				bad["biome_id"] = cell
		
		check(bad.is_empty(), "%s: values out of range, field and a cell: %s" % [case_name, bad])

func test_worlds_have_land_sea_and_rivers() -> void:
	for case_name: String in SampleWorlds.cases():
		var world: vWorldGrid = SampleWorlds.world(case_name)
		var land: int = 0
		var interior: int = 0
		
		for cell: int in world.cell_count:
			if world.is_border_cell[cell] == 0:
				interior += 1
				land += 1 if world.is_land(cell) else 0
		
		var land_share: float = float(land) / float(interior)
		check(land_share > 0.1 and land_share < 0.8, "%s: %.0f%% land" % [case_name, land_share * 100.0])
		check(not world.rivers.is_empty(), "%s has no rivers" % case_name)

func test_land_drains_to_water() -> void:
	for case_name: String in SampleWorlds.cases():
		var world: vWorldGrid = SampleWorlds.world(case_name)
		var stuck: PackedInt32Array = PackedInt32Array()
		var uphill: PackedInt32Array = PackedInt32Array()
		
		for cell: int in world.cell_count:
			if world.is_border_cell[cell] == 1 or world.is_water(cell):
				continue
			
			var target: int = world.flow_target[cell]
			
			#land always runs to a lower neighbor, lakes are where it pools
			if target < 0 or not world.neighbors[cell].has(target) or world.surface_height(target) >= world.height[cell]:
				uphill.append(cell)
			
			if not _reaches_water(world, cell):
				stuck.append(cell)
		
		check(uphill.is_empty(), "%s: %d land cells don't flow to a lower neighbor, like %s" % [case_name, uphill.size(), uphill.slice(0, MAX_REPORTS)])
		check(stuck.is_empty(), "%s: %d land cells never reach water, like %s" % [case_name, stuck.size(), stuck.slice(0, MAX_REPORTS)])

func test_features_partition_the_cells() -> void:
	for case_name: String in SampleWorlds.cases():
		var world: vWorldGrid = SampleWorlds.world(case_name)
		var seen: PackedByteArray = PackedByteArray()
		seen.resize(world.cell_count)
		var counts: Dictionary[int, int] = {}
		
		for index: int in world.features.size():
			var feature: vWorldFeature = world.features[index]
			check_equal(feature.feature_id, index, "%s feature %d id" % [case_name, index])
			counts[feature.type] = counts.get(feature.type, 0) + 1
			var mismatched: int = 0
			
			for cell: int in feature.cells:
				seen[cell] += 1
				var wrong_kind: bool = world.is_land(cell) != (feature.type == vFeatureType.KIND.ISLAND)
				
				if world.feature_id[cell] != index or wrong_kind:
					mismatched += 1
			
			check(mismatched == 0, "%s feature %d has %d cells that aren't its own or its kind" % [case_name, index, mismatched])
			
			if feature.type == vFeatureType.KIND.LAKE:
				_check_lake(world, case_name, feature)
		
		check(seen.count(1) == world.cell_count, "%s: %d cells aren't in exactly one feature" % [case_name, world.cell_count - seen.count(1)])
		check(counts.get(vFeatureType.KIND.OCEAN, 0) >= 1, "%s has no ocean" % case_name)
		check(counts.get(vFeatureType.KIND.ISLAND, 0) >= 1, "%s has no landmass" % case_name)

func test_distance_to_coast_matches_the_shoreline() -> void:
	for case_name: String in SampleWorlds.cases():
		var world: vWorldGrid = SampleWorlds.world(case_name)
		var bad: PackedInt32Array = PackedInt32Array()
		
		for cell: int in world.cell_count:
			var distance: int = world.distance_to_coast[cell]
			var coastal: bool = false
			
			for neighbor: int in world.neighbors[cell]:
				coastal = coastal or world.is_land(neighbor) != world.is_land(cell)
			
			var expected_sign: int = 1 if world.is_land(cell) else -1
			var ok: bool = signi(distance) == expected_sign and (absi(distance) == 1) == coastal
			
			#one step further from the coast than its closest neighbor on the same side
			for neighbor: int in world.neighbors[cell]:
				if world.is_land(neighbor) == world.is_land(cell):
					ok = ok and absi(world.distance_to_coast[neighbor] - distance) <= 1
			
			if not ok:
				bad.append(cell)
		
		check(bad.is_empty(), "%s: %d cells with a wrong distance_to_coast, like %s" % [case_name, bad.size(), bad.slice(0, MAX_REPORTS)])

func test_rivers_follow_the_flow() -> void:
	for case_name: String in SampleWorlds.cases():
		var world: vWorldGrid = SampleWorlds.world(case_name)
		var steps: int = vRiverGenerator.RIVER_STEPS_PER_HOP
		var problems_before: int = 0
		
		for index: int in world.rivers.size():
			var river: vWorldRiver = world.rivers[index]
			var path: PackedInt32Array = river.cell_path
			var label: String = "%s river %d" % [case_name, index]
			
			if problems_before >= MAX_REPORTS:
				break
			
			var ok: bool = check_equal(river.river_id, index, label + " id")
			ok = check(path.size() >= 2, label + " is shorter than 2 cells") and ok
			
			if path.size() < 2:
				problems_before += 1
				continue
			
			#one report per river, the rest of its path tends to go wrong the same way
			for step: int in path.size() - 1:
				if not check(world.flow_target[path[step]] == path[step + 1], "%s: cell %d doesn't flow into %d" % [label, path[step], path[step + 1]]):
					ok = false
					break
				
				#only a lake outflow starts in the water, the rest of the line is its own land
				var own_cell: bool = step > 0 or world.is_land(path[0])
				
				if own_cell and not check(world.river_id[path[step]] == index, "%s: cell %d is labelled river %d" % [label, path[step], world.river_id[path[step]]]):
					ok = false
					break
			
			ok = check_equal(river.smoothed_points.size(), (path.size() - 1) * steps + 1, label + " smoothed_points") and ok
			ok = check_equal(river.point_widths.size(), river.smoothed_points.size(), label + " point_widths") and ok
			ok = check(river.parent_river_id >= -1 and river.parent_river_id < world.rivers.size() and river.parent_river_id != index, "%s has parent %d" % [label, river.parent_river_id]) and ok
			
			if not ok:
				problems_before += 1
		
		check(_parents_reach_the_sea(world), "%s: rivers' parents loop back on themselves" % case_name)

func test_river_labels_point_at_real_rivers() -> void:
	for case_name: String in SampleWorlds.cases():
		var world: vWorldGrid = SampleWorlds.world(case_name)
		var on_a_path: PackedByteArray = PackedByteArray()
		on_a_path.resize(world.cell_count)
		
		for river: vWorldRiver in world.rivers:
			for cell: int in river.cell_path:
				on_a_path[cell] = 1
		
		var orphans: PackedInt32Array = PackedInt32Array()
		
		for cell: int in world.cell_count:
			if world.river_id[cell] != -1 and (world.river_id[cell] >= world.rivers.size() or on_a_path[cell] == 0):
				orphans.append(cell)
		
		check(orphans.is_empty(), "%s: %d cells name a river that doesn't run through them, like %s" % [case_name, orphans.size(), orphans.slice(0, MAX_REPORTS)])

func test_biomes_match_land_and_water() -> void:
	for case_name: String in SampleWorlds.cases():
		var world: vWorldGrid = SampleWorlds.world(case_name)
		var bad: PackedInt32Array = PackedInt32Array()
		
		for cell: int in world.cell_count:
			var biome: int = world.biome_id[cell]
			var expected_water_biome: int = vBiomeType.KIND.LAKE if world.is_lake(cell) else vBiomeType.KIND.OCEAN
			var water_biome: bool = biome == vBiomeType.KIND.OCEAN or biome == vBiomeType.KIND.LAKE
			
			if world.is_water(cell) and biome != expected_water_biome or world.is_land(cell) and water_biome:
				bad.append(cell)
		
		check(bad.is_empty(), "%s: %d cells with a biome for the wrong surface, like %s" % [case_name, bad.size(), bad.slice(0, MAX_REPORTS)])

func test_cell_at_finds_each_cell_from_its_center() -> void:
	var world: vWorldGrid = SampleWorlds.world("coarse_relaxed")
	var misses: PackedInt32Array = PackedInt32Array()
	
	for cell: int in world.cell_count:
		if world.is_border_cell[cell] == 0 and world.cell_at(world.points[cell]) != cell:
			misses.append(cell)
	
	check(misses.is_empty(), "cell_at() missed %d cells, like %s" % [misses.size(), misses.slice(0, MAX_REPORTS)])
	check_equal(world.cell_at(Vector2(-1.0, 10.0)), -1, "cell_at() left of the map")
	check_equal(world.cell_at(world.map_size + Vector2.ONE), -1, "cell_at() past the far corner")


#region private methods
func _check_lake(world: vWorldGrid, case_name: String, lake: vWorldFeature) -> void:
	var label: String = "%s lake %d" % [case_name, lake.feature_id]
	var dry: int = 0
	
	for cell: int in lake.cells:
		if world.height[cell] >= lake.water_level or not is_equal_approx(world.water_level[cell], lake.water_level):
			dry += 1
	
	check(dry == 0, "%s has %d cells above or off its water level" % [label, dry])
	
	if lake.is_closed_lake:
		check_equal(lake.outlet_cell, -1, label + " is closed but has an outlet")
	
	else:
		check(lake.outlet_cell >= 0 and world.feature_id[lake.outlet_cell] != lake.feature_id, "%s spills into %d" % [label, lake.outlet_cell])

#follows flow_target, false on a loop or a dead end on land
func _reaches_water(world: vWorldGrid, start: int) -> bool:
	var current: int = start
	
	for step: int in world.cell_count:
		if world.is_water(current) or world.is_border_cell[current] == 1:
			return true
		
		current = world.flow_target[current]
		
		if current < 0:
			return false
	
	return false

func _parents_reach_the_sea(world: vWorldGrid) -> bool:
	for river: vWorldRiver in world.rivers:
		var current: int = river.river_id
		var hops: int = 0
		
		while current != -1:
			hops += 1
			
			if hops > world.rivers.size():
				return false
			
			current = world.rivers[current].parent_river_id
	
	return true

#endregion


#region helpers
func _signed_area(polygon: PackedVector2Array) -> float:
	var area: float = 0.0
	
	for index: int in polygon.size():
		area += polygon[index].cross(polygon[(index + 1) % polygon.size()])
	
	return area * 0.5

#endregion
