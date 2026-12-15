extends RefCounted

class_name vRiverGenerator
##Runs water downhill and turns cells carrying enough of it into rivers
#flux weights rain by cell area, so rivers need the same catchment at any cell count


const LAKE_EVAPORATION_RATE: float = 0.25 ##per reference cell of lake area and degree above freezing

#line widths in reference spacings, so rivers keep their size at any cell count
const RIVER_STEPS_PER_HOP: int = 4 ##smoothed points per hop between cells
const RIVER_WIDTH_PER_FLUX: float = 0.011 ##times the square root of the flux
const RIVER_WIDTH_MIN: float = 0.034
const RIVER_WIDTH_MAX: float = 0.255


#region public APIs
func generate(grid: vWorldGrid, river_flux_threshold: float) -> void:
	grid.flux.fill(0.0)
	grid.river_id.fill(-1)
	grid.rivers.clear()
	var cell_area: float = pow(grid.hop_scale(), 2.0)
	var land_cells: Array[int] = []
	
	for cell: int in grid.cell_count:
		if grid.is_border_cell[cell] == 0 and grid.is_land(cell):
			land_cells.append(cell)
			grid.flux[cell] = grid.precipitation[cell] * cell_area
	
	#highest first, a cell gets everything from above before passing it on
	land_cells.sort_custom(func(first: int, second: int) -> bool: return grid.height[first] > grid.height[second])
	var lakes_by_outlet: Dictionary[int, Array] = _lakes_by_outlet(grid)
	var lake_inflow: Dictionary[int, float] = {}
	var lake_outflow_by_start: Dictionary[int, float] = {}
	#where rivers meet the one bringing the most water keeps its id
	var main_stem_flux: PackedFloat32Array = PackedFloat32Array()
	main_stem_flux.resize(grid.cell_count)
	main_stem_flux.fill(0.0)
	var next_river_id: int = 0
	
	for cell: int in land_cells:
		var lake_outflows: Dictionary[int, float] = {}
		
		#a lake's inflow is all higher than its outlet, so it's all in by now
		for lake: vWorldFeature in lakes_by_outlet.get(cell, []):
			var outflow: float = _empty_lake(grid, lake, lake_inflow.get(lake.feature_id, 0.0), cell_area)
			grid.flux[cell] += outflow
			var start_cell: int = _lake_start_cell(grid, lake)
			
			if outflow > 0.0 and start_cell >= 0:
				lake_outflows[start_cell] = outflow
		
		var target: int = grid.flow_target[cell]
		
		if target < 0:
			continue
		
		#half the cell's own rain joins below its middle, where the line starts
		var flux_at_middle: float = grid.flux[cell] - 0.5 * grid.precipitation[cell] * cell_area
		
		if flux_at_middle >= river_flux_threshold:
			#a lake's outflow takes over like any river coming in
			#still gets its own line under a bigger river, given enough water
			for start_cell: int in lake_outflows:
				var outflow: float = lake_outflows[start_cell]
				var takes_over: bool = grid.river_id[cell] == -1 or main_stem_flux[cell] < outflow
				
				if takes_over or outflow >= river_flux_threshold:
					grid.river_id[start_cell] = next_river_id
					next_river_id += 1
					lake_outflow_by_start[start_cell] = outflow
				
				if takes_over:
					grid.river_id[cell] = grid.river_id[start_cell]
					main_stem_flux[cell] = outflow
			
			if grid.river_id[cell] == -1:
				grid.river_id[cell] = next_river_id
				next_river_id += 1
			
			if grid.is_land(target) and (grid.river_id[target] == -1 or main_stem_flux[target] < grid.flux[cell]):
				grid.river_id[target] = grid.river_id[cell]
				main_stem_flux[target] = grid.flux[cell]
		
		if grid.is_lake(target):
			lake_inflow[grid.feature_id[target]] = lake_inflow.get(grid.feature_id[target], 0.0) + grid.flux[cell]
		
		grid.flux[target] += grid.flux[cell]
	
	#lakes spilling off the map or nowhere never came up in the loop
	for outlet: int in lakes_by_outlet:
		if outlet >= 0 and grid.is_border_cell[outlet] == 0 and grid.is_land(outlet):
			continue
		
		for lake: vWorldFeature in lakes_by_outlet[outlet]:
			var outflow: float = _empty_lake(grid, lake, lake_inflow.get(lake.feature_id, 0.0), cell_area)
			
			if outlet >= 0:
				grid.flux[outlet] += outflow
	
	_build_river_paths(grid, lake_outflow_by_start)

