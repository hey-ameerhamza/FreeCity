class_name Surfaces
## Index of every tiling city surface, packed into two compressed texture arrays
## so that a whole city block renders with one or two materials.

const LIST: Array = [  # name, Poly Haven id, metres per tile
	["brick_red", "brick_wall_006", 2.4], ["brick_brown", "brick_wall_10", 2.4], ["brick_patch", "red_brick_plaster_patch_02", 3.0],
	["brick_factory", "factory_brick", 2.6], ["concrete", "concrete_wall_004", 3.0], ["panel", "concrete_tile_facade", 3.4],
	["stone", "rectangular_facade_tiles", 2.4], ["plaster_white", "white_plaster_02", 2.6], ["plaster_yellow", "yellow_plaster", 2.6],
	["plaster_grey", "grey_plaster", 2.6], ["metal", "box_profile_metal_sheet", 2.4], ["shutter", "painted_metal_shutter", 2.4],
	["asphalt", "asphalt_02", 4.0], ["roof_flat", "asphalt_04", 4.0], ["sidewalk", "concrete_pavement", 2.6],
	["plaza", "concrete_pavement_02", 2.6], ["herringbone", "herringbone_pavement", 2.0], ["grass", "leafy_grass", 3.0],
	["hill", "aerial_grass_rock", 14.0], ["gravel", "gravel_floor", 3.0], ["roof_clay", "clay_roof_tiles_02", 2.4],
	["roof_grey", "grey_roof_tiles", 2.4], ["wood", "wood_floor", 2.2], ["marble", "marble_tiles", 2.4],
	["tiles", "interior_tiles", 2.0], ["concrete_floor", "concrete_floor_02", 3.0],
]
static var _index := {}

static func id(name: String) -> int:
	if _index.is_empty():
		for i in LIST.size(): _index[LIST[i][0]] = i
	return _index[name]

static func scale(i: int) -> float:
	return LIST[i][2]
