--[[
	FactoryLook
	------------
	The look pass: real materials, shaped detail and clutter on every plot.

	Nothing here changes gameplay. It only adds anchored parts:

	  floor    concrete slab joins, stains, painted safety lines, lane chevrons,
	           metal grates and bolts
	  edges    brick piers with warning stripes, a brick back wall with a cap
	           course, buttresses, corrugated panels and wall pipes
	  gate     one entrance arch at the head of the lane, with a warm lamp
	  props    20 pieces of clutter per plot (crates, pallets, barrels, cones,
	           tool boxes, cable reels, wall pipes)
	  machine  a frame of beams, a riveted panel, a pipe, a vent, a lamp and a
	           name plate on each of the 20 machines

	Every material is a real textured Material (Brick, Cobblestone, WoodPlanks,
	DiamondPlate, CorrodedMetal, Slate, Concrete, Metal). Neon is only used for
	light sources. Nothing is SmoothPlastic.

	Budget: one plot adds about 159 parts. The constants below are checked by
	tools/runtime-check.py.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.PixelFactoryTycoon.Config)

local FactoryLook = {}

FactoryLook.CLUTTER_MIN = 20
FactoryLook.PLOT_DETAIL_LIMIT = 240
FactoryLook.WORLD_PART_LIMIT = 6000
FactoryLook.LIGHT_LIMIT = 20
FactoryLook.MATERIALS = {
	"Brick",
	"Cobblestone",
	"WoodPlanks",
	"DiamondPlate",
	"CorrodedMetal",
	"Slate",
	"Concrete",
	"Metal",
	"Neon",
}

local M = {
	Brick = Enum.Material.Brick,
	Cobble = Enum.Material.Cobblestone,
	Wood = Enum.Material.WoodPlanks,
	Plate = Enum.Material.DiamondPlate,
	Corroded = Enum.Material.CorrodedMetal,
	Slate = Enum.Material.Slate,
	Concrete = Enum.Material.Concrete,
	Metal = Enum.Material.Metal,
	Neon = Enum.Material.Neon,
}

local C = {
	Brick = Color3.fromRGB(150, 84, 66),
	BrickDark = Color3.fromRGB(108, 58, 48),
	Cap = Color3.fromRGB(86, 88, 96),
	Concrete = Color3.fromRGB(104, 102, 100),
	ConcreteDark = Color3.fromRGB(62, 62, 66),
	Slab = Color3.fromRGB(134, 132, 126),
	Safety = Color3.fromRGB(236, 188, 46),
	Ink = Color3.fromRGB(28, 29, 34),
	Wood = Color3.fromRGB(126, 92, 56),
	WoodDark = Color3.fromRGB(86, 60, 38),
	Steel = Color3.fromRGB(122, 130, 144),
	SteelDark = Color3.fromRGB(62, 66, 76),
	Rust = Color3.fromRGB(122, 78, 52),
	Lamp = Color3.fromRGB(255, 214, 150),
	Brass = Color3.fromRGB(188, 148, 72),
}

local function add(
	parent: Instance,
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material,
	shape: Enum.PartType?,
	collide: boolean?
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.CFrame = cframe
	part.Anchored = true
	part.CanCollide = collide == true
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = true
	part.Material = material
	part.Color = color
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	if shape then
		part.Shape = shape
	end
	if material == M.Neon then
		part.CastShadow = false
	end
	part.Parent = parent
	return part
end

local function tag(part: BasePart, id: string): BasePart
	part:SetAttribute("Prop", id)
	return part
end

-- Rotations are only used for cylinders (barrels, reels, pipes, cones).
local function turn(cframe: CFrame, rx: number, ry: number, rz: number): CFrame
	return cframe * CFrame.Angles(math.rad(rx), math.rad(ry), math.rad(rz))
end

-- ---------------------------------------------------------------------------
-- Floor: slab joins, stains, safety paint, grates, bolts
-- ---------------------------------------------------------------------------
local function dressFloor(model: Instance, origin: Vector3, size: number, half: number, laneZ: number)
	local y = origin.Y

	-- slab joins every two cells, so the concrete reads as cast panels
	local step = Config.CellSize * 2
	local offset = -half + step
	while offset < half - 1 do
		add(model, "SlabJoin", Vector3.new(size - 2, 0.05, 0.14), CFrame.new(origin.X, y + 0.025, origin.Z + offset), C.ConcreteDark, M.Concrete)
		add(model, "SlabJoin", Vector3.new(0.14, 0.05, size - 2), CFrame.new(origin.X + offset, y + 0.025, origin.Z), C.ConcreteDark, M.Concrete)
		offset += step
	end

	-- worn patches: oil and rust stains
	local stains = {
		{ -0.34, -0.3, 2.6 },
		{ 0.26, 0.34, 3.2 },
		{ 0.36, -0.32, 2.0 },
		{ -0.08, 0.38, 2.2 },
		{ -0.42, 0.14, 1.8 },
	}
	for i, stain in ipairs(stains) do
		local patch = add(
			model,
			"Stain",
			Vector3.new(stain[3], 0.04, stain[3] * 0.7),
			CFrame.new(origin.X + stain[1] * size, y + 0.02, origin.Z + stain[2] * size),
			i % 2 == 0 and C.ConcreteDark or C.Rust,
			M.Slate
		)
		patch.Transparency = 0.35
	end

	-- painted safety lines either side of the conveyor lane
	local laneEdge = Config.CellSize * 0.5 + 0.5
	for _, side in ipairs({ -1, 1 }) do
		add(
			model,
			"SafetyLine",
			Vector3.new(size - 2.5, 0.05, 0.26),
			CFrame.new(origin.X, y + 0.03, origin.Z + laneZ + side * laneEdge),
			C.Safety,
			M.Metal
		)
	end
	for i = -1, 1 do
		add(
			model,
			"SafetyDash",
			Vector3.new(0.16, 0.05, 1.1),
			CFrame.new(origin.X + i * size * 0.3, y + 0.03, origin.Z + laneZ - laneEdge - 0.9),
			C.Safety,
			M.Metal
		)
	end

	-- direction chevrons on the lane, pointing the way parts travel
	for i = -1, 1 do
		local cx = origin.X + i * size * 0.28
		add(model, "LaneArrow", Vector3.new(1.5, 0.05, 0.18), CFrame.new(cx, y + 0.04, origin.Z + laneZ), C.Safety, M.Metal)
		for _, side in ipairs({ -1, 1 }) do
			add(
				model,
				"LaneArrowHead",
				Vector3.new(0.9, 0.05, 0.18),
				turn(CFrame.new(cx + 0.85, y + 0.04, origin.Z + laneZ + side * 0.3), 0, side * 40, 0),
				C.Safety,
				M.Metal
			)
		end
	end

	-- two metal grate sections in the floor, one per corner
	for _, corner in ipairs({ { -1, -1 }, { 1, 1 } }) do
		local gx = origin.X + corner[1] * (half - 4.4)
		local gz = origin.Z + corner[2] * (half - 5.2)
		add(model, "Grate", Vector3.new(3.0, 0.1, 2.4), CFrame.new(gx, y + 0.05, gz), C.SteelDark, M.Plate)
		for i = -2, 2 do
			add(model, "GrateBar", Vector3.new(0.16, 0.14, 2.2), CFrame.new(gx + i * 0.6, y + 0.11, gz), C.Steel, M.Plate)
		end
	end

	-- anchor bolts where the slab joins meet the border
	for i = -1, 1, 1 do
		for _, side in ipairs({ -1, 1 }) do
			add(
				model,
				"FloorBolt",
				Vector3.new(0.3, 0.08, 0.3),
				CFrame.new(origin.X + i * half * 0.55, y + 0.06, origin.Z + side * (half - 0.8)),
				C.Steel,
				M.Metal,
				Enum.PartType.Cylinder
			)
		end
	end
end

-- ---------------------------------------------------------------------------
-- Edges: brick piers, hazard stripes, back wall with cap course and panels
-- ---------------------------------------------------------------------------
local function dressEdges(model: Instance, origin: Vector3, size: number, half: number, backZ: number)
	local y = origin.Y

	for _, sx in ipairs({ -1, 1 }) do
		for _, sz in ipairs({ -1, 1 }) do
			local px = origin.X + sx * half
			local pz = origin.Z + sz * half
			add(model, "PierBase", Vector3.new(1.9, 0.55, 1.9), CFrame.new(px, y + 0.27, pz), C.Concrete, M.Concrete)
			add(model, "Pier", Vector3.new(1.35, 4.4, 1.35), CFrame.new(px, y + 2.75, pz), C.Brick, M.Brick)
			add(model, "PierCap", Vector3.new(1.85, 0.3, 1.85), CFrame.new(px, y + 5.1, pz), C.Cap, M.Concrete)
			add(model, "PierStripe", Vector3.new(1.42, 0.44, 1.42), CFrame.new(px, y + 1.1, pz), C.Safety, M.Metal)
			add(model, "PierStripe", Vector3.new(1.42, 0.44, 1.42), CFrame.new(px, y + 1.74, pz), C.Ink, M.Metal)
		end
	end

	-- slimmer piers halfway along each side edge
	for _, sx in ipairs({ -1, 1 }) do
		for _, sz in ipairs({ -1, 1 }) do
			local px = origin.X + sx * half
			local pz = origin.Z + sz * (half * 0.5)
			add(model, "Pier", Vector3.new(0.9, 3.6, 0.9), CFrame.new(px, y + 1.8, pz), C.BrickDark, M.Brick)
			add(model, "PierCap", Vector3.new(1.2, 0.24, 1.2), CFrame.new(px, y + 3.7, pz), C.Cap, M.Concrete)
		end
	end

	-- back wall: brick body, cap course, buttresses, corrugated panels, pipes
	local wallZ = origin.Z + backZ * (half + 1.0)
	add(model, "WallBody", Vector3.new(size + 1.6, 6.4, 1.0), CFrame.new(origin.X, y + 3.2, wallZ), C.Brick, M.Brick, nil, true)
	add(model, "WallCap", Vector3.new(size + 2.2, 0.42, 1.4), CFrame.new(origin.X, y + 6.6, wallZ), C.Cap, M.Concrete)
	for i = -1, 1 do
		add(
			model,
			"WallButtress",
			Vector3.new(0.95, 5.8, 0.7),
			CFrame.new(origin.X + i * size * 0.3, y + 2.9, wallZ - backZ * 0.8),
			C.BrickDark,
			M.Brick,
			nil,
			true
		)
	end
	for _, sx in ipairs({ -1, 1 }) do
		add(
			model,
			"WallPanel",
			Vector3.new(4.6, 3.2, 0.14),
			CFrame.new(origin.X + sx * size * 0.2, y + 2.7, wallZ - backZ * 0.56),
			C.Steel,
			M.Plate
		)
	end
	for i, sx in ipairs({ -1, 1 }) do
		local px = origin.X + sx * size * 0.38
		local pipeId = "pipe" .. tostring(i)
		tag(
			add(
				model,
				"WallPipe",
				Vector3.new(5.4, 0.36, 0.36),
				turn(CFrame.new(px, y + 2.7, wallZ - backZ * 0.95), 0, 0, 90),
				C.Rust,
				M.Corroded,
				Enum.PartType.Cylinder
			),
			pipeId
		)
		for j = 0, 1 do
			tag(
				add(
					model,
					"PipeBracket",
					Vector3.new(0.34, 0.16, 0.5),
					CFrame.new(px, y + 1.2 + j * 2.9, wallZ - backZ * 0.82 + backZ * 0.1),
					C.SteelDark,
					M.Metal
				),
				pipeId
			)
		end
	end
end

-- ---------------------------------------------------------------------------
-- Gate at the head of the lane, with a warm lamp. This is the hero frame.
-- ---------------------------------------------------------------------------
local function buildGate(model: Instance, origin: Vector3, half: number, def: any, tint: Color3)
	local y = origin.Y
	local gx = origin.X - (half + 2.0)

	for _, sz in ipairs({ -1, 1 }) do
		local pz = origin.Z + sz * 3.2
		add(model, "GatePost", Vector3.new(0.55, 6.4, 0.55), CFrame.new(gx, y + 3.2, pz), C.SteelDark, M.Metal, nil, true)
		add(model, "GateStripe", Vector3.new(0.62, 0.5, 0.62), CFrame.new(gx, y + 0.7, pz), C.Safety, M.Metal)
		add(model, "GateStripe", Vector3.new(0.62, 0.5, 0.62), CFrame.new(gx, y + 1.35, pz), C.Ink, M.Metal)
		add(model, "GateFoot", Vector3.new(1.0, 0.2, 1.0), CFrame.new(gx, y + 0.1, pz), C.ConcreteDark, M.Concrete)
	end

	add(model, "GateHeader", Vector3.new(0.6, 0.6, 7.4), CFrame.new(gx, y + 6.6, origin.Z), C.Steel, M.Metal)
	local board = add(model, "GateBoard", Vector3.new(0.3, 1.5, 5.6), CFrame.new(gx - 0.2, y + 7.7, origin.Z), Color3.fromRGB(38, 32, 26), M.Wood)
	board.CanCollide = false

	local gui = Instance.new("SurfaceGui")
	gui.Name = "GateGui"
	gui.Face = Enum.NormalId.Left
	gui.CanvasSize = Vector2.new(560, 150)
	gui.LightInfluence = 0.2
	gui.Parent = board

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.BackgroundTransparency = 1
	title.Size = UDim2.fromScale(1, 0.6)
	title.Position = UDim2.fromScale(0, 0.04)
	title.Font = Enum.Font.Arcade
	title.Text = string.upper(def.name)
	title.TextColor3 = tint
	title.TextScaled = true
	title.Parent = gui

	local sub = Instance.new("TextLabel")
	sub.Name = "Sub"
	sub.BackgroundTransparency = 1
	sub.Size = UDim2.fromScale(1, 0.3)
	sub.Position = UDim2.fromScale(0, 0.64)
	sub.Font = Enum.Font.Arcade
	sub.Text = "LINE ENTRANCE"
	sub.TextColor3 = C.Safety
	sub.TextScaled = true
	sub.Parent = gui

	-- warm work lamp hanging under the header
	add(model, "GateLampArm", Vector3.new(0.7, 0.14, 0.14), CFrame.new(gx + 0.45, y + 6.1, origin.Z), C.SteelDark, M.Metal)
	local housing = add(model, "GateLampHousing", Vector3.new(0.95, 0.34, 0.95), CFrame.new(gx + 0.85, y + 5.95, origin.Z), C.SteelDark, M.Metal)
	add(model, "GateLampBulb", Vector3.new(0.66, 0.16, 0.66), CFrame.new(gx + 0.85, y + 5.74, origin.Z), C.Lamp, M.Neon)

	local light = Instance.new("SurfaceLight")
	light.Name = "GateLight"
	light.Face = Enum.NormalId.Bottom
	light.Color = C.Lamp
	light.Range = 22
	light.Brightness = 1.4
	light.Angle = 120
	light.Parent = housing
end

-- The far end of the lane, so the view from the gate has a bright anchor.
local function buildLaneExit(model: Instance, origin: Vector3, half: number)
	local y = origin.Y
	local ex = origin.X + (half + 2.0)

	for _, sz in ipairs({ -1, 1 }) do
		local pz = origin.Z + sz * 3.2
		add(model, "ExitPost", Vector3.new(0.45, 4.8, 0.45), CFrame.new(ex, y + 2.4, pz), C.SteelDark, M.Metal, nil, true)
		add(model, "ExitStripe", Vector3.new(0.52, 0.42, 0.52), CFrame.new(ex, y + 0.9, pz), C.Safety, M.Metal)
	end
	add(model, "ExitHeader", Vector3.new(0.5, 0.5, 7.2), CFrame.new(ex, y + 5.0, origin.Z), C.Steel, M.Metal)
	add(model, "ExitBar", Vector3.new(0.24, 0.22, 6.8), CFrame.new(ex - 0.3, y + 4.62, origin.Z), C.Lamp, M.Neon)

	local board = add(model, "ExitBoard", Vector3.new(0.24, 1.1, 4.8), CFrame.new(ex - 0.2, y + 5.9, origin.Z), Color3.fromRGB(38, 32, 26), M.Wood)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "ExitGui"
	gui.Face = Enum.NormalId.Left
	gui.CanvasSize = Vector2.new(480, 110)
	gui.LightInfluence = 0.2
	gui.Parent = board
	local label = Instance.new("TextLabel")
	label.Name = "Label"
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.Arcade
	label.Text = "COINS  >>"
	label.TextColor3 = C.Safety
	label.TextScaled = true
	label.Parent = gui
end

-- ---------------------------------------------------------------------------
-- Clutter: 20 pieces per plot, four kinds repeated
-- ---------------------------------------------------------------------------
local function propCrate(model: Instance, x: number, y: number, z: number, id: string, scale: number)
	local s = 1.18 * scale
	tag(add(model, "PropCrate", Vector3.new(s, s, s), CFrame.new(x, y + s / 2, z), C.Wood, M.Wood), id)
	for _, level in ipairs({ 0.28, 0.74 }) do
		tag(add(model, "PropCrateBand", Vector3.new(s + 0.07, 0.11, s + 0.07), CFrame.new(x, y + s * level, z), C.SteelDark, M.Metal), id)
	end
end

local function propBarrel(model: Instance, x: number, y: number, z: number, id: string, scale: number)
	local h = 1.15 * scale
	local d = 0.92 * scale
	tag(
		add(model, "PropBarrel", Vector3.new(h, d, d), turn(CFrame.new(x, y + h / 2, z), 0, 0, 90), C.WoodDark, M.Wood, Enum.PartType.Cylinder),
		id
	)
	for _, level in ipairs({ 0.26, 0.72 }) do
		tag(
			add(
				model,
				"PropBarrelRing",
				Vector3.new(0.14, d + 0.06, d + 0.06),
				turn(CFrame.new(x, y + h * level, z), 0, 0, 90),
				C.SteelDark,
				M.Metal,
				Enum.PartType.Cylinder
			),
			id
		)
	end
end

local function propPallet(model: Instance, x: number, y: number, z: number, id: string, scale: number)
	local w = 1.7 * scale
	for _, side in ipairs({ -1, 1 }) do
		tag(add(model, "PropPalletRunner", Vector3.new(w, 0.2, 0.2), CFrame.new(x, y + 0.12, z + side * 0.5), C.WoodDark, M.Wood), id)
	end
	for _, side in ipairs({ -1, 1 }) do
		tag(add(model, "PropPalletBoard", Vector3.new(w, 0.09, 0.52), CFrame.new(x, y + 0.26, z + side * 0.36), C.Wood, M.Wood), id)
	end
end

local function propCone(model: Instance, x: number, y: number, z: number, id: string)
	tag(add(model, "PropConeBase", Vector3.new(0.72, 0.1, 0.72), CFrame.new(x, y + 0.05, z), C.Ink, M.Metal), id)
	tag(
		add(
			model,
			"PropConeBody",
			Vector3.new(0.86, 0.5, 0.5),
			turn(CFrame.new(x, y + 0.5, z), 0, 0, 90),
			Color3.fromRGB(232, 116, 44),
			M.Metal,
			Enum.PartType.Cylinder
		),
		id
	)
	tag(
		add(
			model,
			"PropConeBand",
			Vector3.new(0.16, 0.42, 0.42),
			turn(CFrame.new(x, y + 0.66, z), 0, 0, 90),
			C.Safety,
			M.Metal,
			Enum.PartType.Cylinder
		),
		id
	)
end

local function propToolbox(model: Instance, x: number, y: number, z: number, id: string)
	tag(add(model, "PropToolbox", Vector3.new(0.95, 0.42, 0.55), CFrame.new(x, y + 0.23, z), Color3.fromRGB(190, 72, 58), M.Metal), id)
	tag(add(model, "PropToolboxLid", Vector3.new(0.98, 0.1, 0.58), CFrame.new(x, y + 0.49, z), C.SteelDark, M.Metal), id)
	tag(add(model, "PropToolboxHandle", Vector3.new(0.34, 0.12, 0.1), CFrame.new(x, y + 0.58, z), C.Steel, M.Metal), id)
end

local function propReel(model: Instance, x: number, y: number, z: number, id: string, scale: number)
	local d = 1.3 * scale
	local cy = y + 0.65
	for _, side in ipairs({ -1, 1 }) do
		tag(
			add(
				model,
				"PropReelDisc",
				Vector3.new(0.14, d, d),
				turn(CFrame.new(x, cy, z + side * 0.38), 0, 90, 0),
				C.WoodDark,
				M.Wood,
				Enum.PartType.Cylinder
			),
			id
		)
	end
	tag(
		add(model, "PropReelHub", Vector3.new(0.62, 0.6, 0.6), turn(CFrame.new(x, cy, z), 0, 90, 0), C.Rust, M.Corroded, Enum.PartType.Cylinder),
		id
	)
end

local CLUTTER = {
	crate = propCrate,
	barrel = propBarrel,
	pallet = propPallet,
	cone = propCone,
	toolbox = propToolbox,
	reel = propReel,
}

local PLAN = {
	{ kind = "crate", side = "right", t = 0.08 },
	{ kind = "barrel", side = "right", t = 0.25 },
	{ kind = "pallet", side = "right", t = 0.43 },
	{ kind = "reel", side = "right", t = 0.6 },
	{ kind = "toolbox", side = "right", t = 0.77 },
	{ kind = "cone", side = "right", t = 0.93 },
	{ kind = "crate", side = "left", t = 0.1 },
	{ kind = "toolbox", side = "left", t = 0.66 },
	{ kind = "cone", side = "left", t = 0.9 },
	{ kind = "barrel", side = "front", t = 0.12 },
	{ kind = "crate", side = "front", t = 0.3 },
	{ kind = "pallet", side = "front", t = 0.48 },
	{ kind = "reel", side = "front", t = 0.66 },
	{ kind = "cone", side = "front", t = 0.84 },
	{ kind = "crate", side = "back", t = 0.12 },
	{ kind = "crate", side = "back", t = 0.33, scale = 0.82 },
	{ kind = "barrel", side = "back", t = 0.51 },
	{ kind = "barrel", side = "back", t = 0.68 },
	{ kind = "pallet", side = "back", t = 0.86 },
	{ kind = "crate", side = "front", t = 0.96, scale = 0.9 },
}

local function dressProps(model: Instance, origin: Vector3, size: number, half: number, frontZ: number, backZ: number)
	local rim = half + 2.3
	for index, entry in ipairs(PLAN) do
		local x, z
		if entry.side == "right" then
			x = origin.X + rim
			z = origin.Z - half + entry.t * size
		elseif entry.side == "left" then
			x = origin.X - rim
			z = origin.Z - half + entry.t * size
		elseif entry.side == "front" then
			z = origin.Z + frontZ * rim
			x = origin.X - half + entry.t * size
		else
			z = origin.Z + backZ * rim
			x = origin.X - half + entry.t * size
		end
		local build = CLUTTER[entry.kind]
		if build then
			build(model, x, origin.Y, z, "prop" .. tostring(index), entry.scale or 1)
		end
	end
end

-- ---------------------------------------------------------------------------
-- Public: dress one plot
-- ---------------------------------------------------------------------------
function FactoryLook.dressPlot(plot: any)
	if not plot or not plot.model or plot.dressBuilt then
		return
	end
	plot.dressBuilt = true

	local origin = plot.origin
	local size = plot.size
	local half = size / 2
	local frontZ = (origin.Z <= 0) and 1 or -1
	local backZ = -frontZ

	dressFloor(plot.model, origin, size, half, 0)
	dressEdges(plot.model, origin, size, half, backZ)
	buildGate(plot.model, origin, half, plot.def, plot.tint or C.Safety)
	buildLaneExit(plot.model, origin, half)
	dressProps(plot.model, origin, size, half, frontZ, backZ)
end

-- A widened column gets the same slab join and safety paint, so the new floor
-- reads as part of the same yard.
function FactoryLook.dressExtension(plot: any, x: number, level: number)
	if not plot or not plot.model then
		return
	end
	local origin = plot.origin
	add(plot.model, "SlabJoin", Vector3.new(0.14, 0.05, plot.size - 2), CFrame.new(x - Config.CellSize / 2, origin.Y + 0.025, origin.Z), C.ConcreteDark, M.Concrete)
	add(
		plot.model,
		"SafetyLine",
		Vector3.new(Config.CellSize - 0.3, 0.05, 0.26),
		CFrame.new(x, origin.Y + 0.03, origin.Z + Config.CellSize * 0.5 + 0.5),
		C.Safety,
		M.Metal
	)
	add(
		plot.model,
		"FloorBolt",
		Vector3.new(0.3, 0.08, 0.3),
		CFrame.new(x, origin.Y + 0.06, origin.Z - plot.size / 2 + 0.9),
		C.Steel,
		M.Metal,
		Enum.PartType.Cylinder
	)
	plot.dressExtension = level
end

-- ---------------------------------------------------------------------------
-- Public: dress one machine in its own local space
-- ---------------------------------------------------------------------------
function FactoryLook.dressMachine(model: Model, machineType: string, def: any, accent: Color3)
	local y = 0
	local plateColor = accent
	local plateDark = Color3.new(math.clamp(accent.R * 0.55, 0, 1), math.clamp(accent.G * 0.55, 0, 1), math.clamp(accent.B * 0.55, 0, 1))

	-- a frame of beams around the body
	for _, sx in ipairs({ -1, 1 }) do
		for _, sz in ipairs({ -1, 1 }) do
			add(
				model,
				"DressPost",
				Vector3.new(0.26, 1.55, 0.26),
				CFrame.new(sx * 1.78, y + 0.86, sz * 1.78),
				C.SteelDark,
				M.Metal
			)
		end
	end
	add(model, "DressBeam", Vector3.new(3.86, 0.24, 0.26), CFrame.new(0, y + 1.7, -1.78), C.Steel, M.Metal)

	-- riveted access panel on the front face
	local panel = add(model, "DressPanel", Vector3.new(1.5, 0.72, 0.1), CFrame.new(-0.75, y + 1.02, -1.94), plateDark, M.Plate)
	panel.CanCollide = false
	for i = -1, 1, 2 do
		add(model, "DressRivet", Vector3.new(0.14, 0.1, 0.1), CFrame.new(-0.75 + i * 0.5, y + 1.02, -2.01), C.Steel, M.Metal, Enum.PartType.Cylinder)
	end

	-- one pipe up the back corner, one vent grille on the side
	add(model, "DressPipe", Vector3.new(1.5, 0.24, 0.24), CFrame.new(1.55, y + 1.25, 1.5), C.Rust, M.Corroded, Enum.PartType.Cylinder)
	add(model, "DressPipeElbow", Vector3.new(0.34, 0.34, 0.34), CFrame.new(1.55, y + 1.9, 1.5), C.Rust, M.Corroded)
	add(model, "DressVent", Vector3.new(0.86, 0.5, 0.1), CFrame.new(0.95, y + 1.02, -1.94), C.SteelDark, M.Plate)

	-- a small work lamp on the frame
	add(model, "DressLampArm", Vector3.new(0.34, 0.12, 0.12), CFrame.new(1.5, y + 1.68, -1.9), C.Steel, M.Metal)
	add(model, "DressLamp", Vector3.new(0.24, 0.24, 0.24), CFrame.new(1.72, y + 1.6, -1.9), C.Lamp, M.Neon)

	-- name plate with the machine name
	local namePlate = add(model, "DressNamePlate", Vector3.new(1.7, 0.32, 0.08), CFrame.new(0.75, y + 0.72, -1.95), C.Ink, M.Metal)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "NameGui"
	gui.Face = Enum.NormalId.Front
	gui.CanvasSize = Vector2.new(170, 32)
	gui.LightInfluence = 0
	gui.Parent = namePlate
	local label = Instance.new("TextLabel")
	label.Name = "Label"
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.Arcade
	label.Text = string.upper(def.name)
	label.TextColor3 = plateColor
	label.TextScaled = true
	label.Parent = gui

	-- conveyors also get legs and a clear travel marker
	if machineType == "conveyor" then
		for _, sx in ipairs({ -1, 1 }) do
			add(model, "DressLeg", Vector3.new(0.24, 0.72, 0.24), CFrame.new(sx * 1.55, y + 0.36, 1.3), C.SteelDark, M.Metal)
		end
		add(model, "DressArrow", Vector3.new(1.1, 0.04, 0.16), CFrame.new(1.0, y + 0.99, 1.5), C.Safety, M.Neon)
		add(model, "DressArrowHead", Vector3.new(0.18, 0.04, 0.62), CFrame.new(1.55, y + 0.99, 1.5), C.Safety, M.Neon)
	end
end

-- ---------------------------------------------------------------------------
-- Boot report: one line with the detail counts and the light budget.
-- ---------------------------------------------------------------------------
function FactoryLook.report(plots: any)
	local parts, lights = 0, 0
	local props = {}
	for _, plot in pairs(plots) do
		if plot.model then
			for _, descendant in ipairs(plot.model:GetDescendants()) do
				if descendant:IsA("BasePart") then
					parts += 1
				end
				if descendant.ClassName == "PointLight" then
					lights += 1
				end
				local prop = descendant:GetAttribute("Prop")
				if prop then
					props[prop] = true
				end
			end
		end
	end
	local propCount = 0
	for _ in pairs(props) do
		propCount += 1
	end
	print(string.format(
		"[PFT Look] detail %d parts/plot (limit %d), clutter %d pieces, materials %d, plot lights %d/%d",
		math.floor(parts / math.max(1, FactoryLook.plotCount)),
		FactoryLook.PLOT_DETAIL_LIMIT,
		propCount,
		#FactoryLook.MATERIALS,
		lights,
		FactoryLook.LIGHT_LIMIT
	))
	return parts, propCount
end

FactoryLook.plotCount = 1

function FactoryLook.setPlotCount(count: number)
	FactoryLook.plotCount = math.max(1, count)
end

return FactoryLook
