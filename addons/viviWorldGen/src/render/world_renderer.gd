@tool
extends Node2D

class_name vWorldRenderer
##Draws a vWorldGrid as one colored cell mesh with coastlines and rivers on top
#lengths are in TUNED_MAP_SIZE pixels, scaled so any map size looks the same


@onready var cell_mesh: MeshInstance2D = $cell_mesh
@onready var coastline_layer: vSegmentLayer = $coastline_lines
@onready var river_layer: vRiverLayer = $river_lines


const COASTLINE_COLOR: Color = Color(0.05, 0.07, 0.12)
const COASTLINE_WIDTH: float = 1.5
const RIVER_COLOR: Color = Color(0.2, 0.42, 0.78)
const RIVER_FEATHER: float = 1.0 ##how far river edges fade out
const VERTEX_KEY_SCALE: float = 4.0 ##corners within a quarter pixel count as the same corner
const LAND_HEIGHT_RANGE: float = 100.0 - vWorldGrid.SEA_LEVEL

#hillshade, the light comes from the top left
const SUN_DIRECTION: Vector2 = Vector2(-0.55, -0.83)
const HILLSHADE_STRENGTH: float = 0.09
const HILLSHADE_MIN: float = 0.74
const HILLSHADE_MAX: float = 1.22

#sand only on warm coasts, cold, marshy and mountain shores stay bare
const SAND_COLOR: Color = Color(0.85, 0.78, 0.58)
const BEACH_BLEND: float = 0.6
const BEACH_WIDTH: float = 1.0 ##in reference hops, never less than the first cell
const BEACH_BIOMES: Array[int] = [
	vBiomeType.KIND.TEMPERATE_GRASSLAND, vBiomeType.KIND.TEMPERATE_FOREST,
	vBiomeType.KIND.SAVANNA, vBiomeType.KIND.DESERT,
	vBiomeType.KIND.TROPICAL_FOREST, vBiomeType.KIND.TROPICAL_RAINFOREST,
]


@export var stylized_material: ShaderMaterial ##noise texture for the stylized layer

var _map_scale: float = 1.0 ##vWorldGrid.map_scale() of the map being drawn
#held aside while the editor saves, a drawn mesh doesn't belong in the .tscn
var _mesh_while_saving: Mesh = null
var _material_while_saving: Material = null


#region public APIs
##Rebuilds the cell mesh and both line layers for grid, colored by layer
func render_grid(grid: vWorldGrid, layer: vRenderLayer.KIND) -> void:
	_map_scale = grid.map_scale()
	_build_cell_mesh(grid, layer)
	_build_coastlines(grid)
	_build_rivers(grid)

#endregion


#region editor saving
#only matters with editable children on, the editor skips it otherwise
func _notification(what: int) -> void:
	if what == NOTIFICATION_EDITOR_PRE_SAVE:
		_mesh_while_saving = cell_mesh.mesh
		_material_while_saving = cell_mesh.material
		cell_mesh.mesh = null
		cell_mesh.material = null
	
	elif what == NOTIFICATION_EDITOR_POST_SAVE:
		cell_mesh.mesh = _mesh_while_saving
		cell_mesh.material = _material_while_saving
		_mesh_while_saving = null
		_material_while_saving = null

#endregion