#endregion


#region private methods
func _lakes_by_outlet(grid: vWorldGrid) -> Dictionary[int, Array]:
	var lakes_by_outlet: Dictionary[int, Array] = {}
	
	for feature: vWorldFeature in grid.features:
		if feature.type == vFeatureType.KIND.LAKE:
			lakes_by_outlet.get_or_add(feature.outlet_cell, []).append(feature)
	
	return lakes_by_outlet

#inflow plus own rain minus evaporation, 0 if the lake ends up closed
func _empty_lake(grid: vWorldGrid, lake: vWorldFeature, inflow: float, cell_area: float) -> float:
	var rainfall: float = 0.0
	var temperature_sum: float = 0.0
	
	for cell: int in lake.cells:
		rainfall += grid.precipitation[cell] * cell_area
		temperature_sum += grid.temperature[cell]
	
	var warmth: float = maxf(temperature_sum / lake.cells.size(), 0.0)
	var evaporation: float = LAKE_EVAPORATION_RATE * warmth * lake.cells.size() * cell_area
	var outflow: float = inflow + rainfall - evaporation
	
	if outflow > 0.0 and lake.outlet_cell >= 0:
		return outflow
	
	_close_lake(grid, lake)
	return 0.0

#nothing flows out, so the lake's cells stop pointing at the outlet
func _close_lake(grid: vWorldGrid, lake: vWorldFeature) -> void:
	lake.is_closed_lake = true
	lake.outlet_cell = -1
	
	for cell: int in lake.cells:
		grid.flow_target[cell] = -1

#deepest lake cell beside the outlet, where the river out starts, -1 if closed
func _lake_start_cell(grid: vWorldGrid, lake: vWorldFeature) -> int:
	var start_cell: int = -1
	
	if lake.outlet_cell < 0:
		return start_cell
	
	for neighbor: int in grid.neighbors[lake.outlet_cell]:
		if grid.feature_id[neighbor] != lake.feature_id:
			continue
		
		if start_cell < 0 or grid.height[neighbor] < grid.height[start_cell]:
			start_cell = neighbor
	
	return start_cell

#ids come out top-down, so renumber every cell to its river's index once traced
func _build_river_paths(grid: vWorldGrid, lake_outflow_by_start: Dictionary[int, float]) -> void:
	var visited: PackedByteArray = PackedByteArray()
	visited.resize(grid.cell_count)
	visited.fill(0)
	var river_index_by_label: Dictionary[int, int] = {}
	
	for cell: int in grid.cell_count:
		if grid.river_id[cell] == -1 or visited[cell] == 1 or not _is_river_head(grid, cell):
			continue
		
		var river: vWorldRiver = _trace_river(grid, cell, visited)
		
		if river.cell_path.size() >= 2:
			river.river_id = grid.rivers.size()
			river_index_by_label[grid.river_id[cell]] = river.river_id
			grid.rivers.append(river)
	
	#a path too short to keep leaves its cells without a river
	for cell: int in grid.cell_count:
		if grid.river_id[cell] != -1:
			grid.river_id[cell] = river_index_by_label.get(grid.river_id[cell], -1)
	
	var outflow_river_by_lake: Dictionary[int, int] = {}
	
	for river: vWorldRiver in grid.rivers:
		if grid.is_lake(river.cell_path[0]):
			outflow_river_by_lake[grid.feature_id[river.cell_path[0]]] = river.river_id
	
	var width_unit: float = grid.reference_spacing()
	
	for river: vWorldRiver in grid.rivers:
		river.parent_river_id = _parent_river(grid, river, outflow_river_by_lake)
		_build_river_line(grid, river, lake_outflow_by_start, width_unit)

#head = no cell of its own flows in, tributaries ending here don't count
func _is_river_head(grid: vWorldGrid, cell: int) -> bool:
	for neighbor: int in grid.neighbors[cell]:
		if grid.flow_target[neighbor] == cell and grid.river_id[neighbor] == grid.river_id[cell]:
			return false
	
	return true

