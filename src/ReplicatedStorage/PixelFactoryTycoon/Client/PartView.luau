--[[
	PartView
	--------
	Client renderer for the server's part simulation.

	The server sends a flat snapshot (id, x, y, z, colour, plot) at Config.SyncHz.
	This module keeps a pool of cubes and smoothly moves them to their targets,
	so 200+ parts cost the network very little and never create Instances per frame.

	It also owns the sell feedback: gold "+N" popups and small neon cube bursts,
	both pooled.
]]

local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")
local Players = game:GetService("Players")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.PixelFactoryTycoon.Config)
local Util = require(ReplicatedStorage.PixelFactoryTycoon.Util)
local Theme = require(script.Parent.Theme)
local Effects = require(script.Parent.Effects)

local PartView = {}

-- Hooks set by App: coin fly to the counter and the buy pop.
PartView.onCoinFly = nil
PartView.onBuild = nil

local STRIDE = 6
-- Pool caps come from Effects, so one module owns the extra part budget.
local MAX_PARTS = Effects.PART_POOL
local MAX_POPUPS = 14
local MAX_CUBES = Effects.SPARK_POOL

local folder: Folder? = nil
local active: { [number]: any } = {}   -- id -> { part, target, colorIndex, plot, angle }
local pool: { Part } = {}
local popups: { any } = {}
local cubes: { Part } = {}

local function paletteColor(index: number): Color3
	local colors = Config.PartValueColors
	return colors[math.clamp(index, 1, #colors)]
end

local function createPart(): Part
	local part = Instance.new("Part")
	part.Name = "PixelPart"
	part.Size = Vector3.new(Config.PartSize, Config.PartSize, Config.PartSize)
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = folder
	return part
end

local function acquire(): Part
	local part = table.remove(pool)
	if part then
		part.Transparency = 0
		return part
	end
	return createPart()
end

local function release(part: Part)
	part.Transparency = 1
	if #pool < MAX_PARTS then
		table.insert(pool, part)
	else
		part:Destroy()
	end
end

local function createPopup(): any
	local part = Instance.new("Part")
	part.Name = "SalePopup"
	part.Size = Vector3.new(0.2, 0.2, 0.2)
	part.Transparency = 1
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Parent = folder

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "Gui"
	billboard.Size = UDim2.fromOffset(180, 60)
	billboard.AlwaysOnTop = true
	billboard.LightInfluence = 0
	billboard.MaxDistance = 220
	billboard.Adornee = part
	billboard.StudsOffsetWorldSpace = Vector3.new(0, 0.5, 0)
	billboard.Parent = part

	local label = Theme.label({
		name = "Text",
		text = "",
		size = UDim2.fromScale(1, 1),
		color = Config.Palette.Gold,
		textSize = 44,
		align = Enum.TextXAlignment.Center,
		parent = billboard,
	})

	return { part = part, billboard = billboard, label = label, busy = false }
end

local function createCube(): Part
	local part = Instance.new("Part")
	part.Name = "PixelSparks"
	part.Size = Vector3.new(0.5, 0.5, 0.5)
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.Neon
	part.Transparency = 1
	part.Parent = folder
	return part
end

local function coinPopup(position: Vector3, value: number)
	local popup = nil
	for _, entry in ipairs(popups) do
		if not entry.busy then
			popup = entry
			break
		end
	end
	if not popup then
		return
	end
	popup.busy = true
	popup.part.Position = position
	popup.billboard.StudsOffsetWorldSpace = Vector3.new(0, 1, 0)
	popup.label.Text = "+" .. Util.formatNumber(value)
	popup.label.TextTransparency = 0
	popup.label.TextColor3 = Config.Palette.Gold

	TweenService:Create(popup.billboard, TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		StudsOffsetWorldSpace = Vector3.new(0, 5.5, 0),
	}):Play()
	TweenService:Create(popup.label, TweenInfo.new(0.9), { TextTransparency = 1 }):Play()

	task.delay(1, function()
		popup.busy = false
	end)
end

local function sparkBurst(position: Vector3, color: Color3, count: number)
	for _ = 1, count do
		local part = table.remove(cubes)
		if not part then
			return
		end
		part.Transparency = 0
		part.Color = color
		part.Position = position
		part.Size = Vector3.new(0.5, 0.5, 0.5)

		local offset = Vector3.new(
			(math.random() - 0.5) * 4,
			math.random() * 3 + 1,
			(math.random() - 0.5) * 4
		)
		local target = position + offset
		TweenService:Create(part, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Position = target,
			Size = Vector3.new(0.1, 0.1, 0.1),
			Transparency = 1,
		}):Play()
		task.delay(0.5, function()
			if #cubes < MAX_CUBES then
				table.insert(cubes, part)
			end
		end)
	end