#region private methods
#stylized blends across corners and adds noise, data layers stay flat per cell
#each polygon corner is one vertex, the fan over it goes in as indices
func _build_cell_mesh(grid: vWorldGrid, layer: vRenderLayer.KIND) -> void:
	var stylized: bool = layer == vRenderLayer.KIND.STYLIZED
	cell_mesh.material = stylized_material if stylized else null
	var vertices: PackedVector2Array = PackedVector2Array()
	var colors: PackedColorArray = _blended_corner_colors(grid) if stylized else PackedColorArray()
	var uvs: PackedVector2Array = PackedVector2Array()
	var indices: PackedInt32Array = PackedInt32Array()
	
	for cell: int in grid.cell_count:
		var polygon: PackedVector2Array = grid.cell_polygons[cell]
		
		if grid.is_border_cell[cell] == 1 or polygon.size() < 3:
			continue
		
		var first_vertex: int = vertices.size()
		vertices.append_array(polygon)
		
		for vertex: Vector2 in polygon:
			uvs.append(vertex / _map_scale) #in tuned pixels, so the noise scales with the map
		
		if not stylized:
			var flat_color: Color = _color_for_cell(grid, cell, layer)
			
			for corner: int in polygon.size():
				colors.append(flat_color)
		
		#fan out from the first corner, cells are convex so that covers them
		for corner: int in range(1, polygon.size() - 1):
			indices.append(first_vertex)
			indices.append(first_vertex + corner)
			indices.append(first_vertex + corner + 1)
	
	var mesh: ArrayMesh = ArrayMesh.new()
	
	if not indices.is_empty():
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_INDEX] = indices
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	
	cell_mesh.mesh = mesh

#count every land polygon edge, the ones only used once are coastline
func _build_coastlines(grid: vWorldGrid) -> void:
	var edge_index: Dictionary[Vector4i, int] = {}
	var edge_counts: PackedInt32Array = PackedInt32Array()
	var edge_endpoints: PackedVector2Array = PackedVector2Array() #two per edge, as first walked
	
	for cell: int in grid.cell_count:
		if grid.is_border_cell[cell] == 1 or not grid.is_land(cell):
			continue
		
		var polygon: PackedVector2Array = grid.cell_polygons[cell]
		
		for index: int in polygon.size():
			var start_point: Vector2 = polygon[index]
			var end_point: Vector2 = polygon[(index + 1) % polygon.size()]
			var key: Vector4i = _edge_key(start_point, end_point)
			var edge: int = edge_index.get(key, -1)
			
			if edge >= 0:
				edge_counts[edge] += 1
				continue
			
			edge_index[key] = edge_counts.size()
			edge_counts.append(1)
			edge_endpoints.append(start_point)
			edge_endpoints.append(end_point)
	
	var segments: PackedVector2Array = PackedVector2Array()
	
	for edge: int in edge_counts.size():
		if edge_counts[edge] == 1:
			segments.append(edge_endpoints[edge * 2])
			segments.append(edge_endpoints[edge * 2 + 1])
	
	coastline_layer.set_segments(segments, COASTLINE_COLOR, COASTLINE_WIDTH * _map_scale)

#the river stage already smoothed and sized them, so straight through
func _build_rivers(grid: vWorldGrid) -> void:
	var lines: Array[PackedVector2Array] = []
	var point_widths: Array[PackedFloat32Array] = []
	
	for river: vWorldRiver in grid.rivers:
		lines.append(river.smoothed_points)
		point_widths.append(river.point_widths)
	
	river_layer.set_rivers(lines, point_widths, RIVER_COLOR, RIVER_FEATHER * _map_scale)

func _compute_cell_colors(grid: vWorldGrid) -> PackedColorArray:
	var colors: PackedColorArray = PackedColorArray()
	colors.resize(grid.cell_count)
	
	for cell: int in grid.cell_count:
		if grid.is_border_cell[cell] == 0:
			colors[cell] = _default_color(grid, cell)
	
	return colors

