--!strict
-- habbo/movie.txt sets 24 fps. Balloon Manager advances by 3, 7 or 21 pixels per tick.
local Constants = require("../Config/Constants")
local Timing = {}

function Timing.step(backlog: number): number
	local pitch = Constants.BALLOON_VERTICAL_SPACING
	if backlog >= 2 then return pitch end
	if backlog == 1 then return pitch / Constants.BALLOON_SCROLL_STEP end
	return Constants.BALLOON_SCROLL_STEP
end

function Timing.advance(remainder: number, dt: number): (number, number)
	local ticks = remainder + math.max(0, dt) * 24
	local whole = math.floor(ticks + 1e-9)
	return math.min(whole, 24), math.max(0, ticks - whole)
end

return table.freeze(Timing)
