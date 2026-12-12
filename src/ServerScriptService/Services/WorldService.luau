--[[
	WorldService
	------------
	Builds the whole factory floor from parts: baseplate, plaza, spawn, six plot
	pads with build grids, signs, claim prompts and decoration. Everything is
	anchored and created once at server start, so there is no per-frame cost.

	Coordinates: a plot pad has origin at the centre of its walkable top.
	Cell (1,1) is the pad's -X/-Z corner.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local Lighting = game:GetService("Lighting")

local Config = require(ReplicatedStorage.PixelFactoryTycoon.Config)

local WorldService = {}

WorldService.plots = {}      -- [index] = plot (official 1..6 plus overflow)
WorldService.folder = nil    -- Workspace.PixelFactoryWorld
WorldService.overflowCount = 0

local Palette = Config.Palette

local function part(
	parent: Instance,
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material?,
	shape: Enum.PartType?
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cframe
	p.Anchored = true
	p.CanCollide = true
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = material or Enum.Material.SmoothPlastic
	p.Color = color
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if shape then
		p.Shape = shape
	end
	p.Parent = parent
	return p
end

local function textPanel(parent: Instance, name: string, size: Vector3, cframe: CFrame, text: string, textColor: Color3)
	local board = part(parent, name, size, cframe, Palette.Ink, Enum.Material.SmoothPlastic)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Gui"
	gui.Face = Enum.NormalId.Front
	gui.CanvasSize = Vector2.new(size.X * 64, size.Y * 64)
	gui.LightInfluence = 0.2
	gui.Parent = board

	local label = Instance.new("TextLabel")
	label.Name = "Text"
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.Arcade
	label.TextScaled = true
	label.TextColor3 = textColor
	label.Text = text
	label.Parent = gui
	return board, label
end

local function lerpColor(a: Color3, b: Color3, alpha: number): Color3
	return Color3.new(
		a.R + (b.R - a.R) * alpha,
		a.G + (b.G - a.G) * alpha,
		a.B + (b.B - a.B) * alpha
	)
end

local function buildLighting()
	for _, name in ipairs({ "PFT_Atmosphere", "PFT_Bloom", "PFT_Color", "PFT_SunRays" }) do
		local existing = Lighting:FindFirstChild(name)
		if existing then
			existing:Destroy()
		end
	end

	local atmosphere = Instance.new("Atmosphere")
	atmosphere.Name = "PFT_Atmosphere"
	atmosphere.Density = 0.28
	atmosphere.Offset = 0.15
	atmosphere.Color = Color3.fromRGB(199, 210, 224)
	atmosphere.Decay = Color3.fromRGB(106, 112, 125)
	atmosphere.Glare = 0.15
	atmosphere.Haze = 1.2
	atmosphere.Parent = Lighting

	local bloom = Instance.new("BloomEffect")
	bloom.Name = "PFT_Bloom"
	bloom.Intensity = 0.55
	bloom.Size = 18
	bloom.Threshold = 1.1
	bloom.Parent = Lighting

	local color = Instance.new("ColorCorrectionEffect")
	color.Name = "PFT_Color"
	color.Brightness = 0.02
	color.Contrast = 0.12
	color.Saturation = 0.18
	color.TintColor = Color3.fromRGB(255, 246, 232)
	color.Parent = Lighting

	local rays = Instance.new("SunRaysEffect")
	rays.Name = "PFT_SunRays"
	rays.Intensity = 0.08
	rays.Spread = 0.6
	rays.Parent = Lighting
end

local function buildBaseplate()
	local base = part(
		WorldService.folder,
		"Baseplate",
		Vector3.new(900, 4, 900),
		CFrame.new(0, Config.BaseY - 4, 0),
		Color3.fromRGB(38, 41, 52),
		Enum.Material.Slate
	)
	base.CanCollide = true
	base.Name = "Ground"

	-- chunky tile pattern on the factory floor
	local tileSize = 50
	for x = -4, 4 do
		for z = -4, 4 do
			local dist = math.abs(x) + math.abs(z)
			local shade = (dist % 2 == 0) and Color3.fromRGB(58, 62, 76) or Color3.fromRGB(52, 56, 69)
			local tile = part(
				WorldService.folder,
				"FloorTile",
				Vector3.new(tileSize - 0.6, 1, tileSize - 0.6),
				CFrame.new(x * tileSize, Config.BaseY - 0.5, z * tileSize),
				shade,
				Enum.Material.Slate
			)
			tile.CanQuery = false
		end
	end
end

local function buildSpawn()
	local plaza = part(
		WorldService.folder,
		"SpawnPlaza",
		Vector3.new(46, 1.2, 46),
		CFrame.new(0, Config.BaseY - 0.6, 0),
		Color3.fromRGB(66, 70, 86),
		Enum.Material.Plastic
	)
	plaza.CanQuery = false

	-- gold inlay ring (four strips, hard edges)
	local ringColor = Palette.Gold
	for _, offset in ipairs({
		{ Vector3.new(0, 0.06, -21), Vector3.new(42, 0.12, 1.4) },
		{ Vector3.new(0, 0.06, 21), Vector3.new(42, 0.12, 1.4) },
		{ Vector3.new(-21, 0.06, 0), Vector3.new(1.4, 0.12, 42) },
		{ Vector3.new(21, 0.06, 0), Vector3.new(1.4, 0.12, 42) },
	}) do
		local pos = offset[1] :: Vector3
		local size = offset[2] :: Vector3
		part(WorldService.folder, "PlazaInlay", size, CFrame.new(pos + Vector3.new(0, Config.BaseY, 0)), ringColor, Enum.Material.Neon)
	end

	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "FactorySpawn"
	spawn.Size = Vector3.new(10, 1, 10)
	spawn.CFrame = CFrame.new(0, Config.BaseY + 0.5, 0)
	spawn.Anchored = true
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.Color = Palette.Teal
	spawn.Material = Enum.Material.SmoothPlastic
	spawn.TopSurface = Enum.SurfaceType.Smooth
	spawn.CanCollide = true
	-- keep the spawn directly in Workspace: nested SpawnLocations are not
	-- reliably picked up by every join path
	spawn.Parent = Workspace

	-- spawn glow cross
	part(WorldService.folder, "SpawnGlow", Vector3.new(8, 0.16, 1.2), CFrame.new(0, Config.BaseY + 1.06, 0), Palette.Teal, Enum.Material.Neon)
	part(WorldService.folder, "SpawnGlow2", Vector3.new(1.2, 0.16, 8), CFrame.new(0, Config.BaseY + 1.06, 0), Palette.Teal, Enum.Material.Neon)

	-- welcome sign behind the spawn
	local signPost = part(WorldService.folder, "SpawnSignPost", Vector3.new(1.2, 12, 1.2), CFrame.new(0, Config.BaseY + 6, -24), Palette.SteelDark, Enum.Material.Metal)
	signPost.CanCollide = false
	local board = part(WorldService.folder, "SpawnSign", Vector3.new(26, 8, 1), CFrame.new(0, Config.BaseY + 13, -24), Palette.Ink, Enum.Material.SmoothPlastic)
	board.CanCollide = false

	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.CanvasSize = Vector2.new(1300, 400)
	gui.LightInfluence = 0
	gui.Parent = board

	local title = Instance.new("TextLabel")
	title.BackgroundTransparency = 1
	title.Size = UDim2.fromScale(1, 0.55)
	title.Position = UDim2.fromScale(0, 0.04)
	title.Font = Enum.Font.Arcade
	title.Text = "PIXEL FACTORY"
	title.TextColor3 = Palette.Gold
	title.TextScaled = true
	title.Parent = gui

	local sub = Instance.new("TextLabel")
	sub.BackgroundTransparency = 1
	sub.Size = UDim2.fromScale(1, 0.3)
	sub.Position = UDim2.fromScale(0, 0.6)
	sub.Font = Enum.Font.Arcade
	sub.Text = "T Y C O O N"
	sub.TextColor3 = Palette.Teal
	sub.TextScaled = true
	sub.Parent = gui

	-- gold trim blocks on the sign
	for i = -5, 5, 2 do
		part(WorldService.folder, "SignTrim", Vector3.new(0.8, 0.8, 0.3), CFrame.new(i * 2.2, Config.BaseY + 9.8, -23.5), Palette.Orange, Enum.Material.Neon).CanCollide = false
	end
end

local function buildDecor()
	-- boundary walls made of chunky blocks
	for _, side in ipairs({ -1, 1 }) do
		for i = -4, 4 do
			local wall = part(
				WorldService.folder,
				"Wall",
				Vector3.new(24, 14, 2),
				CFrame.new(i * 25, Config.BaseY + 7, side * 240),
				Color3.fromRGB(44, 47, 60),
				Enum.Material.Slate
			)
			wall.CanCollide = true
			if i % 2 == 0 then
				part(
					WorldService.folder,
					"WallLight",
					Vector3.new(2, 0.6, 0.4),
					CFrame.new(i * 25, Config.BaseY + 12, side * 238.8),
					Palette.Orange,
					Enum.Material.Neon
				).CanCollide = false
			end
		end
	end
	for _, side in ipairs({ -1, 1 }) do
		for i = -4, 4 do
			part(
				WorldService.folder,
				"Wall",
				Vector3.new(2, 14, 24),
				CFrame.new(side * 240, Config.BaseY + 7, i * 25),
				Color3.fromRGB(44, 47, 60),
				Enum.Material.Slate
			)
		end
	end

	-- smokestacks in the four corners
	for _, corner in ipairs({
		Vector3.new(-190, 0, -190),
		Vector3.new(190, 0, -190),
		Vector3.new(-190, 0, 190),
		Vector3.new(190, 0, 190),
	}) do
		local x, z = corner.X, corner.Z
		part(WorldService.folder, "StackBase", Vector3.new(16, 4, 16), CFrame.new(x, Config.BaseY + 2, z), Palette.SteelDark, Enum.Material.Metal)
		part(WorldService.folder, "Stack", Vector3.new(9, 40, 9), CFrame.new(x, Config.BaseY + 24, z), Color3.fromRGB(96, 100, 112), Enum.Material.Metal)
		part(WorldService.folder, "StackBand", Vector3.new(10, 1.5, 10), CFrame.new(x, Config.BaseY + 16, z), Palette.Orange, Enum.Material.Neon)
		part(WorldService.folder, "StackBand2", Vector3.new(10, 1.5, 10), CFrame.new(x, Config.BaseY + 30, z), Palette.Teal, Enum.Material.Neon)
		part(WorldService.folder, "StackTop", Vector3.new(11, 1.5, 11), CFrame.new(x, Config.BaseY + 44, z), Palette.SteelLight, Enum.Material.Metal)

		-- pixel smoke cubes, static so they cost nothing
		for i = 1, 4 do
			local size = 5 - i * 0.6
			local smoke = part(
				WorldService.folder,
				"Smoke",
				Vector3.new(size, size, size),
				CFrame.new(x + i * 1.8, Config.BaseY + 46 + i * 4.2, z + i * 0.6),
				Color3.fromRGB(210, 214, 222),
				Enum.Material.SmoothPlastic
			)
			smoke.CanCollide = false
			smoke.CanQuery = false
			smoke.Transparency = 0.35 + i * 0.12
		end
	end

	-- cargo crates between the plot rows
	local crateSpots = {
		Vector3.new(-70, 0, 0), Vector3.new(70, 0, 0),
		Vector3.new(-60, 0, 45), Vector3.new(60, 0, -45),
		Vector3.new(-150, 0, 0), Vector3.new(150, 0, 0),
	}
	for i, spot in ipairs(crateSpots) do
		local color = (i % 3 == 0 and Palette.Teal) or (i % 3 == 1 and Palette.Orange or Palette.Gold)
		part(WorldService.folder, "Crate", Vector3.new(7, 7, 7), CFrame.new(spot.X, Config.BaseY + 3.5, spot.Z), Palette.SteelDark, Enum.Material.WoodPlanks)
		part(WorldService.folder, "CrateTrim", Vector3.new(7.4, 0.8, 7.4), CFrame.new(spot.X, Config.BaseY + 6.9, spot.Z), color, Enum.Material.Neon)
		part(WorldService.folder, "CrateSmall", Vector3.new(4, 4, 4), CFrame.new(spot.X + 5, Config.BaseY + 2, spot.Z + 3), Palette.SteelLight, Enum.Material.WoodPlanks)
	end

	-- lamp posts along the mid walkway
	for i = -3, 3 do
		if i ~= 0 then
			local x = i * 30
			part(WorldService.folder, "LampPost", Vector3.new(0.7, 11, 0.7), CFrame.new(x, Config.BaseY + 5.5, 0), Palette.SteelDark, Enum.Material.Metal)
			part(WorldService.folder, "LampHead", Vector3.new(2.2, 0.7, 2.2), CFrame.new(x, Config.BaseY + 11.2, 0), Palette.Gold, Enum.Material.Neon)
		end
	end

	-- conveyor belt running through the plaza (decoration only)
	for i = -4, 4 do
		part(
			WorldService.folder,
			"DecorBelt",
			Vector3.new(8, 0.8, 6),
			CFrame.new(i * 8, Config.BaseY + 0.4, 26),
			Palette.SteelDark,
			Enum.Material.Metal
		)
		if i % 2 == 0 then
			part(
				WorldService.folder,
				"DecorBeltStripe",
				Vector3.new(7, 0.12, 1),
				CFrame.new(i * 8, Config.BaseY + 0.85, 26),
				Palette.Gold,
				Enum.Material.Neon
			).CanCollide = false
		end
	end
end

-- Creates one plot pad + its plot table. `tier` is 1..6, `slot` is unique.
function WorldService.createPlot(slot: number, tier: number, position: Vector3, isOverflow: boolean)
	local def = Config.Plots[tier] or Config.Plots[1]
	local grid = def.grid
	local cell = Config.CellSize
	local size = grid * cell
	local tint = Palette[def.tint] or Palette.Steel
	local origin = Vector3.new(position.X, Config.BaseY, position.Z)

	local model = Instance.new("Model")
	model.Name = string.format("Plot_%02d_%s", slot, def.name)
	model.Parent = WorldService.folder

	-- foundation
	local foundation = part(
		model,
		"Foundation",
		Vector3.new(size + 4, 3, size + 4),
		CFrame.new(origin.X, origin.Y - 1.5, origin.Z),
		Color3.fromRGB(46, 48, 60),
		Enum.Material.Slate
	)
	foundation.CanCollide = true

	-- walkable floor
	local floorColor = lerpColor(Palette.PanelLight, tint, 0.22)
	local floor = part(
		model,
		"Floor",
		Vector3.new(size + 2, 0.6, size + 2),
		CFrame.new(origin.X, origin.Y - 0.3, origin.Z),
		floorColor,
		Enum.Material.SmoothPlastic
	)
	floor.CanQuery = false

	-- neon border
	for _, strip in ipairs({
		{ Vector3.new(size + 3, 0.35, 1), Vector3.new(0, 0.15, -(size / 2 + 1)) },
		{ Vector3.new(size + 3, 0.35, 1), Vector3.new(0, 0.15, size / 2 + 1) },
		{ Vector3.new(1, 0.35, size + 3), Vector3.new(-(size / 2 + 1), 0.15, 0) },
		{ Vector3.new(1, 0.35, size + 3), Vector3.new(size / 2 + 1, 0.15, 0) },
	}) do
		local s = strip[1] :: Vector3
		local o = strip[2] :: Vector3
		part(model, "Border", s, CFrame.new(origin + o), tint, Enum.Material.Neon).CanCollide = false
	end

	-- build grid lines
	for i = 0, grid do
		local offset = -size / 2 + i * cell
		part(
			model,
			"GridLine",
			Vector3.new(size, 0.05, 0.12),
			CFrame.new(origin + Vector3.new(0, 0.04, offset)),
			Color3.fromRGB(28, 30, 40),
			Enum.Material.SmoothPlastic
		).CanCollide = false
		part(
			model,
			"GridLine",
			Vector3.new(0.12, 0.05, size),
			CFrame.new(origin + Vector3.new(offset, 0.04, 0)),
			Color3.fromRGB(28, 30, 40),
			Enum.Material.SmoothPlastic
		).CanCollide = false
	end

	-- corner posts with neon caps
	for _, sign in ipairs({ { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } }) do
		local px = origin.X + sign[1] * (size / 2 + 1)
		local pz = origin.Z + sign[2] * (size / 2 + 1)
		part(model, "CornerPost", Vector3.new(1.2, 4, 1.2), CFrame.new(px, origin.Y + 2, pz), Palette.SteelDark, Enum.Material.Metal)
		part(model, "CornerLamp", Vector3.new(1.4, 0.6, 1.4), CFrame.new(px, origin.Y + 4.2, pz), tint, Enum.Material.Neon)
	end

	-- sign board, facing the middle of the map
	local signZ = origin.Z + (position.Z < 0 and size / 2 + 3 or -(size / 2 + 3))
	local postHeight = 9
	part(model, "SignPost", Vector3.new(1, postHeight, 1), CFrame.new(origin.X, origin.Y + postHeight / 2, signZ), Palette.SteelDark, Enum.Material.Metal)
	local board = part(model, "SignBoard", Vector3.new(16, 5, 0.8), CFrame.new(origin.X, origin.Y + postHeight + 1, signZ), Palette.Ink, Enum.Material.SmoothPlastic)
	board.CanCollide = false
	local gui = Instance.new("BillboardGui")
	gui.Name = "SignGui"
	gui.Size = UDim2.fromScale(16, 5)
	gui.StudsOffsetWorldSpace = Vector3.new(0, 1, 0)
	gui.AlwaysOnTop = false
	gui.MaxDistance = 320
	gui.Adornee = board
	gui.Parent = board

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.BackgroundTransparency = 1
	title.Size = UDim2.fromScale(1, 0.5)
	title.Position = UDim2.fromScale(0, 0.04)
	title.Font = Enum.Font.Arcade
	title.Text = def.name:upper()
	title.TextColor3 = tint
	title.TextScaled = true
	title.Parent = gui

	local subtitle = Instance.new("TextLabel")
	subtitle.Name = "Subtitle"
	subtitle.BackgroundTransparency = 1
	subtitle.Size = UDim2.fromScale(1, 0.34)
	subtitle.Position = UDim2.fromScale(0, 0.56)
	subtitle.Font = Enum.Font.Arcade
	subtitle.Text = "UNCLAIMED"
	subtitle.TextColor3 = Palette.Grey
	subtitle.TextScaled = true
	subtitle.Parent = gui

	-- claim prompt sits on the pad; PlotService connects it
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "ClaimPrompt"
	prompt.ActionText = "Claim Plot"
	prompt.ObjectText = def.name
	prompt.HoldDuration = 0.25
	prompt.MaxActivationDistance = 24
	prompt.RequiresLineOfSight = false
	prompt.Enabled = true
	prompt.Parent = foundation

	local plot = {
		index = slot,
		tier = tier,
		def = def,
		grid = grid,
		size = size,
		origin = origin,
		model = model,
		prompt = prompt,
		signGui = gui,
		tint = tint,
		floor = floor,
		ownerUserId = nil,
		ownerName = nil,
		machines = {},
		machineList = {},
		occupied = {},
		boosterSpeed = 0,
		isOverflow = isOverflow,
	}

	WorldService.plots[slot] = plot
	return plot
end

function WorldService.updatePlotSign(plot: any)
	if not plot.signGui then
		return
	end
	local title = plot.signGui:FindFirstChild("Title")
	local subtitle = plot.signGui:FindFirstChild("Subtitle")
	local role = nil
	if plot.ownerUserId then
		role = plot.ownerName or "PLAYER"
		if title then
			title.Text = plot.def.name:upper()
		end
		if subtitle then
			subtitle.Text = role:upper()
			subtitle.TextColor3 = Palette.Gold
		end
		plot.prompt.Enabled = false
	else
		if subtitle then
			if plot.def.unlockCost > 0 then
				subtitle.Text = "BUY " .. string.format("%d", plot.def.unlockCost)
			else
				subtitle.Text = "UNCLAIMED"
			end
			subtitle.TextColor3 = Palette.Grey
		end
		plot.prompt.Enabled = true
	end
end

function WorldService.getPlot(slot: number)
	return WorldService.plots[slot]
end

function WorldService.getOfficialPlots(): { any }
	local list = {}
	for i = 1, Config.MaxPlotTier do
		if WorldService.plots[i] then
			table.insert(list, WorldService.plots[i])
		end
	end
	return list
end

-- Creates a spare pad when all six official pads are taken in this server.
function WorldService.createOverflowPlot(): any
	WorldService.overflowCount += 1
	local slot = Config.MaxPlotTier + WorldService.overflowCount
	local index = WorldService.overflowCount - 1
	-- spare pads sit to the left and right of the main rows, clear of the walls
	local side = (index % 2 == 0) and 1 or -1
	local row = math.floor(index / 2)
	local x = side * 195
	local z = -140 + row * 85
	local plot = WorldService.createPlot(slot, 1, Vector3.new(x, 0, z), true)
	WorldService.updatePlotSign(plot)
	return plot
end

function WorldService.cellToWorld(plot: any, cx: number, cz: number): Vector3
	local cell = Config.CellSize
	return Vector3.new(
		plot.origin.X + (cx - (plot.grid + 1) / 2) * cell,
		plot.origin.Y,
		plot.origin.Z + (cz - (plot.grid + 1) / 2) * cell
	)
end

function WorldService.machineCFrame(plot: any, cx: number, cz: number, dir: string): CFrame
	local pos = WorldService.cellToWorld(plot, cx, cz)
	local vector = Config.Directions[dir] or Config.Directions.north
	local look = Vector3.new(vector[1], 0, vector[2])
	return CFrame.lookAt(pos, pos + look)
end

-- Returns cell coordinates for a world position, plus whether it is inside.
function WorldService.worldToCell(plot: any, position: Vector3): (number, number, boolean)
	local cell = Config.CellSize
	local fx = (position.X - plot.origin.X) / cell + (plot.grid + 1) / 2
	local fz = (position.Z - plot.origin.Z) / cell + (plot.grid + 1) / 2
	-- cell 1 is centred on fx = 1, so shift by half a cell before flooring
	local cx = math.floor(fx + 0.5)
	local cz = math.floor(fz + 0.5)
	local inside = cx >= 1 and cx <= plot.grid and cz >= 1 and cz <= plot.grid
	return cx, cz, inside
end

function WorldService.init()
	WorldService.folder = Instance.new("Folder")
	WorldService.folder.Name = "PixelFactoryWorld"
	WorldService.folder.Parent = Workspace

	buildLighting()
	buildBaseplate()
	buildSpawn()
	buildDecor()

	-- official six plots: two rows of three
	for i, def in ipairs(Config.Plots) do
		local col = (i - 1) % 3
		local row = math.floor((i - 1) / 3)
		local x = (col - 1) * 120
		local z = (row == 0) and -85 or 85
		local plot = WorldService.createPlot(i, i, Vector3.new(x, 0, z), false)
		WorldService.updatePlotSign(plot)
	end

	local terrain = Workspace:FindFirstChildOfClass("Terrain")
	if terrain then
		terrain.WaterWaveSize = 0
	end
end

return WorldService
