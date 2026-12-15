extends RefCounted

class_name vGridBuilder
##Builds the voronoi cell graph the rest of the pipeline works on
#jittered hex lattice + mirrored frame -> delaunay -> neighbors and clipped polygons


const JITTER_FRACTION: float = 0.4 ##of the spacing
const ROW_SPACING_FACTOR: float = 0.8660254 ##sqrt(3)/2, the hex row pitch
#margin wider than the jitter so points never cross the left or top edge
const EVEN_ROW_OFFSET: float = 0.45
const ODD_ROW_OFFSET: float = 0.95
#real circumcenters stay within ~1.2 spacings, past this it's a near-flat triangle
const MAX_CIRCUMCENTER_OFFSET: float = 2.0 ##in spacings
const COLLINEAR_EPSILON: float = 0.000001
const ZERO_AREA_EPSILON: float = 0.0001
#edge cell corners stay within ~1.45 spacings, so every edge cell gets a mirror
const MIRROR_BAND: float = 1.5 ##in spacings
#a bit past the true reflection, exact mirrors put 4 points on one circle
const MIRROR_STRETCH: float = 0.1 ##share of the point's distance to the edge
const MIRROR_GAP: float = 0.05 ##in spacings, so a point on the edge doesn't mirror onto itself


var _spacing: float = 0.0


#region public APIs
##Fills grid with cells, leaves it empty if the map has no area
func build(grid: vWorldGrid, desired_cell_count: int, relaxation_iterations: int, rng: RandomNumberGenerator) -> void:
	var map_size: Vector2 = grid.map_size
	
	#no area = spacing of 0, the point loops would never end
	if map_size.x <= 0.0 or map_size.y <= 0.0:
		push_error("map_size needs to be positive, got %s" % map_size)
		return
	
	_spacing = spacing_for(map_size, desired_cell_count)
	var interior: PackedVector2Array = _lattice_points(map_size, rng)
	
	for iteration: int in relaxation_iterations:
		interior = _relax_points(interior, map_size)
	
	_build_into_grid(grid, interior)

##Distance between neighboring points when cell_count cells share map_size
static func spacing_for(map_size: Vector2, cell_count: int) -> float:
	return sqrt(map_size.x * map_size.y / (float(maxi(cell_count, 1)) * ROW_SPACING_FACTOR))

#endregion


#region private methods
#staggered rows make a hex lattice, then every point gets nudged a little
func _lattice_points(map_size: Vector2, rng: RandomNumberGenerator) -> PackedVector2Array:
	var jitter: float = _spacing * JITTER_FRACTION
	var lattice: PackedVector2Array = PackedVector2Array()
	var row: int = 0
	var y: float = _spacing * ROW_SPACING_FACTOR * 0.5
	
	while y < map_size.y:
		var x: float = _spacing * (EVEN_ROW_OFFSET if row % 2 == 0 else ODD_ROW_OFFSET)
		
		while x < map_size.x:
			var jittered_x: float = _fold_inside(x + rng.randf_range(-jitter, jitter), map_size.x)
			var jittered_y: float = _fold_inside(y + rng.randf_range(-jitter, jitter), map_size.y)
			lattice.append(Vector2(jittered_x, jittered_y))
			x += _spacing
		
		y += _spacing * ROW_SPACING_FACTOR
		row += 1
	
	return lattice

