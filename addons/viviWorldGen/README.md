# ViviWorldGen

Procedural fantasy world generator plugin for Godot 4.4+, generate at runtime and handled as data. The map is split into Voronoi cells, and every cell gets a height, water, climate, river and biome.

This file covers how your game talks to the addon. Full docs, demos and source are on GitHub: https://github.com/FunctionF9/viviWorldGen

MIT licensed, see [LICENSE](LICENSE). Made by FunctionF9 / ViviTale Studios.


## Finding your way around

Every class the addon adds starts with `v`, so just type `v` in the script editor to list them all. They're all documented in Godot's built-in help too (Search Help, F1).

| class | what it's for |
|---|---|
| `vWorldMap` | The drop-in node, `src/world_map.tscn`. Builds a world on a worker thread and draws it, with Generate and Save world buttons in the inspector. |
| `vWorldGenerator` | Builds worlds from code, `generate()` blocks and `generate_async()` doesn't. |
| `vWorldGenSettings` | The recipe for a world, a resource you can save as a `.tres`. `presets/` has a couple to start from. |
| `vWorldGrid` | A finished world, arrays indexed by cell id plus the lookups. |
| `vWorldFeature`, `vWorldRiver` | One ocean, lake or landmass, and one river. |
| `vBiomeType`, `vFeatureType`, `vRenderLayer` | The enums, plus each biome's color and display name. |
| `vWorldRenderer` | Draws a world, `src/render/world_renderer.tscn`. |
| `vWorldFile` | A world as bytes, for keeping it inside your own save files. |

The rest (`vGridBuilder`, `vHeightmapGenerator`, `vClimateSimulator` and the other stages) are the steps the generator runs. You don't need them to use the addon, but if you want to run them one at a time, `vWorldGenerator.build_pipeline()` hands them to you in order.


## Getting a world

With the node, drop `src/world_map.tscn` into a scene, pick a seed and settings in the inspector and wait for `generated`:

```gdscript
var world: vWorldGrid = await $world_map.generated
```

`generated` gives null when no world came out, like with invalid settings, and `generate()` returns false if it can't start. Either way the old world stays on the map.

From code:

```gdscript
var generator: vWorldGenerator = vWorldGenerator.new()
generator.settings = preload("res://addons/viviWorldGen/presets/continents.tres")
var world: vWorldGrid = generator.generate(1234) #null when the settings are invalid
```

Same seed and settings always give the same world. `generate_async()` does the same build on a worker thread, see the GitHub README for that.

On Godot 4.6 and older, quitting while `generate_async()` is still running crashes the engine on exit, so call `cancel()` and then `wait_to_finish()` before you quit mid-build. The node does this for you.


## Reading it

Everything is a packed array with one entry per cell, so cell `i` is `world.height[i]`, `world.biome_id[i]`, `world.river_id[i]` and so on:

```gdscript
for cell: int in world.cell_count:
	if world.is_border_cell[cell] == 1:
		continue #a frame just outside the map, not part of it
	
	if world.is_land(cell) and world.biome_id[cell] == vBiomeType.KIND.DESERT:
		print("desert at ", world.points[cell])
```

- `world.neighbors[cell]` lists the cells it touches, `world.points[cell]` is its centre and `world.cell_polygons[cell]` its outline, all in map pixels.
- `world.cell_at(position)` finds the cell under a spot on the map, `world.feature_of(cell)` its ocean, lake or landmass, and `world.river_of(cell)` its river.
- `is_land()`, `is_water()` and `is_lake()` cover the usual questions.
- `world.features` and `world.rivers` list every feature and river, and `vBiomeType.display_name()` / `vBiomeType.color()` give a biome's name and color.


## Your own data

Keep your game's per-cell data, like who owns each cell, in your own arrays of `cell_count` entries, indexed by the same cell id. You can change the world's arrays too, but nothing recomputes by itself, so if you lower some heights the coasts, rivers and biomes stay as they were.


## Saving it

```gdscript
ResourceSaver.save(world, "user://my_world.vworld")
var loaded: vWorldGrid = load("user://my_world.vworld")
```

A `.vworld` file holds the whole world, so it loads back exactly as it was, even if an update changes what a seed generates. It's plain data and can't run code, so worlds from other players are safe to load. `vWorldFile.to_bytes()` and `vWorldFile.from_bytes()` do the same with bytes, for your own save format. On the node, `save_world(path)` saves the current world and `show_world(world)` puts a loaded one on the map.


## Drawing it

`vWorldRenderer.render_grid(world, vRenderLayer.KIND.STYLIZED)` draws a world, the other layers show height, biomes, temperature, rain, cells and features. If you want to draw it your own way, just skip the renderer and use `cell_polygons`, `points` and the rivers' `smoothed_points`.


## Good to know

- Building a world takes about a second at the default 12,000 cells and about 9 seconds at 48,000, the cap is 100,000. `generate_async()` and the node keep the game running meanwhile, and their signals arrive on the main thread.
- Drawing happens on the main thread, takes about 160 ms at 12,000 cells and 540 ms at 48,000.
- Works on Godot 4.4 and up, tested on 4.4 to 4.8 on Windows.


## This item uses AI

Most of the code, comments, and README were written with an AI coding assistant. No use of generative AI, as the addon has no images, audio or other media.
