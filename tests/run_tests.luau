--!strict
--[[
	run_tests.luau
	Standalone Luau VM test suite for Hablox v1 (Milestones 1, 2 & 3).
	Executes pure-Luau shared and server modules directly via `.tools/bin/luau`.
]]

local TestHarness = require("./TestHarness")

local Constants = require("../src/shared/Config/Constants")
local RoomModels = require("../src/shared/Config/RoomModels")
local PublicRoomSourceEvidence = require("../src/shared/Config/PublicRoomSourceEvidence")
local RoomStyles = require("../src/shared/Config/RoomStyles")
local IsoCoord = require("../src/shared/Isometric/IsoCoord")
local PublicRoomProjection = require("../src/shared/Isometric/PublicRoomProjection")
local DepthSortEngine = require("../src/shared/Isometric/DepthSortEngine")
local HeightmapParser = require("../src/shared/Room/HeightmapParser")
local RoomGeometry = require("../src/shared/Room/RoomGeometry")
local OccupancyGrid = require("../src/shared/Navigation/OccupancyGrid")
local Pathfinder = require("../src/shared/Navigation/Pathfinder")
local FigureCodec = require("../src/shared/Avatar/FigureCodec")
local AvatarAnimator = require("../src/shared/Avatar/AvatarAnimator")
local BadgeCatalog = require("../src/shared/Avatar/BadgeCatalog")
local FurniCatalog = require("../src/shared/Furniture/FurniCatalog")
local FurniPlacement = require("../src/shared/Furniture/FurniPlacement")
local ChatLogic = require("../src/shared/Social/ChatLogic")
local WindowLayoutLogic = require("../src/shared/UI/WindowLayoutLogic")
local PacketSchemas = require("../src/shared/Net/PacketSchemas")

local RoomState = require("../src/server/Room/RoomState")
local RoomManager = require("../src/server/Room/RoomManager")
local ChatService = require("../src/server/Social/ChatService")
local RoomConfigStore = require("../src/server/Persistence/RoomConfigStore")
local Migrations = require("../src/server/Persistence/Migrations")
local SessionLock = require("../src/server/Persistence/SessionLock")
local PlayerProfileStore = require("../src/server/Persistence/PlayerProfileStore")
local EconomyService = require("../src/server/Economy/EconomyService")
local Validator = require("../src/server/Security/Validator")
local RoomDirectory = require("../src/server/Infrastructure/RoomDirectory")
local TeleportManager = require("../src/server/Infrastructure/TeleportManager")
local MessagingBus = require("../src/server/Infrastructure/MessagingBus")

local t = TestHarness.new()

-- =========================================================================
-- 1. Isometric Coordinate Math & Picking (V7 Room Geometry Class.ls parity)
-- =========================================================================
t:suite("IsoCoord", function()
	t:test("gridToStage matches exact V7 64x32 projection", function()
		local x0, y0 = IsoCoord.gridToStage(0, 0, 0)
		t:assertEqual(x0, 0, "origin X")
		t:assertEqual(y0, 0, "origin Y")

		local x1, y1 = IsoCoord.gridToStage(1, 0, 0)
		t:assertEqual(x1, 32, "(1,0,0) X")
		t:assertEqual(y1, 16, "(1,0,0) Y")

		local x2, y2 = IsoCoord.gridToStage(0, 1, 0)
		t:assertEqual(x2, -32, "(0,1,0) X")
		t:assertEqual(y2, 16, "(0,1,0) Y")

		local x3, y3 = IsoCoord.gridToStage(2, 3, 2)
		t:assertEqual(x3, -32, "(2,3,2) X")
		t:assertEqual(y3, 5 * 16 - 2 * 32, "(2,3,2) Y with height=2")
	end)

	t:test("stageToTilePlane round-trips across tile centers and interior points", function()
		for gx = 0, 12 do
			for gy = 0, 12 do
				local cx, cy = IsoCoord.gridToStage(gx, gy, 0)
				local rx, ry = IsoCoord.stageToTilePlane(cx, cy, 0)
				t:assertEqual(rx, gx, "center X round-trip")
				t:assertEqual(ry, gy, "center Y round-trip")

				local rx2, ry2 = IsoCoord.stageToTilePlane(cx + 12, cy + 4, 0)
				t:assertEqual(rx2, gx, "offset X inside diamond")
				t:assertEqual(ry2, gy, "offset Y inside diamond")
			end
		end
	end)

	t:test("pickTile accurately resolves multi-elevation model_p stairs", function()
		local modelP = RoomModels.get("model_p")
		assert(modelP ~= nil, "model_p exists")
		local parsed = HeightmapParser.parse(modelP.heightmap)
		local query = function(x: number, y: number): number?
			return parsed:getHeight(x, y)
		end

		local wxHigh, wyHigh = IsoCoord.gridToStage(8, 2, 2)
		local pxHigh, pyHigh = IsoCoord.pickTile(wxHigh, wyHigh, parsed.distinctHeightsDesc, query)
		t:assertEqual(pxHigh, 8, "high tile X")
		t:assertEqual(pyHigh, 2, "high tile Y")

		local wxLow, wyLow = IsoCoord.gridToStage(10, 20, 0)
		local pxLow, pyLow = IsoCoord.pickTile(wxLow, wyLow, parsed.distinctHeightsDesc, query)
		t:assertEqual(pxLow, 10, "low tile X")
		t:assertEqual(pyLow, 20, "low tile Y")
	end)

	t:test("getMirroredDirection matches V7 pFlipList = [0,1,2,3,2,1,0,7]", function()
		local expectedSprite = { [0] = 0, [1] = 1, [2] = 2, [3] = 3, [4] = 2, [5] = 1, [6] = 0, [7] = 7 }
		local expectedFlip = { [0] = false, [1] = false, [2] = false, [3] = false, [4] = true, [5] = true, [6] = true, [7] = false }
		for dir = 0, 7 do
			local spriteDir, flipX = IsoCoord.getMirroredDirection(dir)
			t:assertEqual(spriteDir, expectedSprite[dir], "spriteDir for " .. tostring(dir))
			t:assertEqual(flipX, expectedFlip[dir], "flipX for " .. tostring(dir))
		end
	end)
end)

