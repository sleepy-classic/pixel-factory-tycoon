--[[
	Effects
	-------
	One shared client tick for every bit of juice.

	* Every animation (machine motion, part easing, coin flights, dust) is
	  driven by the single RenderStepped loop in Effects.init. Nothing else in
	  the client connects its own loop, so a phone pays for one pass per frame.
	* Every effect is pooled and created once at boot. No Instance.new runs
	  inside the tick, which is the rule the build check enforces.
	* The extra part budget stays under 250:
	      PartView parts 176 + PartView sparks 24 + dust 16 = 216.

	Effects.coinFly and Effects.dust are the only entry points the HUD and the
	part renderer need.
]]

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.PixelFactoryTycoon.Config)
local P = Config.Palette

local Effects = {}

-- Pool sizes. PartView reads PART_POOL and SPARK_POOL, so the budget is
-- counted in exactly one place.
Effects.PART_POOL = 176
Effects.SPARK_POOL = 24
Effects.DUST_POOL = 16
Effects.COIN_POOL = 12
Effects.PART_LIMIT = 250 -- the hard extra part budget from the brief

Effects.onCoinArrive = nil -- set by the HUD: gold flash on the counter

local booted = false
local folder: Folder? = nil
local coinLayer: Instance? = nil
local clock = 0
local updaters = {}

local dust = {}   -- array of { part, life, ttl, vx, vy, vz, size }
local dustCursor = 1
local coins = {}  -- array of { frame, from, to, t, active }
local coinCursor = 1

local function makeDustPart(): Part
	local part = Instance.new("Part")
	part.Name = "PFTDust"
	part.Size = Vector3.new(0.55, 0.55, 0.55)
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	part.Color = P.SteelLight
	part.Transparency = 1
	part.Parent = folder
	return part
end

local function makeCoinFrame(): Frame
	local frame = Instance.new("Frame")
	frame.Name = "CoinFly"
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Size = UDim2.fromOffset(14, 14)
	frame.BackgroundColor3 = P.Gold
	frame.BorderSizePixel = 0
	frame.Visible = false
	frame.ZIndex = 40
	frame.Parent = coinLayer
	local stroke = Instance.new("UIStroke")
	stroke.Color = P.Ink
	stroke.Thickness = 2
	stroke.LineJoinMode = Enum.LineJoinMode.Miter
	stroke.Parent = frame
	return frame
end

-- Registers an updater with the shared tick. Returns nothing; updaters live
-- for the session, which is what the client needs.
function Effects.step(fn: (number) -> ())
	table.insert(updaters, fn)
end

function Effects.time(): number
	return clock
end

-- A gold square flies from a screen point to the coin counter.
function Effects.coinFly(from: Vector2, to: Vector2)
	for _ = 1, #coins do
		local entry = coins[coinCursor]
		coinCursor = coinCursor % #coins + 1
		if entry and not entry.active then
			entry.active = true
			entry.t = 0
			entry.from = from
			entry.to = to
			entry.frame.Position = UDim2.fromOffset(from.X, from.Y)
			entry.frame.Size = UDim2.fromOffset(16, 16)
			entry.frame.BackgroundTransparency = 0
			entry.frame.Visible = true
			return
		end
	end
end

-- A short dust puff where a machine was placed.
function Effects.dust(position: Vector3)
	for _ = 1, 4 do
		local entry = dust[dustCursor]
		dustCursor = dustCursor % #dust + 1
		if entry then
			local angle = math.random() * math.pi * 2
			local speed = 2.2 + math.random() * 2.6
			entry.life = 0
			entry.ttl = 0.32 + math.random() * 0.14
			entry.vx = math.cos(angle) * speed
			entry.vz = math.sin(angle) * speed
			entry.vy = 1.6 + math.random() * 1.8
			entry.size = 0.35 + math.random() * 0.35
			entry.part.Size = Vector3.new(entry.size, entry.size, entry.size)
			entry.part.Position = position + Vector3.new(
				(math.random() - 0.5) * 1.2,
				math.random() * 0.4,
				(math.random() - 0.5) * 1.2
			)
			entry.part.Transparency = 0.15
		end
	end
end

function Effects.extraParts(): number
	return Effects.PART_POOL + Effects.SPARK_POOL + Effects.DUST_POOL
end

function Effects.budgetLine(): string
	return string.format(
		"[PFT Effects] pools: parts=%d sparks=%d dust=%d coins=%d | extra parts %d/%d",
		Effects.PART_POOL,
		Effects.SPARK_POOL,
		Effects.DUST_POOL,
		Effects.COIN_POOL,
		Effects.extraParts(),
		Effects.PART_LIMIT
	)
end

-- One tick. No Instance.new below this line.
local function tick(delta: number)
	clock += math.min(delta, 0.1)

	for _, fn in ipairs(updaters) do
		fn(delta)
	end

	for _, entry in ipairs(dust) do
		if entry.part.Transparency < 1 then
			entry.life += delta
			if entry.life >= entry.ttl then
				entry.part.Transparency = 1
			else
				local k = entry.life
				entry.part.Position = entry.part.Position + Vector3.new(entry.vx, entry.vy, entry.vz) * delta
				entry.vx *= 0.92
				entry.vz *= 0.92
				entry.vy = entry.vy * 0.94 + 0.5 * delta
				entry.part.Transparency = 0.15 + (k / entry.ttl) * 0.85
			end
		end
	end

	for _, entry in ipairs(coins) do
		if entry.active then
			entry.t += delta / 0.34
			local t = math.min(entry.t, 1)
			local eased = t * t
			local x = entry.from.X + (entry.to.X - entry.from.X) * eased
			local y = entry.from.Y + (entry.to.Y - entry.from.Y) * eased - math.sin(t * math.pi) * 18
			entry.frame.Position = UDim2.fromOffset(x, y)
			entry.frame.Size = UDim2.fromOffset(16 - 8 * t, 16 - 8 * t)
			if t >= 1 then
				entry.active = false
				entry.frame.Visible = false
				if Effects.onCoinArrive then
					Effects.onCoinArrive()
				end
			end
		end
	end
end

function Effects.init(layer: Instance?)
	if booted then
		coinLayer = layer or coinLayer
		return
	end
	booted = true
	coinLayer = layer

	folder = Instance.new("Folder")
	folder.Name = "PFT_Effects"
	folder.Parent = Workspace

	for _ = 1, Effects.DUST_POOL do
		table.insert(dust, { part = makeDustPart(), life = 0, ttl = 0, vx = 0, vy = 0, vz = 0, size = 0.5 })
	end
	if coinLayer then
		for _ = 1, Effects.COIN_POOL do
			table.insert(coins, { frame = makeCoinFrame(), from = Vector2.new(0, 0), to = Vector2.new(0, 0), t = 1, active = false })
		end
	end

	RunService.RenderStepped:Connect(tick)
	print(Effects.budgetLine())
end

return Effects
