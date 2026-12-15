extends RefCounted

class_name vFeatureClassifier
##Groups connected land or water cells into oceans, lakes and landmasses
#water that reaches the frame is ocean, water walled in by land is a lake


#region public APIs
func classify(grid: vWorldGrid) -> void:
	grid.feature_id.fill(-1)
	grid.features.clear()
	var visited: PackedByteArray = PackedByteArray()
	visited.resize(grid.cell_count)
	visited.fill(0)
	
	for start_cell: int in grid.cell_count:
		if visited[start_cell] == 1:
			continue
		
		var component_is_land: bool = grid.is_land(start_cell)
		var queue: PackedInt32Array = PackedInt32Array([start_cell])
		visited[start_cell] = 1
		var touches_border: bool = false
		var head: int = 0
		
		while head < queue.size():
			var current: int = queue[head]
			head += 1
			
			if grid.is_border_cell[current] == 1:
				touches_border = true
			
			for neighbor: int in grid.neighbors[current]:
				if visited[neighbor] == 1 or grid.is_land(neighbor) != component_is_land:
					continue
				
				visited[neighbor] = 1
				queue.append(neighbor)
		
		var feature: vWorldFeature = vWorldFeature.new()
		feature.feature_id = grid.features.size()
		feature.cells = queue
		feature.type = _feature_type(component_is_land, touches_border)
		
		if feature.type == vFeatureType.KIND.LAKE:
			feature.water_level = grid.water_level[start_cell]
			feature.outlet_cell = grid.flow_target[start_cell]
		
		for cell: int in queue:
			grid.feature_id[cell] = feature.feature_id
		
		grid.features.append(feature)
	
	_compute_distance_to_coast(grid)

func count_features_of_type(grid: vWorldGrid, type: vFeatureType.KIND) -> int:
	var total: int = 0
	
	for feature: vWorldFeature in grid.features:
		if feature.type == type:
			total += 1
	
	return total

#endregion


#region private methods
func _feature_type(is_land: bool, touches_border: bool) -> vFeatureType.KIND:
	if is_land:
		return vFeatureType.KIND.ISLAND
	
	return vFeatureType.KIND.OCEAN if touches_border else vFeatureType.KIND.LAKE

#bfs from every coastal cell, both inland and out to sea
func _compute_distance_to_coast(grid: vWorldGrid) -> void:
	grid.distance_to_coast.fill(0)
	var visited: PackedByteArray = PackedByteArray()
	visited.resize(grid.cell_count)
	visited.fill(0)
	var queue: PackedInt32Array = PackedInt32Array()
	
	for cell: int in grid.cell_count:
		if _is_coastal(grid, cell):
			grid.distance_to_coast[cell] = 1 if grid.is_land(cell) else -1
			visited[cell] = 1
			queue.append(cell)
	
	var head: int = 0
	
	while head < queue.size():
		var current: int = queue[head]
		head += 1
		var current_is_land: bool = grid.is_land(current)
		var step: int = 1 if current_is_land else -1
		
		for neighbor: int in grid.neighbors[current]:
			if visited[neighbor] == 1 or grid.is_land(neighbor) != current_is_land:
				continue
			
			visited[neighbor] = 1
			grid.distance_to_coast[neighbor] = grid.distance_to_coast[current] + step
			queue.append(neighbor)

#a cell with a neighbor on the other side of the shoreline
func _is_coastal(grid: vWorldGrid, cell: int) -> bool:
	var cell_is_land: bool = grid.is_land(cell)
	
	for neighbor: int in grid.neighbors[cell]:
		if grid.is_land(neighbor) != cell_is_land:
			return true
	
	return false

#endregion
