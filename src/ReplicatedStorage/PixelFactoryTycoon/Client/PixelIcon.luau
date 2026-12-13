--[[
	PixelIcon
	---------
	Twenty distinct 6x6 mosaic icons for the machine shop, drawn from plain
	Frames. Same pixel look as the world, no images.

	Pattern characters:
		.  empty
		a  machine accent colour
		d  ink (dark)
		l  steel light
		w  white
		g  gold
		t  teal
		o  orange
		r  red
		e  green

	Each icon is about 30 tiny frames at 40 px, so all twenty cost roughly 600
	light Frames and only while the shop panel is open.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.PixelFactoryTycoon.Config)
local P = Config.Palette

local PixelIcon = {}

local GRID = 6

local PATTERNS = {
	conveyor = {
		"......",
		"aaaaaa",
		"dddddd",
		"aaaaaa",
		"......",
		"......",
	},
	dropper = {
		"aaaaaa",
		".aaaa.",
		"..aa..",
		"..aa..",
		"..dd..",
		"......",
	},
	premiumDropper = {
		"aaaaaa",
		".awwa.",
		".aawa.",
		"..aa..",
		"..gg..",
		"......",
	},
	seller = {
		"..gg..",
		".gddg.",
		".gddg.",
		"..gg..",
		".aaaa.",
		"......",
	},
	collector = {
		".a..a.",
		".aaaa.",
		"..aa..",
		".a..a.",
		".a..a.",
		"......",
	},
	storage = {
		".aaaa.",
		".aaaa.",
		"..dd..",
		".aaaa.",
		".aaaa.",
		"......",
	},
	upgrader2 = {
		"..aa..",
		".a..a.",
		"a....a",
		"..aa..",
		"..aa..",
		"......",
	},
	furnace = {
		"aaaaaa",
		"adddda",
		"adoood",
		"adoood",
		"adddda",
		"......",
	},
	washer = {
		".aaaa.",
		"atttta",
		"atddta",
		"atddta",
		"atttta",
		".aaaa.",
	},
	painter = {
		"..aa..",
		".aaaa.",
		".aaaa.",
		".aaaa.",
		".aaaa.",
		"..aa..",
	},
	upgrader5 = {
		"aaaaaa",
		".dddd.",
		"aaaaaa",
		".dddd.",
		"aaaaaa",
		"......",
	},
	booster = {
		"...aa.",
		"..aa..",
		".aaaa.",
		"...aa.",
		"..aa..",
		".a....",
	},
	upgrader10 = {
		"..aa..",
		".a..a.",
		"aa..aa",
		".a..a.",
		"..aa..",
		"......",
	},
	splitter = {
		"aa....",
		"..aa..",
		"....aa",
		"....aa",
		"..aa..",
		"aa....",
	},
	compactor = {
		"aaaaaa",
		"..dd..",
		"..dd..",
		"aaaaaa",
		".dddd.",
		"......",
	},
	qualityLab = {
		"..aa..",
		"..aa..",
		".aaaa.",
		"aaaaaa",
		"aaaaaa",
		".aaaa.",
	},
	recycler = {
		"..aa..",
		".a..a.",
		"a....a",
		".aaaa.",
		".a..a.",
		"...aa.",
	},
	autoRepair = {
		"..aa..",
		"..aa..",
		"aaaaaa",
		"aaaaaa",
		"..aa..",
		"..aa..",
	},
	upgrader20 = {
		"..aa..",
		".a..a.",
		"a....a",
		".a..a.",
		"..aa..",
		"..gg..",
	},
	megaFurnace = {
		"a....a",
		"a....a",
		"aaaaaa",
		"adoood",
		"adoood",
		"aaaaaa",
	},
}

local FALLBACK = {
	"aaaaaa",
	"a....a",
	"a....a",
	"a....a",
	"a....a",
	"aaaaaa",
}

local COLOR = {
	d = P.Ink,
	l = P.SteelLight,
	w = P.White,
	g = P.Gold,
	t = P.Teal,
	o = P.Orange,
	r = P.Red,
	e = P.Green,
}

-- Draws an icon centred in parent. size is the icon's square edge in pixels.
function PixelIcon.draw(parent: Instance, machineType: string, size: number, accent: Color3?): Frame
	local pattern = PATTERNS[machineType] or FALLBACK
	local holder = Instance.new("Frame")
	holder.Name = "PixelIcon"
	holder.BackgroundTransparency = 1
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	holder.Position = UDim2.fromScale(0.5, 0.5)
	holder.Size = UDim2.fromOffset(size, size)
	holder.ClipsDescendants = false
	holder.Parent = parent

	local cell = size / GRID
	local step = math.floor(cell + 0.5)
	local offset = math.floor((size - step * GRID) / 2)
	local accentColor = accent or P.Gold

	for row = 1, GRID do
		local line = pattern[row] or "......"
		for col = 1, GRID do
			local char = string.sub(line, col, col)
			if char ~= "." then
				local color = char == "a" and accentColor or COLOR[char]
				if color then
					local pixel = Instance.new("Frame")
					pixel.Name = "px"
					pixel.BorderSizePixel = 0
					pixel.BackgroundColor3 = color
					pixel.Size = UDim2.fromOffset(step, step)
					pixel.Position = UDim2.fromOffset(offset + (col - 1) * step, offset + (row - 1) * step)
					pixel.Parent = holder
				end
			end
		end
	end

	return holder
end

function PixelIcon.has(machineType: string): boolean
	return PATTERNS[machineType] ~= nil
end

function PixelIcon.count(): number
	local total = 0
	for _ in pairs(PATTERNS) do
		total += 1
	end
	return total
end

return PixelIcon
