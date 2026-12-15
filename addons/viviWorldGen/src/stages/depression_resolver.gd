extends RefCounted

class_name vDepressionResolver
##Gives every land cell a way to the sea, deep basins become lakes
#spill level = how high water has to rise to run off to the sea


const FILL_EPSILON: float = 0.1 ##slope a filled basin gets, per reference hop
#smaller basins are heightmap noise and get filled in
const LAKE_MIN_DEPTH: float = 5.0 ##from the spill level down to the basin's lowest cell
const LAKE_MIN_AREA: float = 4.0 ##in reference cells, so it's the same cut at any cell count


#region public APIs
func resolve(grid: vWorldGrid) -> void:
	grid.water_level.fill(vWorldGrid.SEA_LEVEL)
	grid.flow_target.fill(-1)
	var open_sea: PackedByteArray = _find_open_sea(grid)
	var spill_levels: PackedFloat32Array = _spill_levels(grid, open_sea)
	var lakes: Array[PackedInt32Array] = _deep_basins(grid, spill_levels)
	
	for lake_cells: PackedInt32Array in lakes:
		for cell: int in lake_cells:
			grid.water_level[cell] = spill_levels[cell]
	
	_drain_toward_sea(grid, open_sea, lakes)

#endregion


#region private methods
#water that reaches the frame, what the features stage calls ocean
func _find_open_sea(grid: vWorldGrid) -> PackedByteArray:
	var open_sea: PackedByteArray = PackedByteArray()
	open_sea.resize(grid.cell_count)
	open_sea.fill(0)
	var queue: PackedInt32Array = PackedInt32Array()
	
	for cell: int in grid.cell_count:
		if grid.is_border_cell[cell] == 1 and grid.is_water(cell):
			open_sea[cell] = 1
			queue.append(cell)
	
	var head: int = 0
	
	while head < queue.size():
		var current: int = queue[head]
		head += 1
		
		for neighbor: int in grid.neighbors[current]:
			if open_sea[neighbor] == 0 and grid.is_water(neighbor):
				open_sea[neighbor] = 1
				queue.append(neighbor)
	
	return open_sea

#priority flood in from the sea, heights stay as they are
func _spill_levels(grid: vWorldGrid, open_sea: PackedByteArray) -> PackedFloat32Array:
	var spill_levels: PackedFloat32Array = grid.height.duplicate()
	var closed: PackedByteArray = PackedByteArray()
	closed.resize(grid.cell_count)
	closed.fill(0)
	var heap: Array[Vector2] = [] #height and cell id, ids stay exact in a float far past MAX_CELL_COUNT
	
	for cell: int in grid.cell_count:
		if _is_sea_or_frame(grid, open_sea, cell):
			closed[cell] = 1
			_heap_push(heap, Vector2(grid.height[cell], float(cell)))
	
	while not heap.is_empty():
		var current: Vector2 = _heap_pop(heap)
		
		for neighbor: int in grid.neighbors[int(current.y)]:
			if closed[neighbor] == 1:
				continue
			
			closed[neighbor] = 1
			spill_levels[neighbor] = maxf(grid.height[neighbor], current.x)
			_heap_push(heap, Vector2(spill_levels[neighbor], float(neighbor)))
	
	return spill_levels

#basins big enough for a lake, as lists of cells
#neighboring basin cells always share a spill level, either way out works for both
func _deep_basins(grid: vWorldGrid, spill_levels: PackedFloat32Array) -> Array[PackedInt32Array]:
	var cell_area: float = pow(grid.hop_scale(), 2.0)
	var visited: PackedByteArray = PackedByteArray()
	visited.resize(grid.cell_count)
	visited.fill(0)
	var lakes: Array[PackedInt32Array] = []
	
	for start_cell: int in grid.cell_count:
		if visited[start_cell] == 1 or not _is_in_basin(grid, spill_levels, start_cell):
			continue
		
		var basin: PackedInt32Array = PackedInt32Array([start_cell])
		visited[start_cell] = 1
		var lowest_height: float = grid.height[start_cell]
		var head: int = 0
		
		while head < basin.size():
			var cell: int = basin[head]
			head += 1
			lowest_height = minf(lowest_height, grid.height[cell])
			
			for neighbor: int in grid.neighbors[cell]:
				if visited[neighbor] == 1 or not _is_in_basin(grid, spill_levels, neighbor):
					continue
				
				visited[neighbor] = 1
				basin.append(neighbor)
		
		var depth: float = spill_levels[start_cell] - lowest_height
		
		if depth >= LAKE_MIN_DEPTH and basin.size() * cell_area >= LAKE_MIN_AREA:
			lakes.append(basin)
	
	return lakes

