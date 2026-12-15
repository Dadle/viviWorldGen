# ViviWorldGen

[![Godot 4.4+](https://img.shields.io/badge/Godot-4.4%2B-478cbf?logo=godotengine&logoColor=white)](https://godotengine.org)
[![MIT license](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
[![Patreon](https://img.shields.io/badge/Patreon-ViviTale%20Studios-f96854?logo=patreon&logoColor=white)](https://www.patreon.com/ViviTaleStudios)
[![tests](https://github.com/FunctionF9/viviWorldGen/actions/workflows/tests.yml/badge.svg)](https://github.com/FunctionF9/viviWorldGen/actions/workflows/tests.yml)

![A world from seed 11 with the default settings, drawn by the built-in renderer](docs/images/hero.webp)
<p align="center"><sub>Seed 11, default settings, straight out of the built-in renderer.</sub></p>

Procedural fantasy worlds for Godot intended to make geographic sense, able to generate during runtime, handled as plain data.

ViviWorldGen splits a map into Voronoi cells and builds the world up in stages; continents and mountains, oceans and lakes, temperature and rainfall shaped by wind and terrain, rivers, and biomes follow from all of that. Everything comes back as arrays indexed by cell, so your game can read, query and change the world directly.

> First beta, 0.1.0.0. The API might still change before 1.0. A seed keeps giving the same world until the major version goes up, see [Seeds and versions](#seeds-and-versions).


## Features

- Voronoi cell map with neighbours and cell outlines
- Heightmap with continents, hills and mountain ranges
- Oceans, lakes and islands, detected and labelled
- Temperature from latitude and altitude
- Rainfall carried by the wind, with rain shadows behind mountains
- Rivers that follow the terrain downhill
- Biomes from temperature, rainfall and height
- The same seed and settings always give the same world, within a major version
- Save and load worlds as `.vworld` files with Godot's own `ResourceSaver.save()` and `load()`
- 2D renderer with a stylised map view, plus data views for height, biomes, climate, cells and features
- Pure GDScript, no dependencies


## How a world is built

Each stage reads what the ones before it made. These are the same world after each stage, drawn with the renderer's data layers:

<table>
<tr>
<td width="33%"><img src="docs/images/stage_1_cells.webp" alt="Voronoi cells"><br><b>1. Cells.</b> A jittered hex lattice cut into Voronoi cells, about 12,000 by default (shown close up).</td>
<td width="33%"><img src="docs/images/stage_2_height.webp" alt="Heightmap"><br><b>2. Height.</b> Hills, ranges and troughs, cut out by a noisy continent mask.</td>
<td width="33%"><img src="docs/images/stage_3_features.webp" alt="Oceans, lakes and landmasses"><br><b>3. Water.</b> Basins fill into lakes, then every ocean, lake and landmass gets labelled.</td>
</tr>
<tr>
<td><img src="docs/images/stage_4_temperature.webp" alt="Temperature"><br><b>4. Temperature.</b> Warm at the equator, here the bottom edge, and colder with altitude.</td>
<td><img src="docs/images/stage_5_precipitation.webp" alt="Rainfall"><br><b>5. Rain.</b> The wind carries sea moisture inland and wrings it out over the mountains.</td>
<td><img src="docs/images/stage_6_biomes.webp" alt="Biomes and rivers"><br><b>6. Rivers and biomes.</b> Water runs downhill into rivers, and temperature, rain and height pick each biome.</td>
</tr>
</table>


## A few more worlds

<table>
<tr>
<td width="50%"><img src="docs/images/gallery_continents.webp" alt="Four continents"><br>The <code>continents</code> preset, seed 5.</td>
<td width="50%"><img src="docs/images/gallery_islands.webp" alt="An archipelago"><br><code>continent_count</code> 8 and <code>land_amount</code> 0.45, seed 9.</td>
</tr>
<tr>
<td><img src="docs/images/gallery_cold.webp" alt="A cold world with an ice cap"><br><code>temperature_pole</code> -22 °C, seed 58. Glaciers up north, forest by the warm south coast.</td>
<td><img src="docs/images/detail.webp" alt="Close up of a coast with rivers and lakes"><br>Close up of a coast at 48,000 cells. Rivers widen as they collect water.</td>
</tr>
</table>

`docs/make_images.gd` draws all of these with the addon itself, so they show what it really makes. Run `godot --path . --script res://docs/make_images.gd` to draw them again.


## Installation

1. Download this repository (Code > Download ZIP) and copy `addons/viviWorldGen` into your project's `addons/` folder.
2. Enable **ViviWorldGen** under Project > Project Settings > Plugins.

Works on Godot 4.4 and up, I've tested it on 4.4 to 4.8 on Windows.


## Trying it out

The repository is a Godot project itself, so just open it and press play. Demos are in `preview_demos/`:

- `settings_preview/` is the main scene, with a slider for every setting. Number keys 1-8 switch views, R regenerates and N rolls a new seed.
- `step_by_step_generation/` plays the stages one at a time.
- `cell_inspector/` lets you click any cell to see all its data, and lights up its neighbours, river and landmass/body of water.
- `world_map_node/` is a small scene using the drop-in node. N rolls a new seed, the old world stays up and a timer keeps counting while the new one builds. S saves the current world and L loads it back.


## Usage
### The drop-in node

Drag `addons/viviWorldGen/src/world_map.tscn` into a scene. Give it a `vWorldGenSettings` in the inspector (or leave it empty for defaults), pick a seed and press **Generate** to see the world right there in the editor. In game it builds the world on a worker thread when the scene starts (`generate_on_ready`), and fires `generated` once it's drawn:

```gdscript
$world_map.generated.connect(func(world: vWorldGrid) -> void:
	print(world.cell_count, " cells"))
$world_map.world_seed = 42
$world_map.generate()
```

`generate()` returns false if it can't start, like with invalid settings. `generated` then fires with null, same as when a build gets cut short, so an `await` on it won't hang. The old world stays on the map. `stage_started` fires for each stage, handy for a progress bar. A bare `vWorldMap` node without the `world_renderer` child only builds the data, no drawing.


### From code

```gdscript
var generator: vWorldGenerator = vWorldGenerator.new()
generator.settings.map_size = Vector2i(1600, 900)
generator.settings.desired_cell_count = 12000

var world: vWorldGrid = generator.generate(1234)

for cell: int in world.cell_count:
	if world.is_land(cell) and world.biome_id[cell] == vBiomeType.KIND.DESERT:
		print("desert at ", world.points[cell])
```

`generate()` blocks until the world is done, about a second at default size. To keep the game running meanwhile build it on a worker thread instead, both signals still fire on the main thread:

```gdscript
generator.stage_started.connect(func(stage_id: StringName, stage_index: int, stage_count: int) -> void:
	print("working on ", stage_id))
generator.generated.connect(func(world: vWorldGrid) -> void:
	print("done, ", world.cell_count, " cells"))
generator.generate_async(1234)
```

`cancel()` stops a running build once the current stage is done, and `generated` then fires with null. Invalid settings give null too, one frame after `generate_async()` returns false.

On Godot 4.6 and older, quitting while a build is still running crashes the engine on exit, so call `cancel()` and then `wait_to_finish()` before you quit mid-build. The drop-in node does this for you.


### Settings

Settings live in a `vWorldGenSettings` resource, so you can save them as a `.tres`, edit them in the inspector and swap the whole set at once. There's a couple of presets in `addons/viviWorldGen/presets/` to start from:

```gdscript
generator.settings = preload("res://addons/viviWorldGen/presets/continents.tres")
```

| setting | default | what it does |
|---|---|---|
| `map_size` | 1600 × 900 | map size in pixels |
| `desired_cell_count` | 12000 | roughly how many cells the map is split into |
| `relaxation_iterations` | 0 | extra passes that even out the cell shapes |
| `continent_count` | 1 | how many continents to place |
| `land_amount` | 0.64 | how big the continents are, 0.64 gives about 38% land |
| `coastline_roughness` | 0.25 | how ragged the coastlines are |
| `temperature_equator` | 28 | temperature at the equator, in °C |
| `temperature_pole` | 6 | temperature at the poles, in °C |
| `equator_position` | 1.0 | where the equator sits, 0 is the top edge and 1 the bottom edge |
| `polar_extent` | 1.0 | how far from the equator the pole temperature is reached |
| `wind_direction` | (1, 0.15) | the prevailing wind, which carries rain inland |
| `river_flux_threshold` | 10 | how much water a cell needs before it counts as a river |


### The data

Every array on `vWorldGrid` is indexed by cell id:

| field | per cell |
|---|---|
| `points` | cell centre, in map pixels |
| `neighbors` | ids of the cells it touches |
| `cell_polygons` | the cell's outline, cut to the map edge |
| `height` | 0 to 100, sea level is 20 (`vWorldGrid.SEA_LEVEL`) |
| `water_level` | the water surface over it, sea level or a lake's level, the cell is water when its height is lower |
| `temperature` | in °C |
| `precipitation` | rainfall, in relative units |
| `flux` | how much water flows through it |
| `flow_target` | the cell it drains into, a lake's outlet for its cells, -1 for none |
| `river_id` | the river running through it, -1 for none |
| `biome_id` | a `vBiomeType.KIND` value |
| `feature_id` | the ocean, lake or landmass it belongs to |
| `distance_to_coast` | cells to the coast, positive on land and negative at sea |

`features` lists every ocean, lake and landmass, and `rivers` lists every river with the cells it runs through. Lakes also get a `water_level`, the `outlet_cell` they spill into, and `is_closed_lake` for when all the water evaporates instead. Rivers also get `smoothed_points`, a line ready to draw, with the width at each point in `point_widths`. Their `parent_river_id` is the river they flow into, either where the two meet or out of the lake they end in. When rivers meet, the one bringing the most water keeps its id. Cells flagged in `is_border_cell` are a frame just outside the map with no outline, most code can skip them.


### Looking things up

```gdscript
var cell: int = world.cell_at(clicked_position) #-1 off the map
var landmass: vWorldFeature = world.feature_of(cell)
var river: vWorldRiver = world.river_of(cell) #null when no river runs through it
```

`cell_at` takes a position in map pixels, same space as `points`. `is_land`, `is_water` and `is_lake` cover the usual questions about a cell.


### Saving and loading

A world saves as a `.vworld` file and loads back exactly the same, so you never have to generate it twice:

```gdscript
ResourceSaver.save(world, "user://my_world.vworld")
var loaded: vWorldGrid = load("user://my_world.vworld")
```

The file holds everything the generator made, plus the `world_seed`, `settings` and `generator_version` it was made with, around 0.7 MB at default size. A saved world stays the same even if a later version of the addon generates that seed differently.

It's plain data and can't run code, so loading worlds other people made is safe. A damaged file fails to load, with an error saying what's wrong. `load()` caches by path like any other resource, so if you save over a file, read it back with `ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)`. `vWorldFile.to_bytes()` and `vWorldFile.from_bytes()` give you the same data as bytes, if you'd rather keep the world inside your own save files.

On the drop-in node, pick a `save_path` and press **Save world**. The node then keeps the file as its `saved_world` and shows that whenever the scene opens, instead of generating. Generating a new world clears it again. From code, `save_world(path)` saves the current world and `show_world(world)` puts any world on the map.


### Drawing it

`world_renderer.tscn` in `addons/viviWorldGen/src/render/` draws a world as a 2D mesh, with coastlines and rivers on top. Add it to your scene and give it a world:

```gdscript
world_renderer.render_grid(world, vRenderLayer.KIND.STYLIZED)
```

For a full setup with a camera and a foldable menu, see the settings preview in `preview_demos/settings_preview/`.


## Known limitations

- Building a world takes about 1 second at the default 12,000 cells, 9 seconds at 48,000 and 30 seconds at the 100,000 cap.
- Drawing happens on the main thread, takes about 160 ms at 12,000 cells and 540 ms at 48,000.
- Changing the cell count gives the same seed different coastlines and terrain, changing the map size doesn't.
- Every lake drains somewhere for now, closed salt lakes don't form yet.
- Only tested on Windows so far.


## Seeds and versions

Versions go `major.minor.patch.build`, like `0.1.0.0`. Within one major version, the same seed and settings always give the same world: minor, patch and build updates add features and fix bugs, but they never change a world you already generated. Changing what a seed generates, even slightly, needs a new major version. So you can store just a seed and settings and rebuild the world later, as long as the major version is the same. To keep a world across major versions, save it as a `.vworld` file, which loads back exactly whatever version made it.

The tests enforce this, see below.


## Running the tests

The tests run headless, with no plugins to install. From the repository folder:

```
godot --headless --path . --import
godot --headless --path . --script res://tests/run_tests.gd
```

They build a few sample worlds and check that each one holds together (land drains to the sea, rivers follow the flow, features and biomes match the cells), that `.vworld` files load back exactly and refuse damaged data, and that the generator handles bad settings and cancelling. `-- --only=<text>` runs just the tests whose file or name contains the text.

`tests/golden/worlds.json` holds a fingerprint of every field of each sample world, plus the version that made them. Any change to what a seed generates fails the tests, naming the first field that changed. `-- --update-golden` only rewrites the fingerprints once `vWorldGenerator.VERSION` (and `plugin.cfg`, which has to match it) is on a new major version, so a seed change can't slip into a minor update. GitHub Actions runs everything on Linux and Windows with Godot 4.4 to 4.8, and the fingerprints have to match on all of them.


## Inspired by Fantasy Map Generator

ViviWorldGen is heavily inspired by Azgaar's [Fantasy Map Generator](https://azgaar.github.io/Fantasy-Map-Generator/) ([source on GitHub](https://github.com/Azgaar/Fantasy-Map-Generator)), and the world model follows the same approach: Voronoi cells, a heightmap built from blobs and ranges, drainage, rivers and biomes. FMG's license is included in [THIRD_PARTY_NOTICES.md](addons/viviWorldGen/THIRD_PARTY_NOTICES.md).

ViviWorldGen is an independent project, not affiliated with or endorsed by Azgaar. If you'd rather design a single map by hand, with cultures, states and full cartography tools, just use Fantasy Map Generator itself, it's made for exactly that.


## Support

ViviWorldGen is made by FunctionF9 / ViviTale Studios and is free to use under the MIT license.
If it's useful to you, you can support my work on [Patreon](https://www.patreon.com/ViviTaleStudios).


## License

MIT, see [LICENSE](LICENSE). Copyright (c) 2026 FunctionF9 / ViviTale Studios.
