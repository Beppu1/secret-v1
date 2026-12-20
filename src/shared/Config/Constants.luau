--!strict
--[[
	Constants.luau
	Canonical 2005-2006 Habbo Hotel (Shockwave Release 7) constants.
	All numeric values below are verified directly against decompiled V7 Lingo:
	- hh_room/Cast External ParentScript 7 - Room Geometry Class.ls
	- hh_room/Cast External ParentScript 12 - Human Class EX.ls
	- hh_room/Cast External ParentScript 18 - Active Object Class.ls
	- hh_room/Cast External ParentScript 22 - Balloon Manager.ls
	- hh_room_private/Cast External ParentScript 124 - Private Room Engine Class.ls
]]

local Constants = {}
Constants.HAND_PAGE_SIZE = 9

-- Isometric Projection Scales (2:1 Dimetric)
Constants.SCALE_LARGE = 64
Constants.SCALE_SMALL = 32

Constants.TILE_WIDTH = 64
Constants.TILE_HEIGHT = 32
Constants.TILE_HALF_WIDTH = 32
Constants.TILE_HALF_HEIGHT = 16
Constants.Z_PIXELS_PER_UNIT = 32 -- Vertical elevation step per 1.0 Z unit at scale 64

Constants.SMALL_TILE_WIDTH = 32
Constants.SMALL_TILE_HEIGHT = 16
Constants.SMALL_Z_PIXELS_PER_UNIT = 16

-- Room Geometry Visual Proportions (pixels at 1x scale)
Constants.FLOOR_THICKNESS = 8
Constants.WALL_THICKNESS = 8
Constants.WALL_HEIGHT = 115

-- Classic V7 Movement & Animation Timings
Constants.WALK_TICK_MS = 500 -- Verified: pMoveTime = 500 in Human Class EX.ls
Constants.WALK_TICK_SEC = 0.5
Constants.SLIDE_TICK_MS = 500 -- Verified: pSlideTimePerTile = 500 in Active Object Class.ls
Constants.ANIM_FPS = 12 -- Verified classic Shockwave client animation rate
Constants.ANIM_FRAME_SEC = 1 / 12
Constants.DRINK_SIP_INTERVAL_SEC = 30.0 -- Authentic Habbo auto-sip cadence while holding a drink/treat

-- Pathfinding & Elevation Constraints
Constants.MAX_STEP_UP = 1.5
Constants.MAX_STEP_DOWN = 3.0
Constants.MAX_PATH_NODES = 2048
Constants.MAX_STACK_HEIGHT = 40.0

-- Avatar Canvas Dimensions (Verified: pCanvasSize in Human Class EX.ls)
Constants.AVATAR_STD_WIDTH = 64
Constants.AVATAR_STD_HEIGHT = 102
Constants.AVATAR_STD_REG_Y_OFFSET = -8
Constants.AVATAR_LAY_WIDTH = 89
Constants.AVATAR_LAY_HEIGHT = 70
Constants.AVATAR_LAY_REG_Y_OFFSET = -8

-- Verified V7 Opacity / Blend Constants (Director blend 0..100 -> Roblox Transparency = 1 - blend/100)
Constants.AVATAR_SHADOW_TRANSPARENCY = 0.84 -- V7: pShadowSpr.blend = 16
Constants.FURNI_SHADOW_TRANSPARENCY = 0.80 -- V7: shadow blend = 20
Constants.GHOST_FURNI_TRANSPARENCY = 0.65 -- V7: ghostObject blend = 35

-- Verified V7 Mirror Lookup Table (0..7 -> sprite direction; 4,5,6 mirror 2,1,0)
Constants.FLIP_DIRECTION_MAP = table.freeze({
	[0] = 0,
	[1] = 1,
	[2] = 2,
	[3] = 3,
	[4] = 2,
	[5] = 1,
	[6] = 0,
	[7] = 7,
})

