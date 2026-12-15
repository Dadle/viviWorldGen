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
func _build_cell_mesh(grid: vWorldGrid, layer: vRenderLayer.KIND) -> void:
	var stylized: bool = layer == vRenderLayer.KIND.STYLIZED
	cell_mesh.material = stylized_material if stylized else null
	var cell_colors: PackedColorArray = PackedColorArray()
	var vertex_cells: Dictionary[String, PackedInt32Array] = {}
	
	if stylized:
		cell_colors = _compute_cell_colors(grid)
		vertex_cells = _build_vertex_cell_map(grid)
	
	var surface_tool: SurfaceTool = SurfaceTool.new()
	surface_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	
	for cell: int in grid.cell_count:
		var polygon: PackedVector2Array = grid.cell_polygons[cell]
		
		if grid.is_border_cell[cell] == 1 or polygon.size() < 3:
			continue
		
		var vertex_colors: PackedColorArray = PackedColorArray()
		vertex_colors.resize(polygon.size())
		
		if stylized:
			for index: int in polygon.size():
				vertex_colors[index] = _smoothed_vertex_color(grid, cell, polygon[index], vertex_cells, cell_colors)
		
		else:
			vertex_colors.fill(_color_for_cell(grid, cell, layer))
		
		_add_polygon_fan(surface_tool, polygon, vertex_colors)
	
	cell_mesh.mesh = surface_tool.commit()

#count every land polygon edge, the ones only used once are coastline
func _build_coastlines(grid: vWorldGrid) -> void:
	var edge_counts: Dictionary[String, int] = {}
	var edge_endpoints: Dictionary[String, PackedVector2Array] = {}
	
	for cell: int in grid.cell_count:
		if grid.is_border_cell[cell] == 1 or not grid.is_land(cell):
			continue
		
		var polygon: PackedVector2Array = grid.cell_polygons[cell]
		
		for index: int in polygon.size():
			var start_point: Vector2 = polygon[index]
			var end_point: Vector2 = polygon[(index + 1) % polygon.size()]
			var key: String = _edge_key(start_point, end_point)
			edge_counts[key] = edge_counts.get(key, 0) + 1
			
			if not edge_endpoints.has(key):
				edge_endpoints[key] = PackedVector2Array([start_point, end_point])
	
	var segments: PackedVector2Array = PackedVector2Array()
	
	for key: String in edge_counts:
		var endpoints: PackedVector2Array = edge_endpoints[key]
		
		if edge_counts[key] == 1:
			segments.append_array(endpoints)
	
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

#which cells meet at each polygon corner, for blending colors across them
func _build_vertex_cell_map(grid: vWorldGrid) -> Dictionary[String, PackedInt32Array]:
	var vertex_cells: Dictionary[String, PackedInt32Array] = {}
	
	for cell: int in grid.cell_count:
		var polygon: PackedVector2Array = grid.cell_polygons[cell]
		
		if grid.is_border_cell[cell] == 1 or polygon.size() < 3:
			continue
		
		for vertex: Vector2 in polygon:
			var key: String = _vertex_key(vertex)
			var sharers: PackedInt32Array = vertex_cells.get(key, PackedInt32Array())
			sharers.append(cell)
			vertex_cells[key] = sharers
	
	return vertex_cells

#only cells on our side of the coast, so coasts stay sharp
func _smoothed_vertex_color(grid: vWorldGrid, cell: int, vertex: Vector2,
		vertex_cells: Dictionary[String, PackedInt32Array], cell_colors: PackedColorArray) -> Color:
	var sharers: PackedInt32Array = vertex_cells.get(_vertex_key(vertex), PackedInt32Array())
	var cell_is_land: bool = grid.is_land(cell)
	var accumulated: Color = Color(0.0, 0.0, 0.0, 0.0)
	var count: int = 0
	
	for other: int in sharers:
		if grid.is_land(other) != cell_is_land:
			continue
		
		accumulated += cell_colors[other]
		count += 1
	
	if count == 0:
		return cell_colors[cell]
	
	return accumulated * (1.0 / float(count))

#fan out from the first corner, cells are convex so that covers them
func _add_polygon_fan(surface_tool: SurfaceTool, polygon: PackedVector2Array, vertex_colors: PackedColorArray) -> void:
	for corner: int in range(1, polygon.size() - 1):
		_add_vertex(surface_tool, vertex_colors[0], polygon[0])
		_add_vertex(surface_tool, vertex_colors[corner], polygon[corner])
		_add_vertex(surface_tool, vertex_colors[corner + 1], polygon[corner + 1])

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

#uv = vertex in tuned pixels, so the noise scales with the map
func _add_vertex(surface_tool: SurfaceTool, color: Color, vertex: Vector2) -> void:
	surface_tool.set_color(color)
	surface_tool.set_uv(vertex / _map_scale)
	surface_tool.add_vertex(Vector3(vertex.x, vertex.y, 0.0))

#same key whichever way round the edge is walked
func _edge_key(first: Vector2, second: Vector2) -> String:
	var first_key: String = _vertex_key(first)
	var second_key: String = _vertex_key(second)
	return first_key + "|" + second_key if first_key < second_key else second_key + "|" + first_key

func _vertex_key(vertex: Vector2) -> String:
	return "%d:%d" % [roundi(vertex.x * VERTEX_KEY_SCALE / _map_scale), roundi(vertex.y * VERTEX_KEY_SCALE / _map_scale)]

#endregion