#every polygon corner's color in mesh order, walking the cells the way _build_cell_mesh does
#a corner's the average of the cells meeting there on its side of the coast, so coasts stay sharp
#summed in cell order, so a corner gets the same color whichever cell it's drawn for
func _blended_corner_colors(grid: vWorldGrid) -> PackedColorArray:
	var cell_colors: PackedColorArray = _compute_cell_colors(grid)
	var corner_by_key: Dictionary[Vector3i, int] = {} #position key plus side, 1 land and 0 water
	var corner_sums: PackedColorArray = PackedColorArray()
	var corner_counts: PackedInt32Array = PackedInt32Array()
	var vertex_corners: PackedInt32Array = PackedInt32Array()
	
	for cell: int in grid.cell_count:
		var polygon: PackedVector2Array = grid.cell_polygons[cell]
		
		if grid.is_border_cell[cell] == 1 or polygon.size() < 3:
			continue
		
		var side: int = 1 if grid.is_land(cell) else 0
		
		for vertex: Vector2 in polygon:
			var key: Vector2i = _vertex_key(vertex)
			var corner_key: Vector3i = Vector3i(key.x, key.y, side)
			var corner: int = corner_by_key.get(corner_key, -1)
			
			if corner < 0:
				corner = corner_sums.size()
				corner_by_key[corner_key] = corner
				corner_sums.append(Color(0.0, 0.0, 0.0, 0.0))
				corner_counts.append(0)
			
			corner_sums[corner] += cell_colors[cell]
			corner_counts[corner] += 1
			vertex_corners.append(corner)
	
	for corner: int in corner_sums.size():
		corner_sums[corner] = corner_sums[corner] * (1.0 / float(corner_counts[corner]))
	
	var vertex_colors: PackedColorArray = PackedColorArray()
	vertex_colors.resize(vertex_corners.size())
	
	for vertex: int in vertex_corners.size():
		vertex_colors[vertex] = corner_sums[vertex_corners[vertex]]
	
	return vertex_colors

#endregion


#region layer colors
func _color_for_cell(grid: vWorldGrid, cell: int, layer: vRenderLayer.KIND) -> Color:
	match layer:
		vRenderLayer.KIND.DEFAULT:
			return _default_color(grid, cell)
		vRenderLayer.KIND.CELLS:
			return _cell_id_color(cell)
		vRenderLayer.KIND.HEIGHT:
			return _height_color(grid, cell)
		vRenderLayer.KIND.TEMPERATURE:
			return _temperature_color(grid.temperature[cell])
		vRenderLayer.KIND.PRECIPITATION:
			return _precipitation_color(grid, cell)
		vRenderLayer.KIND.BIOME:
			return vBiomeType.color(grid.biome_id[cell])
		vRenderLayer.KIND.FEATURES:
			return _feature_color(grid, cell)
	
	return Color.MAGENTA

#biome color, darker deep water, lighter high land, plus hillshade and beaches
func _default_color(grid: vWorldGrid, cell: int) -> Color:
	var base: Color = vBiomeType.color(grid.biome_id[cell])
	
	if grid.is_water(cell):
		var depth_ratio: float = clampf(_water_depth(grid, cell) / vWorldGrid.SEA_LEVEL, 0.0, 1.0)
		return base.lightened(0.22).lerp(base.darkened(0.5), smoothstep(0.0, 0.85, depth_ratio))
	
	var land_ratio: float = clampf((grid.height[cell] - vWorldGrid.SEA_LEVEL) / LAND_HEIGHT_RANGE, 0.0, 1.0)
	var lit: Color = base.lerp(base.lightened(0.4), land_ratio * land_ratio)
	
	if _is_beach(grid, cell):
		lit = lit.lerp(SAND_COLOR, BEACH_BLEND)
	
	var shade: float = _hillshade(grid, cell)
	return Color(clampf(lit.r * shade, 0.0, 1.0), clampf(lit.g * shade, 0.0, 1.0), clampf(lit.b * shade, 0.0, 1.0))

#how much the slope faces the sun, from height steps to the neighbors
func _hillshade(grid: vWorldGrid, cell: int) -> float:
	var point: Vector2 = grid.points[cell]
	var cell_height: float = grid.height[cell]
	var gradient: Vector2 = Vector2.ZERO
	
	for neighbor: int in grid.neighbors[cell]:
		var offset: Vector2 = grid.points[neighbor] - point
		var distance: float = offset.length()
		
		if distance < 0.001:
			continue #same spot, no slope to read
		
		var slope: float = (grid.height[neighbor] - cell_height) / distance * _map_scale #per tuned pixel, so the shading doesn't flatten on a bigger map
		gradient += offset / distance * slope
	
	return clampf(1.0 + gradient.dot(SUN_DIRECTION) * HILLSHADE_STRENGTH, HILLSHADE_MIN, HILLSHADE_MAX)