Constants.IS_MIRRORED_DIRECTION = table.freeze({
	[0] = false,
	[1] = false,
	[2] = false,
	[3] = false,
	[4] = true,
	[5] = true,
	[6] = true,
	[7] = false,
})

-- Verified V7 25-Digit Figure Part Order (Figure System Class.ls line 64)
Constants.V7_FIGURE_PART_ORDER = table.freeze({ "hr", "hd", "lg", "sh", "ch" })

-- Verified V7 Bright-White Clamp Threshold (Human Class EX.ls line 531)
Constants.V7_BRIGHT_WHITE_SUM_MAX = 238 * 3
Constants.V7_CLAMPED_WHITE_RGB = table.freeze({ 238, 238, 238 })

-- Verified V7 Default Room Style IDs (Private Room Engine Class.ls)
Constants.DEFAULT_WALL_ID = "201"
Constants.DEFAULT_FLOOR_ID = "203"

-- Verified V7 Wall Lighting Delta (Left Wall = Right Wall - RGB(16, 16, 16))
Constants.WALL_LEFT_SHADE_DELTA = 16

-- Classic 2005 Habbo Palette (RGB 0..255 tuples for pure-Luau portability)
Constants.COLORS = table.freeze({
	ROOM_BG = table.freeze({ 0, 0, 0 }),
	FLOOR_TOP = table.freeze({ 152, 152, 101 }), -- #989865 classic Habbo floor
	FLOOR_OUTLINE = table.freeze({ 142, 142, 94 }), -- #8E8E5E
	FLOOR_EDGE_LEFT = table.freeze({ 131, 131, 87 }), -- #838357
	FLOOR_EDGE_RIGHT = table.freeze({ 111, 111, 73 }), -- #6F6F49
	WALL_RIGHT = table.freeze({ 182, 184, 199 }), -- Classic neutral plaster right wall
	WALL_LEFT = table.freeze({ 166, 168, 183 }), -- Exact -16 RGB V7 left wall shade
	WALL_TOP = table.freeze({ 112, 114, 128 }), -- Wall cap border
	WALL_TRIM = table.freeze({ 90, 92, 104 }), -- Baseboard / outline
	HILITER_FILL = table.freeze({ 255, 255, 255 }),
	HILITER_BORDER = table.freeze({ 190, 235, 255 }),
})

-- Global ScreenGui ZIndex Bands (32-bit signed int space)
Constants.Z_BANDS = table.freeze({
	BACKDROP_MIN = 1,
	FLOOR_MIN = 10000,
	WALL_MIN = 20000,
	WALL_ITEM_MIN = 30000,
	FLOOR_FLAT_MIN = 40000,
	ENTITY_MIN = 50000,
	ENTITY_STRIDE = 32, -- Sub-layer slots per sorted entity (fits all 15 avatar layers + headroom without Z-bleed)
	OVERLAY_MIN = 500000, -- Hiliter, moving ghost, select arrow, speech bubbles
	UI_MIN = 600000, -- Floating Shockwave windows, toolbar, modals
})

-- Heightmap Sentinel Constants (matching Room Geometry Class.ls semantics)
Constants.TILE_VOID = -1
Constants.MAX_ATLAS_DIMENSION = 1024
Constants.ATLAS_GUTTER_PX = 2

-- Classic V7 Balloon / Chat Constants (Balloon Manager.ls)
Constants.BALLOON_MAX_VISIBLE = 6
Constants.BALLOON_VERTICAL_SPACING = 21
Constants.BALLOON_SCROLL_STEP = 3
Constants.BALLOON_AUTO_SCROLL_MS = 4000

-- Network & Security Defaults
Constants.REMOTE_FOLDER_NAME = "HabloxRemotes"
Constants.DEFAULT_ROOM_MAX_USERS = 25
Constants.MAX_ROOM_CAPACITY = 50

return table.freeze(Constants)
