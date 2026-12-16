# Runtime streaming and coordinates

National road JSON is read and parsed on at most two background threads. Nodes, ArrayMesh surfaces and materials are created only on the main thread. Geometry preparation has both a segment cap and a microsecond budget per frame, and mesh batches contain at most 2,048 road polygons. IO is prioritized around the current tile. Work whose target is no longer wanted is discarded; active readers are joined before teardown.

Near-terrain workers assemble packed vertex, index, normal, color and collision-face arrays. Scene nodes, mesh upload, physics resources and coast registration stay on the main thread. The main thread commits at most one near tile per frame and skips far-overview work on that upload frame. The tile becomes ready only after its collision and coast are attached. Terrain resolution, coast clipping, collision winding and map coordinates are unchanged.

Run `godot --headless --path godot --script res://tests/terrain_stream_performance_test.gd` for a nine-tile, 65×65-height-grid CPU fixture. It reports total and peak main-thread time inside the terrain streamer, wall time to readiness, and the worker cap. Compare repeated runs on the same host and engine. It does not measure the full scene, GPU, Android FPS, or vehicle stalls.

The default load radius is two tiles. One extra retention ring avoids boundary oscillation. Failed resources raise explicit errors and are not repeatedly retried every frame. Readiness is exposed through is_tile_ready and tile_ready. Mesh residency lives in _loaded; topology lives in the separate graph database and remains available after tile unload. Graph partitions have a separate LRU cap.

YardmanCoordinates holds the EPSG origin and render origin in double-precision scalar fields. local_to_world and world_to_local convert only at the nearby rendering boundary. world_to_projected and projected_to_world are exact inverses of the registered local EPSG:3448 mapping. Longitude/latitude projection belongs to the offline PROJ compiler; the runtime does not use a spherical approximation. Negative tiles use floor, never truncation.

rebase_origin(world_x, world_z, world_y) moves road roots and returns the local shift. The owning game applies that shift once to its actors and other world layers. Terrain, saving and gameplay must share the same coordinate object. Rebasing preserves metres, height, tile identity and persistent coordinates.

godot/tests/streaming_test.gd checks national coordinate precision, uncompressed peak-height values, graph lookup/adjacency, national relocation, unload/reload independence, rapid request cancellation, IO caps, bounded residency and teardown. It uses the real generated road dataset.