#mirrors sit farther out than their points, so frame cells never reach into the map
func _with_mirrored_frame(interior: PackedVector2Array, map_size: Vector2) -> PackedVector2Array:
	var band: float = _spacing * MIRROR_BAND
	var points: PackedVector2Array = interior.duplicate()
	
	for point: Vector2 in interior:
		var mirrored_x: PackedFloat64Array = PackedFloat64Array()
		var mirrored_y: PackedFloat64Array = PackedFloat64Array()
		
		if point.x < band:
			mirrored_x.append(_mirror_across(point.x, 0.0, -1.0))
		
		if map_size.x - point.x < band:
			mirrored_x.append(_mirror_across(point.x, map_size.x, 1.0))
		
		if point.y < band:
			mirrored_y.append(_mirror_across(point.y, 0.0, -1.0))
		
		if map_size.y - point.y < band:
			mirrored_y.append(_mirror_across(point.y, map_size.y, 1.0))
		
		for x: float in mirrored_x:
			points.append(Vector2(x, point.y))
		
		for y: float in mirrored_y:
			points.append(Vector2(point.x, y))
		
		#corners get the diagonal mirror too, or they'd be left open
		for x: float in mirrored_x:
			for y: float in mirrored_y:
				points.append(Vector2(x, y))
	
	return points

#one lloyd pass, every interior point moves to the centroid of its cell
func _relax_points(interior: PackedVector2Array, map_size: Vector2) -> PackedVector2Array:
	var points: PackedVector2Array = _with_mirrored_frame(interior, map_size)
	var delaunay: PackedInt32Array = Geometry2D.triangulate_delaunay(points)
	
	if delaunay.is_empty():
		return interior
	
	var cell_triangles: Array[Array] = _build_cell_triangles(points.size(), delaunay)
	var circumcenters: PackedVector2Array = _compute_circumcenters(points, delaunay)
	var relaxed: PackedVector2Array = interior.duplicate()
	
	for cell: int in interior.size():
		var triangle_list: Array = cell_triangles[cell]
		
		if triangle_list.size() < 3:
			continue
		
		var polygon: PackedVector2Array = _clip_to_map(_ordered_polygon(points[cell], triangle_list, circumcenters), map_size)
		
		if polygon.size() < 3:
			continue
		
		var centroid: Vector2 = _polygon_centroid(polygon)
		relaxed[cell] = Vector2(clampf(centroid.x, 0.0, map_size.x), clampf(centroid.y, 0.0, map_size.y))
	
	return relaxed

func _build_into_grid(grid: vWorldGrid, interior: PackedVector2Array) -> void:
	var map_size: Vector2 = grid.map_size
	var points: PackedVector2Array = _with_mirrored_frame(interior, map_size)
	var delaunay: PackedInt32Array = Geometry2D.triangulate_delaunay(points)
	var point_count: int = points.size()
	grid.resize_cell_arrays(point_count)
	grid.points = points
	grid.cell_spacing = _spacing
	
	for cell: int in point_count:
		grid.is_border_cell[cell] = 1 if cell >= interior.size() else 0
	
	var cell_triangles: Array[Array] = _build_cell_triangles(point_count, delaunay)
	var circumcenters: PackedVector2Array = _compute_circumcenters(points, delaunay)
	var raw_neighbors: Array[PackedInt32Array] = _raw_neighbors(point_count, delaunay)
	
	for cell: int in point_count:
		grid.neighbors[cell] = _unique_in_order(raw_neighbors[cell]) #later stages care about neighbor order
		var triangle_list: Array = cell_triangles[cell]
		
		#frame cells have no outer neighbors, their polygons would just be guesses
		if grid.is_border_cell[cell] == 0 and triangle_list.size() >= 3:
			grid.cell_polygons[cell] = _clip_to_map(_ordered_polygon(points[cell], triangle_list, circumcenters), map_size)
		
		else:
			grid.cell_polygons[cell] = PackedVector2Array()

#every triangle edge seen from both ends, duplicates and all
func _raw_neighbors(point_count: int, delaunay: PackedInt32Array) -> Array[PackedInt32Array]:
	var raw_neighbors: Array[PackedInt32Array] = []
	raw_neighbors.resize(point_count)
	
	for cell: int in point_count:
		raw_neighbors[cell] = PackedInt32Array()
	
	@warning_ignore("integer_division")
	var triangle_count: int = delaunay.size() / 3
	
	for triangle: int in triangle_count:
		var base: int = triangle * 3
		var a: int = delaunay[base]
		var b: int = delaunay[base + 1]
		var c: int = delaunay[base + 2]
		raw_neighbors[a].append(b)
		raw_neighbors[a].append(c)
		raw_neighbors[b].append(a)
		raw_neighbors[b].append(c)
		raw_neighbors[c].append(a)
		raw_neighbors[c].append(b)
	
	return raw_neighbors

