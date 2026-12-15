extends "res://tests/support/test_case.gd"
##vWorldRenderer draws exactly what it drew before, every layer, finished worlds and half-built ones
#compares what ends up on screen: mesh triangles with their colors and uvs, coastlines, river strips


const SampleWorlds: GDScript = preload("res://tests/support/sample_worlds.gd")
const RENDERER_SCENE: PackedScene = preload("res://addons/viviWorldGen/src/render/world_renderer.tscn")
const GOLDEN_PATH: String = "res://tests/golden/renders.json"
const RENDER_CASES: Array[String] = ["coarse_relaxed", "square_cold"]


func test_matches_golden_renders() -> void:
	var renderer: vWorldRenderer = _make_renderer()
	var current: Dictionary = {}
	
	for case_name: String in RENDER_CASES:
		var world: vWorldGrid = SampleWorlds.world(case_name)
		
		for layer: String in vRenderLayer.KIND:
			renderer.render_grid(world, vRenderLayer.KIND[layer])
			current["%s/%s" % [case_name, layer.to_lower()]] = _render_fingerprint(renderer)
	
	#the step by step demo draws the world between stages, with later fields still blank
	var case: Dictionary = SampleWorlds.cases()["coarse_relaxed"]
	var generator: vWorldGenerator = vWorldGenerator.new()
	generator.settings = case.settings
	var grid: vWorldGrid = generator.create_grid()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = case.seed
	
	for stage: vWorldGenStage in generator.build_pipeline(grid, rng, case.seed):
		stage.run.call()
		
		for layer: vRenderLayer.KIND in [vRenderLayer.KIND.STYLIZED, vRenderLayer.KIND.HEIGHT, vRenderLayer.KIND.FEATURES]:
			renderer.render_grid(grid, layer)
			current["coarse_relaxed/after_%s/%s" % [stage.id, vRenderLayer.KIND.keys()[layer].to_lower()]] = _render_fingerprint(renderer)
	
	renderer.free()
	
	if context.get("update_golden", false):
		DirAccess.make_dir_recursive_absolute(GOLDEN_PATH.get_base_dir())
		var file: FileAccess = FileAccess.open(GOLDEN_PATH, FileAccess.WRITE)
		file.store_string(JSON.stringify(current, "\t", true) + "\n")
		check_equal(file.get_error(), OK, "writing " + GOLDEN_PATH)
		print("        wrote %s" % GOLDEN_PATH)
		return
	
	var golden: Variant = JSON.parse_string(FileAccess.get_file_as_string(GOLDEN_PATH)) if FileAccess.file_exists(GOLDEN_PATH) else null
	
	if not check(golden is Dictionary, "no golden renders at %s, run with -- --update-golden" % GOLDEN_PATH):
		return
	
	for render: String in current:
		if not check(golden.has(render), "%s has no golden fingerprint" % render):
			continue
		
		for part: String in current[render]:
			check(golden[render].get(part) == current[render][part], "%s %s changed, %s now, %s in golden" % [render, part, current[render][part], golden[render].get(part, "nothing")])

func test_renders_an_empty_world() -> void:
	var renderer: vWorldRenderer = _make_renderer()
	var grid: vWorldGrid = vWorldGrid.new()
	grid.map_size = Vector2(1600.0, 900.0)
	renderer.render_grid(grid, vRenderLayer.KIND.STYLIZED)
	var mesh: Mesh = renderer.cell_mesh.mesh
	check(mesh == null or mesh.get_surface_count() == 0, "an empty world drew cells")
	renderer.free()


#region private methods
func _make_renderer() -> vWorldRenderer:
	var renderer: vWorldRenderer = RENDERER_SCENE.instantiate()
	tree.root.add_child(renderer)
	return renderer

#triangles spelled out corner by corner, so an indexed and a flat mesh of the same triangles match
func _render_fingerprint(renderer: vWorldRenderer) -> Dictionary:
	var positions: PackedVector2Array = PackedVector2Array()
	var colors: PackedColorArray = PackedColorArray()
	var uvs: PackedVector2Array = PackedVector2Array()
	var mesh: Mesh = renderer.cell_mesh.mesh
	
	if mesh != null and mesh.get_surface_count() > 0:
		var arrays: Array = mesh.surface_get_arrays(0)
		var vertices: Array = Array(arrays[Mesh.ARRAY_VERTEX])
		var corners: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(vertices.size()))
		
		for corner: int in corners:
			var vertex: Variant = vertices[corner]
			positions.append(Vector2(vertex.x, vertex.y))
			colors.append(arrays[Mesh.ARRAY_COLOR][corner])
			uvs.append(arrays[Mesh.ARRAY_TEX_UV][corner])
	
	var coastlines: vSegmentLayer = renderer.coastline_layer
	var rivers: vRiverLayer = renderer.river_layer
	return {
		"cell_positions": SampleWorlds.hash_bytes(positions.to_byte_array()),
		"cell_colors": SampleWorlds.hash_bytes(colors.to_byte_array()),
		"cell_uvs": SampleWorlds.hash_bytes(uvs.to_byte_array()),
		"material": "stylized" if renderer.cell_mesh.material != null else "none",
		"coastlines": SampleWorlds.hash_bytes(coastlines._segments.to_byte_array()),
		"coastline_style": "%s %s" % [coastlines._line_color, coastlines._line_width],
		"river_vertices": SampleWorlds.hash_bytes(rivers._vertices.to_byte_array()),
		"river_colors": SampleWorlds.hash_bytes(rivers._colors.to_byte_array()),
		"river_indices": SampleWorlds.hash_bytes(rivers._indices.to_byte_array()),
	}

#endregion