end

local function onSnapshot(data: any)
	if type(data) ~= "table" then
		return
	end
	local seen: { [number]: boolean } = {}
	local seenCount = 0

	local index = 1
	while index + STRIDE - 1 <= #data do
		local id = data[index]
		local x = data[index + 1]
		local y = data[index + 2]
		local z = data[index + 3]
		local colorIndex = data[index + 4]
		local plotIndex = data[index + 5]
		index += STRIDE

		if type(id) == "number" and type(x) == "number" then
			seen[id] = true
			seenCount += 1
			local entry = active[id]
			if not entry then
				if seenCount > MAX_PARTS then
					continue
				end
				local part = acquire()
				part.Color = paletteColor(colorIndex)
				part.CFrame = CFrame.new(x, y, z) * CFrame.Angles(0, (id % 4) * (math.pi / 2), 0)
				entry = {
					part = part,
					target = Vector3.new(x, y, z),
					colorIndex = colorIndex,
					plot = plotIndex,
				}
				active[id] = entry
			else
				entry.target = Vector3.new(x, y, z)
				if entry.colorIndex ~= colorIndex then
					entry.colorIndex = colorIndex
					entry.part.Color = paletteColor(colorIndex)
				end
			end
		end
	end

	for id, entry in pairs(active) do
		if not seen[id] then
			release(entry.part)
			active[id] = nil
		end
	end
end

local function onFx(event: any)
	if type(event) ~= "table" then
		return
	end
	if event.kind == "sales" and type(event.list) == "table" then
		local count = 0
		for _, sale in ipairs(event.list) do
			if count >= 12 then
				break
			end
			count += 1
			local position = Vector3.new(sale.x, sale.y, sale.z)
			if sale.v and sale.v > 0 then
				coinPopup(position, sale.v)
				sparkBurst(position, Config.Palette.Gold, 2)
				if count <= 2 and PartView.onCoinFly then
					PartView.onCoinFly(position)
				end
			else
				sparkBurst(position, Config.Palette.Teal, 2)
			end
		end
	end
	if event.kind == "build" then
		-- The server sends the world point, so the puff lands on the new machine.
		if type(event.wx) == "number" and type(event.wz) == "number" then
			Effects.dust(Vector3.new(event.wx, event.wy or 13, event.wz))
		end
		if PartView.onBuild then
			PartView.onBuild(event)
		end
	end
end

function PartView.init(remotes: any)
	folder = Instance.new("Folder")
	folder.Name = "PFT_ClientParts"
	folder.Parent = Workspace

	for _ = 1, MAX_POPUPS do
		table.insert(popups, createPopup())
	end
	for _ = 1, MAX_CUBES do
		table.insert(cubes, createCube())
	end

	remotes.PartsSync.OnClientEvent:Connect(onSnapshot)
	remotes.FxEvent.OnClientEvent:Connect(onFx)

	-- Rides the one shared Effects tick; nothing is created in here.
	Effects.step(function(delta)
		local alpha = 1 - math.exp(-delta * 18)
		for _, entry in pairs(active) do
			local current = entry.part.Position
			if (current - entry.target).Magnitude > 0.02 then
				entry.part.Position = current:Lerp(entry.target, alpha)
			else
				entry.part.Position = entry.target
			end
		end
	end)
end

function PartView.clearPart(pos: Vector3)
	sparkBurst(pos, Config.Palette.Orange, 4)
end

-- Exposed for tests / cleanup; not needed in normal play.
function PartView.count(): number
	local count = 0
	for _ in pairs(active) do
		count += 1
	end
	return count
end

return PartView
