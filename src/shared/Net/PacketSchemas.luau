--!strict
--[[
	PacketSchemas.luau
	Typed client-server packet definitions and RemoteEvent registry for Hablox v1 (Milestones 1–4).
]]

export type AvatarSnapshot = {
	userId: number,
	name: string,
	figure: string,
	gender: "M" | "F",
	motto: string,
	badgeCode: string,
	badgeVisible: boolean,
	ownedBadges: { string },
	x: number,
	y: number,
	z: number,
	bodyDir: number,
	headDir: number,
	action: string, -- "std" | "wlk" | "sit" | "lay" | "dance"
	danceStyle: number,
	isMoving: boolean,
	targetX: number?,
	targetY: number?,
	targetZ: number?,
}

export type PlacedFurniPacket = {
	itemId: string,
	defId: string,
	dedication: string?,
	ownerUserId: number,
	ownerName: string,
	x: number,
	y: number,
	z: number,
	dir: number,
	state: number,
}

export type HandItemPacket = {
	itemId: string,
	defId: string,
	dedication: string?,
}

export type RoomAccessMode = "open" | "doorbell" | "password"

export type RoomSummary = {
	roomId: string,
	name: string,
	description: string,
	ownerUserId: number,
	ownerName: string,
	roomType: "public" | "private",
	modelId: string,
	occupantCount: number,
	maxUsers: number,
	accessMode: RoomAccessMode?,
	category: string?,
	showOwner: boolean?,
}

export type RoomSnapshotPacket = {
	roomId: string,
	name: string,
	description: string,
	ownerUserId: number,
	ownerName: string,
	roomType: "public" | "private",
	modelId: string,
	doorX: number,
	doorY: number,
	doorZ: number,
	doorDir: number,
	floorId: string,
	wallId: string,
	accessMode: RoomAccessMode,
	rightsUserIds: { number },
	heightmap: string,
	avatars: { AvatarSnapshot },
	furni: { PlacedFurniPacket },
	availableRooms: { RoomSummary },
}

export type AvatarStepPacket = {
	userId: number,
	fromX: number,
	fromY: number,
	fromZ: number,
	toX: number,
	toY: number,
	toZ: number,
	bodyDir: number,
	headDir: number,
	durationMs: number,
}

export type AvatarStopPacket = {
	userId: number,
	x: number,
	y: number,
	z: number,
	bodyDir: number,
	headDir: number,
	action: string,
}

export type AvatarUpdatedPacket = {
	userId: number,
	figure: string?,
	gender: ("M" | "F")?,
	motto: string?,
	badgeCode: string?,
	badgeVisible: boolean?,
	bodyDir: number?,
	headDir: number?,
	action: string?,
	danceStyle: number?,
	wave: boolean?,
	speak: boolean?,
	gesture: string?,
}

export type AvatarLeftPacket = {
	userId: number,
}

export type LeftRoomPacket = {
	availableRooms: { RoomSummary },
}

export type NavigatorListPacket = {
	rooms: { RoomSummary }?,
	requestId: number?,
	creationFailed: boolean?,
	favourites: {string}?,
	createdRoomId: string?,
	createdRoomName: string?,
}

export type InventorySnapshotPacket = {
	page: number,
	pages: number,
	pageRequest: boolean,
	tradeItems: { HandItemPacket }?,
	items: { HandItemPacket },
}

export type FurniRemovedPacket = {
	itemId: string,
}

export type RoomStyleUpdatedPacket = {
	roomId: string,
	wallId: string,
	floorId: string,
}

-- =========================================================================
-- Milestone 4: Economy, Safe Trading, Console/Friends & Room Permissions
-- =========================================================================

export type LedgerEntryPacket = {
	timestamp: number,
	delta: number,
	balanceAfter: number,
	reason: string,
}

export type PurseUpdatedPacket = {
	credits: number,
	canClaimDaily: boolean,
	ledger: { LedgerEntryPacket },
}

export type TradeOfferSide = {
	userId: number,
	name: string,
	items: { HandItemPacket },
	accepted: boolean,
	confirmed: boolean,
}

export type TradeStateUpdatedPacket = {
	handItems: { HandItemPacket }?,
	active: boolean,
	tradeId: string?,
	phase: "open" | "confirming" | "completed" | "cancelled",
	confirmUnlockAt: number?,
	secondsRemaining: number?,
	reason: string?,
	selfSide: TradeOfferSide?,
	partnerSide: TradeOfferSide?,
}

export type FriendEntryPacket = {
	userId: number,
	name: string,
	motto: string,
	online: boolean,
	roomId: string?,
	roomName: string?,
}

export type FriendRequestPacket = {
	fromUserId: number,
	fromName: string,
}

export type ConsoleSnapshotPacket = {
	friends: { FriendEntryPacket },
	incomingRequests: { FriendRequestPacket },
}