#which triangles touch each point, the corners of that point's cell
func _build_cell_triangles(point_count: int, delaunay: PackedInt32Array) -> Array[Array]:
	var cell_triangles: Array[Array] = []
	cell_triangles.resize(point_count)
	
	for cell: int in point_count:
		cell_triangles[cell] = []
	
	@warning_ignore("integer_division")
	var triangle_count: int = delaunay.size() / 3
	
	for triangle: int in triangle_count:
		var base: int = triangle * 3
		cell_triangles[delaunay[base]].append(triangle)
		cell_triangles[delaunay[base + 1]].append(triangle)
		cell_triangles[delaunay[base + 2]].append(triangle)
	
	return cell_triangles

func _compute_circumcenters(points: PackedVector2Array, delaunay: PackedInt32Array) -> PackedVector2Array:
	@warning_ignore("integer_division")
	var triangle_count: int = delaunay.size() / 3
	var circumcenters: PackedVector2Array = PackedVector2Array()
	circumcenters.resize(triangle_count)
	
	for triangle: int in triangle_count:
		var base: int = triangle * 3
		circumcenters[triangle] = _circumcenter(points[delaunay[base]], points[delaunay[base + 1]], points[delaunay[base + 2]])
	
	return circumcenters

#endregion


#region helpers
#bounce back in, clamped points would line up on the edge
func _fold_inside(value: float, limit: float) -> float:
	if value > limit:
		value = 2.0 * limit - value
	
	return clampf(value, 0.0, limit) #only a map thinner than the jitter still needs this

#reflects a coordinate across a map edge, then pushes it a little further out
func _mirror_across(value: float, edge: float, outward: float) -> float:
	var depth: float = absf(value - edge)
	return edge + outward * (depth * (1.0 + MIRROR_STRETCH) + MIRROR_GAP * _spacing)

func _unique_in_order(values: PackedInt32Array) -> PackedInt32Array:
	var unique: PackedInt32Array = PackedInt32Array()
	
	for value: int in values:
		if not unique.has(value):
			unique.append(value)
	
	return unique

#centroid for flat triangles and ones whose circumcenter flies off
func _circumcenter(a: Vector2, b: Vector2, c: Vector2) -> Vector2:
	var centroid: Vector2 = (a + b + c) / 3.0
	var d: float = 2.0 * (a.x * (b.y - c.y) + b.x * (c.y - a.y) + c.x * (a.y - b.y))
	
	if absf(d) < COLLINEAR_EPSILON:
		return centroid
	
	var a_sq: float = a.x * a.x + a.y * a.y
	var b_sq: float = b.x * b.x + b.y * b.y
	var c_sq: float = c.x * c.x + c.y * c.y
	var ux: float = (a_sq * (b.y - c.y) + b_sq * (c.y - a.y) + c_sq * (a.y - b.y)) / d
	var uy: float = (a_sq * (c.x - b.x) + b_sq * (a.x - c.x) + c_sq * (b.x - a.x)) / d
	var center: Vector2 = Vector2(ux, uy)
	
	if center.distance_to(centroid) > MAX_CIRCUMCENTER_OFFSET * _spacing:
		return centroid
	
	return center