#same flood again, lifting each land cell just above where it was reached from
#lakes are reached whole through their outlet, the flood goes on from the shores
func _drain_toward_sea(grid: vWorldGrid, open_sea: PackedByteArray, lakes: Array[PackedInt32Array]) -> void:
	var lake_of_cell: PackedInt32Array = PackedInt32Array()
	lake_of_cell.resize(grid.cell_count)
	lake_of_cell.fill(-1)
	
	for lake: int in lakes.size():
		for cell: int in lakes[lake]:
			lake_of_cell[cell] = lake
	
	var closed: PackedByteArray = PackedByteArray()
	closed.resize(grid.cell_count)
	closed.fill(0)
	var heap: Array[Vector2] = []
	var fill_step: float = FILL_EPSILON * grid.hop_scale()
	
	for cell: int in grid.cell_count:
		if _is_sea_or_frame(grid, open_sea, cell):
			closed[cell] = 1
			_heap_push(heap, Vector2(grid.height[cell], float(cell)))
	
	while not heap.is_empty():
		var current: Vector2 = _heap_pop(heap)
		var cell: int = int(current.y)
		
		for neighbor: int in grid.neighbors[cell]:
			if closed[neighbor] == 1:
				continue
			
			if lake_of_cell[neighbor] >= 0:
				_drain_lake_through(grid, lakes[lake_of_cell[neighbor]], cell, current.x, closed, heap)
				continue
			
			closed[neighbor] = 1
			grid.height[neighbor] = maxf(grid.height[neighbor], current.x + fill_step)
			grid.flow_target[neighbor] = cell
			_heap_push(heap, Vector2(grid.height[neighbor], float(neighbor)))

#lake beds keep their heights, the water sits on top up to water_level
func _drain_lake_through(grid: vWorldGrid, lake_cells: PackedInt32Array, outlet: int, outlet_level: float, closed: PackedByteArray, heap: Array[Vector2]) -> void:
	for lake_cell: int in lake_cells:
		closed[lake_cell] = 1
		grid.flow_target[lake_cell] = outlet
		_heap_push(heap, Vector2(outlet_level, float(lake_cell)))

#endregion


#region helpers
func _is_sea_or_frame(grid: vWorldGrid, open_sea: PackedByteArray, cell: int) -> bool:
	return grid.is_border_cell[cell] == 1 or open_sea[cell] == 1

#below its spill level, water can't drain till the basin fills up
func _is_in_basin(grid: vWorldGrid, spill_levels: PackedFloat32Array, cell: int) -> bool:
	return grid.is_border_cell[cell] == 0 and spill_levels[cell] > grid.height[cell]

#binary min-heap ordered by height
func _heap_push(heap: Array[Vector2], value: Vector2) -> void:
	heap.append(value)
	var index: int = heap.size() - 1
	
	while index > 0:
		var parent: int = (index - 1) >> 1
		
		if heap[parent].x <= heap[index].x:
			break
		
		var swap: Vector2 = heap[parent]
		heap[parent] = heap[index]
		heap[index] = swap
		index = parent

func _heap_pop(heap: Array[Vector2]) -> Vector2:
	var top: Vector2 = heap[0]
	var last: Vector2 = heap.pop_back()
	var count: int = heap.size()
	
	if count == 0:
		return top
	
	heap[0] = last
	var index: int = 0
	
	while true:
		var smallest: int = index
		var left: int = 2 * index + 1
		var right: int = 2 * index + 2
		
		if left < count and heap[left].x < heap[smallest].x:
			smallest = left
		
		if right < count and heap[right].x < heap[smallest].x:
			smallest = right
		
		if smallest == index:
			break
		
		var swap: Vector2 = heap[smallest]
		heap[smallest] = heap[index]
		heap[index] = swap
		index = smallest
	
	return top

#endregion