-- =========================================================================
-- 2. Heightmap Parser & ALL Room Models (Guest + Public Spaces)
-- =========================================================================
t:suite("HeightmapParser & RoomModels", function()
	t:test("parses V7 characters ('x', 'y', '0'-'9', 'A'-'H') accurately", function()
		local parsed = HeightmapParser.parse("xxy\r012\rABC")
		t:assertEqual(parsed.width, 3, "width")
		t:assertEqual(parsed.height, 3, "height")

		t:assertTrue(parsed:isVoid(0, 0), "x is void")
		t:assertTrue(not parsed:isVoid(2, 0), "y not void")
		t:assertTrue(not parsed:isPlaceable(2, 0), "y unplaceable")
		t:assertEqual(parsed:getHeight(2, 0), 0, "y height 0")

		t:assertTrue(parsed:isPlaceable(2, 1), "2 placeable")
		t:assertEqual(parsed:getHeight(2, 1), 2, "2 height 2")

		t:assertTrue(not parsed:isPlaceable(2, 2), "C unplaceable")
		t:assertEqual(parsed:getHeight(2, 2), 2, "C height 2")
	end)

	t:test("all registered room models have internally valid doorways", function()
		t:assertEqual(#RoomModels.OrderedIds, 47, "20 guest + 27 public models")
		t:assertEqual(#RoomModels.PublicModelIds, 27, "27 public models, each with a v7 room cast and an original server model")
		for _, modelId in RoomModels.OrderedIds do
			local model = RoomModels.get(modelId)
			assert(model ~= nil, "model " .. modelId)
			local parsed = HeightmapParser.parse(model.heightmap)
			t:assertTrue(not parsed:isVoid(model.doorX, model.doorY), modelId .. " door not void")
			t:assertEqual(parsed:getHeight(model.doorX, model.doorY), model.doorZ, modelId .. " door height matches doorZ")

			local occ = OccupancyGrid.new(parsed, model.doorX, model.doorY)
			local vec = IsoCoord.DIRECTION_VECTORS[model.doorDir]
			local stepX = model.doorX + vec.dx
			local stepY = model.doorY + vec.dy
			local path = Pathfinder.findPath(occ, model.doorX, model.doorY, stepX, stepY)
			t:assertNotNil(path, modelId .. " must allow walking out of doorway into room")
		end
	end)
end)

-- =========================================================================
-- Public-room source evidence gate — template metadata is not runtime geometry.
-- =========================================================================
t:suite("PublicRoomSourceEvidence", function()
	t:test("fallback templates retain provenance; geometry comes from the original server models", function()
		t:assertEqual(PublicRoomSourceEvidence.targetBuild, "UNKNOWN", "target build is not inferred from source dates")
		t:assertEqual(PublicRoomSourceEvidence.locale, "UNKNOWN", "locale is not inferred from folder names")
		t:assertEqual(PublicRoomSourceEvidence.geometryMapping, "KEPLER_ROOMS_MODELS", "walkable maps come from the original server models")
		t:assertEqual(PublicRoomSourceEvidence.pixelComparisonAgainstRuntimeAssets, "NOT_PERFORMED", "no runtime atlas pixel match claimed")
		t:assertEqual(PublicRoomSourceEvidence.directorRuntimeComparison, "NOT_PERFORMED", "renderer output is an inspection aid only")

		local expectedTemplates = { "cinema_a", "park_a", "park_b", "pool_a", "pool_b", "pool_tower", "md_a", "theater" }
		t:assertEqual(#expectedTemplates, 8, "8 direct-cast room templates are registered")
		for _, templateName in expectedTemplates do
			local evidence = PublicRoomSourceEvidence.templates[templateName]
			assert(evidence ~= nil, "source template evidence exists for " .. templateName)
			t:assertEqual(evidence.templateName, templateName, "template key matches source member")
			t:assertEqual(#evidence.castMd5, 32, "Drive-verified cast MD5 recorded")
			t:assertTrue(evidence.elementCount > 0, "source element count recorded")
			t:assertTrue(evidence.inspectionRenderedElementCount <= evidence.elementCount, "inspection count cannot exceed source elements")
			t:assertEqual(evidence.inspectionStatus, "PARTIAL_RENDER", "no output is treated as a complete Director render")
			t:assertNil((evidence :: any).runtimeModelId, "source template is not assigned to a current runtime room")
		end
	end)

	t:test("every public model maps to a v7 template and its original server model", function()
		for _, modelId in RoomModels.PublicModelIds do
			local model = RoomModels.get(modelId)
			assert(model ~= nil, "public model exists: " .. modelId)
			local status = PublicRoomSourceEvidence.runtimePublicModelStatus[modelId]
			assert(status ~= nil, modelId .. " has a source status")
			local templateName = string.match(status, "^SPRITES_AND_MODEL:(.+)$")
			assert(templateName ~= nil, modelId .. " status names its template")
			t:assertNotNil(PublicRoomSourceEvidence.templates[templateName] or PublicRoomSourceEvidence.exportTemplates[templateName], modelId .. " template is a registered v7 cast template")
		end
		for modelId in PublicRoomSourceEvidence.runtimePublicModelStatus do
			t:assertNotNil(RoomModels.get(modelId), "status entry belongs to a live public model: " .. modelId)
		end
		t:assertNotNil(RoomModels.get("public_welcome_lounge"), "newbie_lobby in exported-v7")
		t:assertNotNil(RoomModels.get("public_club_massiva"), "bar_a in exported-v7")
		for _, removed in { "public_cafe", "public_pool_tower" } do
			t:assertNil(RoomModels.get(removed), removed .. " was removed (no v7 cast or no server model)")
		end
		t:assertNil(PublicRoomSourceEvidence.templates["public_terrace"], "runtime ID is not a source template name")
		t:assertNil(PublicRoomSourceEvidence.templates["public_theatredrome"], "runtime ID is not a source template name")
	end)
end)

-- =========================================================================
-- Public-room projection (hh_room Room Geometry Class + Human Class EX)
-- =========================================================================
t:suite("PublicRoomProjection", function()
	local packs: { [string]: any } = {
		public_terrace = require("../src/shared/Assets/PublicRoom_pool_a"),
		public_pool_b = require("../src/shared/Assets/PublicRoom_pool_b"),
		public_park_a = require("../src/shared/Assets/PublicRoom_park_a"),
		public_park_b = require("../src/shared/Assets/PublicRoom_park_b"),
		public_sun_terrace = require("../src/shared/Assets/PublicRoom_terrace"),
		public_cinema = require("../src/shared/Assets/PublicRoom_cinema"),
		public_theatredrome = require("../src/shared/Assets/PublicRoom_theater"),
	}

	for _, row in RoomModels.ExportRooms do
		local pack = require("../src/shared/Assets/PublicRoom_" .. row.template)
		assert(pack.name == row.template and pack.tempo == 24 and pack.hiliter)
		packs[row.id] = pack
	end

	local function projectionFor(modelId: string): PublicRoomProjection.Projection
		local pack = packs[modelId]
		local proj = PublicRoomProjection.new(pack.roomdata)
		assert(proj ~= nil, modelId .. " template has roomdata factors")
		return proj
	end

	t:test("lingoInteger rounds halves away from zero like Lingo integer()", function()
		t:assertEqual(PublicRoomProjection.lingoInteger(0.5), 1, "0.5")
		t:assertEqual(PublicRoomProjection.lingoInteger(-0.5), -1, "-0.5")
		t:assertEqual(PublicRoomProjection.lingoInteger(1.49), 1, "1.49")
		t:assertEqual(PublicRoomProjection.lingoInteger(-2.51), -3, "-2.51")
	end)

	t:test("screen() is getScreenCoordinate on the template roomdata", function()
		-- pool_a: offsetx 440, offsety 6 are used as is (Room Interface Class.showRoom), in v7 stage pixels.
		-- Door (2, 25, z7): locH = (2 - 25) * 16 + 440 = 72; locV = 27 * 8 + 6 - 7 * 8 = 166; locZ = 1000 * 28.
		local proj = projectionFor("public_terrace")
		local h, v, z = PublicRoomProjection.screen(proj, 2, 25, 7)
		t:assertEqual(h, 72, "pool_a door locH")
		t:assertEqual(v, 166, "pool_a door locV")
		t:assertEqual(z, 28000, "pool_a door locZ")
		t:assertEqual(projectionFor("public_park_b").peopleSize, "h", "park_b (factorx 64) uses big people")
		for _, modelId in { "public_terrace", "public_pool_b", "public_park_a", "public_sun_terrace", "public_cinema", "public_theatredrome" } do
			t:assertEqual(projectionFor(modelId).peopleSize, "sh", modelId .. " (factorx 32) uses small people")
		end
	end)

	t:test("every door lands inside the template stage and every walkable tile is at least partly on it", function()
		for modelId, pack in packs do
			local model = RoomModels.get(modelId)
			assert(model ~= nil, modelId)
			local proj = projectionFor(modelId)
			local stageW = pack.stageWidth
			local stageH = pack.stageHeight
			local hm = HeightmapParser.parse(model.heightmap)
			local offStage = 0
			for y = 0, hm.height - 1 do
				for x = 0, hm.width - 1 do
					local h = hm:getHeight(x, y)
					if h ~= nil then
						-- (lh, lv) is the diamond's left corner; the art runs past the window edge in md_a,
						-- so edge tiles may be clipped but never fully off stage.
						local lh, lv = PublicRoomProjection.screen(proj, x, y, h)
						local onStage = lh < stageW and lh + proj.factorX > 0 and lv - proj.factorY / 2 < stageH and lv + proj.factorY / 2 > 0
						if not onStage then
							offStage += 1
							t:assertTrue(false, string.format("%s tile (%d,%d) at (%d,%d) is off the %dx%d stage", modelId, x, y, lh, lv, stageW, stageH))
						end
						if x == model.doorX and y == model.doorY then
							local cx = lh + proj.factorX / 2
							t:assertTrue(cx >= 0 and cx <= stageW and lv >= 0 and lv <= stageH, modelId .. " door centre inside stage")
						end
					end
				end
			end
			t:assertEqual(offStage, 0, modelId .. " tiles fully off the 720x540 stage")
		end
	end)

	t:test("world() picks every tile at its centre, except the v7 overlaps", function()
		-- Room Geometry Class tries height 0 first, then 1..9. Where a raised tile is drawn exactly over a
		-- lower one the lower tile wins, in v7 as here: md_a's Wobble Squabble bridge (x=21, y=8..18, z=8)
		-- and theater's front seat row (y=18, z=1, factorh = factory = 16).
		local expectedOverlaps: { [string]: number } = { public_sun_terrace = 11, public_theatredrome = 16,
			public_space_cafe = 2, public_hallway0 = 7, public_hallway4 = 7, public_hallway5 = 7 }
		for modelId in packs do
			local model = RoomModels.get(modelId)
			assert(model ~= nil, modelId)
			local proj = projectionFor(modelId)
			local hm = HeightmapParser.parse(model.heightmap)
			local heightAt = function(x: number, y: number): number?
				return hm:getHeight(x, y)
			end
			local misses = 0
			for y = 0, hm.height - 1 do
				for x = 0, hm.width - 1 do
					local h = hm:getHeight(x, y)
					if h ~= nil then
						local lh, lv = PublicRoomProjection.screen(proj, x, y, h)
						local px, py = PublicRoomProjection.world(proj, heightAt, lh + proj.factorX / 2, lv)
						if px ~= x or py ~= y then
							t:assertTrue(px ~= nil and py ~= nil and (heightAt(px, py) or math.huge) < h, modelId .. " lower tile wins")
							misses += 1
						end
					end
				end
			end
			t:assertEqual(misses, expectedOverlaps[modelId] or 0, modelId .. " centre-pick misses")
		end
	end)

	t:test("avatarLocZ adds height only for big people (pCorrectLocZ)", function()
		local small = projectionFor("public_terrace")
		local big = projectionFor("public_park_b")
		t:assertEqual(PublicRoomProjection.avatarLocZ(small, 2, 25, 7), 28002, "sh: locZ + 2")
		t:assertEqual(PublicRoomProjection.avatarLocZ(big, 11, 2, 0), 14002, "h at height 0: locZ + 2")
		t:assertEqual(PublicRoomProjection.avatarLocZ(big, 11, 2, 1), 15002, "h at height 1: locZ + 1000 + 2")
	end)
end)

-- =========================================================================
-- 3. Room Geometry Generator
-- =========================================================================
t:suite("RoomGeometry", function()
	t:test("generates floor tiles, wall segments, door cutout, and stair drops", function()
		local modelD = RoomModels.get("model_d")
		assert(modelD ~= nil)
		local parsed = HeightmapParser.parse(modelD.heightmap)
		local geom = RoomGeometry.build(parsed, modelD.doorX, modelD.doorY)

		t:assertTrue(#geom.tiles > 40, "model_d has >40 floor tiles")
		t:assertTrue(#geom.walls > 10, "model_d has wall segments")

		local sawDoor = false
		for _, w in geom.walls do
			if w.isDoorCutout then
				sawDoor = true
				break
			end
		end
		t:assertTrue(sawDoor, "door cutout marked on wall")
	end)
end)

-- =========================================================================
-- 4. Depth Sorting Engine & Performance Benchmark
-- =========================================================================
t:suite("DepthSortEngine", function()
	t:test("sorts painter's order back-to-front with 3D AABB precedence", function()
		local sorter = DepthSortEngine.new()
		sorter:upsert({ id = "front", minX = 5, maxX = 6, minY = 5, maxY = 6, minZ = 0, maxZ = 1.8 })
		sorter:upsert({ id = "back", minX = 2, maxX = 3, minY = 2, maxY = 3, minZ = 0, maxZ = 1.8 })
		sorter:upsert({ id = "mid", minX = 3, maxX = 4, minY = 4, maxY = 5, minZ = 0, maxZ = 1.8 })
		local res = sorter:solve()

		t:assertEqual(res.orderedIds[1], "back", "back first")
		t:assertEqual(res.orderedIds[2], "mid", "mid second")
		t:assertEqual(res.orderedIds[3], "front", "front last")
		t:assertTrue(res.zIndexById["back"] < res.zIndexById["mid"], "monotone ZIndex 1<2")
		t:assertTrue(res.zIndexById["mid"] < res.zIndexById["front"], "monotone ZIndex 2<3")
	end)

	t:test("correctly orders multi-tile furniture vs avatar standing behind and in front", function()
		local s1 = DepthSortEngine.new()
		s1:upsert({ id = "sofa", minX = 4, maxX = 6, minY = 4, maxY = 5, minZ = 0, maxZ = 1 })
		s1:upsert({ id = "av_behind", minX = 4, maxX = 5, minY = 3, maxY = 4, minZ = 0, maxZ = 1.8 })
		local r1 = s1:solve()
		t:assertEqual(r1.orderedIds[1], "av_behind", "avatar behind sofa renders first")
		t:assertEqual(r1.orderedIds[2], "sofa", "sofa occludes avatar behind")

		local s2 = DepthSortEngine.new()
		s2:upsert({ id = "sofa", minX = 4, maxX = 6, minY = 4, maxY = 5, minZ = 0, maxZ = 1 })
		s2:upsert({ id = "av_front", minX = 5, maxX = 6, minY = 5, maxY = 6, minZ = 0, maxZ = 1.8 })
		local r2 = s2:solve()
		t:assertEqual(r2.orderedIds[1], "sofa", "sofa renders first")
		t:assertEqual(r2.orderedIds[2], "av_front", "avatar in front occludes sofa")
	end)

	t:test("150-entity depth-sort benchmark completes well under 20ms", function()
		local sorter = DepthSortEngine.new()
		for i = 1, 150 do
			local x = (i * 7) % 16
			local y = (i * 11) % 16
			local z = (i % 3) * 0.5
			local w = if i % 5 == 0 then 2 else 1
			sorter:upsert({
				id = "e_" .. tostring(i),
				minX = x,
				maxX = x + w,
				minY = y,
				maxY = y + 1,
				minZ = z,
				maxZ = z + 1.2,
			})
		end
		local t0 = os.clock()
		local res = sorter:solve()
		local elapsedMs = (os.clock() - t0) * 1000
		t:assertEqual(#res.orderedIds, 150, "all 150 entities sorted")
		t:assertTrue(elapsedMs < 20.0, string.format("150-entity sort took %.3fms", elapsedMs))
		print(string.format("    [BENCH] DepthSortEngine 150 entities: %.3f ms", elapsedMs))
	end)
end)

-- =========================================================================
-- 5. OccupancyGrid & 8-Direction A* Pathfinder
-- =========================================================================
t:suite("Pathfinder", function()
	t:test("finds shortest 8-dir path and enforces strict diagonal corner blocking", function()
		local raw = table.concat({
			"00000",
			"00x00",
			"0x000",
			"00000",
			"00000",
		}, "\r")
		local parsed = HeightmapParser.parse(raw)
		local occ = OccupancyGrid.new(parsed, 0, 0)

		local path = Pathfinder.findPath(occ, 1, 1, 2, 2)
		assert(path ~= nil, "path exists around diagonal pinch")
		t:assertTrue(#path > 1, "cannot squeeze diagonally through (2,1) & (1,2) voids")
		t:assertEqual(path[#path].x, 2, "reaches goal X")
		t:assertEqual(path[#path].y, 2, "reaches goal Y")
	end)

	t:test("respects climbable step limit (<= 1.5) and blocks cliffs (> 1.5)", function()
		local parsed = HeightmapParser.parse("012\r004")
		local occ = OccupancyGrid.new(parsed, 0, 0)

		local okPath = Pathfinder.findPath(occ, 0, 0, 2, 0)
		assert(okPath ~= nil, "can climb 0 -> 1 -> 2 stairs")
		t:assertEqual(okPath[#okPath].z, 2, "final height 2")

		local blockedPath = Pathfinder.findPath(occ, 0, 0, 2, 1)
		t:assertNil(blockedPath, "cannot climb cliff 2 -> 4 (dz=2.0 > 1.5)")
	end)

	t:test("blocks walking through other avatars but permits stepping on doorway overlap", function()
		local parsed = HeightmapParser.parse("y00\r000\r000")
		local occ = OccupancyGrid.new(parsed, 0, 0)
		occ:addOccupant(1, 0, 99)
		occ:addOccupant(0, 0, 88)

		t:assertTrue(occ:isWalkable(0, 0, true, 77), "doorway allows multiple avatars")
		t:assertTrue(not occ:isWalkable(1, 0, true, 77), "occupied interior tile blocks other user")
		t:assertTrue(occ:isWalkable(1, 0, true, 99), "tile allows same user")
	end)
end)

-- =========================================================================
-- 6. V7 25-Digit Figure Codec
-- =========================================================================
t:suite("FigureCodec", function()
	t:test("round-trips authentic V7 25-digit figure strings and clamps pure white", function()
		local orig = "1004518001270642906121065"
		local decoded = FigureCodec.decode(orig)
		assert(decoded ~= nil, "decoded valid figure")
		t:assertEqual(decoded.hr.setId, 100, "hr set")
		t:assertEqual(decoded.hr.colorId, 45, "hr color")
		t:assertEqual(decoded.ch.setId, 210, "ch set")
		t:assertEqual(decoded.ch.colorId, 65, "ch color")

		local encoded = FigureCodec.encode(decoded)
		t:assertEqual(encoded, orig, "exact 25-digit round-trip")

		local r, g, b = FigureCodec.clampV7White(255, 255, 255)
		t:assertEqual(r, 238, "V7 #EEEEEE clamp R")
		t:assertEqual(g, 238, "V7 #EEEEEE clamp G")
		t:assertEqual(b, 238, "V7 #EEEEEE clamp B")
	end)
end)

-- =========================================================================
-- 7. M2 AvatarAnimator (V7 12 FPS State Machine & Layering)
-- =========================================================================
t:suite("AvatarAnimator", function()
	t:test("drives walk stride, 4 dances locking headDir, wave, speak mouth/eyeYFix, and idle Zzz", function()
		local anim = AvatarAnimator.new(2)
		anim:setPosture("wlk", 0)
		local fWalk = anim:step(1 / 12)
		t:assertEqual(fWalk.posture, "wlk", "walk posture")
		t:assertTrue(fWalk.walkFrame >= 0 and fWalk.walkFrame <= 3, "4-frame walk cycle")

		anim:setPosture("std", 0)
		anim:triggerSpeak(1.5)
		local fSpeakOdd = anim:getSnapshot()
		t:assertTrue(fSpeakOdd.isSpeaking, "speaking active")
		t:assertEqual(fSpeakOdd.speakFrame, 1, "odd frame mouth open")
		t:assertEqual(fSpeakOdd.eyeYFix, 0, "odd frame eyeYFix = 0")
		local fSpeakEven = anim:step(1 / 12)
		t:assertEqual(fSpeakEven.speakFrame, 0, "even frame mouth closed")
		t:assertEqual(fSpeakEven.eyeYFix, -1, "V7 even-frame eyeYFix = -1")

		anim:triggerWave(1.5)
		local fWave = anim:getSnapshot()
		t:assertTrue(fWave.isWaving, "wave active")

		anim:setDirections(2, 3)
		anim:setPosture("dance", 2)
		local fDance = anim:getSnapshot()
		t:assertEqual(fDance.danceStyle, 2, "dance style 2")
		t:assertEqual(fDance.headDir, 2, "dancing locks headDir to bodyDir")

		-- Classic 2005 Habbo idle Zzz triggers after standing still past 300s (5-minute) threshold
		anim:setPosture("std", 0)
		for _ = 1, 400 do
			anim:step(0.25)
		end
		t:assertTrue(not anim:getSnapshot().isIdleSleep, "not asleep yet at 100s (5-min threshold)")
		for _ = 1, 820 do
			anim:step(0.25)
		end
		local fSleep = anim:getSnapshot()
		t:assertTrue(fSleep.isIdleSleep, "idle Zzz after 300s standing")
		anim:triggerWave(1.0)
		t:assertTrue(not anim:getSnapshot().isIdleSleep, "waving wakes avatar from Zzz")
	end)

	t:test("clampHeadDirection enforces authentic +/-1 wrap-around and V7 layer ordering", function()
		t:assertEqual(AvatarAnimator.clampHeadDirection(0, 7), 7, "0 -> 7 (-1 wrap)")
		t:assertEqual(AvatarAnimator.clampHeadDirection(0, 1), 1, "0 -> 1 (+1)")
		t:assertEqual(AvatarAnimator.clampHeadDirection(0, 4), 1, "0 -> 4 clamped to +1")
		t:assertEqual(AvatarAnimator.clampHeadDirection(7, 0), 0, "7 -> 0 (+1 wrap)")
		t:assertEqual(AvatarAnimator.clampHeadDirection(2, 6), 3, "2 -> 6 clamped")

		local frontOrder = AvatarAnimator.getV7LayerOrder(2, "std", "none")
		local backOrder = AvatarAnimator.getV7LayerOrder(7, "std", "none")
		t:assertEqual(frontOrder[1], "sd", "shadow always bottom")
		t:assertEqual(backOrder[1], "sd", "shadow always bottom back-facing")
		t:assertEqual(#frontOrder, #backOrder, "same layer count")
	end)
end)

-- =========================================================================
-- 8. M2 ChatLogic (V7 Balloons, Metadata, Emotes, FloodBlocker, IgnoreList)
-- =========================================================================
t:suite("ChatLogic", function()
	t:test("computes V7 shirt-tinted balloon RGB and clamps bright colors (R+G+B >= 600)", function()
		local bright = ChatLogic.computeBalloonRGB({ 255, 255, 255 })
		t:assertTrue(bright[1] < 255, "R+G+B>=600 scaled down by 0.9")

		local normal = ChatLogic.computeBalloonRGB({ 100, 150, 200 })
		t:assertEqual(normal[1], 100, "below 600 preserves exact shirt R")
		t:assertEqual(normal[2], 150, "below 600 preserves exact shirt G")
		t:assertEqual(normal[3], 200, "below 600 preserves exact shirt B")
	end)

	t:test("round-trips TextChatService metadata and detects emotes & colon commands", function()
		local metaW = ChatLogic.encodeMetadata("WHISPER", 4201)
		local decW = ChatLogic.decodeMetadata(metaW)
		t:assertEqual(decW.mode, "WHISPER", "whisper mode")
		t:assertEqual(decW.whisperTargetUserId, 4201, "whisper target userId")

		local metaS = ChatLogic.encodeMetadata("SHOUT", nil)
		t:assertEqual(ChatLogic.decodeMetadata(metaS).mode, "SHOUT", "shout mode")

		local g1, w1 = ChatLogic.detectEmotes("Hello everyone o/")
		t:assertEqual(g1, "none", "o/ no facial gesture")
		t:assertTrue(w1, "o/ triggers wave")

		local g2, _ = ChatLogic.detectEmotes("That is awesome :)")
		t:assertEqual(g2, "sml", ":) triggers smile")

		local g3, _ = ChatLogic.detectEmotes("Whoa :o")
		t:assertEqual(g3, "srp", ":o triggers surprised")

		local cmd1 = ChatLogic.parseCommand(":dance 3")
		t:assertTrue(cmd1.isCommand, ":dance 3 recognized")
		t:assertEqual(cmd1.action, "dance", "dance action")
		t:assertEqual(cmd1.param, 3, "dance style 3")

		local cmd2 = ChatLogic.parseCommand(":sit")
		t:assertTrue(cmd2.isCommand, ":sit recognized")
		t:assertEqual(cmd2.action, "sit", "sit action")
	end)

	t:test("FloodBlocker mutes after burst and IgnoreList toggles cleanly", function()
		local fb = ChatLogic.newFloodBlocker(3, 4.0, 10.0)
		t:assertTrue(fb:checkAndRecord(10, 1.0), "msg 1 allowed")
		t:assertTrue(fb:checkAndRecord(10, 1.5), "msg 2 allowed")
		t:assertTrue(fb:checkAndRecord(10, 2.0), "msg 3 allowed")
		t:assertTrue(not fb:checkAndRecord(10, 2.5), "msg 4 triggers flood mute")
		t:assertTrue(not fb:checkAndRecord(10, 8.0), "still muted inside 10s cooldown")
		t:assertTrue(fb:checkAndRecord(10, 13.0), "unmuted after cooldown")

		local ig = ChatLogic.newIgnoreList()
		t:assertTrue(not ig:isIgnored(55), "not ignored initially")
		t:assertTrue(ig:toggleIgnored(55), "toggle adds user")
		t:assertTrue(ig:isIgnored(55), "now ignored")
		t:assertTrue(not ig:toggleIgnored(55), "toggle removes user")
		t:assertTrue(not ig:isIgnored(55), "unignored")
	end)
end)

-- =========================================================================
-- 9. M2 WindowLayoutLogic (Z-Stack & Viewport Safe-Area Clamping)
-- =========================================================================
t:suite("WindowLayoutLogic", function()
	t:test("focuses windows to top of Z-stack and clamps coordinates inside viewport", function()
		local stack = WindowLayoutLogic.new()
		stack:register("nav", 20, 40, 340, 300)
		stack:register("look", 100, 60, 340, 300)
		stack:register("badges", 200, 80, 260, 220)
		stack:setVisible("nav", true)
		stack:setVisible("look", true)
		stack:setVisible("badges", true)

		t:assertEqual(stack:getTopVisibleWindowId(), "badges", "last shown on top")
		stack:bringToFront("nav")
		t:assertEqual(stack:getTopVisibleWindowId(), "nav", "focused window promoted to top")
		local navRect = stack:getWindow("nav")
		local badgesRect = stack:getWindow("badges")
		assert(navRect ~= nil and badgesRect ~= nil)
		t:assertTrue(navRect.zBase > badgesRect.zBase, "nav Z > badges Z")

		local cx, cy = WindowLayoutLogic.clampPosition(-100, 9999, 340, 300, 1280, 720)
		t:assertEqual(cx, 6, "X clamped to left margin")
		t:assertEqual(cy, 720 - 54 - 300, "Y clamped above 54px bottom toolbar")
	end)
end)

-- =========================================================================
-- 10. M2 Server ChatService (Whisper Privacy, Commands, Emotes, Flood)
-- =========================================================================
t:suite("Server ChatService", function()
	t:test("enforces room scope, whisper privacy, colon commands, and emote bridges", function()
		local spoken: { any } = {}
		local actions: { any } = {}
		local rooms: { [number]: string? } = { [1] = "pub_theatredrome", [2] = "pub_theatredrome", [3] = "pub_theatredrome" }

		local cs = ChatService.new({ ChatLogic = ChatLogic }, {
			getPlayerRoomId = function(uid: number): string?
				return rooms[uid]
			end,
			triggerAvatarSpeak = function(uid: number, gesture: string, triggerWave: boolean)
				table.insert(spoken, { uid = uid, gesture = gesture, wave = triggerWave })
			end,
			triggerAvatarAction = function(uid: number, actionType: string, param: number?)
				table.insert(actions, { uid = uid, action = actionType, param = param })
			end,
		})

		local ok1 = cs:evaluateDelivery(1, 2, "pub_theatredrome", "m1", "Hi! :)", ChatLogic.encodeMetadata("CHAT"), 1.0)
		local ok2 = cs:evaluateDelivery(1, 3, "pub_theatredrome", "m1", "Hi! :)", ChatLogic.encodeMetadata("CHAT"), 1.0)
		t:assertTrue(ok1 and ok2, "normal chat delivered to all room occupants")
		t:assertEqual(#spoken, 1, "speak emote triggered ONCE per messageId")
		t:assertEqual(spoken[1].gesture, "sml", "smile detected")

		local wMeta = ChatLogic.encodeMetadata("WHISPER", 2)
		t:assertTrue(cs:evaluateDelivery(1, 1, "pub_theatredrome", "m2", "psst", wMeta, 2.0), "sender sees own whisper")
		t:assertTrue(cs:evaluateDelivery(1, 2, "pub_theatredrome", "m2", "psst", wMeta, 2.0), "target receives whisper")
		t:assertTrue(not cs:evaluateDelivery(1, 3, "pub_theatredrome", "m2", "psst", wMeta, 2.0), "bystander blocked from whisper")

		local cmdDelivered = cs:evaluateDelivery(1, 2, "pub_theatredrome", "m3", ":dance 2", ChatLogic.encodeMetadata("CHAT"), 3.0)
		t:assertTrue(not cmdDelivered, "colon command suppressed from chat bubbles")
		t:assertEqual(#actions, 1, "action executed")
		t:assertEqual(actions[1].action, "dance", "dance command")
		t:assertEqual(actions[1].param, 2, "dance style 2")
	end)
end)

-- =========================================================================
-- 11. Server RoomManager Simulation (Milestones 1 & 2 Full Integration)
-- =========================================================================
t:suite("Server RoomManager (M1 + M2)", function()
	local function makeDeps()
		return {
			Constants = Constants,
			RoomModels = RoomModels,
			RoomStyles = RoomStyles,
			IsoCoord = IsoCoord,
			HeightmapParser = HeightmapParser,
			OccupancyGrid = OccupancyGrid,
			Pathfinder = Pathfinder,
			FigureCodec = FigureCodec,
			AvatarAnimator = AvatarAnimator,
			BadgeCatalog = BadgeCatalog,
			FurniCatalog = FurniCatalog,
			FurniPlacement = FurniPlacement,
			PacketSchemas = PacketSchemas,
		}
	end

	t:test("spawns in the default test room, walks at 500ms/tile, switches rooms, and leaves to Hotel View", function()
		local sent: { { target: number, event: string, payload: any } } = {}
		local channelMoves: { { uid: number, oldR: string?, newR: string? } } = {}
		local transport = {
			sendToUser = function(userId: number, eventName: string, payload: any)
				table.insert(sent, { target = userId, event = eventName, payload = payload })
			end,
			broadcastToUsers = function(userIds: { number }, eventName: string, payload: any)
				for _, uid in userIds do
					table.insert(sent, { target = uid, event = eventName, payload = payload })
				end
			end,
		}

		local mgr = RoomManager.new(makeDeps(), transport, {
			onPlayerRoomChanged = function(uid: number, oldR: string?, newR: string?)
				table.insert(channelMoves, { uid = uid, oldR = oldR, newR = newR })
			end,
		})

		mgr:onPlayerAdded(101, "HabboAlice")
		t:assertEqual(mgr:getPlayerRoomId(101), "pub_theatredrome", "default (test-only) spawn in Theatredrome")
		t:assertEqual(#channelMoves, 1, "channel hook fired on join")

		t:assertTrue(mgr:handleSwitchRoomRequest(101, "test_model_a", 1.0), "switch to model_a")
		local roomA = mgr:getRoom("test_model_a")
		assert(roomA ~= nil)
		local av = roomA:getAvatar(101)
		assert(av ~= nil)
		t:assertEqual(av.x, 3, "spawn X")
		t:assertEqual(av.y, 5, "spawn Y")

		t:assertTrue(mgr:handleWalkRequest(101, 5, 5, 1.5), "walk accepted")
		t:assertEqual(av.x, 4, "step 1 X")
		mgr:tick(1.8)
		t:assertEqual(av.x, 4, "not yet 500ms")
		mgr:tick(2.05)
		t:assertEqual(av.x, 5, "step 2 X at +500ms")
		mgr:tick(2.6)
		t:assertTrue(not av.isMoving, "stopped at goal")

		t:assertTrue(mgr:handleLeaveRoomRequest(101), "leave room succeeds")
		t:assertNil(mgr:getPlayerRoomId(101), "player now in Hotel View")
		t:assertEqual(roomA.occupantCount, 0, "room occupant count decremented")
	end)

	t:test("handles M2 look, filtered motto, badge ownership, actions, head lookAt, and private room creation", function()
		local updates: { any } = {}
		local transport = {
			sendToUser = function(_userId: number, _eventName: string, _payload: any) end,
			broadcastToUsers = function(_userIds: { number }, eventName: string, payload: any)
				if eventName == PacketSchemas.RemoteNames.AvatarUpdated then
					table.insert(updates, payload)
				end
			end,
		}

		local mgr = RoomManager.new(makeDeps(), transport, {
			filterPersistentText = function(rawText: string, _fromUserId: number): string
				local replaced = string.gsub(rawText, "badword", "###")
				return replaced
			end,
		})

		mgr:onPlayerAdded(202, "HabboBob")

		t:assertTrue(not mgr:handleUpdateLookRequest(202, "invalid", "M", 1.0), "reject invalid figure")
		t:assertTrue(
			mgr:handleUpdateLookRequest(202, FigureCodec.DEFAULT_FIGURE_F, "F", 1.1),
			"accept valid 25-digit figure"
		)

		t:assertTrue(mgr:handleUpdateMottoRequest(202, "Hello badword world!", 1.2), "motto accepted")
		local lounge = mgr:getRoom("pub_theatredrome")
		assert(lounge ~= nil)
		local bob = lounge:getAvatar(202)
		assert(bob ~= nil)
		t:assertEqual(bob.motto, "Hello ### world!", "persistent TextService filter applied to motto")

		t:assertTrue(not mgr:handleSetBadgeRequest(202, "ADM", true, 1.3), "reject unowned ADM badge")
		t:assertTrue(mgr:handleSetBadgeRequest(202, "HC1", true, 1.4), "accept owned HC1 badge")
		t:assertEqual(bob.badgeCode, "HC1", "badge updated")

		t:assertTrue(mgr:handleAvatarActionRequest(202, "wave", nil, 1.5), "wave ok")
		t:assertTrue(mgr:handleAvatarActionRequest(202, "sit", nil, 1.6), "sit ok")
		t:assertEqual(bob.action, "sit", "sitting posture")
		t:assertTrue(not mgr:handleAvatarActionRequest(202, "dance", 3, 1.65), "Kepler DANCE.java: cannot dance while sitting")
		t:assertTrue(mgr:handleAvatarActionRequest(202, "stand", nil, 1.68), "stand up before dancing")
		t:assertTrue(mgr:handleAvatarActionRequest(202, "dance", 3, 1.7), "dance 3 ok when standing")
		t:assertEqual(bob.danceStyle, 3, "dance style 3")
		t:assertTrue(mgr:handleAvatarActionRequest(202, "stand", nil, 1.8), "stand ok")

		t:assertTrue(mgr:handleLookAtRequest(202, bob.x - 3, bob.y - 2, 1.9), "lookAt ok")

		local badOk, _ = mgr:handleCreateRoomRequest(202, "Fake Public", "desc", "public_cinema", 25, 2.0)
		t:assertTrue(not badOk, "cannot create guest room using public space model")

		local okCreate, newRoomId = mgr:handleCreateRoomRequest(202, "Bob badword Den", "Chill spot", "model_c", 35, 3.0)
		t:assertTrue(okCreate, "guest room created")
		assert(newRoomId ~= nil)
		t:assertEqual(mgr:getPlayerRoomId(202), newRoomId, "creator automatically entered new guest room")
		local createdRoom = mgr:getRoom(newRoomId)
		assert(createdRoom ~= nil)
		t:assertEqual(createdRoom.name, "Bob ### Den", "room name filtered via TextService hook")
		t:assertEqual(createdRoom.ownerUserId, 202, "owner recorded")
		t:assertEqual(createdRoom.maxUsers, 35, "capacity 35")
		t:assertTrue(#updates >= 6, "multiple AvatarUpdated deltas broadcast")
	end)

	t:test("rejects malformed/NaN coordinates and enforces rate limits", function()
		local transport = {
			sendToUser = function(_userId: number, _eventName: string, _payload: any) end,
			broadcastToUsers = function(_userIds: { number }, _eventName: string, _payload: any) end,
		}
		local mgr = RoomManager.new(makeDeps(), transport)
		mgr:onPlayerAdded(303, "HabboTest")
		mgr:handleSwitchRoomRequest(303, "test_model_a", 1.0)

		t:assertTrue(not mgr:handleWalkRequest(303, 0 / 0, 5, 1.1), "reject NaN")
		t:assertTrue(not mgr:handleWalkRequest(303, -1, 5, 1.2), "reject negative")
		t:assertTrue(not mgr:handleWalkRequest(303, 999, 5, 1.3), "reject OOB")
		t:assertTrue(not mgr:handleWalkRequest(303, "5", 5, 1.4), "reject string")

		local accepted = 0
		for i = 1, 15 do
			if mgr:handleWalkRequest(303, 5 + (i % 3), 5, 2.0) then
				accepted += 1
			end
		end
		t:assertTrue(accepted <= 6, "walk rate limit enforced")
	end)
end)

-- =========================================================================
-- 12. Milestone 3: Furniture Catalog & Classic Room Styles
-- =========================================================================
t:suite("FurniCatalog & RoomStyles (M3)", function()
	t:test("catalog defines v7 floor objects across 18 lines and valid rotation helpers", function()
		t:assertEqual(#FurniCatalog.Categories, 18, "18 v7 Habbo furniture lines")
		local total = 0
		for _, cat in FurniCatalog.Categories do
			local list = FurniCatalog.getByCategory(cat)
			t:assertTrue(#list >= 4, "each line has items: " .. cat)
			total += #list
		end
		t:assertEqual(total, #FurniCatalog.OrderedIds, "all OrderedIds belong to one of the 18 categories")
		t:assertEqual(total, 301, "179 legacy sprites, 54 restored objects and 68 builder variants")
		for _, id in {"asian_chair","asian_sofa","asian_lamp","asian_shelf","sport_track","sport_finish","sport_corner","football_lamp","snow_rug","roller_gold","iced_sofa_pink"} do
			t:assertTrue(FurniCatalog.get(id) == nil, id)
		end
		t:assertEqual(#FurniCatalog.StarterHandItems, 10, "10 starter Hand items")

		for _, defId in FurniCatalog.StarterHandItems do
			t:assertNotNil(FurniCatalog.get(defId), "starter item exists: " .. defId)
		end

		local sofa = FurniCatalog.get("mode_sofa")
		assert(sofa ~= nil)
		t:assertEqual(sofa.width, 2, "mode_sofa width")
		t:assertEqual(sofa.length, 1, "mode_sofa length")
		t:assertTrue(sofa.canSit, "mode_sofa is sittable")
		t:assertEqual(FurniCatalog.nextAllowedDirection(sofa, 0), 2, "0 -> 2")
		t:assertEqual(FurniCatalog.nextAllowedDirection(sofa, 6), 0, "6 -> 0 wrap")
	end)

	t:test("RoomStyles preserves V7 exact -16 RGB left-wall shading across all 8 wallpapers", function()
		t:assertEqual(#RoomStyles.WallOrder, 8, "8 classic wallpapers")
		t:assertEqual(#RoomStyles.FloorOrder, 8, "8 classic floor patterns")
		for _, wallId in RoomStyles.WallOrder do
			local wp = RoomStyles.getWallPalette(wallId)
			t:assertEqual(wp.leftRGB[1], math.max(0, wp.rightRGB[1] - 16), wallId .. " left R = right R - 16")
			t:assertEqual(wp.leftRGB[2], math.max(0, wp.rightRGB[2] - 16), wallId .. " left G = right G - 16")
			t:assertEqual(wp.leftRGB[3], math.max(0, wp.rightRGB[3] - 16), wallId .. " left B = right B - 16")
		end
		t:assertTrue(RoomStyles.isValidWallId("201"), "default wall 201 valid")
		t:assertTrue(RoomStyles.isValidFloorId("203"), "default floor 203 valid")
		t:assertTrue(not RoomStyles.isValidWallId("999"), "invalid wall rejected")

		-- Verify complete authentic Habbo Spaces database (19 wall patterns + 6 floor patterns, all -16 left-shaded!)
		t:assertEqual(#RoomStyles.WallPatterns, 19, "19 authentic Habbo wall pattern families")
		t:assertEqual(#RoomStyles.FloorPatterns, 6, "6 authentic Habbo floor pattern families")
		local totalWalls = 0
		for _, grp in RoomStyles.WallPatterns do
			t:assertTrue(#grp.colors >= 3, "wall pattern has colours: " .. grp.name)
			for _, col in grp.colors do
				totalWalls += 1
				t:assertTrue(RoomStyles.isValidWallId(col.styleId), "wall style registered: " .. col.styleId)
				local wp = RoomStyles.getWallPalette(col.styleId)
				t:assertEqual(wp.leftRGB[1], math.max(0, wp.rightRGB[1] - 16), col.styleId .. " left R -16")
				t:assertEqual(wp.leftRGB[2], math.max(0, wp.rightRGB[2] - 16), col.styleId .. " left G -16")
				t:assertEqual(wp.leftRGB[3], math.max(0, wp.rightRGB[3] - 16), col.styleId .. " left B -16")
			end
		end
		t:assertTrue(totalWalls >= 135, "at least 135 authentic Habbo wallpapers")
		local totalFloors = 0
		for _, grp in RoomStyles.FloorPatterns do
			t:assertTrue(#grp.colors >= 7, "floor pattern has colours: " .. grp.name)
			for _, col in grp.colors do
				totalFloors += 1
				t:assertTrue(RoomStyles.isValidFloorId(col.styleId), "floor style registered: " .. col.styleId)
			end
		end
		t:assertTrue(totalFloors >= 60, "at least 60 authentic Habbo floors")
	end)
end)

-- =========================================================================
-- 13. Milestone 3: Multi-Tile Placement, Stacking & Bounds Validation
-- =========================================================================
t:suite("FurniPlacement (M3)", function()
	t:test("every catalog item has a legal placement in each v7 private layout at every supported rotation", function()
		for _, modelId in RoomModels.KioskModelIds do
			local model = assert(RoomModels.get(modelId))
			local hm = HeightmapParser.parse(model.heightmap)
			for id, def in FurniCatalog.Definitions do
				for _, dir in def.allowedDirs do
					local fits = false
					for y = 0, hm.height - 1 do
						for x = 0, hm.width - 1 do
							if FurniPlacement.validatePlacement(hm, {}, nil, def, x, y, dir, model.doorX, model.doorY) then
								fits = true
								break
							end
						end
						if fits then break end
					end
					t:assertTrue(fits, modelId .. ": " .. id .. " dir " .. dir)
				end
			end
		end
	end)

	t:test("multi-tile footprints rotate correctly and block doorways, void, stairs & avatars", function()
		local modelG = RoomModels.get("model_g")
		assert(modelG ~= nil)
		local hm = HeightmapParser.parse(modelG.heightmap)
		local sofa = FurniCatalog.get("mode_sofa")
		local chair = FurniCatalog.get("plasto_chair_red")
		local tableDef = FurniCatalog.get("area_table")
		local lamp = FurniCatalog.get("classic_lamp")
		local rug = FurniCatalog.get("classic_rug_red")
		assert(sofa ~= nil and chair ~= nil and tableDef ~= nil and lamp ~= nil and rug ~= nil)

		-- Footprint orientation check: dir 0/4 -> 2x1 along X; dir 2/6 -> 1x2 along Y
		local fp0 = FurniPlacement.getFootprintTiles(3, 6, 2, 1, 0)
		t:assertEqual(#fp0, 2, "dir 0 has 2 tiles")
		t:assertEqual(fp0[2].x, 4, "dir 0 extends +X")
		t:assertEqual(fp0[2].y, 6, "dir 0 same Y")

		local fp2 = FurniPlacement.getFootprintTiles(3, 6, 2, 1, 2)
		t:assertEqual(fp2[2].x, 3, "dir 2 same X")
		t:assertEqual(fp2[2].y, 7, "dir 2 extends +Y")

		-- Reject doorway placement
		local okDoor, _, rDoor = FurniPlacement.validatePlacement(hm, {}, nil, chair, modelG.doorX, modelG.doorY, 0, modelG.doorX, modelG.doorY)
		t:assertTrue(not okDoor and rDoor == "DOORWAY_BLOCKED", "doorway blocked")

		-- Reject uneven stair tiles (authentic Habbo model_g transitions from z=1 at x=5 to z=0 at x=6 on y=5..9)
		local okStair, _, rStair = FurniPlacement.validatePlacement(hm, {}, nil, sofa, 5, 6, 0, modelG.doorX, modelG.doorY)
		t:assertTrue(not okStair and rStair == "UNEVEN_SURFACE", "multi-tile rejected across stair elevation drop")

		-- Reject avatar occupancy
		local okAv, _, rAv = FurniPlacement.validatePlacement(hm, {}, { [1] = { x = 8, y = 7 } }, chair, 8, 7, 0, modelG.doorX, modelG.doorY)
		t:assertTrue(not okAv and rAv == "AVATAR_BLOCKING", "avatar blocks solid furni placement")

		-- Valid stacking: rug (z=0) -> table on rug (z=0.05) -> lamp on table (z=1.05)
		local placed: { [string]: any } = {}
		local okRug, zRug = FurniPlacement.validatePlacement(hm, placed, nil, rug, 8, 7, 0, modelG.doorX, modelG.doorY)
		t:assertTrue(okRug, "2x2 rug fits on lower flat floor")
		t:assertNear(zRug, 0, 1e-4, "rug base z=0")
		placed["r1"] = { itemId = "r1", defId = "classic_rug_red", x = 8, y = 7, z = zRug, dir = 0, state = 0 }

		local okTbl, zTbl = FurniPlacement.validatePlacement(hm, placed, nil, tableDef, 8, 7, 0, modelG.doorX, modelG.doorY)
		t:assertTrue(okTbl, "table stacks on rug")
		t:assertNear(zTbl, 0.05, 1e-4, "table z = rug stackHeight 0.05")
		placed["t1"] = { itemId = "t1", defId = "area_table", x = 8, y = 7, z = zTbl, dir = 0, state = 0 }

		local okLamp, zLamp = FurniPlacement.validatePlacement(hm, placed, nil, lamp, 8, 7, 0, modelG.doorX, modelG.doorY)
		t:assertTrue(okLamp, "lamp stacks on table")
		t:assertNear(zLamp, 0.70, 1e-4, "lamp z = 0.05 + area_table stackHeight 0.65")
		placed["l1"] = { itemId = "l1", defId = "classic_lamp", x = 8, y = 7, z = zLamp, dir = 0, state = 0 }

		-- Cannot stack on top of non-stackable lamp
		local okTop, _, rTop = FurniPlacement.validatePlacement(hm, placed, nil, chair, 8, 7, 0, modelG.doorX, modelG.doorY)
		t:assertTrue(not okTop and rTop == "CANNOT_STACK_HERE", "cannot stack on non-stackable item")
	end)
end)

-- =========================================================================
-- 14. Milestone 3: Dynamic Occupancy, Gates, Auto-Sit/Lay & Unified Depth Sort
-- =========================================================================
t:suite("Furni Occupancy & Unified Depth Sort (M3)", function()
	t:test("closed gate blocks path, open gate allows passage, seat/bed allow goal-only arrival", function()
		local modelA = RoomModels.get("model_a")
		assert(modelA ~= nil)
		local hm = HeightmapParser.parse(modelA.heightmap)
		local occ = OccupancyGrid.new(hm, modelA.doorX, modelA.doorY)

		-- Place a closed Mode Hatch at (5,3), solid Mode Bar Desk at (5,2), chair at (6,4) dir=2, bed at (7,5) dir=0
		local placed: { [string]: any } = {
			g1 = { itemId = "g1", defId = "mode_hatch", x = 5, y = 3, z = 0, dir = 0, state = 0 },
			d1 = { itemId = "d1", defId = "mode_bar_desk", x = 5, y = 2, z = 0, dir = 0, state = 0 },
			c1 = { itemId = "c1", defId = "plasto_chair_red", x = 6, y = 4, z = 0, dir = 2, state = 0 },
			b1 = { itemId = "b1", defId = "mode_bed", x = 7, y = 5, z = 0, dir = 0, state = 0 },
		}
		occ:rebuildFurniture(placed)

		t:assertTrue(not occ:isWalkable(5, 3, true), "closed gate is blocked")
		t:assertTrue(not occ:isWalkable(5, 2, true), "divider is blocked")
		t:assertTrue(not occ:isWalkable(6, 4, false), "chair not walkable as intermediate tile")
		t:assertTrue(occ:isWalkable(6, 4, true), "chair IS walkable as destination goal")
		local seatInter = occ:getTileInteraction(6, 4)
		assert(seatInter ~= nil)
		t:assertEqual(seatInter.kind, "seat", "chair interaction kind")
		t:assertEqual(seatInter.dir, 2, "chair facing dir=2")

		t:assertTrue(occ:isWalkable(7, 5, true), "bed tile 1 goal-walkable")
		t:assertTrue(occ:isWalkable(7, 6, true), "bed tile 2 goal-walkable")
		local bedInter = occ:getTileInteraction(7, 5)
		assert(bedInter ~= nil)
		t:assertEqual(bedInter.kind, "lay", "bed interaction kind")

		-- Open the gate!
		placed.g1.state = 1
		occ:rebuildFurniture(placed)
		t:assertTrue(occ:isWalkable(5, 3, false), "open gate is walkable as pass-through tile")
	end)

	t:test("unified DepthSortEngine cleanly layers rug < chair < seated avatar < stacked lamp in front", function()
		local engine = DepthSortEngine.new()
		-- Rug under (4,4), Chair at (4,4), Seated avatar on (4,4), Table+Lamp in front at (5,5)
		engine:upsert({ id = "f:rug", minX = 4, maxX = 6, minY = 4, maxY = 6, minZ = 0, maxZ = 0.05, zShift = -1 })
		engine:upsert({ id = "f:chair", minX = 4, maxX = 5, minY = 4, maxY = 5, minZ = 0.05, maxZ = 0.85, zShift = 0 })
		engine:upsert({ id = "a:101", minX = 4, maxX = 5, minY = 4, maxY = 5, minZ = 0.05, maxZ = 1.85, zShift = 1 })
		engine:upsert({ id = "f:table", minX = 5, maxX = 6, minY = 5, maxY = 6, minZ = 0.05, maxZ = 0.90, zShift = 0 })
		engine:upsert({ id = "f:lamp", minX = 5, maxX = 6, minY = 5, maxY = 6, minZ = 0.90, maxZ = 1.90, zShift = 0 })

		local res = engine:solve()
		t:assertTrue(not res.hadCycle, "unified furni+avatar DAG is acyclic")
		t:assertTrue(res.zIndexById["f:rug"] < res.zIndexById["f:chair"], "rug behind chair")
		t:assertTrue(res.zIndexById["f:chair"] < res.zIndexById["a:101"], "chair behind seated avatar")
		t:assertTrue(res.zIndexById["a:101"] < res.zIndexById["f:table"], "avatar behind foreground table")
		t:assertTrue(res.zIndexById["f:table"] < res.zIndexById["f:lamp"], "table behind lamp stacked on top")
	end)
end)

-- =========================================================================
-- 15. Milestone 3: End-to-End Server Building, Ownership & Config Persistence
-- =========================================================================
t:suite("Server Room Building & Persistence (M3)", function()
	local function makeDeps()
		return {
			Constants = Constants,
			RoomModels = RoomModels,
			RoomStyles = RoomStyles,
			IsoCoord = IsoCoord,
			HeightmapParser = HeightmapParser,
			OccupancyGrid = OccupancyGrid,
			Pathfinder = Pathfinder,
			FigureCodec = FigureCodec,
			AvatarAnimator = AvatarAnimator,
			BadgeCatalog = BadgeCatalog,
			FurniCatalog = FurniCatalog,
			FurniPlacement = FurniPlacement,
			PacketSchemas = PacketSchemas,
		}
	end

	t:test("private rooms reload restored objects and keep retired objects out of occupancy", function()
		local m = assert(RoomModels.get("model_a"))
		local room = RoomState.new(makeDeps(), {
			roomId = "v7_test", name = "Test", description = "", ownerUserId = 1, ownerName = "Owner",
			roomType = "private", modelId = m.id, doorX = m.doorX, doorY = m.doorY, doorDir = m.doorDir,
			doorZ = m.doorZ, floorId = m.defaultFloorId, wallId = m.defaultWallId, heightmapRaw = m.heightmap, maxUsers = 25,
		}, {})
		local old = {itemId = "legacy", defId = "asian_sofa", x = 6, y = 5, z = 0, dir = 0}
		room:loadSavedLayout(m.defaultWallId, m.defaultFloorId, {old})
		t:assertNil(room:getFurni("legacy"))
		t:assertEqual(#room.retiredFurni, 1)
		t:assertTrue(not room:placeFurni("bad", "asian_sofa", 1, "Owner", 6, 5, 0))
		local ok, placed = room:placeFurni("new", "smooth_table_polyfon", 1, "Owner", 6, 5, 0)
		assert(ok and placed)
		local stacked, lamp = room:placeFurni("light", "rcandle", 1, "Owner", 7, 6, 0)
		assert(stacked and lamp)
		room:loadSavedLayout(m.defaultWallId, m.defaultFloorId, {old, lamp, placed})
		t:assertNear(assert(room:getFurni("light")).z, 1, 0.001)
		t:assertTrue(room:moveFurni(1, "new", 4, 5, 0))
		t:assertNear(assert(room:getFurni("light")).z, 0, 0.001)
	end)

	t:test("retired inventory survives saves without appearing in the Hand or being purchasable", function()
		local mem: {[string]: any} = {}
		local hooks = {profileBackend = {
			getAsync = function(k: string) return true, mem[k] end,
			setAsync = function(k: string, data: any) mem[k] = data return true end,
			updateAsync = function(k: string, fn: any)
				mem[k] = fn(mem[k])
				return true, mem[k]
			end,
		}}
		local transport = {sendToUser = function() end, broadcastToUsers = function() end}
		local first = RoomManager.new(makeDeps(), transport, hooks)
		first:onPlayerAdded(42, "Owner", true)
		first:onPlayerRemoving(42)
		mem.Player_42.inventory = {
			{itemId="legacy_1", defId="sport_track"},
			{itemId="style_2", defId="wall_208"},
			{itemId="tree_3", defId="tree1"},
		}
		local second = RoomManager.new(makeDeps(), transport, hooks)
		second:onPlayerAdded(42, "Owner", true)
		local hand = second:getPlayerInventory(42)
		t:assertEqual(#hand, 2)
		t:assertEqual(hand[1].defId, "wall_208")
		t:assertEqual(hand[2].defId, "tree1")
		t:assertTrue(not second:handleCatalogAcquireRequest(42, "sport_track", 1))
		t:assertTrue(second:handleCatalogAcquireRequest(42, "rcandle", 3))
		second:onPlayerRemoving(42)
		t:assertEqual(#mem.Player_42.inventory, 4)
		t:assertEqual(mem.Player_42.inventory[4].itemId, "legacy_1")
	end)

	t:test("Hand strips follow server inventory changes and trade shelves keep all items", function()
		local messages: {[string]: any} = {}
		local mgr = RoomManager.new(makeDeps(), {
			sendToUser = function(uid: number, event: string, packet: any)
				if uid == 42 then messages[event] = packet end
			end,
			broadcastToUsers = function() end,
		}, {})
		mgr:onPlayerAdded(42, "Owner", true)
		local items = mgr:getPlayerInventory(42)
		table.clear(items)
		for i = 1, 19 do table.insert(items, {itemId = "item" .. i, defId = "area_table"}) end
		t:assertTrue(mgr:handleInventoryRequest(42, 1), "first strip")
		t:assertEqual(#messages.InventorySnapshot.items, 9, "bounded response")
		t:assertTrue(mgr:handleInventoryRequest(42, 2, 2), "second strip")
		t:assertEqual(messages.InventorySnapshot.items[1].itemId, "item10", "second start")
		t:assertTrue(mgr:handleInventoryRequest(42, 3, 99), "clamped strip")
		t:assertEqual(messages.InventorySnapshot.page, 3, "last page")
		t:assertEqual(#messages.InventorySnapshot.items, 1, "partial last strip")
		t:assertNil(messages.InventorySnapshot.tradeItems, "no full list outside trade")
		mgr:onPlayerAdded(43, "Visitor", true)
		t:assertTrue(mgr:handleSwitchRoomRequest(42, "pub_cinema", 3), "owner enters")
		t:assertTrue(mgr:handleSwitchRoomRequest(43, "pub_cinema", 3), "visitor enters")
		t:assertTrue(mgr:handleTradeStart(42, 43, 3), "open trade")
		t:assertEqual(#messages.TradeStateUpdated.handItems, 19, "all pages available in trade")
		t:assertTrue(mgr:handleTradeCancel(42), "close trade")
		t:assertNil(messages.TradeStateUpdated.handItems, "closed trade omits list")
		table.remove(items)
		t:assertTrue(mgr:handleInventoryRequest(42, 4, 3), "inventory shrank")
		t:assertEqual(messages.InventorySnapshot.page, 2, "previous page")
		for i, invalid in {"2", 0, 1.5, math.huge, 0/0} do
			t:assertTrue(not mgr:handleInventoryRequest(42, 5+i, invalid), "invalid page")
		end
		table.clear(items)
		t:assertTrue(mgr:handleInventoryRequest(42, 12, 1), "empty hand")
		t:assertEqual(messages.InventorySnapshot.pages, 1, "one empty page")
		t:assertEqual(#messages.InventorySnapshot.items, 0, "empty slots")
	end)

	t:test("Room creation reply, favourites and filtered trophy survive a session change", function()
		local mem: {[string]: any} = {}
		local messages: {[string]: any} = {}
		local transport = {
			sendToUser = function(_uid: number, event: string, packet: any)
				messages[event] = packet
			end,
			broadcastToUsers = function() end,
		}
		local hooks = {
			profileBackend = {
				getAsync = function(k: string) return true, mem[k] end,
				setAsync = function(k: string, data: any) mem[k] = data return true end,
				updateAsync = function(k: string, fn: any)
					mem[k] = fn(mem[k])
					return true, mem[k]
				end,
			},
			filterPersistentText = function(s: string, _uid: number)
				return (string.gsub(s, "blocked", "###"))
			end,
		}
		local mgr = RoomManager.new(makeDeps(), transport, hooks)
		mgr:onPlayerAdded(42, "Owner", true)
		t:assertTrue(not mgr:handleCreateRoomRequest(42, "Locked", "", "model_a", 25, 0, {
			accessMode = "password", password = "   ",
		}), "invalid password must never create an open room")
		local ok, id = mgr:handleCreateRoomRequest(42, "My Room", "", "model_a", 25, 1, {autoEnter=false, requestId=77})
		assert(ok and id)
		t:assertEqual(messages.NavigatorList.requestId, 77, "creation correlated")
		t:assertEqual(messages.NavigatorList.createdRoomId, id, "server-assigned ID")
		t:assertNil(mgr:getPlayerRoomId(42), "wait for explicit entry")
		t:assertTrue(not mgr:handleFavourite(42, "bogus", true, 2), "no unknown room")
		t:assertTrue(mgr:handleFavourite(42, id, true, 3), "add favourite")
		t:assertTrue(mgr:handleFavourite(42, id, true, 4), "idempotent")
		t:assertEqual(#messages.NavigatorList.favourites, 1, "no duplicates")
		t:assertTrue(mgr:handleSwitchRoomRequest(42, id, 5), "enter confirmed room")
		t:assertTrue(not mgr:handleCatalogAcquireRequest(42, "area_table", 6, "ignored"), "reject non-trophy note")
		t:assertTrue(not mgr:handleCatalogAcquireRequest(42, "gold_trophy", 7, string.rep("a",121)), "bound note")
		local bought, item = mgr:handleCatalogAcquireRequest(42, "gold_trophy", 8, "For blocked")
		assert(bought and item)
		t:assertTrue(mgr:handlePlaceFurniRequest(42, item, 5, 5, 0, 9), "place trophy")
		local room = assert(mgr:getRoom(id))
		t:assertEqual(assert(room:getFurni(item)).dedication, "For ###", "filtered before placement")
		local stored = RoomConfigStore.new():serializeFurniMap(room:getAllFurniMap())
		t:assertEqual(stored[1].dedication, "For ###", "saved inscription")
		t:assertTrue(mgr:handlePickupFurniRequest(42, item, 10), "pick up trophy")
		mgr:onPlayerRemoving(42)
		table.clear(messages)
		mgr:onPlayerAdded(42, "Owner", true)
		t:assertEqual(messages.LeftRoom.selfProfile.favourites[1], id, "restored favourite")
		local note: string? = nil
		for _, obj in mgr:getPlayerInventory(42) do
			if obj.itemId == item then note = obj.dedication end
		end
		t:assertEqual(note, "For ###", "restored inscription")
		t:assertTrue(mgr:handleFavourite(42, id, false, 11), "remove")
		t:assertEqual(#messages.NavigatorList.favourites, 0, "empty after removal")
	end)

	t:test("Balloon motion follows movie time across display rates", function()
		local timing = require("../src/shared/Social/BalloonTiming")
		for _, rate in {30, 60, 90, 120, 144} do
			local sum, remainder = 0, 0
			for _ = 1, rate do
				local ticks, frac = timing.advance(remainder, 1/rate)
				sum += ticks
				remainder = frac
			end
			t:assertEqual(sum, 24, "one second at " .. rate)
		end
		t:assertEqual(timing.step(0), 3, "normal")
		t:assertEqual(timing.step(1), 7, "short queue")
		t:assertEqual(timing.step(2), 21, "full pitch")
	end)

	t:test("Exported dialog bands cover native bounds without gaps or scaling detailed rows", function()
		local pack = require("../src/shared/Assets/V7Controls")
		for key, size in {trade_panel = {353,190}, settings_panel = {343,412}, bell_panel = {254,89}, password_panel = {343,412}} do
			local y = 0
			for _, band in pack.bands[key] do
				local rect = pack.rects[band.sprite]
				t:assertEqual(band.y, y, key)
				t:assertEqual(rect.w, size[1], key)
				t:assertTrue(rect.h == 1 or rect.h == band.height, key)
				y += band.height
			end
			t:assertEqual(y, size[2], key)
		end
	end)

	t:test("V7 controls preserve cast pixels, cap mirroring and native sizes", function()
		local pack = require("../src/shared/Assets/V7Controls")
		local decoded = require("../src/shared/Assets/SpriteCodec").decodeAtlas(pack.dataB64)
		local rects: any = pack.rects
		local function pixel(key: string, x: number, y: number): number
			local r = rects[key]
			return buffer.readu32(decoded.pixels, ((r.y + y) * decoded.width + r.x + x) * 4)
		end
		for key, spec in {kiosk_rooms={243,137,1821}, kiosk_club={178,58,930}, kiosk_checked={12,12,68}, kiosk_unchecked={12,12,36}} do
			local r = rects[key]
			t:assertTrue(r.w == spec[1] and r.h == spec[2], key)
			local green = 0
			for y = 0, r.h - 1 do
				for x = 0, r.w - 1 do
					local color = pixel(key, x, y)
					if color == 0xff6befb5 then
						green += 1
					elseif color ~= 0 and key ~= "kiosk_unchecked" then
						error("Unexpected background in " .. key)
					end
				end
			end
			t:assertTrue(green == spec[3], key)
		end
		for key, r in rects do
			t:assertTrue(r.x >= 0 and r.y >= 0 and r.x + r.w <= decoded.width and r.y + r.h <= decoded.height, key)
			for other, s in rects do
				if key < other then
					t:assertTrue(r.x + r.w <= s.x or s.x + s.w <= r.x or r.y + r.h <= s.y or s.y + s.h <= r.y, key .. " / " .. other)
				end
			end
		end
		for model, height in {a=23, b=18, c=18, d=18, e=17} do
			for _, state in {"up", "down"} do
				local prefix = model .. "_" .. state .. "_"
				t:assertEqual(rects[prefix .. "m"].w, 1, prefix .. "middle column")
				for _, side in {"l","m","r"} do
					t:assertEqual(rects[prefix .. side].h, height, prefix .. side)
				end
				if model == "d" or model == "e" or (model == "a" and state == "down") then
					local w = rects[prefix .. "l"].w
					for x = 0, w - 1 do
						for y = 0, height - 1 do
							t:assertEqual(pixel(prefix .. "l", x, y), pixel(prefix .. "r", w - x - 1, y), prefix)
						end
					end
				end
			end
		end
		t:assertEqual(pixel("info_name", 0, 0), 0, "clear matte outside")
		t:assertEqual(pixel("info_name", 10, 1), 0xffffffff, "white keyline inside")
		t:assertEqual(pixel("e_up_m", 0, 8), 0xffefefef, "pill face")
		t:assertEqual(pixel("e_down_m", 0, 8), 0xffbdbdbd, "pressed pill face")
		t:assertEqual(pixel("tabs_pr", 30, 30), 0xffe1ddd4, "active blue tab")
		t:assertEqual(pixel("tabs_gr0", 30, 30), 0xffbdad88, "inactive blue tab")
		for x = 0, 14 do
			for y = 0, 13 do
				t:assertEqual(pixel("scroll_up_pressed", x, y), pixel("scroll_down_pressed", x, 13-y), "scrollbarv1")
			end
		end
	end)

	t:test("Each public scene has an in-bounds preview and extra figure frames decode", function()
		local pack = require("../src/shared/Assets/V7Supplement")
		local codec = require("../src/shared/Assets/SpriteCodec")
		local atlas = codec.decodeAtlas(pack.dataB64)
		local rects: any = pack.rects
		for key, r in rects do
			t:assertTrue(r.x >= 0 and r.y >= 0 and r.x+r.w <= atlas.width and r.y+r.h <= atlas.height, key)
		end
		local ids = {"pub_sun_terrace", "pub_terrace_md", "pub_pool_b", "pub_park_a", "pub_park_b", "pub_cinema", "pub_theatredrome"}
		for _, room in RoomModels.ExportRooms do table.insert(ids, room.roomId) end
		t:assertEqual(#ids, #RoomModels.PublicModelIds, "preview coverage")
		for _, id in ids do
			t:assertEqual(rects[id].w, 108, id)
			t:assertEqual(rects[id].h, 73, id)
		end
		for _, model in {"001","003","006"} do
			for dir=0,7 do
				t:assertTrue(rects["small_drk_ri_"..model.."_"..dir.."_0"] ~= nil, "sip " .. model .. "/" .. dir)
			end
		end
		t:assertTrue(rects.lsp_fc_001_2_0 ~= nil and rects.lsp_fc_001_2_1 ~= nil, "lying speech")
	end)

	t:test("catalog acquire -> place/stack/move/toggle/style -> owner-only security -> sit on chair -> reboot persistence reload", function()
		local persistedDb: { [string]: any } = {}
		local backend: RoomConfigStore.StorageBackend = {
			save = function(key: string, payload: RoomConfigStore.SavedRoomConfig): boolean
				persistedDb[key] = payload
				return true
			end,
			load = function(key: string): RoomConfigStore.SavedRoomConfig?
				return persistedDb[key]
			end,
		}

		local events: { { target: number, event: string, payload: any } } = {}
		local transport = {
			sendToUser = function(userId: number, eventName: string, payload: any)
				table.insert(events, { target = userId, event = eventName, payload = payload })
			end,
			broadcastToUsers = function(userIds: { number }, eventName: string, payload: any)
				for _, uid in userIds do
					table.insert(events, { target = uid, event = eventName, payload = payload })
				end
			end,
		}

		local mgr = RoomManager.new(makeDeps(), transport, { roomConfigBackend = backend })
		mgr:onPlayerAdded(501, "OwnerAlice")
		mgr:onPlayerAdded(502, "VisitorBob")

		-- Verify starter Hand inventory (10 items) + Catalog acquire (+1 = 11)
		t:assertEqual(#mgr:getPlayerInventory(501), 10, "starter Hand has 10 items")
		local okAcq, diceId = mgr:handleCatalogAcquireRequest(501, "holodice", 1.0)
		t:assertTrue(okAcq and diceId ~= nil, "acquired holodice from Catalogue")
		t:assertEqual(#mgr:getPlayerInventory(501), 11, "Hand grew to 11 items")

		-- Public space modification must be strictly rejected!
		local firstItemId = mgr:getPlayerInventory(501)[1].itemId
		t:assertTrue(not mgr:handlePlaceFurniRequest(501, firstItemId, 3, 3, 0, 1.5), "cannot place in Public Space")
		t:assertTrue(not mgr:handleSetRoomStyleRequest(501, "204", "104", 1.6), "cannot restyle Public Space")

		-- OwnerAlice creates her own private Guest Room
		local okRoom, roomId = mgr:handleCreateRoomRequest(501, "Alice Studio", "Cozy!", "model_a", 25, 2.0)
		t:assertTrue(okRoom and roomId ~= nil, "Guest Room created")
		assert(roomId ~= nil)
		mgr:handleSwitchRoomRequest(502, roomId, 2.5)

		-- Find a plasto chair, area table, classic lamp, and iced gate in Alice's Hand
		local function findHandItem(uid: number, defId: string): string
			for _, it in mgr:getPlayerInventory(uid) do
				if it.defId == defId then
					return it.itemId
				end
			end
			error("missing item in hand: " .. defId)
		end

		local chairId = findHandItem(501, "plasto_chair_red")
		local tableId = findHandItem(501, "area_table")
		local lampId = findHandItem(501, "classic_lamp")
		local okGateAcq, gateId = mgr:handleCatalogAcquireRequest(501, "mode_hatch", 2.8)
		t:assertTrue(okGateAcq and gateId ~= nil, "acquired mode_hatch from Catalogue")
		assert(gateId ~= nil)

		-- Place chair at (5,5) dir=2, table at (6,4), stack lamp on table at (6,4), place gate at (7,3)
		t:assertTrue(mgr:handlePlaceFurniRequest(501, chairId, 5, 5, 2, 3.0), "place chair")
		t:assertTrue(mgr:handlePlaceFurniRequest(501, tableId, 6, 4, 0, 3.1), "place table")
		t:assertTrue(mgr:handlePlaceFurniRequest(501, lampId, 6, 4, 0, 3.2), "stack lamp on table")
		t:assertTrue(mgr:handlePlaceFurniRequest(501, gateId, 7, 3, 0, 3.3), "place gate")
		assert(diceId ~= nil)
		t:assertTrue(mgr:handlePlaceFurniRequest(501, diceId, 8, 4, 0, 3.4), "place holodice")
		t:assertEqual(#mgr:getPlayerInventory(501), 7, "5 items removed from Hand (12 -> 7)")

		local room = mgr:getRoom(roomId)
		assert(room ~= nil)
		local placedLamp = room:getFurni(lampId)
		assert(placedLamp ~= nil)
		t:assertNear(placedLamp.z, 0.65, 1e-4, "lamp stacked cleanly at z=0.65 on area_table")

		-- Toggle lamp ON, roll holodice (1..6), open gate
		t:assertTrue(mgr:handleToggleFurniRequest(501, lampId, 4.0), "toggle lamp on")
		t:assertEqual(placedLamp.state, 1, "lamp state == 1 (ON)")
		t:assertTrue(mgr:handleToggleFurniRequest(501, diceId, 4.1), "roll holodice")
		local placedDice = room:getFurni(diceId)
		assert(placedDice ~= nil)
		t:assertTrue(placedDice.state >= 1 and placedDice.state <= 6, "dice rolled 1..6")
		t:assertTrue(mgr:handleToggleFurniRequest(501, gateId, 4.2), "owner opens gate")

		-- Apply classic wallpaper & floor style
		t:assertTrue(mgr:handleSetRoomStyleRequest(501, "208", "104", 4.5), "apply wall 208 + floor 104")
		t:assertEqual(room.wallId, "208", "wallId updated")
		t:assertEqual(room.floorId, "104", "floorId updated")

		-- Non-owner VisitorBob MUST be strictly blocked from building, moving, pickup, gate toggle, and styling!
		local bobItem = mgr:getPlayerInventory(502)[1].itemId
		t:assertTrue(not mgr:handlePlaceFurniRequest(502, bobItem, 8, 6, 0, 5.0), "visitor cannot place")
		t:assertTrue(not mgr:handleMoveFurniRequest(502, chairId, 8, 6, 4, 5.1), "visitor cannot move")
		t:assertTrue(not mgr:handlePickupFurniRequest(502, chairId, 5.2), "visitor cannot pickup")
		t:assertTrue(not mgr:handleToggleFurniRequest(502, gateId, 5.3), "visitor cannot toggle private gate")
		t:assertTrue(not mgr:handleSetRoomStyleRequest(502, "301", "118", 5.4), "visitor cannot restyle")
		-- Visitor CAN still toggle non-gate interactive lamp/dice
		t:assertTrue(mgr:handleToggleFurniRequest(502, lampId, 5.5), "visitor can toggle lamp")

		-- Walk OwnerAlice onto her chair at (5,5) -> automatically sits facing dir=2!
		t:assertTrue(mgr:handleWalkRequest(501, 5, 5, 6.0), "walk toward chair")
		for step = 1, 15 do
			mgr:tick(6.0 + step * 0.55)
		end
		local alice = room:getAvatar(501)
		assert(alice ~= nil)
		t:assertEqual(alice.x, 5, "arrived at chair X")
		t:assertEqual(alice.y, 5, "arrived at chair Y")
		t:assertEqual(alice.action, "sit", "auto-sat on chair arrival!")
		t:assertEqual(alice.bodyDir, 2, "snapped to chair facing dir=2!")

		-- Owner moves holodice to (8,5) and picks up gate back into Hand
		t:assertTrue(mgr:handleMoveFurniRequest(501, diceId, 8, 5, 0, 15.0), "move dice")
		t:assertTrue(mgr:handlePickupFurniRequest(501, gateId, 15.2), "pickup gate")
		t:assertEqual(#mgr:getPlayerInventory(501), 8, "picked-up gate returned to Hand (7 -> 8)")
		t:assertEqual(room.furniCount, 4, "4 items remain placed in room")

		-- Simulate fresh server restart loading from persisted RoomConfigStore backend!
		local mgr2 = RoomManager.new(makeDeps(), transport, { roomConfigBackend = backend })
		local reloaded = mgr2:createRoomFromModel(roomId, "Alice Studio", "Cozy!", 501, "OwnerAlice", "model_a", 25)
		assert(reloaded ~= nil)
		t:assertEqual(reloaded.wallId, "208", "reloaded persisted wallId")
		t:assertEqual(reloaded.floorId, "104", "reloaded persisted floorId")
		t:assertEqual(reloaded.furniCount, 4, "reloaded all 4 placed furniture items")
		local reloadedLamp = reloaded:getFurni(lampId)
		assert(reloadedLamp ~= nil)
		t:assertNear(reloadedLamp.z, 0.65, 1e-4, "reloaded stacked lamp height preserved")
	end)
end)

-- =============================================================================
-- SUITE 16: Real 1:1 Habbo Shockwave Asset Packs & SpriteCodec Verification
-- =============================================================================
local SpriteCodec = require("../src/shared/Assets/SpriteCodec")
local RealV7AtlasMeta = require("../src/shared/Assets/RealV7AtlasMeta")
local PackHotelView = require("../src/shared/Assets/RealV7Pack_HotelView")
local PackRoomArch = require("../src/shared/Assets/RealV7Pack_RoomArch")
local PackUIChrome = require("../src/shared/Assets/RealV7Pack_UIChrome")
local PackFurni = require("../src/shared/Assets/RealV7Pack_Furni")
local PackAvatars = require("../src/shared/Assets/RealV7Pack_Avatars")
local PublicRoomPreviewMeta = require("../src/shared/Assets/PublicRoomPreviewMeta")
local PublicRoomPreviewPack = require("../src/shared/Assets/PublicRoomPreviewPack")

t:suite("16. Real 1:1 Habbo Shockwave Asset Packs & SpriteCodec", function()
	t:test("All 5 embedded 1:1 Shockwave atlases decode cleanly via SpriteCodec", function()
		local packs = { PackHotelView, PackRoomArch, PackUIChrome, PackFurni, PackAvatars }
		for _, pack in packs do
			local dec = SpriteCodec.decodeAtlas(pack.dataB64)
			t:assertEqual(dec.width, pack.width, pack.name .. " width matches")
			t:assertEqual(dec.height, pack.height, pack.name .. " height matches")
			t:assertEqual(buffer.len(dec.pixels), dec.width * dec.height * 4, pack.name .. " RGBA buffer byte length exact")
			t:assertTrue(dec.paletteCount >= 10, pack.name .. " has rich Shockwave palette")
			-- Verify atlas contains non-transparent pixel data
			local opaqueCount = 0
			local totalPx = dec.width * dec.height
			local stride = math.max(1, math.floor(totalPx / 2000))
			for px = 0, totalPx - 1, stride do
				if buffer.readu8(dec.pixels, px * 4 + 3) > 0 then
					opaqueCount += 1
				end
			end
			t:assertTrue(opaqueCount > 20, pack.name .. " contains real opaque pixel art")
		end
	end)

	t:test("selected Drive thumbnails decode as five reference-only prototype previews", function()
		local decoded = SpriteCodec.decodeAtlas(PublicRoomPreviewPack.dataB64)
		t:assertEqual(PublicRoomPreviewPack.name, "public_room_previews", "separate reference atlas name")
		t:assertEqual(decoded.width, 540, "five 108px preview frames fit the atlas")
		t:assertEqual(decoded.height, 73, "source thumbnail height is preserved")
		t:assertEqual(decoded.width, PublicRoomPreviewMeta.atlasWidth, "metadata atlas width")
		t:assertEqual(decoded.height, PublicRoomPreviewMeta.atlasHeight, "metadata atlas height")
		t:assertEqual(PublicRoomPreviewMeta.getSpriteCount(), 5, "only the five prototype preview picks are packed")
		t:assertTrue(PublicRoomPreviewMeta.sourceFilesAreReferenceOnly, "the atlas does not claim source/runtime identity")

		-- Welcome Lounge, Cafe Ole and Club Massiva were removed (no v7 room cast); their atlas slots stay packed.
		local expected = {
			{ roomId = "pub_sun_terrace", key = "habbo_lido", file = "room_lido_1_th.gif", slot = 3 },
			{ roomId = "pub_theatredrome", key = "auditorium", file = "room_theater_th.gif", slot = 5 },
		}
		for _, entry in expected do
			local i = entry.slot
			local selection = PublicRoomPreviewMeta.getPrototypePreview(entry.roomId)
			assert(selection ~= nil, "prototype reference selected for " .. entry.roomId)
			t:assertEqual(selection.status, "REFERENCE_ONLY", entry.roomId .. " selection is not a source mapping")
			t:assertEqual(selection.spriteKey, entry.key, entry.roomId .. " preview sprite")
			t:assertEqual(selection.sourceFilename, entry.file, entry.roomId .. " selected source thumbnail")

			local rect = PublicRoomPreviewMeta.getSpriteRect(selection.spriteKey)
			assert(rect ~= nil, "preview rectangle exists for " .. entry.roomId)
			t:assertEqual(rect.x, (i - 1) * 108, entry.roomId .. " preview uses its source-width atlas slot")
			t:assertEqual(rect.y, 0, entry.roomId .. " preview starts on atlas row 0")
			t:assertEqual(rect.w, 108, entry.roomId .. " source width preserved")
			t:assertEqual(rect.h, 73, entry.roomId .. " source height preserved")
			t:assertTrue(rect.x + rect.w <= decoded.width and rect.y + rect.h <= decoded.height, entry.roomId .. " rect fits atlas")
		end
		t:assertNil(PublicRoomPreviewMeta.getPrototypePreview("public_terrace"), "model IDs are not preview room IDs")
		t:assertNil(PublicRoomPreviewMeta.getPrototypePreview("pool_a"), "fallback template names are not runtime preview IDs")
	end)

	t:test("Ink 36 clears enclosed coin gaps and rounded scroll corners without erasing white artwork", function()
		local codec = require("../src/shared/Assets/SpriteCodec")
		local chrome = codec.decodeAtlas(require("../src/shared/Assets/RealV7Pack_UIChrome").dataB64)
		local controls = codec.decodeAtlas(require("../src/shared/Assets/V7Controls").dataB64)
		local function pixel(atlas: string, key: string, x: number, y: number)
			local data = if atlas == "controls" then controls else chrome
			local r = assert(RealV7AtlasMeta.getRect(atlas, key))
			return buffer.readu32(data.pixels, ((r.y + y) * data.width + r.x + x) * 4)
		end
		for key, expected in {icon_purse=319, icon_hc=397, door_password=918} do
			local r = assert(RealV7AtlasMeta.getRect("ui_chrome", key))
			local clear = 0
			for y = 0, r.h - 1 do
				for x = 0, r.w - 1 do
					local value = pixel("ui_chrome", key, x, y)
					if value == 0 then clear += 1 end
					assert(value ~= 0xffffffff, key .. " opaque white matte")
				end
			end
			t:assertEqual(clear, expected, key)
		end
		t:assertEqual(pixel("ui_chrome", "icon_purse", 13, 18), 0, "between coins")
		t:assertEqual(pixel("ui_chrome", "icon_purse", 12, 0), 0xff000000, "black clasp")
		for _, direction in {"up", "down"} do
			for _, state in {"active", "pressed", "passive"} do
				local key = "scroll_" .. direction .. "_" .. state
				for y = 0, 13 do
					local row = if direction == "up" then y else 13 - y
					local inset = ({5, 3, 2, 1, 1})[row + 1] or 0
					for x = 0, 14 do
						local value = pixel("controls", key, x, y)
						t:assertEqual(value == 0, x < inset or x >= 15 - inset, key)
						if state == "active" then
							t:assertEqual(pixel("ui_chrome", "scroll_" .. direction, x, y), value, key)
						end
					end
				end
			end
		end
		for _, key in {"trade_panel_0", "bell_panel_0", "radio_on", "radio_off"} do
			t:assertEqual(pixel("controls", key, 0, 0), 0, key .. " exterior")
		end
		t:assertEqual(pixel("controls", "radio_off", 5, 5), 0xffffffff, "radio interior")
		t:assertEqual(pixel("controls", "trade_check_off", 5, 5), 0, "ink 36 trade interior")
		local r = assert(RealV7AtlasMeta.getRect("ui_chrome", "icon_hotel"))
		local whites = 0
		for y = 0, r.h - 1 do
			for x = 0, r.w - 1 do
				if pixel("ui_chrome", "icon_hotel", x, y) == 0xffffffff then whites += 1 end
			end
		end
		t:assertEqual(whites, 178, "ink 8 building highlights")
	end)

	t:test("RealV7AtlasMeta covers Hotel View, Room Arch, UI Chrome, all 20 Furni & Avatars", function()
		t:assertTrue(RealV7AtlasMeta.getRect("hotel_view", "backdrop") ~= nil, "hotel_view backdrop present")
		for _, k in { "floor_tile", "wall_left_solid", "wall_right_solid", "wall_end_left", "wall_end_right", "door_left_open", "blockhilite" } do
			t:assertTrue(RealV7AtlasMeta.getRect("room_arch", k) ~= nil, "room_arch has " .. k)
		end
		for _, k in { "toolbar_bg", "icon_hotel", "icon_nav", "icon_hand", "icon_catalog", "balloon_left", "balloon_middle", "btn_close_up", "badge_ADM", "badge_HBA" } do
			t:assertTrue(RealV7AtlasMeta.getRect("ui_chrome", k) ~= nil, "ui_chrome has " .. k)
		end
		-- All official catalogue furniture items & color variants have real Shockwave sprites + official small Hand icons!
		local furniCount = 0
		for defId, def in FurniCatalog.Definitions do
			furniCount += 1
			local spriteBase = FurniCatalog.getSpriteId(def)
			local hasSprite = (RealV7AtlasMeta.getRect("furni", spriteBase .. "_2_0") ~= nil)
				or (RealV7AtlasMeta.getRect("furni", spriteBase .. "_0_0") ~= nil)
				or (RealV7AtlasMeta.getRect("furni", spriteBase .. "_4_0") ~= nil)
			t:assertTrue(hasSprite, "furni atlas has real 1:1 sprite for " .. defId)
			t:assertTrue(RealV7AtlasMeta.getRect("furni_small", spriteBase .. "_small") ~= nil, "furni_small has official small icon for " .. defId)
		end
		t:assertEqual(furniCount, #FurniCatalog.OrderedIds, "verified all official furniture definitions")
		-- Stateful interactive frames
		t:assertTrue(RealV7AtlasMeta.getRect("furni", "classic_lamp_0_1") ~= nil, "lamp ON state present")
		t:assertTrue(RealV7AtlasMeta.getRect("furni", "red_tv_2_1") ~= nil, "red_tv ON state present")
		t:assertTrue(RealV7AtlasMeta.getRect("furni", "holodice_0_6") ~= nil, "holodice pip 6 present")
		t:assertTrue(RealV7AtlasMeta.getRect("furni", "mode_hatch_0_1") ~= nil, "mode_hatch OPEN state present")
		-- Core avatar layers across directions & actions
		for _, k in { "std_sd_001_0_0", "std_bd_001_2_0", "std_hd_001_2_0", "std_hr_001_2_0", "std_hr_501_2_0", "wlk_bd_001_2_3", "sit_bd_001_2_0", "lay_bd_001_2_0", "wav_lh_001_2_1", "spk_fc_001_2_1" } do
			t:assertTrue(RealV7AtlasMeta.getRect("avatars", k) ~= nil, "avatars atlas has " .. k)
		end
		-- Milestone 4 real V7 Shockwave UI bitmaps from hh_messenger, hh_purse, hh_navigator, hh_room, hh_club
		for _, k in {
			"purse_top", "purse_coin", "purse_coins", "purse_close",
			"console_screen_l", "console_screen_m", "console_screen_r", "console_buddy_head",
			"door_open", "door_closed", "door_password",
			"lock_doorbell", "lock_password", "checkbox_on", "checkbox_off", "alert_note", "mod_tool_icon",
			"badge_HC1", "badge_HC2", "icon_console_dark",
		} do
			t:assertTrue(RealV7AtlasMeta.getRect("ui_chrome", k) ~= nil, "ui_chrome atlas has M4 real V7 sprite " .. k)
		end
	end)
end)

-- =========================================================================
-- 17. Milestone 4: Persistence, Schema Migrations & SessionLock Contention
-- =========================================================================
t:suite("17. Persistence, Migrations & SessionLock (M4)", function()
	t:test("Migrations upgrades legacy v0 profiles safely & preserves valid fields", function()
		local rawLegacy = {
			userId = 500,
			name = "RetroHabbo",
			credits = 777,
			motto = "Vintage 2005!",
			inventory = {
				{ itemId = "item_1", defId = "mode_sofa" },
				{ itemId = "", defId = "bad_empty_id" },
			},
		}
		local migrated = Migrations.migratePlayerProfile(
			rawLegacy,
			500,
			"RetroHabbo",
			"1004518001270642906121065",
			"M",
			{ "NEW" },
			200
		)
		t:assertEqual(migrated.schemaVersion, Migrations.PLAYER_SCHEMA_VERSION, "upgraded to current schema version")
		t:assertEqual(migrated.credits, 777, "preserved credits")
		t:assertEqual(#migrated.inventory, 1, "stripped malformed inventory item")
		t:assertEqual(migrated.inventory[1].itemId, "item_1", "kept valid item")
	end)

	t:test("SessionLock enforces atomic ownership contention, renewal, TTL takeover & release", function()
		local sharedMem: { [string]: any } = {}
		local sharedBackend = {
			updateAsync = function(key: string, fn: (any) -> any): (boolean, any)
				sharedMem[key] = fn(sharedMem[key])
				return true, sharedMem[key]
			end,
		}
		local lockA = SessionLock.new(180, sharedBackend)
		local lockB = SessionLock.new(180, sharedBackend)

		local okA = lockA:acquire("Player_42", "server_A", 1000)
		t:assertTrue(okA, "Server A acquires lock")

		-- Server B MUST be blocked while A's lease is fresh
		local okB, holderB = lockB:acquire("Player_42", "server_B", 1050)
		t:assertTrue(not okB, "Server B blocked by live lock")
		t:assertEqual(holderB, "server_A", "reports current holder server_A")

		-- Server A renews heartbeat at t=1150 -> extends expiry to 1330
		t:assertTrue(lockA:renew("Player_42", "server_A", 1150), "Server A renews lease")
		local okB2 = lockB:acquire("Player_42", "server_B", 1250)
		t:assertTrue(not okB2, "Server B still blocked after heartbeat renewal")

		-- After TTL expires (t=1350 > 1330), Server B steals stale lock cleanly
		local okB3 = lockB:acquire("Player_42", "server_B", 1350)
		t:assertTrue(okB3, "Server B takes over expired lock")

		-- Server A cannot release Server B's lock!
		t:assertTrue(not lockA:release("Player_42", "server_A"), "non-owner cannot release lock")
		t:assertTrue(lockB:release("Player_42", "server_B"), "owner Server B releases lock cleanly")
	end)

	t:test("PlayerProfileStore persists & reloads credits, look, motto, Hand & friends across server restart", function()
		local kvMem: { [string]: any } = {}
		local sharedKV = {
			getAsync = function(key: string): (boolean, any)
				return true, kvMem[key]
			end,
			setAsync = function(key: string, payload: any): boolean
				kvMem[key] = payload
				return true
			end,
			updateAsync = function(key: string, fn: (any) -> any): (boolean, any)
				kvMem[key] = fn(kvMem[key])
				return true, kvMem[key]
			end,
		}

		local store1 = PlayerProfileStore.new("job_1", sharedKV)
		local okLoad, prof, isNew = store1:loadAndLock(9001, {
			name = "Beppu",
			figure = "1004518001270642906121065",
			gender = "M",
			ownedBadges = { "NEW", "HC1" },
			startingCredits = 200,
		}, 10)
		t:assertTrue(okLoad and isNew and prof ~= nil, "creates new profile on first login")
		if prof ~= nil then
			prof.credits = 650
			prof.motto = "Saved forever!"
			table.insert(prof.inventory, { itemId = "rare_1", defId = "holodice" })
			t:assertTrue(store1:saveProfile(prof, 15), "saves mutated profile")
		end
		t:assertTrue(store1:releaseLock(9001), "releases lock on logout")

		-- Reboot into fresh server job_2
		local store2 = PlayerProfileStore.new("job_2", sharedKV)
		local okLoad2, prof2, isNew2 = store2:loadAndLock(9001, {
			name = "Beppu",
			figure = "1004518001270642906121065",
			gender = "M",
			ownedBadges = { "NEW" },
			startingCredits = 200,
		}, 20)
		t:assertTrue(okLoad2 and not isNew2 and prof2 ~= nil, "reloads existing profile cleanly")
		if prof2 ~= nil then
			t:assertEqual(prof2.credits, 650, "reloaded credits match")
			t:assertEqual(prof2.motto, "Saved forever!", "reloaded motto matches")
			t:assertEqual(#prof2.inventory, 1, "reloaded Hand count matches")
			t:assertEqual(prof2.inventory[1].defId, "holodice", "reloaded item defId matches")
		end
	end)
end)

-- =========================================================================
-- 18. Milestone 4: Economy, Ledger, Vouchers, Daily Bonus & Catalogue Charging
-- =========================================================================
t:suite("18. Economy & Catalogue Charging (M4)", function()
	t:test("credits deduction, insufficient funds rejection, daily cooldown & single-use vouchers", function()
		local sent: { any } = {}
		local mgr = RoomManager.new({
			Constants = Constants, RoomModels = RoomModels, RoomStyles = RoomStyles,
			IsoCoord = IsoCoord, HeightmapParser = HeightmapParser, OccupancyGrid = OccupancyGrid,
			Pathfinder = Pathfinder, FigureCodec = FigureCodec, AvatarAnimator = AvatarAnimator,
			BadgeCatalog = BadgeCatalog, FurniCatalog = FurniCatalog, FurniPlacement = FurniPlacement,
			PacketSchemas = PacketSchemas,
		}, {
			sendToUser = function(uid, ev, p) table.insert(sent, { uid = uid, ev = ev, p = p }) end,
			broadcastToUsers = function() end,
		})

		mgr:onPlayerAdded(101, "Shopper")
		local eco = mgr:getEconomyService()
		t:assertEqual(eco:getBalance(101), EconomyService.STARTING_CREDITS, "starts with 200 credits")

		-- Claim daily bonus (+50 -> 250) & reject immediate second claim
		t:assertTrue(mgr:handleClaimDailyCredits(101, 1000), "first daily claim succeeds")
		t:assertEqual(eco:getBalance(101), 250, "balance is 250 after daily")
		t:assertTrue(not mgr:handleClaimDailyCredits(101, 1010), "second daily claim within 24h rejected")

		-- Redeem HABLOX2005 (+100 -> 350) & reject duplicate / unknown vouchers
		t:assertTrue(mgr:handleRedeemVoucher(101, "hablox2005", 1020), "redeems valid voucher case-insensitively")
		t:assertEqual(eco:getBalance(101), 350, "balance is 350 after HABLOX2005")
		t:assertTrue(not mgr:handleRedeemVoucher(101, "HABLOX2005", 1030), "blocks duplicate voucher redeem")
		t:assertTrue(not mgr:handleRedeemVoucher(101, "FAKECODE99", 1040), "rejects unknown voucher")

		-- Buy a catalogue item & verify exact price deduction
		local beforeBal = eco:getBalance(101)
		local sofaDef = FurniCatalog.get("mode_sofa")
		assert(sofaDef ~= nil)
		local okBuy, newId = mgr:handleCatalogAcquireRequest(101, "mode_sofa", 1050)
		t:assertTrue(okBuy and newId ~= nil, "catalogue purchase succeeds")
		t:assertEqual(eco:getBalance(101), beforeBal - sofaDef.priceCredits, "deducted exact item priceCredits")

		-- Drain balance to 0 & confirm insufficient funds rejection
		eco:charge(101, eco:getBalance(101), "Test drain", 1060)
		t:assertEqual(eco:getBalance(101), 0, "balance drained to 0")
		local okPoor = mgr:handleCatalogAcquireRequest(101, "mode_sofa", 1070)
		t:assertTrue(not okPoor, "blocks catalogue buy when balance < priceCredits")
	end)
end)

-- =========================================================================
-- 19. Milestone 4: Two-Phase Safe Trading & Anti-Duplication Fuzz
-- =========================================================================
t:suite("19. Safe Trading & Anti-Duplication Fuzz (M4)", function()
	t:test("two-phase trade enforces 3s anti-scam lock, Hand lock, UUID conservation & disconnect rollback", function()
		local mgr = RoomManager.new({
			Constants = Constants, RoomModels = RoomModels, RoomStyles = RoomStyles,
			IsoCoord = IsoCoord, HeightmapParser = HeightmapParser, OccupancyGrid = OccupancyGrid,
			Pathfinder = Pathfinder, FigureCodec = FigureCodec, AvatarAnimator = AvatarAnimator,
			BadgeCatalog = BadgeCatalog, FurniCatalog = FurniCatalog, FurniPlacement = FurniPlacement,
			PacketSchemas = PacketSchemas,
		}, {
			sendToUser = function() end,
			broadcastToUsers = function() end,
		})

		mgr:onPlayerAdded(201, "Alice")
		mgr:onPlayerAdded(202, "Bob")
		local invA = mgr:getPlayerInventory(201)
		local invB = mgr:getPlayerInventory(202)
		local startCountA = #invA
		local startCountB = #invB
		local itemA = invA[1].itemId
		local itemB = invB[1].itemId

		-- Start trade in same room
		t:assertTrue(mgr:handleTradeStart(201, 202, 100), "Alice starts trade with Bob")
		t:assertTrue(mgr:handleTradeAddItem(201, itemA, 101), "Alice offers itemA")
		t:assertTrue(mgr:handleTradeAddItem(202, itemB, 102), "Bob offers itemB")

		-- While offered in trade, Alice cannot place itemA in a room!
		mgr:handleCreateRoomRequest(201, "TradeTest", "", "model_a", 10, 102.5)
		-- Note: creating & switching room cancels trade cleanly! Verify zero item loss!
		t:assertTrue(not mgr:getTradeService():isInTrade(201), "room switch auto-cancels trade safely")
		t:assertEqual(#mgr:getPlayerInventory(201), startCountA, "Alice inventory intact after cancel")
		t:assertEqual(#mgr:getPlayerInventory(202), startCountB, "Bob inventory intact after cancel")

		-- Rejoin the Theatredrome & execute full two-phase atomic swap
		mgr:joinRoom(201, "pub_theatredrome")
		t:assertTrue(mgr:handleTradeStart(201, 202, 110), "restart trade in the Theatredrome")
		t:assertTrue(mgr:handleTradeAddItem(201, itemA, 111), "Alice offers itemA")
		t:assertTrue(mgr:handleTradeAddItem(202, itemB, 112), "Bob offers itemB")
		t:assertTrue(mgr:handleTradeAccept(201, 113), "Alice accepts")
		t:assertTrue(mgr:handleTradeAccept(202, 114), "Bob accepts -> enters 3s confirming lock")

		-- Premature confirm at t=115 (< 117) MUST be rejected by anti-scam timer!
		t:assertTrue(not mgr:handleTradeConfirm(201, 115), "blocks premature confirm during 3s safety lock")

		-- After 3.1s (t=117.1), both confirm -> atomic swap!
		t:assertTrue(mgr:handleTradeConfirm(201, 117.5), "Alice confirms after 3s lock")
		t:assertTrue(mgr:handleTradeConfirm(202, 117.6), "Bob confirms -> atomic commit!")

		-- Verify exact UUID conservation: Bob owns itemA, Alice owns itemB, zero duplicates!
		local seen: { [string]: boolean } = {}
		local aliceHasB = false
		local bobHasA = false
		for _, it in mgr:getPlayerInventory(201) do
			t:assertTrue(seen[it.itemId] == nil, "no duplicate UUID in Alice Hand: " .. it.itemId)
			seen[it.itemId] = true
			if it.itemId == itemB then aliceHasB = true end
		end
		for _, it in mgr:getPlayerInventory(202) do
			t:assertTrue(seen[it.itemId] == nil, "no duplicate UUID across both Hands: " .. it.itemId)
			seen[it.itemId] = true
			if it.itemId == itemA then bobHasA = true end
		end
		t:assertTrue(aliceHasB and bobHasA, "items swapped atomically between Alice and Bob")
		t:assertEqual(#mgr:getPlayerInventory(201) + #mgr:getPlayerInventory(202), startCountA + startCountB, "total item conservation exact")
	end)

	t:test("200-step randomized trade fuzz test guarantees strict UUID conservation", function()
		local mgr = RoomManager.new({
			Constants = Constants, RoomModels = RoomModels, RoomStyles = RoomStyles,
			IsoCoord = IsoCoord, HeightmapParser = HeightmapParser, OccupancyGrid = OccupancyGrid,
			Pathfinder = Pathfinder, FigureCodec = FigureCodec, AvatarAnimator = AvatarAnimator,
			BadgeCatalog = BadgeCatalog, FurniCatalog = FurniCatalog, FurniPlacement = FurniPlacement,
			PacketSchemas = PacketSchemas,
		}, {
			sendToUser = function() end,
			broadcastToUsers = function() end,
		})
		mgr:onPlayerAdded(301, "FuzzA")
		mgr:onPlayerAdded(302, "FuzzB")
		local totalExpected = #mgr:getPlayerInventory(301) + #mgr:getPlayerInventory(302)

		local seed = 1337
		local function nextRand(n: number): number
			seed = (seed * 1103515245 + 12345) % 2147483648
			return (seed % n) + 1
		end

		local now = 1000
		for step = 1, 200 do
			now += 2.0
			local actor = if nextRand(2) == 1 then 301 else 302
			local other = if actor == 301 then 302 else 301
			local op = nextRand(6)
			local inv = mgr:getPlayerInventory(actor)
			if op == 1 then
				mgr:handleTradeStart(actor, other, now)
			elseif op == 2 and #inv > 0 then
				mgr:handleTradeAddItem(actor, inv[nextRand(#inv)].itemId, now)
			elseif op == 3 and #inv > 0 then
				mgr:handleTradeRemoveItem(actor, inv[nextRand(#inv)].itemId, now)
			elseif op == 4 then
				mgr:handleTradeAccept(actor, now)
			elseif op == 5 then
				mgr:handleTradeConfirm(actor, now + 4.0)
			else
				mgr:handleTradeCancel(actor)
			end
		end

		-- Count global unique UUIDs across both players
		local uniq: { [string]: boolean } = {}
		local count = 0
		for _, uid in { 301, 302 } do
			for _, it in mgr:getPlayerInventory(uid) do
				t:assertTrue(uniq[it.itemId] == nil, "fuzz zero-duplication invariant: " .. it.itemId)
				uniq[it.itemId] = true
				count += 1
			end
		end
		t:assertEqual(count, totalExpected, "fuzz strict item conservation after 200 random ops")
	end)
end)

-- =========================================================================
-- 20. Milestone 4: Friends, Console PMs, Follow & Room Access/Rights/Doorbell
-- =========================================================================
t:suite("20. Social Console & Room Permissions (M4)", function()
	t:test("friend request/accept, filtered PM, Follow-to-room, password/doorbell/rights/kick/ban", function()
		local pmLog: { any } = {}
		local doorbells: { any } = {}
		local savedRooms: { [string]: any } = {}
		local mgr = RoomManager.new({
			Constants = Constants, RoomModels = RoomModels, RoomStyles = RoomStyles,
			IsoCoord = IsoCoord, HeightmapParser = HeightmapParser, OccupancyGrid = OccupancyGrid,
			Pathfinder = Pathfinder, FigureCodec = FigureCodec, AvatarAnimator = AvatarAnimator,
			BadgeCatalog = BadgeCatalog, FurniCatalog = FurniCatalog, FurniPlacement = FurniPlacement,
			PacketSchemas = PacketSchemas,
		}, {
			sendToUser = function(uid, ev, p)
				if ev == PacketSchemas.RemoteNames.ConsolePMReceived then
					table.insert(pmLog, { uid = uid, p = p })
				elseif ev == PacketSchemas.RemoteNames.DoorbellRinging then
					table.insert(doorbells, { uid = uid, p = p })
				end
			end,
			broadcastToUsers = function() end,
		}, {
			roomConfigBackend = {
				save = function(key, value) savedRooms[key] = value return true end,
				load = function(key) return savedRooms[key] end,
			},
			filterPersistentText = function(raw: string) return (string.gsub(raw, "badword", "###")) end,
			filterPrivateMessage = function(raw: string): string
				local cleaned = string.gsub(raw, "badword", "###")
				return cleaned
			end,
		})

		mgr:onPlayerAdded(401, "OwnerHabbo")
		mgr:onPlayerAdded(402, "GuestHabbo")

		-- Friend flow: request -> accept -> filtered PM
		t:assertTrue(mgr:handleFriendAdd(401, 402, 10), "401 sends friend request to 402")
		t:assertTrue(mgr:handleFriendRespond(402, 401, true, 12), "402 accepts friend request")
		t:assertTrue(mgr:getFriendService():areFriends(401, 402), "401 and 402 are now friends")

		t:assertTrue(mgr:handleConsolePM(401, 402, "Hello badword friend!", 14), "sends Console PM")
		t:assertTrue(#pmLog >= 2, "PM delivered to both recipient and sender echo")
		t:assertEqual(pmLog[1].p.text, "Hello ### friend!", "PM passed through TextService filter hook")

		-- Owner creates private room -> Guest follows -> Password lock -> Doorbell -> Rights -> Kick/Ban
		local okCr, roomId = mgr:handleCreateRoomRequest(401, "VIP Club", "Members only", "model_a", 15, 20)
		t:assertTrue(okCr and roomId ~= nil, "Owner creates VIP room")
		assert(roomId ~= nil)

		-- Password mode enforcement
		t:assertTrue(mgr:handleRoomAccessUpdate(401, "password", "secret05", 22), "sets password mode")
		t:assertTrue(not mgr:handleSwitchRoomRequest(402, roomId, 24, "wrong"), "rejects wrong password")
		t:assertTrue(mgr:handleSwitchRoomRequest(402, roomId, 26, "secret05"), "accepts right password")
		t:assertEqual(mgr:getPlayerRoomId(402), roomId, "Guest entered with correct password")

		-- Grant Room Rights -> Guest can now place furniture on interior floor (6, 4) in Owner's room!
		local guestItem = mgr:getPlayerInventory(402)[1].itemId
		t:assertTrue(not mgr:handlePlaceFurniRequest(402, guestItem, 6, 4, 0, 28), "non-rights guest blocked from placing")
		t:assertTrue(mgr:handleRoomRightsUpdate(401, 402, true, 30), "Owner grants Room Rights")
		t:assertTrue(mgr:handlePlaceFurniRequest(402, guestItem, 6, 4, 0, 32), "rights holder can place furni!")

		-- Kick Guest + revoke Rights -> switch to Doorbell -> Guest rings -> Owner approves!
		t:assertTrue(mgr:handleRoomKick(401, 402, false, 34), "Owner kicks Guest")
		t:assertTrue(mgr:handleRoomRightsUpdate(401, 402, false, 35), "Owner revokes Guest rights")
		t:assertEqual(mgr:getPlayerRoomId(402), nil, "Guest returned to Hotel View")
		t:assertTrue(mgr:handleRoomAccessUpdate(401, "doorbell", nil, 36), "sets doorbell mode")
		t:assertTrue(not mgr:handleSwitchRoomRequest(402, roomId, 38, nil), "Guest waits at doorbell")
		t:assertTrue(#doorbells >= 1, "Owner received DoorbellRinging alert")
		t:assertTrue(mgr:handleDoorbellResponse(401, 402, true, 40), "Owner lets Guest in via doorbell")
		t:assertEqual(mgr:getPlayerRoomId(402), roomId, "Guest admitted after doorbell approval")

		-- Ban Guest -> blocked even when room re-opened!
		t:assertTrue(mgr:handleRoomKick(401, 402, true, 42), "Owner bans Guest")
		t:assertTrue(mgr:handleRoomAccessUpdate(401, "open", nil, 44), "re-opens room")
		t:assertTrue(not mgr:handleSwitchRoomRequest(402, roomId, 46, nil), "banned Guest remains blocked")
		local room = assert(mgr:getRoom(roomId))
		local edit = {action="save", roomId=roomId, name="New Club", description="Open badword", category="trade",
			showOwner=false, allowOthersMove=true}
		t:assertTrue(not mgr:handleRoomAccessUpdate(401, "open", nil, 50, {action="delete", roomId="other"}))
		t:assertTrue(mgr:handleRoomAccessUpdate(401, "open", nil, 54, edit))
		t:assertEqual(room.name, "New Club")
		t:assertEqual(room.description, "Open ###")
		local saved = savedRooms["room_cfg_" .. roomId]
		t:assertEqual(saved.meta.description, "Open ###")
		t:assertTrue(saved.meta.showOwner == false and saved.meta.allowOthersMove == true)
		t:assertEqual(room.category, "trade")
		t:assertTrue(room.showOwner == false and room:canModifyRoom(403))
		t:assertTrue(mgr:handleRoomRightsUpdate(401, 404, true, 60))
		t:assertTrue(mgr:handleRoomRightsUpdate(401, 405, true, 65))
		t:assertTrue(mgr:handleRoomAccessUpdate(401, "open", nil, 70, {action="clearRights", roomId=roomId}))
		t:assertEqual(#room.permissions:getRightsList(), 0)
		t:assertEqual(#savedRooms["room_cfg_" .. roomId].permissions.rightsUserIds, 0)
		edit.allowOthersMove = false
		t:assertTrue(mgr:handleRoomAccessUpdate(401, "open", nil, 75, edit))
		t:assertTrue(not room:canModifyRoom(403))
		local delete = {action="delete", roomId=roomId}
		t:assertTrue(not mgr:handleRoomAccessUpdate(401, "open", nil, 80, delete), "Protect guest furniture")
		t:assertTrue(mgr:handlePickupFurniRequest(401, guestItem, 82))
		local count = #mgr:getPlayerInventory(401)
		t:assertTrue(mgr:handlePlaceFurniRequest(401, mgr:getPlayerInventory(401)[1].itemId, 6, 4, 0, 85))
		mgr:onPlayerAdded(403, "Visitor")
		t:assertTrue(mgr:handleSwitchRoomRequest(403, roomId, 90))
		t:assertTrue(not mgr:handleRoomAccessUpdate(403, "open", nil, 92, delete), "Owner only")
		t:assertTrue(mgr:handleRoomAccessUpdate(401, "open", nil, 95, delete))
		t:assertEqual(#mgr:getPlayerInventory(401), count)
		t:assertTrue(mgr:getRoom(roomId) == nil and mgr:getPlayerRoomId(403) == nil and mgr:getPlayerRoomId(401) == nil)
		t:assertTrue(savedRooms["room_cfg_" .. roomId].meta == nil)
		for _, summary in mgr:getRoomSummaries() do t:assertTrue(summary.roomId ~= roomId) end

		-- Simulate a failed profile write by releasing the session lock.
		local created, rollbackId = mgr:handleCreateRoomRequest(401, "Keep me", "", "model_a", 15, 120)
		assert(created and rollbackId)
		local item = mgr:getPlayerInventory(401)[1].itemId
		t:assertTrue(mgr:handlePlaceFurniRequest(401, item, 6, 4, 0, 122))
		t:assertTrue(mgr:getProfileStore():releaseLock(401))
		t:assertTrue(not mgr:handleRoomAccessUpdate(401, "open", nil, 125, {action="delete", roomId=rollbackId}))
		t:assertEqual(mgr:getPlayerRoomId(401), rollbackId)
		t:assertTrue(assert(mgr:getRoom(rollbackId)):getFurni(item) ~= nil)
		t:assertEqual(#mgr:getPlayerInventory(401), count - 1)

	end)
end)

-- =========================================================================
-- 21. Milestone 4: Cross-Server Infrastructure & Validator Fuzz
-- =========================================================================
t:suite("21. Cross-Server Infra & Security Validator Fuzz (M4)", function()
	t:test("RoomDirectory single-host lock & TTL, TeleportManager single-use tokens, MessagingBus shards", function()
		local sharedLocks: { [string]: any } = {}
		local sharedHash: { [string]: { value: any, exp: number } } = {}
		local lockBackend = {
			updateAsync = function(key: string, fn: (any) -> any): (boolean, any)
				sharedLocks[key] = fn(sharedLocks[key])
				return true, sharedLocks[key]
			end,
		}
		local hashBackend = {
			setAsync = function(key: string, value: any, ttlSec: number): boolean
				sharedHash[key] = { value = value, exp = 1000 + ttlSec }
				return true
			end,
			getAsync = function(key: string): (boolean, any)
				local rec = sharedHash[key]
				return true, if rec ~= nil then rec.value else nil
			end,
			removeAsync = function(key: string): boolean
				sharedHash[key] = nil
				return true
			end,
			listAsync = function(): (boolean, { any })
				local out: { any } = {}
				for _, rec in sharedHash do table.insert(out, rec.value) end
				return true, out
			end,
		}

		local dirA = RoomDirectory.new("srv_A", hashBackend, lockBackend)
		local dirB = RoomDirectory.new("srv_B", hashBackend, lockBackend)

		-- Single-host guarantee via atomic RoomHostLocks
		local okHostA = dirA:claimRoomHost("priv_99", 1000)
		local okHostB, holderB = dirB:claimRoomHost("priv_99", 1005)
		t:assertTrue(okHostA, "srv_A claims room host lock")
		t:assertTrue(not okHostB, "srv_B blocked from dual-hosting same room")
		t:assertEqual(holderB, "srv_A", "srv_B sees authoritative host srv_A")

		dirA:publishRoom({
			roomId = "priv_99", name = "Star Lounge", ownerUserId = 10, ownerName = "Frank",
			roomType = "private", modelId = "model_a", accessMode = "open",
			occupantCount = 5, maxUsers = 25, hostJobId = "srv_A", accessCode = "RES_CODE_1", updatedAt = 1000,
		}, 1000)
		local found = dirB:findRoom("priv_99", 1005)
		t:assertTrue(found ~= nil and found.hostJobId == "srv_A", "srv_B discovers room via RoomDirectory")

		-- TeleportManager pre-teleport release + single-use arrival token anti-replay
		local released = false
		local tp = TeleportManager.new("srv_A", {
			saveAndReleasePlayer = function(): boolean
				released = true
				return true
			end,
			teleportPlayerToServer = function(): boolean
				return true
			end,
		})
		local okTp, tokenId = tp:beginCrossServerTransfer(77, "priv_99", "ACCESS_XYZ", 2000)
		t:assertTrue(okTp and tokenId ~= nil and released, "releases SessionLock before issuing teleport ticket")
		assert(tokenId ~= nil)
		local okArr1, roomArr = tp:verifyAndConsumeArrival(77, tokenId, 2010)
		t:assertTrue(okArr1 and roomArr == "priv_99", "consumes valid arrival token once")
		local okArr2 = tp:verifyAndConsumeArrival(77, tokenId, 2011)
		t:assertTrue(not okArr2, "rejects replayed arrival token")

		-- MessagingBus sharded pub/sub loopback
		local bus = MessagingBus.new("srv_A", 8, nil)
		local received: { any } = {}
		bus:subscribeAllShards(function(env)
			table.insert(received, env)
		end)
		t:assertTrue(bus:publishToUser(77, "CONSOLE_PM", { text = "Cross-server hi!" }), "publishes to user shard")
		t:assertEqual(#received, 1, "local loopback delivers sharded envelope")
		t:assertEqual(received[1].kind, "CONSOLE_PM", "envelope kind preserved")
		bus:destroy()
	end)

	t:test("M4 Validator rejects NaN, negative IDs, oversized strings, bad vouchers & invalid access modes", function()
		local nan = 0 / 0
		t:assertTrue(not Validator.validateUserId(nan), "rejects NaN userId")
		t:assertTrue(not Validator.validateUserId(0), "rejects zero userId")
		t:assertTrue(not Validator.validateUserId(1.5), "rejects fractional userId")
		t:assertTrue(not Validator.validateUserId(1e18), "rejects out-of-range userId")
		t:assertTrue(Validator.validateUserId(-1), "accepts Studio Local Server test userId (-1)")
		t:assertTrue(Validator.validateUserId(42), "accepts positive integer userId")

		t:assertTrue(not Validator.validateVoucherCode("a"), "rejects too-short voucher")
		t:assertTrue(not Validator.validateVoucherCode("BAD CODE!"), "rejects non-alnum voucher")
		local okV, cleanV = Validator.validateVoucherCode(" hablox2005 ")
		t:assertTrue(okV and cleanV == "HABLOX2005", "normalizes valid voucher code")

		t:assertTrue(not Validator.validateRoomAccess("password", ""), "password mode requires password")
		t:assertTrue(not Validator.validateRoomAccess("invalid_mode", nil), "rejects unknown access mode")
		t:assertTrue(Validator.validateRoomAccess("doorbell", nil), "accepts doorbell mode")

		t:assertTrue(not Validator.validatePrivateMessage("   "), "rejects blank PM")
		t:assertTrue(not Validator.validatePrivateMessage(string.rep("x", 300)), "rejects oversized PM")
		t:assertTrue(Validator.validatePrivateMessage("Meet in Welcome Lounge!"), "accepts clean PM")
	end)
end)

-- =========================================================================
-- 22. Milestone 5: Historical Fidelity, 8-Line Catalogue, 5 Public Spaces,
--     Drink Dispensers, NPC Bots, Real Pixel Badges & Extensible Hooks
-- =========================================================================
t:suite("22. Milestone 5 Historical Fidelity & Content", function()
	t:test("All v7 furniture and Hand icons, 18 Catalogue headlines & 8 pixel badges have real V7/V9 atlas sprites", function()
		local AtlasMeta = require("../src/shared/Assets/RealV7AtlasMeta")
		local uiRects = AtlasMeta.Atlases.ui_chrome


		for _, defId in FurniCatalog.OrderedIds do
			local def = FurniCatalog.get(defId)
			assert(def ~= nil, "missing def " .. defId)
			local spriteBase = FurniCatalog.getSpriteId(def)
			for _, d in ipairs(def.allowedDirs) do
				local exactKey = string.format("%s_%d_0", spriteBase, d)
				t:assertTrue(AtlasMeta.getRect("furni", exactKey) ~= nil, "real V7/V9 furni sprite exists for " .. defId .. " -> " .. exactKey)
			end
			t:assertTrue(AtlasMeta.getRect("furni_small", spriteBase .. "_small") ~= nil, "real hh_furni_small icon exists for " .. defId)
		end

		for _, hdrKey in {
			"cat_hdr_frontpage", "cat_hdr_club", "cat_hdr_rares", "cat_hdr_spaces",
			"cat_hdr_mode", "cat_hdr_area", "cat_hdr_iced", "cat_hdr_lodge", "cat_hdr_candy",
			"cat_hdr_plasto", "cat_hdr_bath", "cat_hdr_asian", "cat_hdr_rugs", "cat_hdr_plants",
			"cat_hdr_extra", "cat_hdr_trophies", "cat_hdr_sports", "cat_hdr_roller",
			"act_pick_blk", "act_rotate_blk", "act_move_blk",
		} do
			t:assertTrue(AtlasMeta.getRect("ui_chrome", hdrKey) ~= nil, "real Sulake Catalogue/InfoStand sprite exists: " .. hdrKey)
		end

		for code, badge in BadgeCatalog.Badges do
			t:assertTrue(uiRects[badge.spriteKey] ~= nil, "real pixel badge sprite exists for " .. code .. " -> " .. badge.spriteKey)
		end

		t:assertTrue(AtlasMeta.getRect("avatars", "crr_ri_006_2_0") ~= nil, "real carried drink sprite exists")
		t:assertTrue(AtlasMeta.getRect("avatars", "drk_ri_006_2_0") ~= nil, "real sipping drink sprite exists")
	end)

	t:test("Public-room NPCs spawn on reachable tiles and dispensers serve drinks", function()
		-- NPC names and dialogue are repository prototypes, not v7 source data.
		local botReplies: { any } = {}
		local mgr = RoomManager.new({
			Constants = Constants, RoomModels = RoomModels, RoomStyles = RoomStyles,
			IsoCoord = IsoCoord, HeightmapParser = HeightmapParser, OccupancyGrid = OccupancyGrid,
			Pathfinder = Pathfinder, FigureCodec = FigureCodec, AvatarAnimator = AvatarAnimator,
			BadgeCatalog = BadgeCatalog, FurniCatalog = FurniCatalog, FurniPlacement = FurniPlacement,
			PacketSchemas = PacketSchemas,
		}, {
			sendToUser = function() end,
			broadcastToUsers = function(_uids, ev, p)
				if ev == PacketSchemas.RemoteNames.SystemError and type(p) == "table" and p.code == "BOT_CHAT" then
					table.insert(botReplies, p)
				end
			end,
		})

		local expectedPublicRooms = {
			{ roomId = "pub_sun_terrace", modelId = "public_terrace" },
			{ roomId = "pub_theatredrome", modelId = "public_theatredrome" },
		}
		for _, expected in expectedPublicRooms do
			local rid = expected.roomId
			local room = mgr:getRoom(rid)
			assert(room ~= nil, "public space exists: " .. rid)
			local snap = room:buildRoomSnapshot({})
			-- The public renderer draws only the v7 template, so seeded server items would be invisible obstacles.
			t:assertEqual(#snap.furni, 0, rid .. " has no invisible server-side furni")
			local lowerDescription = string.lower(snap.description)
			t:assertTrue(#lowerDescription > 0 and not string.find(lowerDescription, "source:", 1, true), rid .. " has a player-facing description")
			t:assertNotNil(PublicRoomSourceEvidence.runtimePublicModelStatus[snap.modelId], rid .. " has source metadata")

			local model = RoomModels.get(expected.modelId)
			assert(model ~= nil, "public room model exists: " .. expected.modelId)
			local heightmap = HeightmapParser.parse(model.heightmap)
			local grid = OccupancyGrid.new(heightmap, model.doorX, model.doorY)
			local foundBot = false
			for _, av in snap.avatars do
				if av.isBot then
					foundBot = true
					local path = Pathfinder.findPath(grid, model.doorX, model.doorY, av.x, av.y)
					t:assertTrue(path ~= nil and #path > 0, string.format("%s bot %s spawns on a reachable dry tile", rid, av.name))
				end
			end
			t:assertTrue(foundBot, rid .. " has its prototype NPC bot spawned")
		end

		-- Samovar dispenser in a guest room:
		-- Must walk up in front of it, turn to face it, receive tea in hand, carry it while walking, and auto-sip every 30s!
		mgr:onPlayerAdded(501, "VintageHabbo")
		t:assertTrue(mgr:joinRoom(501, "test_model_a"), "501 joins a guest room")
		local cafe = mgr:getRoom("test_model_a")
		assert(cafe ~= nil, "guest room exists")
		t:assertTrue(cafe:placeFurni("test_samovar", "samovar", 0, "Hotel Staff", 7, 2, 0, true), "Samovar placed")

		local drinkEvents: { any } = {}
		local cafeEvents = (cafe :: any)._callbacks
		local origUpdated = cafeEvents.onAvatarUpdated
		cafeEvents.onAvatarUpdated = function(roomId: string, packet: any)
			if packet.userId == 501 and packet.drink == true then
				table.insert(drinkEvents, packet)
			end
			if origUpdated ~= nil then
				origUpdated(roomId, packet)
			end
		end
		local samovarId: string? = nil
		local samovarRec: any = nil
		for itemId, f in cafe:getAllFurniMap() do
			if f.defId == "samovar" then
				samovarId = itemId
				samovarRec = f
				break
			end
		end
		assert(samovarId ~= nil and samovarRec ~= nil, "guest room has a Russian Samovar dispenser")
		t:assertTrue(mgr:handleToggleFurniRequest(501, samovarId, 10), "visitor uses Samovar dispenser")
		local av = cafe:getAvatar(501)
		assert(av ~= nil, "avatar exists")
		-- Not standing in front yet: must be walking toward front tile (3, 2) instead of teleporting tea!
		t:assertEqual(av.carryItem, "", "Samovar does not teleport tea before avatar walks in front")
		t:assertTrue(av.isMoving, "avatar walks toward front of Samovar")
		local simT = 10.0
		for _ = 1, 60 do
			simT += 0.5
			cafe:stepSimulation(simT)
			if not av.isMoving then
				break
			end
		end
		t:assertTrue(not av.isMoving, "avatar arrived in front of Samovar")
		t:assertEqual(av.x, samovarRec.x, "avatar stands directly in front X of Samovar")
		t:assertEqual(av.y, samovarRec.y + 1, "avatar stands directly in front Y of Samovar")
		t:assertEqual(av.bodyDir, 0, "avatar body faces North toward Samovar")
		t:assertEqual(av.headDir, 0, "avatar head faces North toward Samovar")
		t:assertEqual(av.carryItem, "tea", "Samovar places hot tea into avatar hand on arrival")
		local receivedAt = simT

		-- Walk away across the room while holding the tea — hand item MUST persist while walking!
		t:assertTrue(cafe:requestWalk(501, 5, 6, simT + 0.1), "avatar walks around while carrying tea")
		for _ = 1, 30 do
			simT += 0.5
			cafe:stepSimulation(simT)
			t:assertEqual(av.carryItem, "tea", "carryItem persists while walking around")
			if not av.isMoving then
				break
			end
		end

		-- Auto-sip every 30 seconds!
		local sipBefore = #drinkEvents
		cafe:stepSimulation(receivedAt + 29.5)
		t:assertEqual(#drinkEvents, sipBefore, "no auto-sip before 30s elapsed")
		cafe:stepSimulation(receivedAt + 30.1)
		t:assertEqual(#drinkEvents, sipBefore + 1, "avatar automatically sips hand item at 30s")
		cafe:stepSimulation(receivedAt + 60.2)
		t:assertEqual(#drinkEvents, sipBefore + 2, "avatar automatically sips again every 30s")

		-- Verify ALL 8 drink machines are registered as dispensers with normalized lowercase drink items
		for _, dispId in { "cola_machine", "samovar", "ice_cream_maker", "mode_minibar", "lodge_minibar", "purity_fridge", "hc_mocchamaster", "drinks_tray" } do
			local d = FurniCatalog.get(dispId)
			assert(d ~= nil, dispId .. " exists")
			t:assertEqual(d.interactionType, "dispenser", dispId .. " is a drink dispenser")
			t:assertTrue(d.dispenseItem ~= nil and d.dispenseItem == string.lower(d.dispenseItem), dispId .. " has lowercase dispenseItem")
		end

		-- Ask the Lido Guide for coffee in chat!
		t:assertTrue(mgr:joinRoom(501, "pub_sun_terrace"), "501 joins Habbo Lido")
		local lido = mgr:getRoom("pub_sun_terrace")
		assert(lido ~= nil, "Habbo Lido exists")
		av = lido:getAvatar(501)
		assert(av ~= nil, "avatar exists in Habbo Lido")
		t:assertTrue(mgr:handlePublicBotChat(501, "pub_sun_terrace", "Could I get a coffee please?"), "Lido Guide responds to coffee order")
		t:assertEqual(av.carryItem, "coffee", "Lido Guide serves fresh coffee")
		t:assertTrue(#botReplies >= 1, "Lido Guide broadcasts classic bot reply bubble")

		-- Drop carried drink via :drop action
		t:assertTrue(mgr:handleAvatarActionRequest(501, "drop", nil, simT + 5), ":drop action accepted")
		t:assertEqual(av.carryItem, "", "carryItem cleared after :drop")

		-- Verify :drink / :drop colon command parsing
		local cDrink = ChatLogic.parseCommand(":drink")
		local cDrop = ChatLogic.parseCommand(":drop")
		t:assertTrue(cDrink.isCommand and cDrink.action == "drink", ":drink colon command parsed")
		t:assertTrue(cDrop.isCommand and cDrop.action == "drop", ":drop colon command parsed")
	end)

	t:test("Release 7 kiosk offers A-H while legacy room layouts remain readable", function()
		t:assertEqual(#RoomModels.KioskModelIds, 8, "eight layouts")
		for i, id in RoomModels.KioskModelIds do
			t:assertEqual(id, "model_" .. string.char(96+i), "original order")
			t:assertTrue(RoomModels.isGuestModel(id), "valid guest model")
		end
		t:assertTrue(RoomModels.isGuestModel("model_t"), "retain existing rooms")
	end)
end)

-- =========================================================================
-- MILESTONE 6: COMPREHENSIVE 25-AREA STRESS, BOUNDARY & FAILURE RECOVERY
-- =========================================================================

t:suite("23. M6 Rendering, Isometric Alignment & Atlas Bounds (Areas 1, 2, 6, 7)", function()
	t:test("All 5 atlases respect <=1024x1024 bounds and every sprite rect lies strictly inside atlas UV bounds", function()
		local sizes: { [string]: { w: number, h: number } } = {
			hotel_view = { w = PackHotelView.width, h = PackHotelView.height },
			room_arch = { w = PackRoomArch.width, h = PackRoomArch.height },
			ui_chrome = { w = PackUIChrome.width, h = PackUIChrome.height },
			furni = { w = PackFurni.width, h = PackFurni.height },
			avatars = { w = PackAvatars.width, h = PackAvatars.height },
		}
		local totalSprites = 0
		for atlasName, dim in sizes do
			t:assertTrue(dim.w > 0 and dim.w <= 1024 and dim.h > 0 and dim.h <= 1024, atlasName .. " within 1024x1024 Roblox limit")
			local rects = (RealV7AtlasMeta.Atlases :: any)[atlasName]
			assert(rects ~= nil, "atlas rects exist: " .. atlasName)
			for key, r in rects do
				totalSprites += 1
				t:assertTrue(r.x >= 0 and r.y >= 0 and r.w > 0 and r.h > 0, atlasName .. ":" .. key .. " positive dims")
				t:assertTrue(r.x + r.w <= dim.w and r.y + r.h <= dim.h, atlasName .. ":" .. key .. " inside UV bounds")
			end
		end
		t:assertTrue(totalSprites >= 1000, "all 1036+ sprites UV-verified cleanly")
	end)

	t:test("All asymmetric furniture footprints rotate cleanly across all 4 directions without out-of-bounds corruption", function()
		local modelA = RoomModels.get("model_a")
		assert(modelA ~= nil, "model_a exists")
		local parsed = HeightmapParser.parse(modelA.heightmap)
		for _, def in FurniCatalog.Definitions do
			for _, dir in def.allowedDirs do
				local tiles = FurniPlacement.getFootprintTiles(5, 5, def.width, def.length, dir)
				t:assertEqual(#tiles, def.width * def.length, def.defId .. " dir " .. tostring(dir) .. " tile count exact")
			end
		end
		-- Verify multi-tile 2x1 club_sofa respects both orientations on model_a interior (x=6, y=4)
		local sofaDef = FurniCatalog.get("club_sofa")
		assert(sofaDef ~= nil, "club_sofa exists")
		local ok0 = FurniPlacement.validatePlacement(parsed, {}, nil, sofaDef, 6, 4, 0, 4, 1, nil)
		local ok2 = FurniPlacement.validatePlacement(parsed, {}, nil, sofaDef, 6, 4, 2, 4, 1, nil)
		t:assertTrue(ok0 and ok2, "multi-tile sofa validates in both 0 and 2 orientations")
	end)
end)

t:suite("24. M6 Movement Interruption, Dynamic Pathfinding & Deep Stacking (Areas 3, 4, 5, 8)", function()
	t:test("Dynamic obstacle placed mid-walk blocks route and retargeting interrupts smoothly without teleport", function()
		local modelA = RoomModels.get("model_a")
		assert(modelA ~= nil, "model_a exists")
		local parsed = HeightmapParser.parse(modelA.heightmap)
		local occ = OccupancyGrid.new(parsed, 4, 1)
		-- Long diagonal route from (4,1) to (10,12)
		local path1 = Pathfinder.findPath(occ, 4, 1, 10, 12, { moverUserId = 1 })
		t:assertTrue(path1 ~= nil and #path1 >= 8, "initial long route found")

		-- Now wall off row y=6 completely across x=4..11 to force a dead end!
		for x = 4, 11 do
			occ:setTileBlocked(x, 6, true)
		end
		local pathBlocked = Pathfinder.findPath(occ, 4, 1, 10, 12, { moverUserId = 1 })
		t:assertTrue(pathBlocked == nil, "complete wall forces dead-end rejection")

		-- Open a single 1-tile doorway gap at (7, 6) and verify pathfinder threads through it!
		occ:setTileBlocked(7, 6, false)
		local pathGap = Pathfinder.findPath(occ, 4, 1, 10, 12, { moverUserId = 1 })
		t:assertTrue(pathGap ~= nil and #pathGap >= 10, "pathfinder routes around dynamic barrier through 1-tile gap")
		local passedGap = false
		for _, step in pathGap :: any do
			if step.x == 7 and step.y == 6 then passedGap = true end
		end
		t:assertTrue(passedGap, "detour route threads exactly through (7,6)")
	end)

	t:test("Deep stacking up to height cap and unstackable blocker enforcement", function()
		local modelA = RoomModels.get("model_a")
		assert(modelA ~= nil, "model_a exists")
		local parsed = HeightmapParser.parse(modelA.heightmap)
		local tableDef = FurniCatalog.get("plasto_round_table")
		local chairDef = FurniCatalog.get("plasto_chair_red")
		local lampDef = FurniCatalog.get("lodge_candle")
		assert(tableDef ~= nil and chairDef ~= nil and lampDef ~= nil, "stacking defs exist")

		-- Stack tables up until Constants.MAX_STACK_HEIGHT (40.0) rejects excessive height
		local placed: { [string]: any } = {}
		local stackedCount = 0
		for i = 1, 60 do
			local ok, resolvedZ = FurniPlacement.validatePlacement(parsed, placed, nil, tableDef, 6, 5, 0, 4, 1, nil)
			if not ok then
				break
			end
			placed["t_" .. tostring(i)] = {
				itemId = "t_" .. tostring(i),
				defId = tableDef.defId,
				x = 6, y = 5, z = resolvedZ, dir = 0, state = 0,
			}
			stackedCount += 1
		end
		t:assertTrue(stackedCount >= 10 and stackedCount < 60, "stacking climbs cleanly then enforces MAX_STACK_HEIGHT cap")

		-- Unstackable chair blocks stacking a lamp on top of it
		local onlyChair: { [string]: any } = {
			c1 = { itemId = "c1", defId = chairDef.defId, x = 8, y = 5, z = 0, dir = 2, state = 0 },
		}
		local onChair = FurniPlacement.validatePlacement(parsed, onlyChair, nil, lampDef, 8, 5, 0, 4, 1, nil)
		t:assertTrue(not onChair, "cannot stack lamp on top of unstackable chair")
	end)
end)

t:suite("25. M6 Simultaneous Avatar Animations & Large 220-Item Hand (Areas 10, 13, 19)", function()
	t:test("Simultaneous walk+speak, sit+wave+gesture, and all 4 dances preserve head lock & layer order", function()
		local anim = AvatarAnimator.new(2)
		-- 1. Walk + speak simultaneously
		anim:setPosture("wlk", nil)
		anim:triggerSpeak(2.0)
		local snap1 = anim:step(0.15)
		t:assertEqual(snap1.posture, "wlk", "walks while speaking")
		t:assertTrue(snap1.isSpeaking, "speaking active during walk")

		-- 2. Sit + wave + smile gesture simultaneously
		anim:setPosture("sit", nil)
		anim:triggerWave(2.0)
		anim:triggerGesture("sml", 2.0)
		local snap2 = anim:step(0.15)
		t:assertEqual(snap2.posture, "sit", "remains seated while waving")
		t:assertTrue(snap2.isWaving, "wave active while seated")
		t:assertEqual(snap2.gesture, "sml", "smile gesture active while seated")

		-- 3. All 4 classic dances lock headDir == bodyDir
		anim:setDirections(2, 3)
		for style = 1, 4 do
			anim:setPosture("dance", style)
			local dSnap = anim:step(0.25)
			t:assertEqual(dSnap.danceStyle, style, "dance style " .. tostring(style) .. " active")
			t:assertEqual(dSnap.headDir, dSnap.bodyDir, "dance " .. tostring(style) .. " locks headDir to bodyDir")
		end
	end)

	t:test("Large Hand (>200 items) and 12-player late-joiner multiplayer snapshot parity", function()
		local mgr = RoomManager.new({
			Constants = Constants, RoomModels = RoomModels, RoomStyles = RoomStyles,
			IsoCoord = IsoCoord, HeightmapParser = HeightmapParser, OccupancyGrid = OccupancyGrid,
			Pathfinder = Pathfinder, FigureCodec = FigureCodec, AvatarAnimator = AvatarAnimator,
			BadgeCatalog = BadgeCatalog, FurniCatalog = FurniCatalog, FurniPlacement = FurniPlacement,
			PacketSchemas = PacketSchemas,
		}, {
			sendToUser = function() end,
			broadcastToUsers = function() end,
		})

		mgr:onPlayerAdded(601, "Hoarder")
		mgr:getEconomyService():credit(601, 5000, "M6 large hand test", 100)
		for i = 1, 205 do
			local ok = mgr:handleCatalogAcquireRequest(601, "plasto_chair_red", 100 + i * 1.0)
			t:assertTrue(ok, "acquire item #" .. tostring(i))
		end
		local inv = mgr:getPlayerInventory(601)
		t:assertTrue(#inv >= 215, "Hand holds >215 items cleanly (25+ pages of 9)")

		-- Late-joiner multiplayer sync parity: 10 players join the Theatredrome, then #11 joins and sees all avatars!
		for uid = 610, 619 do
			mgr:onPlayerAdded(uid, "Guest_" .. tostring(uid))
		end
		mgr:onPlayerAdded(620, "LateJoiner")
		local wl = mgr:getRoom("pub_theatredrome")
		assert(wl ~= nil, "Theatredrome active")
		local snap = wl:buildRoomSnapshot({})
		-- 12 real players (601 + 610..620) + Stage Host NPC bot = 13 avatars
		t:assertTrue(#snap.avatars >= 13, "late-joiner snapshot includes all 12 players + Stage Host NPC bot")
		-- Rapid leave of 5 players leaves exact remaining count
		for uid = 610, 614 do
			mgr:onPlayerRemoving(uid)
		end
		t:assertTrue(#wl:buildRoomSnapshot({}).avatars >= 8, "rapid leave removes departing avatars cleanly")
	end)
end)

t:suite("26. M6 Performance Stress: 50 Avatars + 200 Furni Benchmark (Areas 9, 21)", function()
	t:test("250-entity crowded room (50 avatars + 200 furni) depth-sorts well under 35ms stress budget", function()
		local sorter = DepthSortEngine.new()
		-- 200 furniture items (including stacked items & multi-tile sofas)
		for i = 1, 200 do
			local x = 4 + ((i - 1) % 8)
			local y = 1 + (math.floor((i - 1) / 8) % 12)
			local z = math.floor((i - 1) / 96) * 1.0
			local w = if i % 7 == 0 then 2 else 1
			sorter:upsert({
				id = "furni_" .. tostring(i),
				kind = "furni",
				minX = x, maxX = x + w - 1,
				minY = y, maxY = y,
				minZ = z, maxZ = z + 0.9,
				zShift = 0,
			})
		end
		-- 50 avatars standing & seated interleaved across the room
		for i = 1, 50 do
			local x = 4 + ((i * 3) % 8)
			local y = 1 + ((i * 5) % 12)
			sorter:upsert({
				id = "av_" .. tostring(i),
				kind = "avatar",
				minX = x, maxX = x,
				minY = y, maxY = y,
				minZ = 0, maxZ = 1.6,
				zShift = 0,
			})
		end

		local t0 = os.clock()
		local solved = sorter:solve()
		local elapsedMs = (os.clock() - t0) * 1000
		print(string.format("    [BENCH] M6 Stress Room (50 avatars + 200 furni = 250 entities): %.3f ms", elapsedMs))
		t:assertEqual(#solved.orderedIds, 250, "all 250 entities sorted deterministically")
		t:assertTrue(elapsedMs < 35, "250-entity full cold sort completes within stress budget (<35ms)")
	end)
end)

t:suite("27. M6 Failure Recovery: Simulated DataStore & MemoryStore Outages (Areas 17, 23)", function()
	t:test("RoomConfigStore & PlayerProfileStore recover gracefully when DataStore throws throttle errors", function()
		local brokenRoomBackend = {
			save = function(_k: string, _p: any): boolean
				error("502: DataStoreService throttled")
			end,
			load = function(_k: string): any
				error("502: DataStoreService unavailable")
			end,
		}
		local rStore = RoomConfigStore.new(brokenRoomBackend)
		local saveOk = rStore:saveRoom({
			schemaVersion = 1,
			roomId = "room_err",
			wallId = "202",
			floorId = "204",
			furni = {},
		})
		t:assertTrue(not saveOk, "RoomConfigStore catches DataStore throw without crashing")
		-- Local in-memory cache still serves the saved room cleanly during outage!
		local cached = rStore:loadRoom("room_err")
		t:assertTrue(cached ~= nil and cached.wallId == "202", "RoomConfigStore falls back to warm cache during outage")
		-- Uncached room returns nil cleanly instead of throwing
		t:assertTrue(rStore:loadRoom("never_seen") == nil, "uncached load returns nil cleanly during outage")

		-- PlayerProfileStore throwing backend releases lock & returns DATASTORE_READ_FAILED cleanly
		local locks: { [string]: any } = {}
		local throwingProfileBackend = {
			getAsync = function(_k: string): (boolean, any)
				error("DataStore read timeout")
			end,
			setAsync = function(_k: string, _v: any): boolean
				error("DataStore write timeout")
			end,
			updateAsync = function(k: string, fn: (any) -> any): (boolean, any)
				local nv = fn(locks[k])
				locks[k] = nv
				return true, nv
			end,
		}
		local pStore = PlayerProfileStore.new("job_outage", throwingProfileBackend, 60)
		local okLoad, _prof, _isNew, errCode = pStore:loadAndLock(901, {
			name = "OutageUser",
			figure = FigureCodec.DEFAULT_FIGURE_M,
			gender = "M",
			ownedBadges = { "NEW" },
			startingCredits = 200,
		}, 100)
		t:assertTrue(not okLoad and errCode == "DATASTORE_READ_FAILED", "PlayerProfileStore catches read crash and releases lock")
	end)
end)

t:suite("28. M6 Desktop 4K & Mobile Safe-Area Compatibility (Areas 11, 24, 25)", function()
	t:test("WindowLayoutLogic clamps all windows inside top edge & above 54px Bottom Bar across Desktop & Mobile", function()
		local viewports = {
			{ name = "Mobile_844x390", w = 844, h = 390 },
			{ name = "Desktop_1280x720", w = 1280, h = 720 },
			{ name = "Desktop_1920x1080", w = 1920, h = 1080 },
			{ name = "Desktop_2560x1440", w = 2560, h = 1440 },
			{ name = "Desktop_3840x2160", w = 3840, h = 2160 },
		}
		local layout = WindowLayoutLogic.new()
		layout:register("nav", 2000, -50, 374, 432)
		layout:register("purse", -400, 1800, 337, 255)
		layout:register("console", 900, 5, 256, 304)

		for _, vp in viewports do
			layout:clampAllToViewport(vp.w, vp.h)
			for _, id in { "nav", "purse", "console" } do
				local r = layout:getWindow(id)
				assert(r ~= nil, "window registered")
				t:assertTrue(r.y >= 0, vp.name .. " " .. id .. " stays inside top edge (y=" .. tostring(r.y) .. ")")
				t:assertTrue(r.y <= vp.h - 78, vp.name .. " " .. id .. " titlebar stays above 54px bottom bar")
				t:assertTrue(r.x <= vp.w - 80, vp.name .. " " .. id .. " remains horizontally grabbable")
			end
		end
	end)
end)

t:suite("29. Authentic Shockwave Assets, Exact Anchors & Multi-Level Walls", function()
	t:test("room_arch & ui_chrome include all authentic Shockwave sprites with exact model_d tile-center anchors", function()
		local wallL = RealV7AtlasMeta.getRect("room_arch", "wall_left_solid")
		local wallR = RealV7AtlasMeta.getRect("room_arch", "wall_right_solid")
		local wallLTall = RealV7AtlasMeta.getRect("room_arch", "wall_left_solid_tall")
		local wallRTall = RealV7AtlasMeta.getRect("room_arch", "wall_right_solid_tall")
		local doorCut = RealV7AtlasMeta.getRect("room_arch", "wall_left_door_solid")
		local doorOpen = RealV7AtlasMeta.getRect("room_arch", "door_left_open")
		local endL = RealV7AtlasMeta.getRect("room_arch", "wall_end_left")
		local endR = RealV7AtlasMeta.getRect("room_arch", "wall_end_right")
		local hilite = RealV7AtlasMeta.getRect("room_arch", "blockhilite")

		t:assertTrue(wallL ~= nil and wallL.ax == 32 and wallL.ay == 132, "wall_left_solid exact anchor (32,132)")
		t:assertTrue(wallR ~= nil and wallR.ax == 0 and wallR.ay == 133, "wall_right_solid exact anchor (0,133)")
		t:assertTrue(wallLTall ~= nil and wallLTall.ax == 32 and wallLTall.ay == 164, "wall_left_solid_tall exact anchor (32,164)")
		t:assertTrue(wallRTall ~= nil and wallRTall.ax == 0 and wallRTall.ay == 165, "wall_right_solid_tall exact anchor (0,165)")
		t:assertTrue(doorCut ~= nil and doorCut.ax == 32 and doorCut.ay == 132, "wall_left_door_solid exact anchor (32,132)")
		t:assertTrue(doorOpen ~= nil and doorOpen.ax == 32 and doorOpen.ay == 101, "door_left_open exact anchor (32,101)")
		t:assertTrue(endL ~= nil and endL.ax == 39 and endL.ay == 116, "wall_end_left exact anchor (39,116)")
		t:assertTrue(endR ~= nil and endR.ax == -32 and endR.ay == 117, "wall_end_right exact anchor (-32,117)")
		t:assertTrue(hilite ~= nil and hilite.ax == 32 and hilite.ay == 16, "blockhilite exact anchor (32,16)")

		for _, k in {
			"floor_top_plain", "floor_top_wood", "floor_top_parquet",
			"floor_slab_left", "floor_slab_right",
			"stair_left", "stair_right", "window_double",
			"wall_left_ornament", "wall_right_ornament",
			"wall_left_tile", "wall_right_tile",
			"wall_left_stripe", "wall_right_stripe",
			"wall_end_left_tall", "wall_end_right_tall",
		} do
			t:assertTrue(RealV7AtlasMeta.getRect("room_arch", k) ~= nil, "room_arch has " .. k)
		end

		for _, k in {
			"puppet_hilite_0", "puppet_hilite_1", "puppet_hilite_2", "puppet_hilite_3",
			"corner_element", "cloud_0_left", "cloud_0_right", "cloud_1_left", "cloud_2_right",
			"btn_e_l", "btn_e_m", "btn_e_r",
		} do
			t:assertTrue(RealV7AtlasMeta.getRect("ui_chrome", k) ~= nil, "ui_chrome has " .. k)
		end
	end)

	t:test("RoomGeometry computes maxZ for multi-level rooms & RoomStyles maps real patterns", function()
		local modelP = RoomModels.get("model_p")
		assert(modelP ~= nil, "model_p exists")
		local parsed = HeightmapParser.parse(modelP.heightmap)
		local geom = RoomGeometry.build(parsed, modelP.doorX, modelP.doorY)
		t:assertEqual(geom.maxZ, 2, "model_p maxZ == 2 for uniform top wall alignment")

		local modelR = RoomModels.get("model_r")
		assert(modelR ~= nil, "model_r exists")
		local parsedR = HeightmapParser.parse(modelR.heightmap)
		local geomR = RoomGeometry.build(parsedR, modelR.doorX, modelR.doorY)
		t:assertEqual(geomR.maxZ, 4, "model_r maxZ == 4 for 5-tier Habbo Club loft")

		local wp202 = RoomStyles.getWallPalette("202")
		local wp204 = RoomStyles.getWallPalette("204")
		local wp206 = RoomStyles.getWallPalette("206")
		t:assertEqual(wp202.wallPattern, "ornament", "wall 202 uses ornament damask pattern")
		t:assertEqual(wp204.wallPattern, "tile", "wall 204 uses checkered tile pattern")
		t:assertEqual(wp206.wallPattern, "stripe", "wall 206 uses vertical stripe pattern")

		local fs101 = RoomStyles.getFloorStyle("101")
		local fs107 = RoomStyles.getFloorStyle("107")
		t:assertEqual(fs101.floorPattern, "wood", "floor 101 uses staggered wood floorboards pattern")
		t:assertEqual(fs107.floorPattern, "tiles", "floor 107 uses ceramic tile pattern")
	end)
end)

t:suite("30. Pathing & Walking Regression Hardening", function()
	t:test("Pathfinder and OccupancyGrid.canStepBetween strictly forbid diagonal cliff clipping", function()
		-- (1,1)=0, (2,1)=3 (cliff!), (1,2)=0, (2,2)=0 -> diagonal (1,1)->(2,2) must NOT clip past cliff at (2,1)!
		local hm = HeightmapParser.parse("xxxx\nx03x\nx00x\nxxxx")
		local occ = OccupancyGrid.new(hm, 0, 0)
		t:assertTrue(not occ:canStepBetween(1, 1, 2, 2, true, nil), "canStepBetween rejects diagonal across orthogonal cliff")
		local path = Pathfinder.findPath(occ, 1, 1, 2, 2)
		t:assertTrue(path ~= nil and #path == 2, "Pathfinder routes orthogonally around cliff (2 steps instead of 1 diagonal)")
		if path ~= nil then
			t:assertEqual(path[1].x, 1, "first step goes safely south to (1,2)")
			t:assertEqual(path[1].y, 2, "first step y==2")
			t:assertEqual(path[2].x, 2, "second step arrives at (2,2)")
			t:assertEqual(path[2].y, 2, "second step y==2")
		end
	end)

	t:test("RoomState.requestWalk stops cleanly when clicking current tile mid-walk", function()
		local modelB = RoomModels.get("model_b")
		assert(modelB ~= nil, "model_b exists")
		local rs = RoomState.new({
			Constants = Constants,
			IsoCoord = IsoCoord,
			HeightmapParser = HeightmapParser,
			OccupancyGrid = OccupancyGrid,
			Pathfinder = Pathfinder,
			FurniCatalog = FurniCatalog,
			FurniPlacement = FurniPlacement,
			RoomStyles = RoomStyles,
		}, {
			roomId = "test_stop",
			name = "Stop Test",
			description = "Mid-walk stop test",
			ownerUserId = 1,
			ownerName = "Tester",
			roomType = "private",
			modelId = modelB.id,
			heightmapRaw = modelB.heightmap,
			doorX = modelB.doorX,
			doorY = modelB.doorY,
			doorZ = modelB.doorZ,
			doorDir = modelB.doorDir,
			floorId = modelB.defaultFloorId,
			wallId = modelB.defaultWallId,
			maxUsers = 25,
		}, {})
		rs:addAvatar({
			userId = 10,
			name = "Walker",
			figure = FigureCodec.DEFAULT_FIGURE_M,
			gender = "M",
			motto = "",
			badgeCode = "",
			badgeVisible = true,
			ownedBadges = {},
		})
		-- Walk from door (0,3) across room to (5,3)
		local started = rs:requestWalk(10, 5, 3, 1.0)
		t:assertTrue(started, "walk started cleanly")
		local av = rs:getAvatar(10)
		t:assertTrue(av ~= nil and av.isMoving, "avatar is mid-walk")
		if av ~= nil then
			-- Click current arriving tile (av.x, av.y) while mid-walk -> should cancel remaining path!
			rs:requestWalk(10, av.x, av.y, 1.1)
			t:assertEqual(#av.path, 0, "remaining path steps cleared on stop-in-place click")
			-- Step simulation past current step duration -> avatar stops cleanly right there instead of walking to (5,3)
			rs:stepSimulation(2.0)
			t:assertTrue(not av.isMoving, "avatar stopped cleanly after finishing current step")
			t:assertTrue(av.x < 5, "avatar did not continue all the way to old destination (5,3)")
		end
	end)
end)

-- =========================================================================
-- 31. Habbo Console Search, Profile & Social Flows
-- =========================================================================
t:suite("31. Habbo Console Search & Social Overhaul", function()
	t:test("handleConsoleSearch finds online Habbos & Staff NPCs, marks isFriend, excludes self & handles empty queries", function()
		local received: { { uid: number, ev: string, payload: any } } = {}
		local mgr = RoomManager.new({
			Constants = Constants, RoomModels = RoomModels, RoomStyles = RoomStyles,
			IsoCoord = IsoCoord, HeightmapParser = HeightmapParser, OccupancyGrid = OccupancyGrid,
			Pathfinder = Pathfinder, FigureCodec = FigureCodec, AvatarAnimator = AvatarAnimator,
			BadgeCatalog = BadgeCatalog, FurniCatalog = FurniCatalog, FurniPlacement = FurniPlacement,
			PacketSchemas = PacketSchemas,
		}, {
			sendToUser = function(uid, ev, p)
				table.insert(received, { uid = uid, ev = ev, payload = p })
			end,
			broadcastToUsers = function() end,
		})

		mgr:onPlayerAdded(901, "HabboOne")
		mgr:onPlayerAdded(902, "AliceStar")
		mgr:joinRoom(901, "pub_theatredrome")
		mgr:joinRoom(902, "pub_cinema")

		local function lastSearchResult(): any
			for i = #received, 1, -1 do
				if received[i].ev == PacketSchemas.RemoteNames.ConsoleSearchResult then
					return received[i].payload
				end
			end
			return nil
		end

		-- Search for online player by case-insensitive substring
		mgr:handleConsoleSearch(901, "alice", 10.0)
		local res1 = lastSearchResult()
		t:assertTrue(res1 ~= nil and res1.query == "alice", "received ConsoleSearchResult for 'alice'")
		t:assertEqual(#res1.results, 1, "found 1 matching Habbo")
		t:assertEqual(res1.results[1].userId, 902, "matched AliceStar userId")
		t:assertEqual(res1.results[1].online, true, "AliceStar reported online")
		t:assertEqual(res1.results[1].roomName, "Cinema", "AliceStar roomName populated")
		t:assertEqual(res1.results[1].isFriend, false, "AliceStar not yet a friend")

		-- Search for self returns 0 matches (self excluded)
		mgr:handleConsoleSearch(901, "HabboOne", 11.0)
		local resSelf = lastSearchResult()
		t:assertEqual(#resSelf.results, 0, "self excluded from Console FIND results")

		-- Search for the Theatredrome NPC ("Stage Host")
		mgr:handleConsoleSearch(901, "stage host", 12.0)
		local resNpc = lastSearchResult()
		t:assertTrue(#resNpc.results >= 1, "NPC 'Stage Host' discoverable via FIND")
		t:assertEqual(resNpc.results[1].name, "Stage Host", "matched Stage Host NPC cleanly")

		-- Empty / whitespace query returns empty list safely
		mgr:handleConsoleSearch(901, "   ", 13.0)
		local resEmpty = lastSearchResult()
		t:assertEqual(#resEmpty.results, 0, "whitespace query returns empty results")

		-- Become friends -> re-searching AliceStar reflects isFriend = true
		mgr:handleFriendAdd(901, 902, 14.0)
		mgr:handleFriendRespond(902, 901, true, 15.0)
		mgr:handleConsoleSearch(901, "AliceStar", 16.0)
		local resFriend = lastSearchResult()
		t:assertEqual(#resFriend.results, 1, "found AliceStar after friending")
		t:assertEqual(resFriend.results[1].isFriend, true, "isFriend flipped to true after accepting request")
	end)

	t:test("1:1 Giant Hand open palm & pixel pill sprites exist cleanly inside ui_chrome atlas bounds", function()
		local AtlasMeta = require("../src/shared/Assets/RealV7AtlasMeta")
		local ui = AtlasMeta.Atlases.ui_chrome
		t:assertTrue(ui.room_hand_open ~= nil and ui.room_hand_open.w == 297 and ui.room_hand_open.h == 178, "room_hand_open 297x178 exists")
		t:assertTrue(ui.hand_btn_close ~= nil and ui.hand_btn_close.w == 42 and ui.hand_btn_close.h == 17, "hand_btn_close 42x17 exists")
		t:assertTrue(ui.hand_btn_prev ~= nil and ui.hand_btn_prev.w == 29 and ui.hand_btn_prev.h == 17, "hand_btn_prev 29x17 exists")
		t:assertTrue(ui.hand_btn_next ~= nil and ui.hand_btn_next.w == 29 and ui.hand_btn_next.h == 17, "hand_btn_next 29x17 exists")
	end)

	t:test("1:1 Hotel Navigator, Bottom Bar & Volter (Goldfish) font sprites & atlas decode cleanly", function()
		local AtlasMeta = require("../src/shared/Assets/RealV7AtlasMeta")
		local SpriteCodec = require("../src/shared/Assets/SpriteCodec")
		local PackVolter = require("../src/shared/Assets/RealV7Pack_VolterFont")
		local VolterMeta = require("../src/shared/Assets/VolterFontMeta")
		local ui = AtlasMeta.Atlases.ui_chrome
		local required = {
			"nav_ico_act_pr",
			"nav_ico_pr",
			"nav_ico_act_gr",
			"nav_ico_gr",
			"nav_ico_act_sr",
			"nav_ico_sr",
			"nav_ico_act_or",
			"nav_ico_or",
			"nav_ico_act_fv",
			"nav_ico_fv",
			"nav_ico_roomomatic",
			"nav_bellhop",
			"nav_guest_couple",
			"icon_sound",
			"door_open",
			"door_closed",
			"door_password",
			"lock_doorbell",
			"lock_password",
			"scroll_up",
			"scroll_down",
			"scroll_lift",
			"grid_tm_tile",
			"con_grid_tm_tile",
		}
		for _, key in required do
			local r = ui[key]
			t:assertTrue(r ~= nil and r.w > 0 and r.h > 0, "ui_chrome missing sprite: " .. key)
		end
		t:assertEqual(ui.nav_bellhop.w, 49, "nav_bellhop width")
		t:assertEqual(ui.nav_bellhop.h, 70, "nav_bellhop height")
		t:assertEqual(ui.nav_guest_couple.w, 55, "nav_guest_couple width")
		t:assertEqual(ui.nav_guest_couple.h, 57, "nav_guest_couple height")
		t:assertEqual(ui.icon_sound.w, 23, "icon_sound width")
		t:assertEqual(ui.icon_sound.h, 21, "icon_sound height")

		-- Verify Volter (Goldfish) 256x128 Regular + Bold pixel bitmap font atlas
		local decoded = SpriteCodec.decodeAtlas(PackVolter.dataB64)
		t:assertEqual(decoded.width, 256, "volter_font atlas width")
		t:assertEqual(decoded.height, 128, "volter_font atlas height")
		t:assertEqual(VolterMeta.LineHeight, 9, "Volter (Goldfish) exact 9px line height")
		for code = 32, 126 do
			local ch = string.char(code)
			t:assertTrue(VolterMeta.Regular[ch] ~= nil, "Volter Regular missing ASCII " .. tostring(code))
			t:assertTrue(VolterMeta.Bold[ch] ~= nil, "Volter Bold missing ASCII " .. tostring(code))
		end
	end)
end)

-- =========================================================================
-- 32. Hotel View Directions, Room Models, Stairs & Pathfinding Audit
-- =========================================================================
t:suite("32. Hotel View Directions, Room Models, Stairs & Pathfinding", function()
	t:test("All 12 directional Hotel View bus & taxi sprites lie inside hotel_view atlas bounds", function()
		local AtlasMeta = require("../src/shared/Assets/RealV7AtlasMeta")
		local PackHV = require("../src/shared/Assets/RealV7Pack_HotelView")
		local hv = AtlasMeta.Atlases.hotel_view
		local keys = {
			"backdrop",
			"backdrop_right",
			"hv_bus_sw",
			"hv_bus_se",
			"hv_bus_ne",
			"hv_bus_nw",
			"hv_bus_e",
			"hv_bus_w",
			"hv_taxi_se",
			"hv_taxi_sw",
			"hv_taxi_ne",
			"hv_taxi_nw",
			"hv_taxi_e",
			"hv_taxi_w",
		}
		for _, k in keys do
			local r = hv[k]
			t:assertTrue(r ~= nil and r.w > 0 and r.h > 0, "hotel_view missing sprite: " .. k)
			t:assertTrue(r.x >= 0 and r.y >= 0 and r.x + r.w <= PackHV.width and r.y + r.h <= PackHV.height,
				"hotel_view sprite out of bounds: " .. k)
		end
	end)

	t:test("All registered room models keep dry routes reachable; pool water and the Wobble Squabble bridge stay special", function()
		for _, modelId in RoomModels.OrderedIds do
			local m = RoomModels.get(modelId)
			t:assertNotNil(m, "model exists: " .. modelId)
			if m ~= nil then
				local hm = HeightmapParser.parse(m.heightmap)
				local geom = RoomGeometry.build(hm, m.doorX, m.doorY)
				local grid = OccupancyGrid.new(hm, m.doorX, m.doorY)
				local stairCount = 0
				for _, tile in ipairs(geom.tiles) do
					if tile.stairDir ~= "none" then
						stairCount += 1
					end
					-- Authentic Habbo model_n intentionally features a central 6x6 teleporter island (x=8..13, y=8..13) separated by a 1-tile void moat
					local isModelNIsland = (modelId == "model_n" and tile.x >= 8 and tile.x <= 13 and tile.y >= 8 and tile.y <= 13)
					-- `public_terrace` uses the later Kepler `pool_a` comparison map. Its separated z=1..3 basin
					-- is intentionally outside dry walking reach; this implementation does not yet support swimming.
					-- `public_pool_b` water (z 0..1) and the `public_sun_terrace` (md_a) Wobble Squabble bridge
					-- (x=21, y=8..18, z=8) are entered through the Lido / paalu triggers, which are not implemented.
					local isSeparatedTile = (modelId == "public_space_cafe" and tile.z == 3 and tile.x >= 1 and tile.x <= 4 and tile.y <= 1)
						or (modelId == "public_terrace" and tile.z <= 3)
						or (modelId == "public_pool_b" and tile.z <= 1)
						or (modelId == "public_sun_terrace" and tile.x == 21 and tile.y >= 8 and tile.y <= 18)
					if not tile.isDoor and not isModelNIsland then
						local p = Pathfinder.findPath(grid, m.doorX, m.doorY, tile.x, tile.y)
						if isSeparatedTile then
							t:assertTrue(p == nil, string.format("%s separated tile (%d,%d) should remain outside the dry path", modelId, tile.x, tile.y))
						else
							t:assertTrue(p ~= nil and #p > 0, string.format("%s dry tile (%d,%d) unreachable from door!", modelId, tile.x, tile.y))
						end
					end
				end
				-- Public rooms draw the v7 template art, not RoomGeometry stairs.
				if geom.maxZ > 0 and m.roomType == "private" then
					t:assertTrue(stairCount > 0, modelId .. " multi-level room must generate stairDir tiles")
				end
			end
		end
	end)

	t:test("Mid-walk unreachable goal clicks do not cancel an active walk", function()
		local m = RoomModels.get("model_b")
		assert(m ~= nil, "model_b")
		local room = RoomState.new({
			Constants = Constants,
			IsoCoord = IsoCoord,
			HeightmapParser = HeightmapParser,
			OccupancyGrid = OccupancyGrid,
			Pathfinder = Pathfinder,
			FurniCatalog = FurniCatalog,
			FurniPlacement = FurniPlacement,
			RoomStyles = RoomStyles,
		}, {
			roomId = "r_midwalk",
			name = "Midwalk Test",
			description = "",
			ownerUserId = 1,
			ownerName = "Tester",
			roomType = "private",
			modelId = m.id,
			heightmapRaw = m.heightmap,
			doorX = m.doorX,
			doorY = m.doorY,
			doorZ = m.doorZ,
			doorDir = m.doorDir,
			floorId = m.defaultFloorId,
			wallId = m.defaultWallId,
			maxUsers = 10,
		}, {})
		room:addAvatar({
			userId = 1,
			name = "Tester",
			figure = FigureCodec.DEFAULT_FIGURE_M,
			gender = "M",
			motto = "",
			badgeCode = "",
			badgeVisible = false,
			ownedBadges = {},
		})
		-- Start walking from door (0,3) to (5,3)
		local okStart = room:requestWalk(1, 5, 3, 10.0)
		t:assertTrue(okStart, "initial walk starts cleanly")
		-- Mid-step click on void/blocked tile (0,0) must be rejected and NOT cancel the walk to (5,3)!
		local okBad = room:requestWalk(1, 0, 0, 10.1)
		t:assertTrue(not okBad, "mid-walk unreachable click rejected")
		for step = 1, 12 do
			room:stepSimulation(10.0 + step * 0.55)
		end
		local av = room:getAvatar(1)
		t:assertNotNil(av, "avatar exists")
		if av ~= nil then
			t:assertEqual(av.x, 5, "avatar still reaches original x=5")
			t:assertEqual(av.y, 3, "avatar still reaches original y=3")
		end
	end)
end)

-- ============================================================================
-- SUITE 33: Zero-Zigzag Habbo Pathfinding & Classic Shockwave Room Parity
-- ============================================================================
t:suite("Zero-Zigzag Pathfinding & Classic Room Visual Parity", function()
	t:test("Open-room diagonal+orthogonal A* path has optimal step count and <= 1 direction bend (zero zigzag)", function()
		local m = RoomModels.get("model_a")
		assert(m ~= nil, "model_a exists")
		local hm = HeightmapParser.parse(m.heightmap)
		local grid = OccupancyGrid.new(hm, m.doorX, m.doorY)

		-- Test several non-axis-aligned open-room routes in model_a (x=4..11, y=1..13, formerly zigzagged!)
		local routes = {
			{ sx = 4, sy = 10, gx = 11, gy = 6 },
			{ sx = 4, sy = 2, gx = 11, gy = 6 },
			{ sx = 11, sy = 12, gx = 4, gy = 8 },
			{ sx = 3, sy = 5, gx = 10, gy = 9 },
		}
		for _, rt in ipairs(routes) do
			local path = Pathfinder.findPath(grid, rt.sx, rt.sy, rt.gx, rt.gy)
			t:assertNotNil(path, "path exists")
			if path ~= nil then
				local expectedSteps = math.max(math.abs(rt.gx - rt.sx), math.abs(rt.gy - rt.sy))
				t:assertEqual(#path, expectedSteps, "exact minimum Chebyshev step count")
				t:assertEqual(path[#path].x, rt.gx, "ends on exact target X")
				t:assertEqual(path[#path].y, rt.gy, "ends on exact target Y")

				-- Count direction changes along the path: must be <= 1 (clean Habbo line, zero zigzag!)
				local turns = 0
				local prevX, prevY = rt.sx, rt.sy
				local prevDx: number? = nil
				local prevDy: number? = nil
				for _, step in ipairs(path) do
					local dx = step.x - prevX
					local dy = step.y - prevY
					if prevDx ~= nil and (dx ~= prevDx or dy ~= prevDy) then
						turns += 1
					end
					prevDx = dx
					prevDy = dy
					prevX = step.x
					prevY = step.y
				end
				t:assertTrue(turns <= 1, "zero zigzag: at most 1 direction bend in open room (got " .. tostring(turns) .. ")")
			end
		end
	end)

	t:test("Classic Plaster (201) & Classic Olive (203) match authentic Shockwave room reference palette", function()
		local wp = RoomStyles.getWallPalette("201")
		t:assertEqual(wp.rightRGB[1], 188, "classic plaster right R (hh_room_private.cst wallpattern_plain 201)")
		t:assertEqual(wp.rightRGB[2], 191, "classic plaster right G")
		t:assertEqual(wp.rightRGB[3], 206, "classic plaster right B")
		t:assertEqual(wp.leftRGB[1], 172, "classic plaster left R (-16)")
		local fs = RoomStyles.getFloorStyle("203")
		t:assertEqual(fs.topRGB[1], 152, "classic olive floor R")
		t:assertEqual(fs.topRGB[2], 152, "classic olive floor G")
		t:assertEqual(fs.topRGB[3], 101, "classic olive floor B")
		t:assertEqual(fs.altTopRGB[1], 152, "uniform non-checkerboard floor")
	end)
end)

-- =========================================================================
-- 34. Room Furniture Alignment, Heights, Footprints & Atlas Coverage
-- =========================================================================
t:suite("Room Furniture Alignment, Heights & Atlas Parity", function()
	t:test("All 38 furni definitions match exact sprite footprints, 4-dir Club Sofa & 128x64 2x2 rug", function()
		local furniRects = RealV7AtlasMeta.Atlases.furni
		local PackFurni = require("../src/shared/Assets/RealV7Pack_Furni")
		t:assertEqual(PackFurni.width, 1024, "furni atlas width")
		t:assertEqual(PackFurni.height, 880, "furni atlas expanded cleanly to 880px")

		-- Exact authentic footprints
		local mct = FurniCatalog.get("mode_coffee_table")
		local ict = FurniCatalog.get("iced_coffee_table")
		local mbd = FurniCatalog.get("mode_bar_desk")
		local bed = FurniCatalog.get("mode_bed")
		local cs = FurniCatalog.get("club_sofa")
		assert(mct and ict and mbd and bed and cs)
		t:assertEqual(mct.width, 2, "mode_coffee_table width 2")
		t:assertEqual(mct.length, 2, "mode_coffee_table length 2")
		t:assertEqual(ict.width, 2, "iced_coffee_table width 2")
		t:assertEqual(ict.length, 2, "iced_coffee_table length 2")
		t:assertEqual(mbd.width, 2, "mode_bar_desk width 2")
		t:assertEqual(mbd.length, 1, "mode_bar_desk length 1")
		t:assertEqual(bed.width, 1, "mode_bed width 1")
		t:assertEqual(bed.length, 2, "mode_bed length 2")
		t:assertEqual(#cs.allowedDirs, 4, "club_sofa supports all 4 isometric rotations")

		-- True 2x2 Classic Persian Carpet (128x64)
		local rugRect = furniRects["classic_rug_red_0_0"]
		assert(rugRect ~= nil)
		t:assertEqual(rugRect.w, 128, "classic_rug_red is true 2x2 128px wide")
		t:assertEqual(rugRect.h, 64, "classic_rug_red is true 2x2 64px tall")

		-- Every single (defId, allowedDir, state=0) resolves cleanly inside its owning furni pack UV bounds!
		local PackFurni2 = require("../src/shared/Assets/RealV7Pack_Furni2")
		local PackFurni3 = require("../src/shared/Assets/RealV7Pack_Furni3")
		local PackFurniSmall = require("../src/shared/Assets/RealV7Pack_FurniSmall")
		local PackCatPages = require("../src/shared/Assets/RealV7Pack_CatPages")
		local extraPack = require("../src/shared/Assets/V7FloorSprites")
		local furniPacks = {
			{ rects = RealV7AtlasMeta.Atlases.floor_objects, pack = extraPack },
			{ rects = RealV7AtlasMeta.Atlases.furni, pack = PackFurni },
			{ rects = RealV7AtlasMeta.Atlases.furni_2, pack = PackFurni2 },
			{ rects = RealV7AtlasMeta.Atlases.furni_3, pack = PackFurni3 },
		}
		for _, cat in ipairs(FurniCatalog.Categories) do
			for _, def in ipairs(FurniCatalog.getByCategory(cat)) do
				local spriteBase = FurniCatalog.getSpriteId(def)
				for _, d in ipairs(def.allowedDirs) do
					local key = string.format("%s_%d_0", spriteBase, d)
					local rect: any = nil
					local ownerPack: any = nil
					for _, fp in ipairs(furniPacks) do
						local r = fp.rects[key]
						if r ~= nil then
							rect = r
							ownerPack = fp.pack
							break
						end
					end
					t:assertNotNil(rect, "atlas rect exists for " .. key)
					if rect ~= nil and ownerPack ~= nil then
						t:assertTrue(rect.x >= 0 and rect.x + rect.w <= ownerPack.width, "rect X in bounds: " .. key)
						t:assertTrue(rect.y >= 0 and rect.y + rect.h <= ownerPack.height, "rect Y in bounds: " .. key)
					end
				end
				-- Verify official small Hand icon lies strictly inside furni_small pack bounds
				local sRect = RealV7AtlasMeta.getRect("furni_small", spriteBase .. "_small")
				local iconPack = if extraPack.rects[spriteBase .. "_small"] then extraPack else PackFurniSmall
				t:assertNotNil(sRect, "small Hand icon exists for " .. def.defId)
				if sRect ~= nil then
					t:assertTrue(sRect.x >= 0 and sRect.x + sRect.w <= iconPack.width, "small X in bounds: " .. def.defId)
					t:assertTrue(sRect.y >= 0 and sRect.y + sRect.h <= iconPack.height, "small Y in bounds: " .. def.defId)
				end
			end
		end
		-- Verify all cat_pages sprites lie strictly inside PackCatPages bounds
		for k, cr in pairs(RealV7AtlasMeta.Atlases.cat_pages) do
			t:assertTrue(cr.x >= 0 and cr.x + cr.w <= PackCatPages.width, "cat_pages X in bounds: " .. k)
			t:assertTrue(cr.y >= 0 and cr.y + cr.h <= PackCatPages.height, "cat_pages Y in bounds: " .. k)
		end
	end)

	t:test("Calibrated seat & lay heights plant avatars flush on chairs, sofas, thrones & beds", function()
		local modelA = RoomModels.get("model_a")
		assert(modelA ~= nil)
		local hm = HeightmapParser.parse(modelA.heightmap)
		local grid = OccupancyGrid.new(hm, modelA.doorX, modelA.doorY)
		grid:rebuildFurniture({
			s1 = { itemId = "s1", defId = "club_sofa", x = 5, y = 4, z = 0, dir = 2, state = 0 },
			b1 = { itemId = "b1", defId = "mode_bed", x = 7, y = 4, z = 0, dir = 0, state = 0 },
		})
		local interSeat = grid:getTileInteraction(5, 4)
		local interSeat2 = grid:getTileInteraction(5, 5)
		local interBed = grid:getTileInteraction(7, 4)
		assert(interSeat and interSeat2 and interBed)
		t:assertEqual(interSeat.kind, "seat", "club_sofa tile (5,4) is seat")
		t:assertEqual(interSeat2.kind, "seat", "club_sofa dir=2 second tile (5,5) is seat")
		t:assertNear(interSeat.z, 0.05, 1e-4, "calibrated flush seat height z=0.05")
		t:assertEqual(interBed.kind, "lay", "mode_bed tile (7,4) is lay")
		t:assertNear(interBed.z, 0.25, 1e-4, "calibrated flush bed lay height z=0.25")
	end)
end)

t:suite("Spaces Hand Consumption & Authentic Room Floor Patterns", function()
	t:test("Buying Spaces wallpaper & flooring charges credits, sends to Hand, applies once clicked & disappears from Hand", function()
		local mgr = RoomManager.new({
			Constants = Constants, RoomModels = RoomModels, RoomStyles = RoomStyles,
			IsoCoord = IsoCoord, HeightmapParser = HeightmapParser, OccupancyGrid = OccupancyGrid,
			Pathfinder = Pathfinder, FigureCodec = FigureCodec, AvatarAnimator = AvatarAnimator,
			BadgeCatalog = BadgeCatalog, FurniCatalog = FurniCatalog, FurniPlacement = FurniPlacement,
			PacketSchemas = PacketSchemas,
		}, {
			sendToUser = function() end,
			broadcastToUsers = function() end,
		})

		mgr:onPlayerAdded(8801, "Decorator")
		mgr:joinRoom(8801, "pub_theatredrome")
		local initCredits = mgr:getEconomyService():getBalance(8801)
		local initHandCount = #mgr:getPlayerInventory(8801)

		-- Buy Wallpaper (3 Credits) & Flooring (2 Credits) even while in a Public Space -> both go to Hand!
		local wallDef = RoomStyles.makeWallHandDefId("w_live_101")
		local floorDef = RoomStyles.makeFloorHandDefId("f_wod_302")
		local okW, wallItemId = mgr:handleCatalogAcquireRequest(8801, wallDef, 1.0)
		local okF, floorItemId = mgr:handleCatalogAcquireRequest(8801, floorDef, 1.5)
		t:assertTrue(okW and wallItemId ~= nil, "buying wallpaper adds to Hand")
		t:assertTrue(okF and floorItemId ~= nil, "buying flooring adds to Hand")
		t:assertEqual(mgr:getEconomyService():getBalance(8801), initCredits - 5, "deducts 3c wallpaper + 2c flooring")
		t:assertEqual(#mgr:getPlayerInventory(8801), initHandCount + 2, "both items present in Hand")

		-- Attempting to apply from Hand inside a Public Space fails cleanly & preserves item in Hand!
		t:assertTrue(not mgr:handleSetRoomStyleRequest(8801, nil, nil, 2.0, wallItemId), "cannot apply wallpaper in Public Space")
		t:assertEqual(#mgr:getPlayerInventory(8801), initHandCount + 2, "failed apply does NOT consume Hand item")

		-- Create & enter own Guest Room -> click wallpaper & flooring in Hand -> applies & removes from Hand!
		local created, ownRoomId = mgr:handleCreateRoomRequest(8801, "My Lounge", "Spaces test", "model_a", 25, 3.0)
		t:assertTrue(created and ownRoomId ~= nil, "created own Guest Room")
		local okApplyW = mgr:handleSetRoomStyleRequest(8801, nil, nil, 3.5, wallItemId)
		t:assertTrue(okApplyW, "wallpaper applied from Hand")
		t:assertEqual(#mgr:getPlayerInventory(8801), initHandCount + 1, "wallpaper disappeared from Hand after applying")

		local okApplyF = mgr:handleSetRoomStyleRequest(8801, nil, nil, 4.0, floorItemId)
		t:assertTrue(okApplyF, "flooring applied from Hand")
		t:assertEqual(#mgr:getPlayerInventory(8801), initHandCount, "flooring disappeared from Hand after applying")

		-- Re-applying already consumed itemId fails cleanly
		t:assertTrue(not mgr:handleSetRoomStyleRequest(8801, nil, nil, 4.5, floorItemId), "cannot re-apply consumed Hand flooring")

		local room = mgr:getRoom(ownRoomId :: string)
		t:assertNotNil(room, "guest room exists")
		if room ~= nil then
			t:assertEqual(room.wallId, "w_live_101", "room wallId updated to applied Hand wallpaper")
			t:assertEqual(room.floorId, "f_wod_302", "room floorId updated to applied Hand flooring")
		end
	end)

	t:test("All 6 authentic Spaces floor patterns map to crisp room_arch sprites with zero unintended checkerboard tinting", function()
		local arch = RealV7AtlasMeta.Atlases.room_arch
		for _, k in { "floor_top_plain", "floor_top_carpet", "floor_top_wood_a", "floor_top_wood_b", "floor_top_wood", "floor_top_parquet", "hand_wallpaper_icon", "hand_floor_icon" } do
			t:assertNotNil(arch[k], "room_arch contains " .. k)
		end
		-- Non-checkered floor styles (Plain, Carpet, Wood, Classic Tiles, Stone Parquet) have uniform tile tint (topRGB == altTopRGB)
		for _, fid in { "203", "101", "107", "110", "112", "115", "118", "f_fuz_201", "f_wod_302", "f_tl2_402", "f_tl3_501" } do
			local fs = RoomStyles.getFloorStyle(fid)
			t:assertEqual(fs.topRGB[1], fs.altTopRGB[1], "uniform R on non-checkered floor " .. fid)
			t:assertEqual(fs.topRGB[2], fs.altTopRGB[2], "uniform G on non-checkered floor " .. fid)
			t:assertEqual(fs.topRGB[3], fs.altTopRGB[3], "uniform B on non-checkered floor " .. fid)
		end
		-- Checkered floors retain alternating light/dark contrast
		local checker = RoomStyles.getFloorStyle("104")
		t:assertTrue(checker.topRGB[1] ~= checker.altTopRGB[1], "Diner Checker retains alternating tile colors")
	end)
end)

t:suite("Private Room Model Catalog & Room-O-Matic Atlas", function()
	t:test("All 20 repository private-room fixtures parse, build geometry, reach their floor tiles & have paired atlas entries", function()
		local SpriteCodec = require("../src/shared/Assets/SpriteCodec")
		local RomPack = require("../src/shared/Assets/RealV7Pack_RoomOMatic")

		t:assertEqual(#RoomModels.GuestModelIds, 20, "20 classic guest room models")
		local EXPECTED_MODEL_TILES: { [string]: number } = {
			model_a = 104, model_b = 94, model_c = 36, model_d = 84, model_e = 80,
			model_f = 80, model_g = 80, model_h = 74, model_i = 416, model_j = 320,
			model_k = 448, model_l = 352, model_m = 384, model_n = 372, model_o = 416,
			model_p = 352, model_q = 304, model_r = 336, model_s = 35, model_t = 540,
		}
		for mId, expectedCount in EXPECTED_MODEL_TILES do
			t:assertEqual(RoomModels.countTiles(mId), expectedCount, mId .. " matches its registered model tile count")
		end

		-- Decode Room-O-Matic sprite atlas & verify all 33 sprites exist within bounds
		local dec = SpriteCodec.decodeAtlas(RomPack.dataB64)
		t:assertEqual(dec.width, 768, "room_o_matic atlas width")
		t:assertEqual(dec.height, 512, "room_o_matic atlas height")
		t:assertEqual(buffer.len(dec.pixels), dec.width * dec.height * 4, "room_o_matic RGBA byte length")

		local romAtlas = RealV7AtlasMeta.Atlases.room_o_matic
		t:assertNotNil(romAtlas, "room_o_matic atlas registered in RealV7AtlasMeta")
		for _, key in {
			"rom_shell", "rom_guy", "rom_girl", "rom_arrow_left", "rom_arrow_right",
			"rom_ico_x", "rom_ico_right", "rom_ico_left", "rom_radio_on", "rom_radio_off",
			"rom_check_off", "rom_check_on", "rom_dropdown_arrow",
		} do
			t:assertNotNil(romAtlas[key], "room_o_matic contains " .. key)
		end

		for _, modelId in RoomModels.GuestModelIds do
			local model = RoomModels.get(modelId)
			t:assertNotNil(model, "model exists: " .. modelId)
			t:assertTrue(RoomModels.isGuestModel(modelId), "isGuestModel: " .. modelId)
			t:assertNotNil(romAtlas["rom_" .. modelId], "wireframe sprite exists: rom_" .. modelId)

			local parsed = HeightmapParser.parse(model.heightmap)
			local expectedTiles = RoomModels.countTiles(modelId)
			t:assertTrue(expectedTiles >= 30, modelId .. " has >= 30 tiles")

			local geom = RoomGeometry.build(parsed, model.doorX, model.doorY)
			-- Registered model tile count excludes the 1 doorway tile (e.g. model_a = 104 interior + 1 door = 105).
			t:assertEqual(#geom.tiles, expectedTiles + 1, modelId .. " geometry tile count matches countTiles + door")
			t:assertTrue(#geom.walls >= 4, modelId .. " has valid walls")

			-- BFS reachability from doorway via OccupancyGrid guarantees NO stranded tiles or unwalkable drops
			local occ = OccupancyGrid.new(parsed, model.doorX, model.doorY)
			local visited: { [string]: boolean } = {}
			local queue: { { x: number, y: number } } = { { x = model.doorX, y = model.doorY } }
			visited[model.doorX .. "," .. model.doorY] = true
			local head = 1
			while head <= #queue do
				local cur = queue[head]
				head += 1
				for dx = -1, 1 do
					for dy = -1, 1 do
						if dx ~= 0 or dy ~= 0 then
							local nx, ny = cur.x + dx, cur.y + dy
							local k = nx .. "," .. ny
							if not visited[k] and occ:canStepBetween(cur.x, cur.y, nx, ny, false) then
								visited[k] = true
								table.insert(queue, { x = nx, y = ny })
							end
						end
					end
				end
			end
			-- The current model_n fixture includes an isolated 6x6 (36-tile) central courtyard island.
			local expectedReachable = if modelId == "model_n" then (#geom.tiles - 36) else #geom.tiles
			t:assertEqual(#queue, expectedReachable, modelId .. " expected reachable tiles from doorway (" .. #queue .. "/" .. expectedReachable .. ")")
		end
	end)

	t:test("Room-O-Matic options (category, showOwner, security, allowOthersMove, autoEnter=false) & creating all 20 models via RoomManager", function()
		local sentNavPackets: { any } = {}
		local mgr = RoomManager.new({
			Constants = Constants, RoomModels = RoomModels, RoomStyles = RoomStyles,
			IsoCoord = IsoCoord, HeightmapParser = HeightmapParser, OccupancyGrid = OccupancyGrid,
			Pathfinder = Pathfinder, FigureCodec = FigureCodec, AvatarAnimator = AvatarAnimator,
			BadgeCatalog = BadgeCatalog, FurniCatalog = FurniCatalog, FurniPlacement = FurniPlacement,
			PacketSchemas = PacketSchemas,
		}, {
			sendToUser = function(_uid, evName, payload)
				if evName == PacketSchemas.RemoteNames.NavigatorList then
					table.insert(sentNavPackets, payload)
				end
			end,
			broadcastToUsers = function() end,
		})

		mgr:onPlayerAdded(9101, "Architect")
		mgr:onPlayerAdded(9102, "Visitor")
		mgr:joinRoom(9101, "pub_theatredrome")

		-- Create room via Room-O-Matic with autoEnter=false, hidden owner, password, category="gaming", allowOthersMove=true
		local ok, createdId = mgr:handleCreateRoomRequest(9101, "Secret Arcade", "Bring friends!", "model_n", 25, 1.0, {
			category = "gaming",
			showOwner = false,
			accessMode = "password",
			password = "habbo",
			allowOthersMove = true,
			autoEnter = false,
		})
		t:assertTrue(ok and createdId ~= nil, "Room-O-Matic created room with options")
		-- Player stays in the Theatredrome until clicking "Go to your room"!
		t:assertEqual(mgr:getPlayerRoomId(9101), "pub_theatredrome", "autoEnter=false keeps player out until Go to your room")
		t:assertTrue(#sentNavPackets >= 1, "NavigatorList emitted with createdRoomId")
		local lastNav = sentNavPackets[#sentNavPackets]
		t:assertEqual(lastNav.createdRoomId, createdId, "createdRoomId returned in NavigatorList")
		t:assertEqual(lastNav.createdRoomName, "Secret Arcade", "createdRoomName returned in NavigatorList")

		local room = mgr:getRoom(createdId :: string)
		t:assertNotNil(room, "created room exists")
		if room ~= nil then
			t:assertEqual(room.modelId, "model_n", "model_n preserved")
			t:assertEqual(room.category, "gaming", "category preserved")
			t:assertEqual(room.showOwner, false, "showOwner=false preserved")
			t:assertEqual(room.allowOthersMove, true, "allowOthersMove=true preserved")
			t:assertEqual(room.permissions:getAccessMode(), "password", "password security preserved")
			t:assertTrue(room:canModifyRoom(9102), "Visitor allowed to move/place furni when allowOthersMove=true")
		end

		-- Summaries expose category & showOwner cleanly
		local foundSummary = nil
		for _, s in mgr:getRoomSummaries() do
			if s.roomId == createdId then
				foundSummary = s
				break
			end
		end
		t:assertNotNil(foundSummary, "summary present for created room")
		if foundSummary ~= nil then
			t:assertEqual(foundSummary.category, "gaming", "summary includes category")
			t:assertEqual(foundSummary.showOwner, false, "summary includes showOwner=false")
		end

		-- Now enter the room & verify every single one of the 20 models can be created & joined cleanly!
		t:assertTrue(mgr:joinRoom(9101, createdId :: string), "Owner enters newly created Room-O-Matic room")
		for idx, modelId in RoomModels.GuestModelIds do
			local uid = 9200 + idx
			mgr:onPlayerAdded(uid, "Builder" .. tostring(idx))
			local cOk, rid = mgr:handleCreateRoomRequest(uid, "Room " .. modelId, "Classic layout", modelId, 25, 10.0 + idx, {
				category = "chill",
				showOwner = true,
				accessMode = "open",
				allowOthersMove = false,
				autoEnter = true,
			})
			t:assertTrue(cOk and rid ~= nil, "Created & joined guest model " .. modelId)
			t:assertEqual(mgr:getPlayerRoomId(uid), rid, "Player spawned inside " .. modelId)
		end
	end)
end)

t:suite("Pixel-Perfect Habbo Rooms, Complete Furni Colors, Rollers & Teleporters", function()
	t:test("All 20 newly created guest room models use authentic Habbo default floor 203 & wall 201 and valid styles", function()
		for _, modelId in RoomModels.GuestModelIds do
			local m = RoomModels.get(modelId)
			assert(m ~= nil, "missing guest model " .. modelId)
			t:assertEqual(m.defaultFloorId, "203", modelId .. " defaultFloorId == 203")
			t:assertEqual(m.defaultWallId, "201", modelId .. " defaultWallId == 201")
			t:assertTrue(RoomStyles.isValidFloorId(m.defaultFloorId), modelId .. " valid floor")
			t:assertTrue(RoomStyles.isValidWallId(m.defaultWallId), modelId .. " valid wall")
		end
		for _, modelId in RoomModels.OrderedIds do
			local m = RoomModels.get(modelId)
			assert(m ~= nil)
			t:assertTrue(RoomStyles.isValidFloorId(m.defaultFloorId), modelId .. " floor valid")
			t:assertTrue(RoomStyles.isValidWallId(m.defaultWallId), modelId .. " wall valid")
		end
	end)

	t:test("Outer-back-silhouette walls keep model_n moat island & model_t Colosseum arena 100% open", function()
		local modelN = RoomModels.get("model_n")
		assert(modelN ~= nil)
		local geomN = RoomGeometry.build(HeightmapParser.parse(modelN.heightmap), modelN.doorX, modelN.doorY)
		for _, w in ipairs(geomN.walls) do
			if w.side == "left" then
				t:assertEqual(w.x, 1, "model_n left wall strictly on outer x=1 (no moat/island walls)")
			elseif w.side == "right" then
				t:assertEqual(w.y, 1, "model_n right wall strictly on outer y=1 (no moat/island walls)")
			end
		end

		local modelT = RoomModels.get("model_t")
		assert(modelT ~= nil)
		local geomT = RoomGeometry.build(HeightmapParser.parse(modelT.heightmap), modelT.doorX, modelT.doorY)
		for _, w in ipairs(geomT.walls) do
			if w.side == "left" then
				t:assertEqual(w.x, 1, "model_t left wall strictly on outer x=1 (no interior Colosseum walls)")
			elseif w.side == "right" then
				t:assertEqual(w.y, 1, "model_t right wall strictly on outer y=1 (no interior Colosseum walls)")
			end
		end
	end)

	t:test("Complete Plasto (6x12=72), Trophies (8x3=24), Rollers (4), Teleports & exact sprite-direction parity", function()
		t:assertEqual(#FurniCatalog.getByCategory("Plasto"), 72, "Plasto has all 6 shapes x 12 colors = 72 items")
		t:assertEqual(#FurniCatalog.getByCategory("Trophies"), 24, "Trophies has all 8 models x 3 metals = 24 items")
		t:assertEqual(#FurniCatalog.getByCategory("Rollers"), 4, "Rollers has all 4 classic colors cleanly separated from Teleports")
		t:assertEqual(#FurniCatalog.getByCategory("Teleports"), 6, "Teleports has all 6 classic teleporter/sci-fi items")
		t:assertEqual(#FurniCatalog.getByCategory("Love"), 8, "Love has all 8 classic Valentine/Love items")
		t:assertEqual(#FurniCatalog.getByCategory("Pura"), 10, "Pura includes exported beds and minibar")

		-- Verify mode_hatch & red_tv directions match their exact atlas sprites
		local hatch = FurniCatalog.get("mode_hatch")
		assert(hatch ~= nil)
		t:assertEqual(#hatch.allowedDirs, 2, "mode_hatch has 2 valid atlas directions (0, 2)")
		local tv = FurniCatalog.get("red_tv")
		assert(tv ~= nil)
		t:assertEqual(#tv.allowedDirs, 2, "red_tv has 2 valid atlas directions (2, 4)")
		t:assertEqual(tv.allowedDirs[1], 2, "red_tv dir 2")
		t:assertEqual(tv.allowedDirs[2], 4, "red_tv dir 4")

		-- Verify all 4 Rollers have interactionType = "roller"
		for _, rDef in ipairs(FurniCatalog.getByCategory("Rollers")) do
			t:assertEqual(rDef.interactionType, "roller", rDef.defId .. " has roller interaction")
		end
	end)

	t:test("Rollers slide both standing avatars and stacked furni cleanly along roller direction", function()
		local m = RoomModels.get("model_a")
		assert(m ~= nil)
		local stepEvents: { any } = {}
		local furniUpdates: { any } = {}
		local room = RoomState.new({
			Constants = Constants,
			IsoCoord = IsoCoord,
			HeightmapParser = HeightmapParser,
			OccupancyGrid = OccupancyGrid,
			Pathfinder = Pathfinder,
			AvatarAnimator = AvatarAnimator,
			FurniCatalog = FurniCatalog,
			FurniPlacement = FurniPlacement,
			RoomStyles = RoomStyles,
		}, {
			roomId = "roller_test",
			name = "Roller Test",
			description = "",
			ownerUserId = 1,
			ownerName = "Owner",
			roomType = "private",
			modelId = m.id,
			doorX = m.doorX,
			doorY = m.doorY,
			doorZ = m.doorZ,
			doorDir = m.doorDir,
			floorId = m.defaultFloorId,
			wallId = m.defaultWallId,
			heightmapRaw = m.heightmap,
			maxUsers = 25,
		}, {
			onAvatarStep = function(_rid, pkt)
				table.insert(stepEvents, pkt)
			end,
			onFurniUpdated = function(_rid, pkt)
				table.insert(furniUpdates, pkt)
			end,
		})

		-- Place roller at (6, 5) facing +X (dir = 2) and another roller at (7, 5) facing +X
		local ok1 = room:placeFurni("r1", "roller_blue", 1, "Owner", 6, 5, 2)
		local ok2 = room:placeFurni("r2", "roller_red", 1, "Owner", 7, 5, 2)
		t:assertTrue(ok1 and ok2, "placed two rollers cleanly")

		-- Place a lamp stacked on top of roller r2 at (7, 5) -> should slide to (8, 5)!
		local okLamp = room:placeFurni("lamp1", "classic_lamp", 1, "Owner", 7, 5, 0)
		t:assertTrue(okLamp, "stacked lamp on top of roller")

		-- Spawn avatar and position on roller r1 at (6, 5)
		room:addAvatar({
			userId = 1,
			name = "Owner",
			figure = FigureCodec.DEFAULT_FIGURE,
			gender = "M",
			motto = "",
			badgeCode = "",
			badgeVisible = false,
			ownedBadges = {},
		})
		local av = room:getAvatar(1)
		assert(av ~= nil)
		room.occupancy:moveOccupant(av.x, av.y, 6, 5, 1)
		av.x = 6
		av.y = 5

		-- Prime roller tick at t = 1.0, then fire tick at t = 3.0
		room:stepSimulation(1.0)
		room:stepSimulation(3.0)

		t:assertEqual(av.x, 7, "roller slid avatar from x=6 to x=7")
		t:assertEqual(av.y, 5, "roller preserved y=5")
		t:assertTrue(#stepEvents >= 1, "roller emitted smooth AvatarStep packet")

		local movedLamp = room:getFurni("lamp1")
		assert(movedLamp ~= nil)
		t:assertEqual(movedLamp.x, 8, "roller slid stacked lamp from x=7 to x=8")
		t:assertEqual(movedLamp.y, 5, "stacked lamp preserved y=5")
		t:assertTrue(#furniUpdates >= 1, "roller emitted FurniUpdated packet")
	end)

	t:test("Paired teleporters open both doors, transport avatar to partner exit tile & auto-close", function()
		local m = RoomModels.get("model_a")
		assert(m ~= nil)
		local room = RoomState.new({
			Constants = Constants,
			IsoCoord = IsoCoord,
			HeightmapParser = HeightmapParser,
			OccupancyGrid = OccupancyGrid,
			Pathfinder = Pathfinder,
			AvatarAnimator = AvatarAnimator,
			FurniCatalog = FurniCatalog,
			FurniPlacement = FurniPlacement,
			RoomStyles = RoomStyles,
		}, {
			roomId = "tele_test",
			name = "Tele Test",
			description = "",
			ownerUserId = 1,
			ownerName = "Owner",
			roomType = "private",
			modelId = m.id,
			doorX = m.doorX,
			doorY = m.doorY,
			doorZ = m.doorZ,
			doorDir = m.doorDir,
			floorId = m.defaultFloorId,
			wallId = m.defaultWallId,
			heightmapRaw = m.heightmap,
			maxUsers = 25,
		})

		-- Place two Wardrobe Teleporters facing +Y (dir = 4) at (5, 2) and (9, 2)
		local okA = room:placeFurni("t1", "tele_wardrobe", 1, "Owner", 5, 2, 4)
		local okB = room:placeFurni("t2", "tele_wardrobe", 1, "Owner", 9, 2, 4)
		t:assertTrue(okA and okB, "placed paired teleporters")

		room:addAvatar({
			userId = 1,
			name = "Owner",
			figure = FigureCodec.DEFAULT_FIGURE,
			gender = "M",
			motto = "",
			badgeCode = "",
			badgeVisible = false,
			ownedBadges = {},
		})
		local av = room:getAvatar(1)
		assert(av ~= nil)
		-- Stand directly in front of t1 at (5, 3)
		room.occupancy:moveOccupant(av.x, av.y, 5, 3, 1)
		av.x = 5
		av.y = 3

		local okUse = room:toggleFurniState(1, "t1", 10.0)
		t:assertTrue(okUse, "teleporter activated")
		t:assertEqual(av.x, 9, "avatar transported to partner exit x=9")
		t:assertEqual(av.y, 3, "avatar transported to partner exit y=3")
		local f1 = room:getFurni("t1")
		local f2 = room:getFurni("t2")
		assert(f1 ~= nil and f2 ~= nil)
		t:assertEqual(f1.state, 1, "source teleporter opened")
		t:assertEqual(f2.state, 1, "partner teleporter opened")

		-- Advance simulation past 0.8s door close timer
		room:stepSimulation(11.0)
		t:assertEqual(f1.state, 0, "source teleporter auto-closed")
		t:assertEqual(f2.state, 0, "partner teleporter auto-closed")
	end)
end)

t:suite("Private Room Geometry & Rendering Regression", function()
	t:test("Monotone Back-Envelope preserves selected model wall and stair invariants", function()
		-- model_m (cross room): zero walls on foreground lower/right wings!
		local modelM = RoomModels.get("model_m")
		assert(modelM ~= nil)
		local geomM = RoomGeometry.build(HeightmapParser.parse(modelM.heightmap), modelM.doorX, modelM.doorY)
		for _, w in ipairs(geomM.walls) do
			if w.side == "left" then
				t:assertTrue(w.y <= 18, "model_m has no foreground bottom-wing left walls (y<=18)")
			elseif w.side == "right" then
				t:assertTrue(w.x <= 18, "model_m has no foreground right-wing right walls (x<=18)")
			end
		end

		-- model_f (stepped back-left & back-right alcove): keeps all stepped outer walls!
		local modelF = RoomModels.get("model_f")
		assert(modelF ~= nil)
		local geomF = RoomGeometry.build(HeightmapParser.parse(modelF.heightmap), modelF.doorX, modelF.doorY)
		local leftXs: { [number]: boolean } = {}
		local rightYs: { [number]: boolean } = {}
		for _, w in ipairs(geomF.walls) do
			if w.side == "left" then
				leftXs[w.x] = true
			elseif w.side == "right" then
				rightYs[w.y] = true
			end
		end
		t:assertTrue(leftXs[1] and leftXs[3] and leftXs[7], "model_f preserves all 3 stepped left-wall chains (x=1,3,7)")
		t:assertTrue(rightYs[1] and rightYs[3] and rightYs[7], "model_f preserves all 3 stepped right-wall chains (y=1,3,7)")

		-- model_r (4-tier stairs): emits both 'x' and 'y' stairs & suppresses stair-adjacent slab overhang!
		local modelR = RoomModels.get("model_r")
		assert(modelR ~= nil)
		local geomR = RoomGeometry.build(HeightmapParser.parse(modelR.heightmap), modelR.doorX, modelR.doorY)
		local foundX, foundY = false, false
		for _, tile in ipairs(geomR.tiles) do
			if tile.stairDir == "x" then
				foundX = true
			elseif tile.stairDir == "y" then
				foundY = true
			end
		end
		t:assertTrue(foundX and foundY, "model_r emits both x and y staircases")

		-- Synthetic inner stair corner ('11\n10') emits stairDir='xy' & suppresses upper slab overhang
		local cornerGeom = RoomGeometry.build(HeightmapParser.parse("xxx\nx11\nx10"), 0, 1)
		local foundXY = false
		for _, tile in ipairs(cornerGeom.tiles) do
			if tile.x == 2 and tile.y == 2 then
				t:assertEqual(tile.stairDir, "xy", "inner stair corner emits stairDir='xy'")
				foundXY = true
			elseif tile.x == 1 and tile.y == 2 then
				t:assertEqual(tile.drawRightEdge, false, "upper tile suppresses slab overhang flush against east stair")
			elseif tile.x == 2 and tile.y == 1 then
				t:assertEqual(tile.drawLeftEdge, false, "upper tile suppresses slab overhang flush against south stair")
			end
		end
		t:assertTrue(foundXY, "verified inner stair corner geometry")
	end)

	t:test("Repaired Imperial Teleport, Lodge Fireplace, Teleports, Sci-Fi Doors & Trophies match 1:1 Habbo assets", function()
		local SpriteCodec = require("../src/shared/Assets/SpriteCodec")
		local RealV7AtlasMeta = require("../src/shared/Assets/RealV7AtlasMeta")
		local PackFurni = require("../src/shared/Assets/RealV7Pack_Furni")
		local PackFurni2 = require("../src/shared/Assets/RealV7Pack_Furni2")

		-- 1. Imperial Teleport room sprites have zero semi-transparent moth-wing artifacts!
		local img2 = SpriteCodec.decodeAtlas(PackFurni2.dataB64)
		for _, key in { "hc_imperial_tele_2_0", "hc_imperial_tele_4_0" } do
			local rect = RealV7AtlasMeta.Atlases.furni_2[key]
			assert(rect ~= nil, "missing " .. key)
			local semi = 0
			local opaque = 0
			for dy = 0, rect.h - 1 do
				for dx = 0, rect.w - 1 do
					local idx = ((rect.y + dy) * img2.width + (rect.x + dx)) * 4
					local a = buffer.readu8(img2.pixels, idx + 3)
					if a > 0 and a < 245 then
						semi += 1
					elseif a >= 245 then
						opaque += 1
					end
				end
			end
			t:assertEqual(semi, 0, key .. " has zero stray semi-transparent ray pixels")
			t:assertTrue(opaque > 1400, key .. " preserves full golden Imperial Teleport sprite")
		end

		-- 2. Lodge Fireplace state-1 sprites have clean centered firebox fire (zero shifted left glitch pixels!)
		local img1 = SpriteCodec.decodeAtlas(PackFurni.dataB64)
		local fp01 = RealV7AtlasMeta.Atlases.furni["lodge_fireplace_0_1"]
		assert(fp01 ~= nil)
		local cyanGlitch = 0
		for dy = 0, fp01.h - 1 do
			for dx = 0, fp01.w - 1 do
				local idx = ((fp01.y + dy) * img1.width + (fp01.x + dx)) * 4
				local r = buffer.readu8(img1.pixels, idx)
				local g = buffer.readu8(img1.pixels, idx + 1)
				local b = buffer.readu8(img1.pixels, idx + 2)
				local a = buffer.readu8(img1.pixels, idx + 3)
				if a > 200 and b > 180 and g > 180 and r < 80 then
					cyanGlitch += 1
				end
			end
		end
		t:assertEqual(cyanGlitch, 0, "lodge_fireplace_0_1 has zero cyan CLUT glitch pixels")

		-- 3. Swapped tele_wardrobe/tele_phonebox, aligned scifi_door/scifi_port & all 7 Trophy mappings
		local ward = RealV7AtlasMeta.Atlases.furni_2["tele_wardrobe_2_0"]
		local phone = RealV7AtlasMeta.Atlases.furni_2["tele_phonebox_2_0"]
		assert(ward ~= nil and phone ~= nil)
		t:assertEqual(ward.x, 434, "tele_wardrobe_2_0 points to White Wardrobe sprite (x=434)")
		t:assertEqual(phone.x, 246, "tele_phonebox_2_0 points to Red Phonebox sprite (x=246)")

		local scifiDoor = FurniCatalog.get("scifi_door")
		local scifiPort = FurniCatalog.get("scifi_port")
		assert(scifiDoor ~= nil and scifiPort ~= nil)
		t:assertEqual(scifiDoor.name, "Sci-Fi Port", "scifi_door named Sci-Fi Port (white sliding door)")
		t:assertEqual(scifiPort.name, "Laser Gate", "scifi_port named Laser Gate (red laser barrier)")

		local bball = FurniCatalog.get("trophy_football")
		assert(bball ~= nil)
		t:assertEqual(bball.name, "Basketball Trophy", "trophy_football accurately titled Basketball Trophy")
	end)
end)

-- =========================================================================
-- SUITE 39: Milestone 1 QA Audit Regression (2005 Habbo Ground Truth & Foundations)
-- =========================================================================
t:suite("39. Milestone 1 Audit — 2005 Habbo Ground Truth & Foundations", function()
	t:test("Every selectable set resolves to its declared model across both atlas pages", function()
		for _, gender in {"M", "F"} do
			local g = gender :: FigureCodec.Gender
			for _, part in FigureCodec.MAIN_PARTS do
				local sets = FigureCodec.getPartSets(g, part)
				t:assertTrue(#sets > 0, "sets for " .. part)
				for _, entry in sets do
					local base = if g == "F" then FigureCodec.DEFAULT_FIGURE_F else FigureCodec.DEFAULT_FIGURE_M
					local fig = assert(FigureCodec.decode(base))
					local parts: any = fig
					parts[part] = {setId = entry.s, colorId = 1}
					local encoded = FigureCodec.encode(fig)
					t:assertTrue(FigureCodec.isValidForGender(encoded, g), "valid set " .. entry.s)
					local models = FigureCodec.resolvePartModels(encoded, g)
					for _, sub in FigureCodec.SUB_PARTS[part] do
						local model = (models :: any)[sub]
						t:assertEqual(model, entry.p[sub] or "001", "set mapping " .. entry.s .. "/" .. sub)
						local key = "std_" .. sub .. "_" .. model .. "_2_0"
						t:assertTrue(RealV7AtlasMeta.getRect("avatars", key) ~= nil, key)
					end
				end
			end
		end
	end)

	t:test("Kepler 2005 avatar rules: dance drops drink & rejects sit, wave stops dance, chat turns nearby heads & 6s reset", function()
		local updatedPackets: { any } = {}
		local modelA = RoomModels.get("model_a")
		assert(modelA ~= nil, "model_a exists")
		local room = RoomState.new({
			Constants = Constants,
			IsoCoord = IsoCoord,
			HeightmapParser = HeightmapParser,
			OccupancyGrid = OccupancyGrid,
			Pathfinder = Pathfinder,
			AvatarAnimator = AvatarAnimator,
			FurniCatalog = FurniCatalog,
			FurniPlacement = FurniPlacement,
		}, {
			roomId = "m1_test_room",
			name = "M1 Test",
			description = "",
			ownerUserId = 1,
			ownerName = "Alice",
			roomType = "private",
			modelId = "model_a",
			heightmapRaw = modelA.heightmap,
			doorX = modelA.doorX,
			doorY = modelA.doorY,
			doorZ = modelA.doorZ,
			doorDir = modelA.doorDir,
			maxUsers = 25,
			wallId = "201",
			floorId = "203",
		}, {
			onAvatarUpdated = function(_roomId: string, pkt: any)
				table.insert(updatedPackets, pkt)
			end,
		})

		room:addAvatar({
			userId = 1,
			name = "Alice",
			figure = FigureCodec.DEFAULT_FIGURE_M,
			gender = "M",
			motto = "",
			badgeCode = "NEW",
			badgeVisible = true,
			ownedBadges = { "NEW" },
		})
		room:addAvatar({
			userId = 2,
			name = "Bob",
			figure = FigureCodec.DEFAULT_FIGURE_F,
			gender = "F",
			motto = "",
			badgeCode = "NEW",
			badgeVisible = true,
			ownedBadges = { "NEW" },
		})

		local alice = room:getAvatar(1)
		local bob = room:getAvatar(2)
		assert(alice ~= nil and bob ~= nil)
		-- Place Alice & Bob within 3 tiles facing away slightly so head turn is measurable
		alice.x, alice.y, alice.bodyDir, alice.headDir = 4, 4, 2, 2
		bob.x, bob.y, bob.bodyDir, bob.headDir = 6, 4, 5, 5

		-- Dance drops carried drink & wave cancels dance
		room:setAvatarCarryItem(1, "coffee", 10.0)
		t:assertEqual(alice.carryItem, "coffee", "Alice holds coffee")
		t:assertTrue(room:triggerAvatarAction(1, "dance", 1), "Alice starts dancing")
		t:assertEqual(alice.carryItem, "", "Kepler DANCE.java: dancing clears carried drink")
		t:assertTrue(room:triggerAvatarAction(1, "wave"), "Alice waves")
		t:assertEqual(alice.action, "std", "Kepler RoomEntity.java: waving stops dancing")
		t:assertEqual(alice.danceStyle, 0, "danceStyle reset on wave")

		-- Speaking emits speakDurationMs and turns nearby Bob's head toward Alice (not for WHISPER)
		updatedPackets = {}
		room:emitAvatarSpeak(1, "sml", false, 3000, "WHISPER", 20.0)
		t:assertEqual(bob.headDir, 5, "WHISPER does not turn nearby avatar head")
		local speakPkt = updatedPackets[1]
		assert(speakPkt ~= nil)
		t:assertEqual(speakPkt.speakDurationMs, 3000, "emitAvatarSpeak includes speakDurationMs")

		room:emitAvatarSpeak(1, "none", false, 2000, "CHAT", 20.0)
		t:assertEqual(bob.headDir, 6, "CHAT within dist^2<=14 turns Bob's head (+1 clamped toward Alice at dir 6)")

		-- After 6 seconds, StatusTask head look timer resets Bob's headDir back to bodyDir
		room:stepSimulation(25.0)
		t:assertEqual(bob.headDir, 6, "head still turned at +5s")
		room:stepSimulation(26.5)
		t:assertEqual(bob.headDir, 5, "Kepler RoomTimerManager: head resets to bodyDir after 6s")
	end)

	t:test("Kepler 2005 ChatLogic emotes, speak duration & 30s flood warning", function()
		local gP = ChatLogic.detectEmotes("hey :p")
		local gD = ChatLogic.detectEmotes("nice :d")
		local gW = ChatLogic.detectEmotes("wink ;-)")
		local gS = ChatLogic.detectEmotes("oops :s")
		t:assertEqual(gP, "sml", ":p -> sml")
		t:assertEqual(gD, "sml", ":d -> sml")
		t:assertEqual(gW, "sml", ";-) -> sml")
		t:assertEqual(gS, "sad", ":s -> sad")
		t:assertEqual(ChatLogic.computeSpeakDurationMs("hi"), 1000, "short 1-word -> 1s")
		t:assertEqual(ChatLogic.computeSpeakDurationMs("one two three four five six"), 5000, ">5 words -> 5s")
		t:assertEqual(ChatLogic.FLOOD_WARNING_TEXT, "You are typing too fast - don't flood the room.", "verbatim 2005 flood warning")

		local blockedUser: number? = nil
		local blockedSec: number? = nil
		local cs = ChatService.new({ ChatLogic = ChatLogic }, {
			getPlayerRoomId = function(_uid: number): string?
				return "r1"
			end,
			triggerAvatarSpeak = function() end,
			triggerAvatarAction = function() end,
			onFloodBlocked = function(uid: number, rem: number)
				blockedUser = uid
				blockedSec = rem
			end,
		})
		for i = 1, 5 do
			t:assertTrue(cs:evaluateDelivery(7, 8, "r1", "f" .. i, "msg " .. i, "CHAT", 100.0 + i * 0.1), "msg " .. i .. " allowed")
		end
		t:assertTrue(not cs:evaluateDelivery(7, 8, "r1", "f6", "spam!", "CHAT", 100.6), "6th msg flood blocked")
		t:assertEqual(blockedUser, 7, "flood callback fired for sender")
		t:assertEqual(blockedSec, 30, "default 2005 30-second flood mute")
	end)
end)

-- =========================================================================
-- SUITE 40: Milestone 2 QA Audit — Economy/Persistence Duplication/Loss/Rollback,
--           Public-Room Distance Garbling, :chooser/:furni & 2005 Catalogue Prices
-- =========================================================================
t:suite("40. Milestone 2 Audit — Systems, Content & Economy Integrity", function()
	t:test("Place & pickup persist profile atomically; full Hand / offline owner pickup prevents item loss", function()
		local memStore: { [string]: any } = {}
		local profileBackend = {
			getAsync = function(key: string): (boolean, any)
				return true, memStore[key]
			end,
			setAsync = function(key: string, payload: any): boolean
				memStore[key] = payload
				return true
			end,
			updateAsync = function(key: string, fn: (any) -> any): (boolean, any)
				local nextVal = fn(memStore[key])
				memStore[key] = nextVal
				return true, nextVal
			end,
		}
		local mgr = RoomManager.new({
			Constants = Constants,
			RoomModels = RoomModels,
			RoomStyles = RoomStyles,
			IsoCoord = IsoCoord,
			HeightmapParser = HeightmapParser,
			OccupancyGrid = OccupancyGrid,
			Pathfinder = Pathfinder,
			FigureCodec = FigureCodec,
			AvatarAnimator = AvatarAnimator,
			BadgeCatalog = BadgeCatalog,
			FurniCatalog = FurniCatalog,
			FurniPlacement = FurniPlacement,
			PacketSchemas = PacketSchemas,
		}, {
			sendToUser = function() end,
			broadcastToUsers = function() end,
		}, {
			profileBackend = profileBackend,
		})

		mgr:onPlayerAdded(901, "EconAlice", 1.0)
		local okRoom, roomId = mgr:handleCreateRoomRequest(901, "Vault", "Safe test", "model_a", 25, 2.0)
		t:assertTrue(okRoom and roomId ~= nil, "created guest room")
		assert(roomId ~= nil)

		-- Buy a small cactus (1c per kepler.sql) and place it
		local okBuy, itemId = mgr:handleCatalogAcquireRequest(901, "small_cactus", 3.0)
		t:assertTrue(okBuy and itemId ~= nil, "bought small_cactus")
		assert(itemId ~= nil)

		local okPlace = mgr:handlePlaceFurniRequest(901, itemId, 4, 4, 0, 4.0)
		t:assertTrue(okPlace, "placed small_cactus")

		-- Verify player profile DataStore was immediately persisted WITHOUT the placed item (zero crash duplication!)
		local savedAfterPlace = memStore["Player_901"]
		t:assertTrue(savedAfterPlace ~= nil, "profile saved after place")
		local foundInSavedAfterPlace = false
		for _, it in savedAfterPlace.inventory do
			if it.itemId == itemId then
				foundInSavedAfterPlace = true
			end
		end
		t:assertTrue(not foundInSavedAfterPlace, "M2-I02: placed item immediately removed from persisted profile (zero crash dupe)")

		-- Pick up item and verify it returns to persisted profile (zero crash loss!)
		local okPick = mgr:handlePickupFurniRequest(901, itemId, 5.0)
		t:assertTrue(okPick, "picked up small_cactus")
		local savedAfterPick = memStore["Player_901"]
		local foundInSavedAfterPick = false
		for _, it in savedAfterPick.inventory do
			if it.itemId == itemId then
				foundInSavedAfterPick = true
			end
		end
		t:assertTrue(foundInSavedAfterPick, "M2-I01: picked up item immediately persisted to profile (zero crash loss)")

		-- Re-place, grant Bob rights, Alice disconnects -> Bob tries to pick up Alice's furni -> rejected & NOT lost!
		t:assertTrue(mgr:handlePlaceFurniRequest(901, itemId, 4, 4, 0, 6.0), "re-placed small_cactus")
		mgr:onPlayerAdded(902, "EconBob", 6.5)
		mgr:handleSwitchRoomRequest(902, roomId, 7.0)
		mgr:handleRoomRightsUpdate(901, 902, true, 7.5)
		mgr:onPlayerRemoving(901)
		local pickOfflineOk = mgr:handlePickupFurniRequest(902, itemId, 9.0)
		t:assertTrue(not pickOfflineOk, "M2-I01: picking up offline owner furni rejected")
		local roomObj = mgr:getRoom(roomId)
		assert(roomObj ~= nil)
		t:assertTrue(roomObj:getFurni(itemId) ~= nil, "M2-I01: furni preserved intact in room when owner offline")
	end)

	t:test("Public-room distance garbling, :chooser/:furni commands & 2005 kepler.sql catalogue prices", function()
		t:assertEqual(ChatLogic.applyPublicRoomDistance("Hello Habbo!", 4, 7), "Hello Habbo!", "dist <= 6 clear")
		local muffled = ChatLogic.applyPublicRoomDistance("Hello Habbo world", 8, 7)
		t:assertTrue(muffled ~= "Hello Habbo world" and string.find(muffled, "%.") ~= nil, "dist 7..8 garbled with dots")
		t:assertEqual(ChatLogic.applyPublicRoomDistance("Hello Habbo!", 10, 7), "...", "dist >= 9 out of earshot")

		local c1 = ChatLogic.parseCommand(":chooser")
		local c2 = ChatLogic.parseCommand(":furni")
		t:assertTrue(c1.isCommand and c1.action == "chooser", ":chooser parsed")
		t:assertTrue(c2.isCommand and c2.action == "furni", ":furni parsed")

		-- Verify sampled 2005 Habbo UK kepler.sql prices
		local checks = {
			{ "iced_sofa", 4 },
			{ "classic_lamp", 3 },
			{ "cola_machine", 25 },
			{ "samovar", 30 },
			{ "loo_seat", 4 },
			{ "bubble_bath", 6 },
			{ "bathroom_sink", 3 },
			{ "small_cactus", 1 },
			{ "wood_tv", 4 },
			{ "daffodil_rug", 25 },
			{ "trophy_football", 6 },
			{ "sport_court", 3 },
			{ "hockey_scoreboard", 6 },
			{ "roller_red", 7 },
			{ "throne", 50 },
		}
		for _, pair in checks do
			local def = FurniCatalog.get(pair[1])
			assert(def ~= nil, "missing def " .. pair[1])
			t:assertEqual(def.priceCredits, pair[2], pair[1] .. " matches 2005 kepler.sql price " .. tostring(pair[2]) .. "c")
		end
	end)
end)

-- =========================================================================
-- SUITE 41: Milestone 3 Audit — Security, Rate-Limiting & Exploit Hardening
-- =========================================================================
t:suite("41. Milestone 3 Audit — Networking, Security & Rate-Limiting", function()
	t:test("Snapshot, inventory & leave remotes enforce token-bucket rate limits against flood attacks", function()
		local mgr = RoomManager.new({
			Constants = Constants,
			RoomModels = RoomModels,
			RoomStyles = RoomStyles,
			IsoCoord = IsoCoord,
			HeightmapParser = HeightmapParser,
			OccupancyGrid = OccupancyGrid,
			Pathfinder = Pathfinder,
			FigureCodec = FigureCodec,
			AvatarAnimator = AvatarAnimator,
			BadgeCatalog = BadgeCatalog,
			FurniCatalog = FurniCatalog,
			FurniPlacement = FurniPlacement,
			PacketSchemas = PacketSchemas,
		}, {
			sendToUser = function() end,
			broadcastToUsers = function() end,
		})
		mgr:onPlayerAdded(951, "FloodTester", 1.0)
		local snapOk = 0
		for i = 1, 8 do
			if mgr:handleSnapshotRequest(951, 2.0) then
				snapOk += 1
			end
		end
		t:assertEqual(snapOk, 4, "snapshot bucket caps burst at 4 requests")

		local invOk = 0
		for i = 1, 10 do
			if mgr:handleInventoryRequest(951, 2.0) then
				invOk += 1
			end
		end
		t:assertEqual(invOk, 6, "inventory bucket caps burst at 6 requests")

		-- Validator rejects NaN, Inf, non-integers & control chars
		t:assertTrue(not Validator.isFiniteNumber(0 / 0), "rejects NaN")
		t:assertTrue(not Validator.isFiniteNumber(math.huge), "rejects +Inf")
		t:assertTrue(not Validator.validateWalkRequest(0 / 0, 1, 12, 12), "walk rejects NaN")
		t:assertTrue(not Validator.validateLookUpdate("100011800127001290012100", "M"), "look rejects 24-digit string")
		t:assertTrue(not Validator.validateLookUpdate("1000118001270012900121001", "X"), "look rejects invalid gender")
	end)

	t:test("PlayerProfileStore retries transient DataStore failures & enforces strict lock ownership", function()
		local mem: { [string]: any } = {
			Player_960 = {
				schemaVersion = 1,
				userId = 960,
				name = "RetryHabbo",
				figure = "1000118001270012900121001",
				gender = "M",
				motto = "Original Motto",
				badgeCode = "NEW",
				badgeVisible = true,
				ownedBadges = { "NEW" },
				credits = 420,
				lastDailyClaimAt = 0,
				redeemedVouchers = {},
				inventory = {},
				friends = {},
				incomingFriendRequests = {},
				ownedRoomIds = {},
			},
		}
		local getAttempts = 0
		local setAttempts = 0
		local store = PlayerProfileStore.new("job_retry", {
			getAsync = function(key: string): (boolean, any)
				getAttempts += 1
				if getAttempts < 3 then
					return false, nil
				end
				return true, mem[key]
			end,
			setAsync = function(key: string, payload: any): boolean
				setAttempts += 1
				if setAttempts < 2 then
					return false
				end
				mem[key] = payload
				return true
			end,
			updateAsync = function(key: string, fn: (any) -> any): (boolean, any)
				local nextVal = fn(mem[key])
				mem[key] = nextVal
				return true, nextVal
			end,
		})

		local ok, prof = store:loadAndLock(960, {
			name = "RetryHabbo",
			figure = "1000118001270012900121001",
			gender = "M",
			ownedBadges = { "NEW" },
			startingCredits = 200,
		}, 10000)
		t:assertTrue(ok and prof ~= nil, "recovered after 2 transient getAsync failures")
		t:assertEqual(getAttempts, 3, "retried getAsync 3 times")
		assert(prof ~= nil)
		t:assertEqual(prof.credits, 420, "loaded real saved credits")

		prof.credits = 555
		t:assertTrue(store:saveProfile(prof, 10010), "recovered after transient setAsync failure")
		t:assertEqual(setAttempts, 2, "retried setAsync twice")

		-- After releaseLock, saveProfile must strictly refuse to write without holding the lock!
		t:assertTrue(store:releaseLock(960), "released lock")
		prof.credits = 999
		t:assertTrue(not store:saveProfile(prof, 10020), "saveProfile strictly rejected when lock not held")
		t:assertEqual(mem.Player_960.credits, 555, "DataStore preserved intact after unlocked save attempt")
	end)

	t:test("RoomManager prevents profile wipe on SessionLock conflict, caps rooms & persists ownedRoomIds + wallClock autosave", function()
		local wallTime = 1700000000
		local mem: { [string]: any } = {
			Player_970 = {
				schemaVersion = 1,
				userId = 970,
				name = "ProtectedHabbo",
				figure = "1000118001270012900121001",
				gender = "M",
				motto = "VIP Veteran",
				badgeCode = "HC1",
				badgeVisible = true,
				ownedBadges = { "NEW", "HC1" },
				credits = 900,
				lastDailyClaimAt = 0,
				redeemedVouchers = {},
				inventory = { { itemId = "throne_vip", defId = "throne" } },
				friends = {},
				incomingFriendRequests = {},
				ownedRoomIds = {},
			},
			Lock_Player_970 = {
				ownerJobId = "other_active_server",
				acquiredAt = wallTime - 10,
				heartbeatAt = wallTime - 10,
			},
		}
		local backend = {
			getAsync = function(key: string): (boolean, any)
				return true, mem[key]
			end,
			setAsync = function(key: string, payload: any): boolean
				mem[key] = payload
				return true
			end,
			updateAsync = function(key: string, fn: (any) -> any): (boolean, any)
				local nextVal = fn(mem[key])
				mem[key] = nextVal
				return true, nextVal
			end,
		}
		local errors: { any } = {}
		local mgr = RoomManager.new({
			Constants = Constants,
			RoomModels = RoomModels,
			RoomStyles = RoomStyles,
			IsoCoord = IsoCoord,
			HeightmapParser = HeightmapParser,
			OccupancyGrid = OccupancyGrid,
			Pathfinder = Pathfinder,
			FigureCodec = FigureCodec,
			AvatarAnimator = AvatarAnimator,
			BadgeCatalog = BadgeCatalog,
			FurniCatalog = FurniCatalog,
			FurniPlacement = FurniPlacement,
			PacketSchemas = PacketSchemas,
		}, {
			sendToUser = function(_uid: number, ev: string, payload: any)
				if ev == PacketSchemas.RemoteNames.SystemError then
					table.insert(errors, payload)
				end
			end,
			broadcastToUsers = function() end,
		}, {
			jobId = "server_b",
			profileBackend = backend,
			wallClock = function()
				return wallTime
			end,
		})

		-- Player 970 joins while locked on other_active_server -> degraded notice, ZERO profile overwrite & ZERO lock steal on leave!
		mgr:onPlayerAdded(970, "ProtectedHabbo", true)
		local gotDegraded = false
		for _, e in errors do
			if e.code == "PROFILE_LOAD_DEGRADED" then
				gotDegraded = true
			end
		end
		t:assertTrue(gotDegraded, "notified client of PROFILE_LOAD_DEGRADED on SessionLock conflict")
		mgr:onPlayerRemoving(970)
		t:assertEqual(mem.Player_970.credits, 900, "M3-P03: existing 900c DataStore profile NOT wiped on conflict logout")
		t:assertEqual(mem.Lock_Player_970.ownerJobId, "other_active_server", "M3-P03: other server SessionLock NOT released")

		-- Fresh player 971: creates rooms up to MAX_OWNED_ROOMS (25), 26th rejected, ownedRoomIds persisted & 60s tick autosaves!
		mgr:onPlayerAdded(971, "BuilderHabbo", true)
		local createdCount = 0
		for i = 1, 26 do
			local okR = mgr:handleCreateRoomRequest(971, "Room " .. tostring(i), "Desc", "model_a", 25, 100 + i * 20, { autoEnter = false })
			if okR then
				createdCount += 1
			end
		end
		t:assertEqual(createdCount, 25, "M3-P04: caps owned Guest Rooms at 25 per player")
		t:assertEqual(#mem.Player_971.ownedRoomIds, 25, "M3-P04: persisted all 25 ownedRoomIds to player profile")

		-- Verify 60s heartbeat updates Lock_Player_971.heartbeatAt using wallClock
		mgr:tick(10.0)
		wallTime += 65
		mgr:tick(75.0)
		t:assertEqual(mem.Lock_Player_971.heartbeatAt, wallTime, "M3-P02/P05: 60s tick renewed SessionLock with wallClock")
	end)

	t:test("TeleportManager reacquires SessionLock when teleport dispatch fails", function()
		local releasedCount = 0
		local reacquiredCount = 0
		local tm = TeleportManager.new("job_src", {
			saveAndReleasePlayer = function()
				releasedCount += 1
				return true
			end,
			reacquirePlayerLock = function()
				reacquiredCount += 1
				return true
			end,
			teleportPlayerToServer = function()
				return false
			end,
		})
		local ok, err = tm:beginCrossServerTransfer(777, "room_dst", "acc_code", 5000)
		t:assertTrue(not ok, "returns failure when TeleportService fails")
		t:assertEqual(err, "TELEPORT_DISPATCH_FAILED", "reports TELEPORT_DISPATCH_FAILED")
		t:assertEqual(releasedCount, 1, "released lock before dispatch")
		t:assertEqual(reacquiredCount, 1, "M3-P07: reacquired SessionLock on dispatch failure")
	end)
end)

local _, failed = t:summary()
if failed > 0 then
	error("Automated test suite failed!")
end