#hashed hue, so neighboring cells get clearly different colors
func _cell_id_color(cell: int) -> Color:
	var hashed: float = sin(float(cell) * 12.9898) * 43758.5453
	return Color.from_hsv(hashed - floor(hashed), 0.5, 0.92)

#water gets the same blues by depth, so high lakes still look like water
func _height_color(grid: vWorldGrid, cell: int) -> Color:
	if grid.is_water(cell):
		var shallow_ratio: float = clampf(1.0 - _water_depth(grid, cell) / vWorldGrid.SEA_LEVEL, 0.0, 1.0)
		return Color(0.03, 0.09, 0.27).lerp(Color(0.22, 0.46, 0.7), shallow_ratio)
	
	var land_ratio: float = clampf((grid.height[cell] - vWorldGrid.SEA_LEVEL) / LAND_HEIGHT_RANGE, 0.0, 1.0)
	
	if land_ratio < 0.5:
		return Color(0.26, 0.5, 0.22).lerp(Color(0.55, 0.46, 0.26), land_ratio / 0.5)
	
	return Color(0.55, 0.46, 0.26).lerp(Color(0.96, 0.96, 0.96), (land_ratio - 0.5) / 0.5)

func _temperature_color(temperature_celsius: float) -> Color:
	var ratio: float = clampf((temperature_celsius + 10.0) / 40.0, 0.0, 1.0)
	return Color(0.15, 0.3, 0.85).lerp(Color(0.9, 0.2, 0.15), ratio)

func _precipitation_color(grid: vWorldGrid, cell: int) -> Color:
	if grid.is_water(cell):
		return Color(0.08, 0.12, 0.2)
	
	var ratio: float = clampf(grid.precipitation[cell] / 20.0, 0.0, 1.0)
	return Color(0.85, 0.8, 0.55).lerp(Color(0.1, 0.35, 0.7), ratio)

#ocean dark blue, lakes cyan, every landmass its own hue
func _feature_color(grid: vWorldGrid, cell: int) -> Color:
	var feature_id: int = grid.feature_id[cell]
	
	if feature_id < 0 or feature_id >= grid.features.size():
		return Color(0.1, 0.18, 0.3)
	
	match grid.features[feature_id].type:
		vFeatureType.KIND.OCEAN:
			return Color(0.12, 0.22, 0.38)
		vFeatureType.KIND.LAKE:
			return Color(0.3, 0.66, 0.82)
		vFeatureType.KIND.ISLAND:
			var hashed: float = sin(float(feature_id) * 21.13) * 8123.7
			return Color.from_hsv((hashed - floor(hashed)) * 0.42, 0.45, 0.78) #hues stop before blue, so land never looks like water
	
	return Color.MAGENTA

#endregion


#region helpers
#counted from the first coastal cell, so fine grids get the same beach width
func _is_beach(grid: vWorldGrid, cell: int) -> bool:
	var coast_distance: int = grid.distance_to_coast[cell]
	var is_on_coast: bool = coast_distance >= 1 and (coast_distance - 1) * grid.hop_scale() < BEACH_WIDTH
	return is_on_coast and BEACH_BIOMES.has(grid.biome_id[cell])

func _water_depth(grid: vWorldGrid, cell: int) -> float:
	return grid.water_level[cell] - grid.height[cell]

#same key whichever way round the edge is walked
func _edge_key(first: Vector2, second: Vector2) -> Vector4i:
	var first_key: Vector2i = _vertex_key(first)
	var second_key: Vector2i = _vertex_key(second)
	
	if second_key < first_key:
		return Vector4i(second_key.x, second_key.y, first_key.x, first_key.y)
	
	return Vector4i(first_key.x, first_key.y, second_key.x, second_key.y)

func _vertex_key(vertex: Vector2) -> Vector2i:
	return Vector2i(roundi(vertex.x * VERTEX_KEY_SCALE / _map_scale), roundi(vertex.y * VERTEX_KEY_SCALE / _map_scale))

#endregion
