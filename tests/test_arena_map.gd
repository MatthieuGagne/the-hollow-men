# tests/test_arena_map.gd
extends GutTest

## Guards the arena map wiring: it must import as a single TileMapLayer named
## "arena" (so Arena.tscn's world_layer_path resolves) with walkable floor under
## the spawn and both terminals, and a wall border that cannot be walked through.

const FLOOR_CELLS: Array[Vector2i] = [
	Vector2i(10, 7),  # spawn      — world (160, 112)
	Vector2i(8, 6),   # in front of the scenario terminal
	Vector2i(12, 6),  # in front of the log terminal
]


func test_map_imports_as_single_tilemaplayer_named_arena() -> void:
	var packed: PackedScene = load("res://maps/arena.tmx")
	assert_not_null(packed, "arena.tmx must import as a PackedScene")
	var root := packed.instantiate()
	assert_true(root is TileMapLayer, "single-layer map root must be a TileMapLayer")
	assert_eq(root.name, "arena", "root node name must equal the TMX basename")
	root.free()


func test_map_is_twenty_by_fourteen() -> void:
	var root: TileMapLayer = load("res://maps/arena.tmx").instantiate()
	assert_eq(root.get_used_rect().size, Vector2i(20, 14))
	root.free()


func test_interior_cells_are_walkable_floor() -> void:
	var root: TileMapLayer = load("res://maps/arena.tmx").instantiate()
	for cell: Vector2i in FLOOR_CELLS:
		var td: TileData = root.get_cell_tile_data(cell)
		assert_not_null(td, "cell %s must have a tile" % cell)
		assert_ne(td.get_meta("class", ""), "wall", "cell %s must be walkable" % cell)
	root.free()


func test_border_cells_are_walls() -> void:
	var root: TileMapLayer = load("res://maps/arena.tmx").instantiate()
	for cell: Vector2i in [Vector2i(0, 0), Vector2i(19, 0), Vector2i(0, 13), Vector2i(19, 13),
			Vector2i(10, 0), Vector2i(10, 13), Vector2i(0, 7), Vector2i(19, 7)]:
		var td: TileData = root.get_cell_tile_data(cell)
		assert_not_null(td, "border cell %s must have a tile" % cell)
		assert_eq(td.get_meta("class", ""), "wall", "border cell %s must be a wall" % cell)
	root.free()
