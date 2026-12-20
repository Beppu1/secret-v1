--!strict
--[[
	RoomInputController.luau
	Client-side input handler for the 2D isometric room viewport (Milestones 1, 2 & 3):
	- Active Ghost Placement/Move mode:
	    * Left-click -> confirms placement/move on hovered tile
	    * Keyboard R -> rotates ghost to next valid direction
	    * Keyboard Escape or Right-click -> cancels ghost mode
	- Normal room mode:
	    * Left-click avatar -> selects avatar (Info Stand + turn head)
	    * Left-click placed furniture -> selects furni (Furni Stand); double-click toggles interactive furni!
	      (Clicking a seat/rug tile still allows walking/sitting cleanly when clicking its floor edge or if already selected)
	    * Left-click tile -> walks to tile (auto-sits on chairs/sofas, auto-lays on beds!)
	    * Left-click doorway -> exits to Hotel View when already on doorway
	    * Right-click or Middle-click drag -> pans the room camera
	    * Keyboard Z -> toggles integer 1x / 2x zoom
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local FurniPlacement = require(Shared.Furniture.FurniPlacement)
local IsoCoord = require(Shared.Isometric.IsoCoord)

-- UserInputService input.Position (MouseButton1, MouseMovement, Touch) is ALREADY in Roblox's
-- canonical GuiInset-relative space, matching GuiObject.AbsolutePosition identically across both
-- IgnoreGuiInset=true and IgnoreGuiInset=false and across any topbar height (0px / 36px / 58px)!
local function toGuiInsetPos(pos: Vector3): (number, number)
	return pos.X, pos.Y
end

export type InputCallbacks = {
	onAvatarClicked: (userId: number) -> (),
	onFurniClicked: (itemId: string, isDoubleClick: boolean) -> (),
	onTileClicked: (x: number, y: number) -> (),
	onDoorClicked: (x: number, y: number) -> (),
	onEmptyClicked: () -> (),
	onZoomToggled: (newZoom: number) -> (),
	onGhostConfirm: (mode: "place" | "move", itemId: string, x: number, y: number, dir: number, valid: boolean) -> (),
	onGhostCancel: () -> (),
	onGhostRotate: () -> (),
	onEscapePressed: (() -> ())?,
}

export type InputControllerInstance = {
	setEnabled: (self: InputControllerInstance, enabled: boolean) -> (),
	destroy: (self: InputControllerInstance) -> (),
}

type ControllerState = {
	_renderer: any,
	_camera: any,
	_callbacks: InputCallbacks,
	_enabled: boolean,
	_isDragging: boolean,
	_lastDragPos: Vector2?,
	_lastMousePos: Vector2?,
	_touchStartPos: Vector2?,
	_touchLastPos: Vector2?,
	_touchPanned: boolean,
	_lastFurniClickId: string?,
	_lastFurniClickAt: number,
	_connections: { RBXScriptConnection },
}

local RoomInputController = {}
RoomInputController.__index = RoomInputController

local TOUCH_PAN_THRESHOLD_PX = 10

-- Resolves the exact walkable target tile when hovering/clicking an interactive walkable furni
-- (rug, seat, bed, or open gate). Returns nil, nil if the furni is solid/non-walkable.
local function resolveWalkableFurniTile(
	renderer: any,
	hitFurniId: string,
	pickedTx: number?,
	pickedTy: number?,
	gx: number,
	gy: number
): (number?, number?)
	local inspect = renderer:getFurniInspectData(hitFurniId)
	if inspect == nil or inspect.def == nil then
		return nil, nil
	end
	local def = inspect.def
	local isOpenGate = (def.interactionType == "gate") and (inspect.state or 0) == 1
	if not (def.canSit or def.canLay or def.isRug or def.canWalk or isOpenGate) then
		return nil, nil
	end
	if (def.isRug or def.canWalk) and pickedTx ~= nil and pickedTy ~= nil then
		return pickedTx, pickedTy
	end
	local footprint = FurniPlacement.getFootprintTiles(
		inspect.x,
		inspect.y,
		def.width,
		def.length,
		inspect.dir
	)
	if pickedTx ~= nil and pickedTy ~= nil then
		for _, cell in ipairs(footprint) do
			if cell.x == pickedTx and cell.y == pickedTy then
				return pickedTx, pickedTy
			end
		end
	end
	local stageX, stageY = renderer:screenToStage(gx, gy)
	local bestTx = inspect.x
	local bestTy = inspect.y
	local bestDistSq = math.huge
	for _, cell in ipairs(footprint) do
		local cx, cy = IsoCoord.gridToStage(cell.x, cell.y, inspect.z or 0)
		local dx = stageX - cx
		local dy = stageY - cy
		local dSq = dx * dx + dy * dy
		if dSq < bestDistSq then
			bestDistSq = dSq
			bestTx = cell.x
			bestTy = cell.y
		end
	end
	return bestTx, bestTy
end

-- Computes the exact tile that should display the yellow Habbo hover outline at (gx, gy),
-- guaranteeing a 1:1 contract: every tile highlighted in yellow will walk the player to THAT tile.
local function updateHoverAt(self: ControllerState, gx: number, gy: number)
	local ghost = self._renderer:getPlacementGhost()
	if ghost ~= nil then
		local tx, ty = self._renderer:pickTileAtScreen(gx, gy)
		self._renderer:setHoverTile(tx, ty)
		return
	end

	-- Don't show a misleading floor walk outline while hovering directly over an avatar
	if self._renderer:pickAvatarAtScreen(gx, gy) ~= nil then
		self._renderer:setHoverTile(nil, nil)
		return
	end

	local pickedTx, pickedTy = self._renderer:pickTileAtScreen(gx, gy)
	local hitFurniId = self._renderer:pickFurniAtScreen(gx, gy)
	if hitFurniId ~= nil then
		local walkX, walkY = resolveWalkableFurniTile(self._renderer, hitFurniId, pickedTx, pickedTy, gx, gy)
		if walkX ~= nil and walkY ~= nil and self._renderer:isTileHoverWalkable(walkX, walkY) then
			self._renderer:setHoverTile(walkX, walkY)
		else
			self._renderer:setHoverTile(nil, nil)
		end
		return
	end

	if pickedTx ~= nil and pickedTy ~= nil and self._renderer:isTileHoverWalkable(pickedTx, pickedTy) then
		self._renderer:setHoverTile(pickedTx, pickedTy)
	else
		self._renderer:setHoverTile(nil, nil)
	end
end

local function handlePrimaryTap(self: ControllerState, gx: number, gy: number)
	local ghost = self._renderer:getPlacementGhost()

	-- Placement / Move Ghost Mode takes top priority on tap/left-click
	if ghost ~= nil then
		local tx, ty = self._renderer:pickTileAtScreen(gx, gy)
		if tx ~= nil and ty ~= nil then
			self._renderer:setHoverTile(tx, ty)
			local valid = self._renderer:validateGhostAt(tx, ty)
			self._callbacks.onGhostConfirm(ghost.mode, ghost.itemId, tx, ty, ghost.dir, valid)
		else
			self._callbacks.onGhostCancel()
		end
		return
	end

	-- Priority 1: Avatar click selection
	local hitUserId = self._renderer:pickAvatarAtScreen(gx, gy)
	if hitUserId ~= nil then
		self._callbacks.onAvatarClicked(hitUserId)
		return
	end

	-- Priority 2: Furni click selection (with double-click/double-tap quick toggle!)
	local pickedTx, pickedTy = self._renderer:pickTileAtScreen(gx, gy)
	local hitFurniId = self._renderer:pickFurniAtScreen(gx, gy)
	if hitFurniId ~= nil then
		local now = os.clock()
		local isDouble = (self._lastFurniClickId == hitFurniId) and ((now - self._lastFurniClickAt) <= 0.42)
		self._lastFurniClickId = hitFurniId
		self._lastFurniClickAt = now
		self._callbacks.onFurniClicked(hitFurniId, isDouble)
		-- Walkable furni (rugs, seats, beds, open gates): walk to the EXACT tile highlighted by hover!
		local walkX, walkY = resolveWalkableFurniTile(self._renderer, hitFurniId, pickedTx, pickedTy, gx, gy)
		if walkX ~= nil and walkY ~= nil then
			self._callbacks.onTileClicked(walkX, walkY)
		end
		return
	end

	-- Priority 3: Tile / doorway click (walks to the EXACT tile highlighted by the yellow outline!)
	if pickedTx ~= nil and pickedTy ~= nil then
		local doorX, doorY = self._renderer:getDoorTile()
		if doorX == pickedTx and doorY == pickedTy then
			self._callbacks.onDoorClicked(pickedTx, pickedTy)
		else
			self._callbacks.onTileClicked(pickedTx, pickedTy)
		end
	else
		self._callbacks.onEmptyClicked()
	end
end

function RoomInputController.new(
	renderer: any,
	camera: any,
	callbacks: InputCallbacks
): InputControllerInstance
	local self: ControllerState = {
		_renderer = renderer,
		_camera = camera,
		_callbacks = callbacks,
		_enabled = true,
		_isDragging = false,
		_lastDragPos = nil,
		_lastMousePos = nil,
		_touchStartPos = nil,
		_touchLastPos = nil,
		_touchPanned = false,
		_lastFurniClickId = nil,
		_lastFurniClickAt = 0,
		_connections = {},
	}

	table.insert(
		self._connections,
		UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
			if gameProcessed or not self._enabled then
				return
			end

			local ghost = self._renderer:getPlacementGhost()

			if input.UserInputType == Enum.UserInputType.Keyboard then
				if input.KeyCode == Enum.KeyCode.Z then
					local nextZoom = self._renderer:toggleZoom()
					self._callbacks.onZoomToggled(nextZoom)
					if self._lastMousePos ~= nil then
						updateHoverAt(self, self._lastMousePos.X, self._lastMousePos.Y)
					end
				elseif ghost ~= nil and input.KeyCode == Enum.KeyCode.R then
					self._callbacks.onGhostRotate()
				elseif input.KeyCode == Enum.KeyCode.Escape then
					if ghost ~= nil then
						self._callbacks.onGhostCancel()
					elseif self._callbacks.onEscapePressed ~= nil then
						self._callbacks.onEscapePressed()
					end
				elseif input.KeyCode == Enum.KeyCode.Left then
					self._camera:panBy(32, 0)
				elseif input.KeyCode == Enum.KeyCode.Right then
					self._camera:panBy(-32, 0)
				elseif input.KeyCode == Enum.KeyCode.Up then
					self._camera:panBy(0, 32)
				elseif input.KeyCode == Enum.KeyCode.Down then
					self._camera:panBy(0, -32)
				end
				return
			end

			if input.UserInputType == Enum.UserInputType.MouseButton1 then
				local gx, gy = toGuiInsetPos(input.Position)
				self._lastMousePos = Vector2.new(gx, gy)
				updateHoverAt(self, gx, gy)
				handlePrimaryTap(self, gx, gy)
			elseif input.UserInputType == Enum.UserInputType.Touch then
				local p = Vector2.new(input.Position.X, input.Position.Y)
				self._touchStartPos = p
				self._touchLastPos = p
				self._touchPanned = false
			elseif
				input.UserInputType == Enum.UserInputType.MouseButton2
				or input.UserInputType == Enum.UserInputType.MouseButton3
			then
				if ghost ~= nil and input.UserInputType == Enum.UserInputType.MouseButton2 then
					self._callbacks.onGhostCancel()
					return
				end
				self._isDragging = true
				self._lastDragPos = Vector2.new(input.Position.X, input.Position.Y)
			end
		end)
	)

	table.insert(
		self._connections,
		UserInputService.InputChanged:Connect(function(input: InputObject, gameProcessed: boolean)
			if not self._enabled then
				return
			end
			if input.UserInputType == Enum.UserInputType.MouseMovement then
				local pos = input.Position
				local gx, gy = toGuiInsetPos(pos)
				self._lastMousePos = Vector2.new(gx, gy)
				if self._isDragging and self._lastDragPos ~= nil then
					local dx = pos.X - self._lastDragPos.X
					local dy = pos.Y - self._lastDragPos.Y
					self._camera:panBy(dx, dy)
					self._lastDragPos = Vector2.new(pos.X, pos.Y)
					updateHoverAt(self, gx, gy)
				elseif not gameProcessed then
					updateHoverAt(self, gx, gy)
				else
					self._renderer:setHoverTile(nil, nil)
				end
			elseif input.UserInputType == Enum.UserInputType.MouseWheel and not gameProcessed then
				local dz = input.Position.Z
				local curZoom = self._camera.zoom
				if (dz > 0 and curZoom < 2) or (dz < 0 and curZoom > 1) then
					local nextZoom = self._renderer:toggleZoom()
					self._callbacks.onZoomToggled(nextZoom)
					if self._lastMousePos ~= nil then
						updateHoverAt(self, self._lastMousePos.X, self._lastMousePos.Y)
					end
				end
			elseif input.UserInputType == Enum.UserInputType.Touch and self._touchStartPos ~= nil and self._touchLastPos ~= nil then
				local pos = Vector2.new(input.Position.X, input.Position.Y)
				local totalDx = pos.X - self._touchStartPos.X
				local totalDy = pos.Y - self._touchStartPos.Y
				if not self._touchPanned and (totalDx * totalDx + totalDy * totalDy) >= (TOUCH_PAN_THRESHOLD_PX * TOUCH_PAN_THRESHOLD_PX) then
					self._touchPanned = true
				end
				if self._touchPanned then
					local dx = pos.X - self._touchLastPos.X
					local dy = pos.Y - self._touchLastPos.Y
					self._camera:panBy(dx, dy)
				end
				self._touchLastPos = pos
			end
		end)
	)

	table.insert(
		self._connections,
		UserInputService.InputEnded:Connect(function(input: InputObject)
			if
				input.UserInputType == Enum.UserInputType.MouseButton2
				or input.UserInputType == Enum.UserInputType.MouseButton3
			then
				self._isDragging = false
				self._lastDragPos = nil
			elseif input.UserInputType == Enum.UserInputType.Touch then
				local wasTap = (self._touchStartPos ~= nil) and (not self._touchPanned) and self._enabled
				self._touchStartPos = nil
				self._touchLastPos = nil
				self._touchPanned = false
				if wasTap then
					local gx, gy = toGuiInsetPos(input.Position)
					handlePrimaryTap(self, gx, gy)
				end
			end
		end)
	)

	setmetatable(self :: any, RoomInputController)
	return (self :: any) :: InputControllerInstance
end

function RoomInputController.setEnabled(self: ControllerState, enabled: boolean)
	self._enabled = enabled
	if not enabled then
		self._isDragging = false
		self._lastDragPos = nil
		self._touchStartPos = nil
		self._touchLastPos = nil
		self._touchPanned = false
		self._renderer:setHoverTile(nil, nil)
	end
end

function RoomInputController.destroy(self: ControllerState)
	for _, conn in self._connections do
		conn:Disconnect()
	end
	table.clear(self._connections)
end

return RoomInputController
