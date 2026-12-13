--[[
	WorldService
	------------
	Builds the whole factory floor from parts: ground, plaza, spawn, shop house,
	six plot pads with fences, lamps and a conveyor lane, trees, rocks, hills and
	a distant skyline. Everything is anchored and created once at server start.

	Lighting lives in default.project.json (Future technology, shadow softness,
	Atmosphere, Sky, Bloom, ColorCorrection), so nothing here fights Studio.

	Materials do the visual work:
	  ground  Grass / Ground     path  Cobblestone
	  plot    Concrete           walls Metal (reflectance 0.1)
	  belts   Rubber             crates Wood
	  accents Neon only

	Coordinates: a plot pad has origin at the centre of its walkable top.
	Cell (1,1) is the pad's -X/-Z corner. Plot tops sit 2 studs above the ground
	top (Config.BaseY) on a foundation, so no plot floats.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.PixelFactoryTycoon.Config)
local FactoryLook = require(ReplicatedStorage.PixelFactoryTycoon.FactoryLook)

local WorldService = {}

WorldService.plots = {}      -- [index] = plot (official 1..6 plus overflow)
WorldService.folder = nil    -- Workspace.PixelFactoryWorld
WorldService.overflowCount = 0
WorldService.groundTop = Config.BaseY
WorldService.plotLift = 2    -- foundation height: plot floor = groundTop + lift

local Palette = Config.Palette

local MAT = {
	Ground = Enum.Material.Grass,
	GroundRock = Enum.Material.Ground,
	Concrete = Enum.Material.Concrete,
	Metal = Enum.Material.Metal,
	Corroded = Enum.Material.CorrodedMetal,
	Rubber = Enum.Material.Rubber,
	Wood = Enum.Material.WoodPlanks,
	Cobble = Enum.Material.Cobblestone,
	Slate = Enum.Material.Slate,
	Neon = Enum.Material.Neon,
	Brick = Enum.Material.Brick,
}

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
	p.CastShadow = true
	p.Material = material or MAT.Concrete
	p.Color = color
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if shape then
		p.Shape = shape
	end
	if p.Material == MAT.Metal then
		p.Reflectance = 0.1
	end
	p.Parent = parent
	return p
end

local function textPanel(parent: Instance, name: string, size: Vector3, cframe: CFrame, text: string, textColor: Color3)
	local board = part(parent, name, size, cframe, Color3.fromRGB(46, 34, 22), MAT.Wood)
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

local function shade(c: Color3, amount: number): Color3
	return Color3.new(math.clamp(c.R * amount, 0, 1), math.clamp(c.G * amount, 0, 1), math.clamp(c.B * amount, 0, 1))
end

local function lerpColor(a: Color3, b: Color3, alpha: number): Color3
	return Color3.new(
		a.R + (b.R - a.R) * alpha,
		a.G + (b.G - a.G) * alpha,
		a.B + (b.B - a.B) * alpha
	)
end

local function pointLight(parent: BasePart, color: Color3, range: number, brightness: number)
	local light = Instance.new("PointLight")
	light.Name = "LampLight"
	light.Color = color
	light.Range = range
	light.Brightness = brightness
	light.Shadows = false
	light.Parent = parent
	return light
end

-- ---------------------------------------------------------------------------
-- Ground, paths, spawn plaza
-- ---------------------------------------------------------------------------
local function buildGround()
	local base = part(
		WorldService.folder,
		"Ground",
		Vector3.new(900, 8, 900),
		CFrame.new(0, Config.BaseY - 4, 0),
		Color3.fromRGB(74, 96, 58),
		MAT.Ground
	)
	base.CanQuery = false

	-- chunky grass tiles with two mown shades
	for x = -4, 4 do
		for z = -4, 4 do
			local dist = math.abs(x) + math.abs(z)
			local shade = (dist % 2 == 0) and Color3.fromRGB(92, 122, 70) or Color3.fromRGB(84, 112, 64)
			part(
				WorldService.folder,
				"GrassTile",
				Vector3.new(99, 1, 99),
				CFrame.new(x * 100, Config.BaseY - 0.5, z * 100),
				shade,
				MAT.Ground
			)
		end
	end

	-- cobblestone walkway ring around the hub and the two plot rows
	for _, strip in ipairs({
		{ Vector3.new(0, 0, 0), Vector3.new(70, 1.1, 26) },
		{ Vector3.new(0, 0, -46), Vector3.new(200, 1.1, 14) },
		{ Vector3.new(0, 0, 46), Vector3.new(200, 1.1, 14) },
		{ Vector3.new(-100, 0, 0), Vector3.new(14, 1.1, 78) },
		{ Vector3.new(100, 0, 0), Vector3.new(14, 1.1, 78) },
	}) do
		local pos = strip[1] :: Vector3
		local size = strip[2] :: Vector3
		part(WorldService.folder, "Path", size, CFrame.new(pos.X, Config.BaseY + 0.05, pos.Z), Color3.fromRGB(96, 96, 100), MAT.Cobble)
	end
end

local function buildSpawn()
	local plaza = part(
		WorldService.folder,
		"SpawnPlaza",
		Vector3.new(58, 1.2, 58),
		CFrame.new(0, Config.BaseY + 0.1, 0),
		Color3.fromRGB(112, 110, 108),
		MAT.Concrete
	)
	plaza.CanQuery = false

	for _, offset in ipairs({
		{ Vector3.new(0, 0.7, -26), Vector3.new(54, 0.16, 1.4) },
		{ Vector3.new(0, 0.7, 26), Vector3.new(54, 0.16, 1.4) },
		{ Vector3.new(-26, 0.7, 0), Vector3.new(1.4, 0.16, 54) },
		{ Vector3.new(26, 0.7, 0), Vector3.new(1.4, 0.16, 54) },
	}) do
		part(WorldService.folder, "PlazaInlay", offset[2], CFrame.new(offset[1]), Palette.Gold, MAT.Neon).CastShadow = false
	end

	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "FactorySpawn"
	spawn.Size = Vector3.new(12, 1.2, 12)
	spawn.CFrame = CFrame.new(0, Config.BaseY + 1.4, 0)
	spawn.Anchored = true
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.Color = Palette.Teal
	spawn.Material = MAT.Metal
	spawn.Reflectance = 0.05
	spawn.TopSurface = Enum.SurfaceType.Smooth
	spawn.CanCollide = true
	-- keep the spawn directly in Workspace: nested SpawnLocations are not
	-- reliably picked up by every join path
	spawn.Parent = Workspace

	part(WorldService.folder, "SpawnGlow", Vector3.new(9, 0.16, 1.4), CFrame.new(0, Config.BaseY + 2.06, 0), Palette.Gold, MAT.Neon).CanCollide = false
	part(WorldService.folder, "SpawnGlow2", Vector3.new(1.4, 0.16, 9), CFrame.new(0, Config.BaseY + 2.06, 0), Palette.Gold, MAT.Neon).CanCollide = false

	-- welcome arch behind the spawn
	for i = -1, 1, 2 do
		part(WorldService.folder, "ArchPost", Vector3.new(2.2, 16, 2.2), CFrame.new(i * 12, Config.BaseY + 8, -34), Color3.fromRGB(70, 72, 82), MAT.Metal)
	end
	local sign = part(WorldService.folder, "ArchSign", Vector3.new(28, 7, 1.4), CFrame.new(0, Config.BaseY + 16, -34), Color3.fromRGB(40, 34, 28), MAT.Wood)
	sign.CanCollide = false

	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.CanvasSize = Vector2.new(1400, 350)
	gui.LightInfluence = 0.1
	gui.Parent = sign

	local title = Instance.new("TextLabel")
	title.BackgroundTransparency = 1
	title.Size = UDim2.fromScale(1, 0.62)
	title.Position = UDim2.fromScale(0, 0.02)
	title.Font = Enum.Font.Arcade
	title.Text = "PIXEL FACTORY"
	title.TextColor3 = Palette.Gold
	title.TextScaled = true
	title.Parent = gui

	local sub = Instance.new("TextLabel")
	sub.BackgroundTransparency = 1
	sub.Size = UDim2.fromScale(1, 0.3)
	sub.Position = UDim2.fromScale(0, 0.64)
	sub.Font = Enum.Font.Arcade
	sub.Text = "T Y C O O N"
	sub.TextColor3 = Palette.Teal
	sub.TextScaled = true
	sub.Parent = gui
end

-- ---------------------------------------------------------------------------
-- Shop house
-- ---------------------------------------------------------------------------
local function buildShopHouse()
	local cx, cz = 0, -62
	local floorY = Config.BaseY + 0.6

	local house = part(WorldService.folder, "ShopFloor", Vector3.new(30, 1.2, 22), CFrame.new(cx, floorY, cz), Color3.fromRGB(96, 88, 78), MAT.Wood)
	house.CanQuery = false

	for i = -1, 1, 2 do
		part(WorldService.folder, "ShopWall", Vector3.new(1.2, 10, 22), CFrame.new(cx + i * 15, floorY + 5, cz), Color3.fromRGB(96, 100, 110), MAT.Metal)
	end
	part(WorldService.folder, "ShopBack", Vector3.new(31, 10, 1.2), CFrame.new(cx, floorY + 5, cz - 11), Color3.fromRGB(96, 100, 110), MAT.Metal)
	part(WorldService.folder, "ShopRoof", Vector3.new(34, 1.2, 26), CFrame.new(cx, floorY + 10.6, cz), Color3.fromRGB(58, 62, 74), MAT.Metal)
	part(WorldService.folder, "ShopDoor", Vector3.new(7, 8, 0.8), CFrame.new(cx, floorY + 4, cz + 11), Color3.fromRGB(78, 54, 34), MAT.Wood)
	part(WorldService.folder, "ShopWindow", Vector3.new(6, 3, 0.4), CFrame.new(cx - 9, floorY + 5.5, cz + 11), Palette.Gold, MAT.Neon).CastShadow = false
	part(WorldService.folder, "ShopWindow2", Vector3.new(6, 3, 0.4), CFrame.new(cx + 9, floorY + 5.5, cz + 11), Palette.Gold, MAT.Neon).CastShadow = false
	part(WorldService.folder, "ShopStep", Vector3.new(12, 0.5, 4), CFrame.new(cx, Config.BaseY + 0.3, cz + 13), Color3.fromRGB(110, 108, 104), MAT.Concrete)

	local board = part(WorldService.folder, "ShopSign", Vector3.new(22, 4.4, 0.6), CFrame.new(cx, floorY + 9.2, cz + 11.6), Color3.fromRGB(40, 34, 28), MAT.Wood)
	board.CanCollide = false
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.CanvasSize = Vector2.new(1100, 220)
	gui.Parent = board
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.Arcade
	label.Text = "MACHINE SHOP"
	label.TextColor3 = Palette.Gold
	label.TextScaled = true
	label.Parent = gui

	-- two lamps on the shop front
	for i = -1, 1, 2 do
		local post = part(WorldService.folder, "ShopLampPost", Vector3.new(0.5, 6, 0.5), CFrame.new(cx + i * 12, floorY + 3, cz + 12), Palette.SteelDark, MAT.Metal)
		local head = part(WorldService.folder, "ShopLamp", Vector3.new(1.1, 0.9, 1.1), CFrame.new(cx + i * 12, floorY + 6.2, cz + 12), Palette.Gold, MAT.Neon)
		head.CastShadow = false
		pointLight(post, Color3.fromRGB(255, 216, 140), 20, 0.7)
	end
end

-- ---------------------------------------------------------------------------
-- Trees, rocks, hills, skyline, stacks
-- ---------------------------------------------------------------------------
local function buildNature()
	local treeSpots = {
		Vector3.new(-60, 0, -100), Vector3.new(60, 0, -100),
		Vector3.new(-60, 0, 100), Vector3.new(60, 0, 100),
		Vector3.new(-150, 0, -40), Vector3.new(150, 0, -40),
		Vector3.new(-150, 0, 40), Vector3.new(150, 0, 40),
		Vector3.new(-30, 0, 120), Vector3.new(30, 0, 120),
	}
	for i, spot in ipairs(treeSpots) do
		local height = 9 + (i % 3) * 3
		part(WorldService.folder, "TreeTrunk", Vector3.new(1.4, height, 1.4), CFrame.new(spot.X, Config.BaseY + height / 2, spot.Z), Color3.fromRGB(84, 58, 34), MAT.Wood)
		part(WorldService.folder, "LeavesA", Vector3.new(14, 5, 14), CFrame.new(spot.X, Config.BaseY + height + 1.5, spot.Z), Color3.fromRGB(58, 118, 52), MAT.Grass)
		part(WorldService.folder, "LeavesB", Vector3.new(9, 5, 9), CFrame.new(spot.X, Config.BaseY + height + 5, spot.Z), Color3.fromRGB(70, 134, 62), MAT.Grass)
	end

	local rockSpots = {
		Vector3.new(-95, 0, -60), Vector3.new(95, 0, 60), Vector3.new(-120, 0, 70),
		Vector3.new(120, 0, -70), Vector3.new(-35, 0, -118), Vector3.new(35, 0, 118),
	}
	for i, spot in ipairs(rockSpots) do
		local s = 5 + (i % 3) * 2
		part(WorldService.folder, "Rock", Vector3.new(s, s * 0.7, s * 1.2), CFrame.new(spot.X, Config.BaseY + s * 0.3, spot.Z), Color3.fromRGB(96, 98, 104), MAT.Slate, Enum.PartType.Ball)
	end

	-- distant hills: big low blocks so the horizon is never empty
	for i, spot in ipairs({
		Vector3.new(-320, 0, -260), Vector3.new(0, 0, -360), Vector3.new(320, 0, -260),
		Vector3.new(-360, 0, 120), Vector3.new(360, 0, 120), Vector3.new(0, 0, 360),
	}) do
		local h = 70 + (i % 3) * 30
		part(WorldService.folder, "Hill", Vector3.new(260, h, 160), CFrame.new(spot.X, Config.BaseY + h / 2 - 6, spot.Z), Color3.fromRGB(72, 96, 68), MAT.Grass)
	end

	-- far skyline: flat metal towers in the haze
	for i = -6, 6 do
		if i ~= 0 then
			local h = 40 + ((i * 37) % 90)
			part(
				WorldService.folder,
				"SkylineTower",
				Vector3.new(26, h, 26),
				CFrame.new(i * 46, Config.BaseY + h / 2, -560),
				Color3.fromRGB(96, 106, 122),
				MAT.Metal
			)
		end
	end
end

local function buildStacks()
	for _, corner in ipairs({
		Vector3.new(-190, 0, -190),
		Vector3.new(190, 0, -190),
		Vector3.new(-190, 0, 190),
		Vector3.new(190, 0, 190),
	}) do
		local x, z = corner.X, corner.Z
		part(WorldService.folder, "StackBase", Vector3.new(16, 4, 16), CFrame.new(x, Config.BaseY + 2, z), Palette.SteelDark, MAT.Metal)
		part(WorldService.folder, "Stack", Vector3.new(9, 40, 9), CFrame.new(x, Config.BaseY + 24, z), Color3.fromRGB(126, 112, 104), MAT.Brick)
		part(WorldService.folder, "StackBand", Vector3.new(10, 1.5, 10), CFrame.new(x, Config.BaseY + 16, z), Palette.Orange, MAT.Neon).CastShadow = false
		part(WorldService.folder, "StackBand2", Vector3.new(10, 1.5, 10), CFrame.new(x, Config.BaseY + 30, z), Palette.Teal, MAT.Neon).CastShadow = false
		part(WorldService.folder, "StackTop", Vector3.new(11, 1.5, 11), CFrame.new(x, Config.BaseY + 44, z), Palette.SteelLight, MAT.Metal)
		for i = 1, 4 do
			local size = 5 - i * 0.6
			local smoke = part(
				WorldService.folder,
				"Smoke",
				Vector3.new(size, size, size),
				CFrame.new(x + i * 1.8, Config.BaseY + 46 + i * 4.2, z + i * 0.6),
				Color3.fromRGB(210, 214, 222),
				MAT.Concrete
			)
			smoke.CanCollide = false
			smoke.Transparency = 0.4 + i * 0.12
		end
	end
end

local function buildCrates()
	local crateSpots = {
		Vector3.new(-70, 0, 0), Vector3.new(70, 0, 0),
		Vector3.new(-60, 0, 45), Vector3.new(60, 0, -45),
	}
	for i, spot in ipairs(crateSpots) do
		local accent = (i % 3 == 0 and Palette.Teal) or (i % 3 == 1 and Palette.Orange or Palette.Gold)
		part(WorldService.folder, "Crate", Vector3.new(7, 7, 7), CFrame.new(spot.X, Config.BaseY + 3.5, spot.Z), Color3.fromRGB(122, 88, 52), MAT.Wood)
		part(WorldService.folder, "CrateTrim", Vector3.new(7.4, 0.8, 7.4), CFrame.new(spot.X, Config.BaseY + 6.9, spot.Z), accent, MAT.Neon).CastShadow = false
		part(WorldService.folder, "CrateSmall", Vector3.new(4, 4, 4), CFrame.new(spot.X + 5, Config.BaseY + 2, spot.Z + 3), Color3.fromRGB(138, 100, 60), MAT.Wood)
	end
end

-- ---------------------------------------------------------------------------
-- Plots
-- ---------------------------------------------------------------------------
-- Creates one plot pad + its plot table. `tier` is 1..6, `slot` is unique.
function WorldService.createPlot(slot: number, tier: number, position: Vector3, isOverflow: boolean)
	local def = Config.Plots[tier] or Config.Plots[1]
	local grid = def.grid
	local cell = Config.CellSize
	local size = grid * cell
	local tint = Palette[def.tint] or Palette.Steel
	local origin = Vector3.new(position.X, Config.BaseY + WorldService.plotLift, position.Z)

	local model = Instance.new("Model")
	model.Name = string.format("Plot_%02d_%s", slot, def.name)
	model.Parent = WorldService.folder

	-- concrete foundation: bottom sits exactly on the ground top
	local foundation = part(
		model,
		"Foundation",
		Vector3.new(size + 6, WorldService.plotLift, size + 6),
		CFrame.new(origin.X, origin.Y - WorldService.plotLift / 2, origin.Z),
		Color3.fromRGB(104, 100, 94),
		MAT.Cobble
	)
	foundation.CanCollide = true

	-- walkable concrete floor
	local floor = part(
		model,
		"Floor",
		Vector3.new(size + 2, 0.6, size + 2),
		CFrame.new(origin.X, origin.Y - 0.3, origin.Z),
		lerpColor(Color3.fromRGB(150, 150, 154), tint, 0.18),
		MAT.Concrete
	)
	floor.CanQuery = false

	-- painted border (metal strips, one neon edge each)
	for _, strip in ipairs({
		{ Vector3.new(size + 3, 0.3, 1), Vector3.new(0, 0.15, -(size / 2 + 1)) },
		{ Vector3.new(size + 3, 0.3, 1), Vector3.new(0, 0.15, size / 2 + 1) },
		{ Vector3.new(1, 0.3, size + 3), Vector3.new(-(size / 2 + 1), 0.15, 0) },
		{ Vector3.new(1, 0.3, size + 3), Vector3.new(size / 2 + 1, 0.15, 0) },
	}) do
		local s = strip[1] :: Vector3
		local o = strip[2] :: Vector3
		part(model, "Border", s, CFrame.new(origin + o), shade(tint, 0.9), MAT.Metal).CanCollide = false
	end

	-- grid lines: the marked pads for machines not bought yet
	for i = 0, grid do
		local offset = -size / 2 + i * cell
		part(
			model,
			"GridLine",
			Vector3.new(size, 0.06, 0.12),
			CFrame.new(origin + Vector3.new(0, 0.02, offset)),
			Color3.fromRGB(70, 70, 76),
			MAT.Metal
		).CanCollide = false
		part(
			model,
			"GridLine",
			Vector3.new(0.12, 0.06, size),
			CFrame.new(origin + Vector3.new(offset, 0.02, 0)),
			Color3.fromRGB(70, 70, 76),
			MAT.Metal
		).CanCollide = false
	end

	-- conveyor lane along the middle row: the visible flow line
	local laneZ = 0
	local lane = part(
		model,
		"ConveyorLane",
		Vector3.new(size - 1, 0.16, cell * 0.86),
		CFrame.new(origin + Vector3.new(0, 0.08, laneZ)),
		Color3.fromRGB(46, 48, 56),
		MAT.Rubber
	)
	lane.CanCollide = false
	for i = 1, grid, 2 do
		local x = -size / 2 + (i - 0.5) * cell
		local roller = part(
			model,
			"LaneRoller",
			Vector3.new(cell * 0.8, 0.2, 0.2),
			CFrame.new(origin + Vector3.new(x, 0.2, laneZ)),
			Palette.Steel,
			MAT.Metal,
			Enum.PartType.Cylinder
		)
		roller.CanCollide = false
	end
	part(model, "LaneRailA", Vector3.new(size - 1, 0.2, 0.18), CFrame.new(origin + Vector3.new(0, 0.24, laneZ - cell * 0.46)), Palette.SteelDark, MAT.Metal).CanCollide = false
	part(model, "LaneRailB", Vector3.new(size - 1, 0.2, 0.18), CFrame.new(origin + Vector3.new(0, 0.24, laneZ + cell * 0.46)), Palette.SteelDark, MAT.Metal).CanCollide = false

	-- low fence with a gap in the middle of the front side
	local fenceY = origin.Y
	local half = size / 2 + 1.6
	for _, side in ipairs({ -1, 1 }) do
		local posts = { -half, half }
		for _, px in ipairs(posts) do
			part(model, "FencePost", Vector3.new(0.8, 3.2, 0.8), CFrame.new(origin.X + px, fenceY + 1.6, origin.Z + side * half), Palette.SteelDark, MAT.Metal)
		end
		part(model, "FenceRail", Vector3.new(size + 3, 0.28, 0.28), CFrame.new(origin.X, fenceY + 1.5, origin.Z + side * half), Palette.Steel, MAT.Metal).CanCollide = false
		part(model, "FenceRail", Vector3.new(size + 3, 0.28, 0.28), CFrame.new(origin.X, fenceY + 2.8, origin.Z + side * half), Palette.Steel, MAT.Metal).CanCollide = false
		for _, pz in ipairs({ -half, half }) do
			part(model, "FencePost", Vector3.new(0.8, 3.2, 0.8), CFrame.new(origin.X + side * half, fenceY + 1.6, origin.Z + pz), Palette.SteelDark, MAT.Metal)
		end
		part(model, "FenceRail", Vector3.new(0.28, 0.28, size + 3), CFrame.new(origin.X + side * half, fenceY + 1.5, origin.Z), Palette.Steel, MAT.Metal).CanCollide = false
		part(model, "FenceRail", Vector3.new(0.28, 0.28, size + 3), CFrame.new(origin.X + side * half, fenceY + 2.8, origin.Z), Palette.Steel, MAT.Metal).CanCollide = false
	end

	-- two lamps per plot, the only PointLights on a plot
	for _, side in ipairs({ -1, 1 }) do
		local lx = origin.X + side * (size / 2 + 0.6)
		local lz = origin.Z + (size / 2 + 0.6)
		part(model, "LampPost", Vector3.new(0.5, 7, 0.5), CFrame.new(lx, fenceY + 3.5, lz), Palette.SteelDark, MAT.Metal)
		local head = part(model, "LampHead", Vector3.new(1.2, 0.8, 1.2), CFrame.new(lx, fenceY + 7.2, lz), Palette.Gold, MAT.Neon)
		head.CastShadow = false
		pointLight(head, Color3.fromRGB(255, 220, 150), 24, 0.8)
	end

	-- sign with the owner's name, on a wooden board
	local signZ = origin.Z + (position.Z < 0 and size / 2 + 4 or -(size / 2 + 4))
	local postHeight = 9
	part(model, "SignPost", Vector3.new(0.8, postHeight, 0.8), CFrame.new(origin.X, origin.Y + postHeight / 2, signZ), Palette.SteelDark, MAT.Metal)
	local board = part(model, "SignBoard", Vector3.new(16, 5, 0.9), CFrame.new(origin.X, origin.Y + postHeight + 1, signZ), Color3.fromRGB(40, 34, 28), MAT.Wood)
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
		buildGrid = grid,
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

	-- textured floor, brick edges, entrance gate and clutter
	FactoryLook.dressPlot(plot)

	WorldService.plots[slot] = plot
	return plot
end

-- Plot upgrade: adds a walkable column of pad on the +X side, with its own
-- grid line and neon edge, so the factory visibly grows. Columns are tagged
-- with a level so a second call cannot build the same column twice.
function WorldService.widenPlot(plot: any, level: number)
	if not plot or not plot.model then
		return
	end
	local cell = Config.CellSize
	local size = plot.size
	local origin = plot.origin
	local tint = Palette[plot.def.tint] or Palette.Steel
	local floorColor = lerpColor(Color3.fromRGB(150, 150, 154), tint, 0.18)

	for lvl = 1, math.max(0, level) do
		local built = false
		for _, child in ipairs(plot.model:GetChildren()) do
			if child:IsA("BasePart") and child:GetAttribute("PadExtension") == lvl then
				built = true
				break
			end
		end
		if not built then
			local x = origin.X + size / 2 + (lvl - 0.5) * cell
			local deckPart = part(plot.model, "Deck", Vector3.new(cell, 0.6, size), CFrame.new(x, origin.Y - 0.3, origin.Z), floorColor, MAT.Concrete)
			deckPart.CanQuery = false
			deckPart:SetAttribute("PadExtension", lvl)

			for _, edgeX in ipairs({ x - cell / 2 + 0.02, x + cell / 2 - 0.02 }) do
				local line = part(plot.model, "GridLine", Vector3.new(0.12, 0.06, size), CFrame.new(edgeX, origin.Y + 0.02, origin.Z), Color3.fromRGB(70, 70, 76), MAT.Metal)
				line.CanCollide = false
				line:SetAttribute("PadExtension", lvl)
			end

			local neon = part(plot.model, "DeckEdge", Vector3.new(0.16, 0.16, size), CFrame.new(x + cell / 2, origin.Y + 0.08, origin.Z), tint, MAT.Neon)
			neon.CanCollide = false
			neon.CastShadow = false
			neon:SetAttribute("PadExtension", lvl)

			local rail = part(plot.model, "DeckRail", Vector3.new(0.22, 0.22, size), CFrame.new(x + cell / 2, origin.Y + 2.2, origin.Z), Palette.Steel, MAT.Metal)
			rail.CanCollide = false
			rail:SetAttribute("PadExtension", lvl)
			FactoryLook.dressExtension(plot, x, lvl)
		end
	end
end

function WorldService.updatePlotSign(plot: any)
	if not plot.signGui then
		return
	end
	local title = plot.signGui:FindFirstChild("Title")
	local subtitle = plot.signGui:FindFirstChild("Subtitle")
	if plot.ownerUserId then
		if title then
			title.Text = plot.def.name:upper()
		end
		if subtitle then
			subtitle.Text = (plot.ownerName or "PLAYER"):upper()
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
	local maxX = plot.buildGrid or plot.grid
	local inside = cx >= 1 and cx <= maxX and cz >= 1 and cz <= plot.grid
	return cx, cz, inside
end

-- Every plot must rest on the ground: its lowest part touches the ground top
-- (a small tolerance is allowed) and no part is below the ground.
function WorldService.checkPlots(): (boolean, string)
	local lowestAllowed = Config.BaseY - 0.05
	for _, plot in pairs(WorldService.plots) do
		local lowest = math.huge
		for _, descendant in ipairs(plot.model:GetDescendants()) do
			if descendant:IsA("BasePart") then
				local y = descendant.Position.Y - descendant.Size.Y / 2
				lowest = math.min(lowest, y)
			end
		end
		if lowest > Config.BaseY + 0.06 then
			return false, string.format("plot %d floats %.2f studs above the ground", plot.index, lowest - Config.BaseY)
		end
		if lowest < lowestAllowed then
			return false, string.format("plot %d sinks %.2f studs into the ground", plot.index, lowestAllowed - lowest)
		end
	end
	return true, "all plots rest on the ground"
end

function WorldService.init()
	WorldService.folder = Instance.new("Folder")
	WorldService.folder.Name = "PixelFactoryWorld"
	WorldService.folder.Parent = Workspace

	buildGround()
	buildSpawn()
	buildShopHouse()
	buildCrates()
	buildStacks()
	buildNature()

	-- official six plots: two rows of three
	for i, def in ipairs(Config.Plots) do
		local col = (i - 1) % 3
		local row = math.floor((i - 1) / 3)
		local x = (col - 1) * 120
		local z = (row == 0) and -85 or 85
		local plot = WorldService.createPlot(i, i, Vector3.new(x, 0, z), false)
		WorldService.updatePlotSign(plot)
	end

	local plotCount = 0
	for _ in pairs(WorldService.plots) do
		plotCount += 1
	end
	FactoryLook.setPlotCount(plotCount)
	FactoryLook.report(WorldService.plots)

	local ok, message = WorldService.checkPlots()
	if ok then
		print("[PFT] world check: " .. message)
	else
		warn("[PFT] world check FAILED: " .. message)
	end
end

return WorldService
