extends SceneTree
## Synthetic nine-tile CPU benchmark. Measures the terrain streamer's main
## thread only; does not claim Android FPS, physics-server or GPU timings.

const GRID := 65
const SPACING := 64.0
const TILE_SIZE := SPACING * (GRID - 1)
const TILE_COUNT := 9

class TimedTerrain extends "res://scripts/terrain_streamer.gd":
    var started_us := 0
    var finish_us := 0
    var measured_us: Array[int] = []
    var commits := 0
    var peak_jobs := 0

    func _process(delta: float) -> void:
        if started_us == 0:
            started_us = Time.get_ticks_usec()
        var before := Time.get_ticks_usec()
        super._process(delta)
        if commits < TILE_COUNT or finish_us == 0:
            finish_us = Time.get_ticks_usec() if commits == TILE_COUNT else 0
            measured_us.append(Time.get_ticks_usec() - before)
            peak_jobs = maxi(peak_jobs, _jobs.size())

func _initialize() -> void:
    call_deferred("_run")

func _write(path: String, bytes: PackedByteArray) -> bool:
    var file := FileAccess.open(path, FileAccess.WRITE)
    if file == null:
        return false
    file.store_buffer(bytes)
    file.close()
    return true

func _make_fixture(directory: String) -> bool:
    var map := directory.path_join("tiles")
    var coast := directory.path_join("coast")
    for path in [map, coast]:
        if DirAccess.make_dir_recursive_absolute(path) != OK:
            return false
    var heights := PackedFloat32Array()
    heights.resize(GRID * GRID)
    for z in range(GRID):
        for x in range(GRID):
            heights[z * GRID + x] = 28.0 + 5.0 * sin(float(x) * TAU / float(GRID - 1)) * cos(float(z) * TAU / float(GRID - 1))
    var mask := PackedByteArray()
    mask.resize((GRID - 1) * (GRID - 1))
    mask.fill(1)
    var tiles: Array = []
    for z in range(-1, 2):
        for x in range(-1, 2):
            var stem := "%d_%d.bin" % [x, z]
            var height_file := "height_" + stem
            tiles.append({"x": x, "z": z, "file": height_file})
            if not _write(map.path_join(height_file), heights.to_byte_array()) or not _write(coast.path_join("mask_" + stem), mask):
                return false
            for prefix in ["land_", "water_", "beach_"]:
                if not _write(coast.path_join(prefix + stem), PackedByteArray()):
                    return false
    var metadata := {"format": 1, "crs": "EPSG:3448", "origin": {"easting": 800000.0, "northing": 650000.0},
        "tile_size": TILE_SIZE, "resolution": GRID}
    if not _write(coast.path_join("manifest.json"), JSON.stringify(metadata).to_utf8_buffer()):
        return false
    metadata["sample_spacing_m"] = SPACING
    metadata["max_height"] = 33.0
    metadata["tiles"] = tiles
    return _write(map.path_join("manifest.json"), JSON.stringify(metadata).to_utf8_buffer())

func _run() -> void:
    var directory := "user://terrain_stream_perf_%d" % OS.get_process_id()
    if not _make_fixture(directory):
        push_error("Could not write terrain benchmark fixture")
        quit(1)
        return
    var terrain := TimedTerrain.new()
    var target := Node3D.new()
    target.position = Vector3(10, 30, 10)
    root.add_child(target)
    terrain.target = target
    terrain.data_root = directory.path_join("tiles")
    terrain.coast_root = directory.path_join("coast")
    terrain.load_radius = 1
    terrain.max_io_jobs = 2
    terrain.tile_ready.connect(func(_tile: Vector2i) -> void: terrain.commits += 1)
    root.add_child(terrain)
    var expires := Time.get_ticks_msec() + 5000
    while terrain.finish_us == 0 and Time.get_ticks_msec() < expires:
        await process_frame
    var passed := terrain.commits == TILE_COUNT and terrain._loaded.size() == TILE_COUNT and terrain.peak_jobs <= 2
    var total := 0
    for sample in terrain.measured_us:
        total += sample
    terrain.measured_us.sort()
    var peak: int = terrain.measured_us[-1] if not terrain.measured_us.is_empty() else 0
    print("YARDMAN_TERRAIN_STREAM_CPU %s tiles=%d total_main_us=%d peak_main_us=%d wall_us=%d peak_jobs=%d" % [
        "PASS" if passed else "FAIL", terrain.commits, total, peak, maxi(0, terrain.finish_us - terrain.started_us), terrain.peak_jobs])
    terrain.free()
    target.free()
    quit(0 if passed else 1)