#ends one cell into the water or on the river it joins
func _trace_river(grid: vWorldGrid, source: int, visited: PackedByteArray) -> vWorldRiver:
	var river: vWorldRiver = vWorldRiver.new()
	var current: int = source
	var steps_left: int = grid.cell_count
	
	while current != -1 and steps_left > 0:
		steps_left -= 1
		river.cell_path.append(current)
		visited[current] = 1
		var next: int = grid.flow_target[current]
		
		if next == -1:
			break
		
		if grid.is_water(next) or grid.river_id[next] != grid.river_id[current]:
			river.cell_path.append(next)
			break
		
		current = next
	
	return river

#the river it ends on, or whatever carries on from the lake it ends in
func _parent_river(grid: vWorldGrid, river: vWorldRiver, outflow_river_by_lake: Dictionary[int, int]) -> int:
	var mouth: int = river.cell_path[river.cell_path.size() - 1]
	
	if grid.is_land(mouth):
		return grid.river_id[mouth] if grid.river_id[mouth] != river.river_id else -1
	
	if not grid.is_lake(mouth):
		return -1
	
	var lake: vWorldFeature = grid.feature_of(mouth)
	
	if outflow_river_by_lake.has(lake.feature_id):
		return outflow_river_by_lake[lake.feature_id]
	
	#too little water for its own line, so it joins whatever passes the outlet
	return grid.river_id[lake.outlet_cell] if lake.outlet_cell >= 0 else -1

#through every cell's middle, out to the shore where it meets water
#each hop as wide as the water leaving its upper cell
func _build_river_line(grid: vWorldGrid, river: vWorldRiver, lake_outflow_by_start: Dictionary[int, float], width_unit: float) -> void:
	var path: PackedInt32Array = river.cell_path
	var last: int = path.size() - 1
	var control_points: PackedVector2Array = PackedVector2Array()
	
	for cell: int in path:
		control_points.append(grid.points[cell])
	
	if grid.is_water(path[0]):
		control_points[0] = (grid.points[path[0]] + grid.points[path[1]]) * 0.5
	
	if grid.is_water(path[last]):
		control_points[last] = (grid.points[path[last - 1]] + grid.points[path[last]]) * 0.5
	
	river.smoothed_points = _smooth_line(control_points)
	river.point_widths = PackedFloat32Array()
	
	for index: int in last:
		var hop_flux: float = lake_outflow_by_start.get(path[index], 0.0) if grid.is_water(path[index]) else grid.flux[path[index]]
		var hop_width: float = _river_width(hop_flux) * width_unit
		
		for step: int in RIVER_STEPS_PER_HOP:
			river.point_widths.append(hop_width)
	
	river.point_widths.append(river.point_widths[river.point_widths.size() - 1])

#endregion


#region helpers
#centripetal catmull-rom goes through every point, so tributaries end right on their river
func _smooth_line(control_points: PackedVector2Array) -> PackedVector2Array:
	var line: PackedVector2Array = PackedVector2Array()
	var last: int = control_points.size() - 1
	
	for index: int in last:
		var from_point: Vector2 = control_points[index]
		var to_point: Vector2 = control_points[index + 1]
		#past either end we mirror the neighbor, so the line leaves and arrives straight
		var before_point: Vector2 = control_points[index - 1] if index > 0 else 2.0 * from_point - to_point
		var after_point: Vector2 = control_points[index + 2] if index + 2 <= last else 2.0 * to_point - from_point
		var to_time: float = sqrt(from_point.distance_to(to_point))
		var before_time: float = -sqrt(before_point.distance_to(from_point))
		var after_time: float = to_time + sqrt(to_point.distance_to(after_point))
		line.append(from_point)
		
		for step: int in range(1, RIVER_STEPS_PER_HOP):
			var weight: float = float(step) / RIVER_STEPS_PER_HOP
			line.append(from_point.cubic_interpolate_in_time(to_point, before_point, after_point, weight, to_time, before_time, after_time))
	
	line.append(control_points[last])
	return line

func _river_width(flux: float) -> float:
	return clampf(sqrt(maxf(flux, 0.0)) * RIVER_WIDTH_PER_FLUX, RIVER_WIDTH_MIN, RIVER_WIDTH_MAX)

#endregion