export type ConsolePMReceivedPacket = {
	fromUserId: number,
	fromName: string,
	toUserId: number,
	text: string,
	sentAt: number,
}

export type ConsoleSearchMatchPacket = {
	userId: number,
	name: string,
	motto: string,
	figure: string,
	gender: "M" | "F",
	online: boolean,
	roomName: string?,
	isFriend: boolean,
}

export type ConsoleSearchResultPacket = {
	query: string,
	results: { ConsoleSearchMatchPacket },
}

export type DoorbellRingingPacket = {
	roomId: string,
	visitorUserId: number,
	visitorName: string,
}

export type RoomPermissionsUpdatedPacket = {
	roomId: string,
	accessMode: RoomAccessMode,
	rightsUserIds: { number },
}

export type SystemErrorPacket = {
	code: string,
	message: string,
}

local PacketSchemas = {}

PacketSchemas.RemoteNames = table.freeze({
	-- Client -> Server (Milestone 1)
	RequestWalk = "RequestWalk",
	RequestSwitchRoom = "RequestSwitchRoom",
	RequestRoomSnapshot = "RequestRoomSnapshot",

	-- Client -> Server (Milestone 2)
	RequestLeaveRoom = "RequestLeaveRoom",
	RequestNavigatorList = "RequestNavigatorList",
	RequestFavourite = "RequestFavourite",
	RequestCreateRoom = "RequestCreateRoom",
	RequestUpdateLook = "RequestUpdateLook",
	RequestUpdateMotto = "RequestUpdateMotto",
	RequestSetBadge = "RequestSetBadge",
	RequestAvatarAction = "RequestAvatarAction",
	RequestLookAt = "RequestLookAt",

	-- Client -> Server (Milestone 3: Furniture & Room Building)
	RequestInventory = "RequestInventory",
	RequestCatalogAcquire = "RequestCatalogAcquire",
	RequestPlaceFurni = "RequestPlaceFurni",
	RequestMoveFurni = "RequestMoveFurni",
	RequestPickupFurni = "RequestPickupFurni",
	RequestToggleFurni = "RequestToggleFurni",
	RequestSetRoomStyle = "RequestSetRoomStyle",

	-- Client -> Server (Milestone 4: Economy, Trading, Friends Console & Room Permissions)
	RequestClaimDailyCredits = "RequestClaimDailyCredits",
	RequestRedeemVoucher = "RequestRedeemVoucher",
	RequestTradeStart = "RequestTradeStart",
	RequestTradeAddItem = "RequestTradeAddItem",
	RequestTradeRemoveItem = "RequestTradeRemoveItem",
	RequestTradeAccept = "RequestTradeAccept",
	RequestTradeConfirm = "RequestTradeConfirm",
	RequestTradeCancel = "RequestTradeCancel",
	RequestFriendAdd = "RequestFriendAdd",
	RequestFriendRespond = "RequestFriendRespond",
	RequestFriendRemove = "RequestFriendRemove",
	RequestFriendFollow = "RequestFriendFollow",
	RequestConsolePM = "RequestConsolePM",
	RequestConsoleSearch = "RequestConsoleSearch",
	RequestRoomAccessUpdate = "RequestRoomAccessUpdate",
	RequestRoomRightsUpdate = "RequestRoomRightsUpdate",
	RequestRoomKick = "RequestRoomKick",
	RequestDoorbellResponse = "RequestDoorbellResponse",

	-- Server -> Client (Milestone 1)
	RoomSnapshot = "RoomSnapshot",
	AvatarJoined = "AvatarJoined",
	AvatarLeft = "AvatarLeft",
	AvatarStep = "AvatarStep",
	AvatarStop = "AvatarStop",
	SystemError = "SystemError",

	-- Server -> Client (Milestone 2)
	LeftRoom = "LeftRoom",
	NavigatorList = "NavigatorList",
	AvatarUpdated = "AvatarUpdated",

	-- Server -> Client (Milestone 3: Furniture & Room Building)
	InventorySnapshot = "InventorySnapshot",
	FurniPlaced = "FurniPlaced",
	FurniUpdated = "FurniUpdated",
	FurniRemoved = "FurniRemoved",
	RoomStyleUpdated = "RoomStyleUpdated",

	-- Server -> Client (Milestone 4: Economy, Trading, Friends Console & Room Permissions)
	PurseUpdated = "PurseUpdated",
	TradeStateUpdated = "TradeStateUpdated",
	ConsoleSnapshot = "ConsoleSnapshot",
	ConsolePMReceived = "ConsolePMReceived",
	ConsoleSearchResult = "ConsoleSearchResult",
	DoorbellRinging = "DoorbellRinging",
	RoomPermissionsUpdated = "RoomPermissionsUpdated",
})

return table.freeze(PacketSchemas)