#sorted by angle around the site, insertion sort since there's only ~6
func _ordered_polygon(site: Vector2, triangle_list: Array, circumcenters: PackedVector2Array) -> PackedVector2Array:
	var vertex_count: int = triangle_list.size()
	var angles: PackedFloat64Array = PackedFloat64Array()
	angles.resize(vertex_count)
	var vertices: PackedVector2Array = PackedVector2Array()
	vertices.resize(vertex_count)
	
	for index: int in vertex_count:
		var vertex: Vector2 = circumcenters[triangle_list[index]]
		vertices[index] = vertex
		angles[index] = (vertex - site).angle()
	
	for index: int in range(1, vertex_count):
		var angle: float = angles[index]
		var vertex: Vector2 = vertices[index]
		var insert_at: int = index - 1
		
		while insert_at >= 0 and angles[insert_at] > angle:
			angles[insert_at + 1] = angles[insert_at]
			vertices[insert_at + 1] = vertices[insert_at]
			insert_at -= 1
		
		angles[insert_at + 1] = angle
		vertices[insert_at + 1] = vertex
	
	return vertices

#edge cells reach past the map, so cut them down to it
func _clip_to_map(polygon: PackedVector2Array, map_size: Vector2) -> PackedVector2Array:
	var clipped: PackedVector2Array = _clip_to_edge(polygon, 0, 0.0, 1.0)
	clipped = _clip_to_edge(clipped, 0, map_size.x, -1.0)
	clipped = _clip_to_edge(clipped, 1, 0.0, 1.0)
	clipped = _clip_to_edge(clipped, 1, map_size.y, -1.0)
	
	if clipped.size() < 3:
		return PackedVector2Array() #fully outside, or only touching the edge
	
	return clipped

#one sutherland-hodgman pass against a single map edge
#inner_side 1 = inside is above the limit on that axis, -1 = below
func _clip_to_edge(polygon: PackedVector2Array, axis: int, limit: float, inner_side: float) -> PackedVector2Array:
	var kept: PackedVector2Array = PackedVector2Array()
	var vertex_count: int = polygon.size()
	
	for index: int in vertex_count:
		var current: Vector2 = polygon[index]
		var next: Vector2 = polygon[(index + 1) % vertex_count]
		var current_depth: float = (current[axis] - limit) * inner_side
		var next_depth: float = (next[axis] - limit) * inner_side
		
		if current_depth >= 0.0:
			kept.append(current)
		
		#a vertex right on the edge is its own crossing, only strict ones add one
		if current_depth > 0.0 and next_depth < 0.0:
			kept.append(_edge_crossing(current, next, axis, limit))
		
		elif current_depth < 0.0 and next_depth > 0.0:
			kept.append(_edge_crossing(next, current, axis, limit))
	
	return kept

#from the inside end, so cells sharing the cut edge land on the same point
func _edge_crossing(inside: Vector2, outside: Vector2, axis: int, limit: float) -> Vector2:
	var travel: float = (limit - inside[axis]) / (outside[axis] - inside[axis])
	var crossing: Vector2 = inside + (outside - inside) * travel
	crossing[axis] = limit
	return crossing

func _polygon_centroid(polygon: PackedVector2Array) -> Vector2:
	var signed_area: float = 0.0
	var centroid_x: float = 0.0
	var centroid_y: float = 0.0
	var vertex_count: int = polygon.size()
	
	for index: int in vertex_count:
		var current: Vector2 = polygon[index]
		var next: Vector2 = polygon[(index + 1) % vertex_count]
		var cross: float = current.x * next.y - next.x * current.y
		signed_area += cross
		centroid_x += (current.x + next.x) * cross
		centroid_y += (current.y + next.y) * cross
	
	#flat polygon, the plain vertex average will do
	if absf(signed_area) < ZERO_AREA_EPSILON:
		var average: Vector2 = Vector2.ZERO
		
		for vertex: Vector2 in polygon:
			average += vertex
		
		return average / float(maxi(vertex_count, 1))
	
	signed_area *= 0.5
	return Vector2(centroid_x / (6.0 * signed_area), centroid_y / (6.0 * signed_area))

#endregion
