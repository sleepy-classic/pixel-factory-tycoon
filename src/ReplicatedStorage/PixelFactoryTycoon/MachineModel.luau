--[[
	MachineModel
	------------
	Builds the chunky pixel/voxel machine models from plain Parts.

	Every machine has the same readable recipe:
	  * Base    - a dark metal pad that rests on the plot floor
	  * Body    - a coloured metal body that gives the machine its silhouette
	  * Moving  - one part that animates while the machine is running
	  * Glow    - one neon part that lights up while the machine is running
	  * Pipe / Crate / Trim - small props that make the machine read at distance

	No uploaded images, no meshes. Materials do the work: Metal bodies, Rubber
	belts, Wooden crates, Neon accents, Concrete pads.

	Local space: +X is right, -Z is forward (the way parts travel).
	Every model is anchored and its base bottom sits at y = 0, so the server can
	pivot it onto a cell without any part floating.

	The model carries the attributes "Running", "Motion" and "Accent". The client
	MachineView reads them to animate the Moving part and switch the Glow part.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.PixelFactoryTycoon.Config)
local FactoryLook = require(ReplicatedStorage.PixelFactoryTycoon.FactoryLook)
local Palette = Config.Palette

local MachineModel = {}

MachineModel.PART_LIMIT = 40

local TAG_MACHINE = "PFT_Machine"

-- Materials used by the factory. No machine part is left on the flat default.
local MATERIAL = {
	Metal = Enum.Material.Metal,
	Rubber = Enum.Material.Rubber,
	Wood = Enum.Material.WoodPlanks,
	Neon = Enum.Material.Neon,
	Concrete = Enum.Material.Concrete,
	Corroded = Enum.Material.CorrodedMetal,
}

local function color(name: string): Color3
	return Palette[name] or Palette.Steel
end

local function shade(c: Color3, amount: number): Color3
	return Color3.new(
		math.clamp(c.R * amount, 0, 1),
		math.clamp(c.G * amount, 0, 1),
		math.clamp(c.B * amount, 0, 1)
	)
end

local function makePart(
	model: Model,
	partName: string,
	size: Vector3,
	offset: CFrame,
	partColor: Color3,
	material: Enum.Material,
	shape: Enum.PartType?
): Part
	local part = Instance.new("Part")
	part.Name = partName
	part.Size = size
	part.CFrame = offset
	part.Anchored = true
	part.CanCollide = true
	part.CanQuery = true -- clients raycast this to select a machine
	part.CanTouch = false
	part.CastShadow = true
	part.Material = material
	part.Color = partColor
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	if shape then
		part.Shape = shape
	end
	if material == MATERIAL.Metal and partName ~= "Bolt" then
		part.Reflectance = 0.05
	end
	part.Parent = model
	return part
end

-- The shared lower deck. Base bottom is exactly y = 0.
local function deck(model: Model, accent: Color3)
	makePart(model, "Base", Vector3.new(3.9, 0.5, 3.9), CFrame.new(0, 0.25, 0), Palette.SteelDark, MATERIAL.Metal)
	-- concrete plate under the metal pad makes the machine look planted
	makePart(model, "Plate", Vector3.new(4.1, 0.12, 4.1), CFrame.new(0, 0.06, 0), Color3.fromRGB(74, 76, 84), MATERIAL.Concrete)
	makePart(model, "DeckTrim", Vector3.new(3.95, 0.1, 3.95), CFrame.new(0, 0.52, 0), shade(accent, 0.8), MATERIAL.Metal)
	for _, offset in ipairs({ Vector3.new(-1.55, 0.62, -1.55), Vector3.new(1.55, 0.62, 1.55) }) do
		makePart(model, "Bolt", Vector3.new(0.34, 0.2, 0.34), CFrame.new(offset), Palette.SteelLight, MATERIAL.Metal)
	end
end

-- The one neon light that turns on while the machine works.
local function glow(model: Model, size: Vector3, offset: CFrame, accent: Color3, partName: string?)
	local part = makePart(model, partName or "Glow", size, offset, accent, MATERIAL.Neon)
	part.CastShadow = false
	part.Reflectance = 0
	return part
end

local function levelLabel(model: Model, topY: number)
	local signPart = makePart(
		model,
		"LevelPlate",
		Vector3.new(1.7, 0.62, 0.16),
		CFrame.new(0, topY, 1.8),
		Palette.Ink,
		MATERIAL.Metal
	)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "LevelGui"
	gui.Face = Enum.NormalId.Back
	gui.CanvasSize = Vector2.new(170, 62)
	gui.LightInfluence = 0
	gui.AlwaysOnTop = false
	gui.Parent = signPart

	local label = Instance.new("TextLabel")
	label.Name = "LevelText"
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.Arcade
	label.TextScaled = true
	label.TextColor3 = Palette.Gold
	label.Text = "Lv 1"
	label.Parent = gui
end

local builders = {}

builders.conveyor = function(model: Model)
	local accent = Palette.Steel
	deck(model, accent)
	makePart(model, "Frame", Vector3.new(3.6, 0.34, 3.8), CFrame.new(0, 0.7, 0), Palette.SteelDark, MATERIAL.Metal)
	makePart(model, "Belt", Vector3.new(3.2, 0.16, 3.6), CFrame.new(0, 0.92, 0), Color3.fromRGB(48, 50, 58), MATERIAL.Rubber)
	makePart(model, "RailL", Vector3.new(0.22, 0.42, 3.7), CFrame.new(-1.75, 1.05, 0), Palette.SteelLight, MATERIAL.Metal)
	makePart(model, "RailR", Vector3.new(0.22, 0.42, 3.7), CFrame.new(1.75, 1.05, 0), Palette.SteelLight, MATERIAL.Metal)
	for i = -1, 1 do
		makePart(model, "Roller", Vector3.new(2.9, 0.18, 0.18), CFrame.new(0, 1.0, i * 1.1), Palette.Steel, MATERIAL.Metal, Enum.PartType.Cylinder)
	end
	local moving = makePart(model, "Moving", Vector3.new(1.9, 0.12, 0.42), CFrame.new(0, 1.02, 0), Palette.Gold, MATERIAL.Neon)
	moving.CastShadow = false
	glow(model, Vector3.new(2.2, 0.1, 0.16), CFrame.new(0, 0.56, -1.85), Palette.Gold)
	levelLabel(model, 1.5)
end

builders.dropper = function(model: Model)
	local accent = Palette.Orange
	deck(model, accent)
	makePart(model, "HopperTop", Vector3.new(3.0, 1.1, 3.0), CFrame.new(0, 2.2, 0.2), accent, MATERIAL.Metal)
	makePart(model, "HopperMid", Vector3.new(2.3, 0.7, 2.3), CFrame.new(0, 1.35, 0.2), shade(accent, 0.85), MATERIAL.Metal)
	makePart(model, "Chute", Vector3.new(1.2, 0.9, 1.3), CFrame.new(0, 1.3, -1.5), Palette.SteelDark, MATERIAL.Corroded)
	makePart(model, "LegL", Vector3.new(0.3, 1.1, 0.3), CFrame.new(-1.5, 1.05, -1.1), Palette.SteelDark, MATERIAL.Metal)
	makePart(model, "LegR", Vector3.new(0.3, 1.1, 0.3), CFrame.new(1.5, 1.05, -1.1), Palette.SteelDark, MATERIAL.Metal)
	makePart(model, "Piston", Vector3.new(0.42, 0.9, 0.42), CFrame.new(0, 2.05, -1.2), Palette.SteelLight, MATERIAL.Metal)
	local moving = makePart(model, "Moving", Vector3.new(0.9, 0.26, 0.9), CFrame.new(0, 1.75, -1.5), Palette.Gold, MATERIAL.Metal)
	moving.CastShadow = false
	glow(model, Vector3.new(3.1, 0.16, 3.1), CFrame.new(0, 2.78, 0.2), Palette.Gold)
	glow(model, Vector3.new(0.9, 0.16, 0.9), CFrame.new(0, 0.95, -1.5), accent, "ChuteGlow")
	levelLabel(model, 3.15)
end

builders.premiumDropper = function(model: Model)
	local accent = Palette.Gold
	deck(model, accent)
	makePart(model, "HopperTop", Vector3.new(3.2, 1.3, 3.2), CFrame.new(0, 2.35, 0), accent, MATERIAL.Metal)
	makePart(model, "HopperMid", Vector3.new(2.4, 0.8, 2.4), CFrame.new(0, 1.35, 0), Palette.GoldDark, MATERIAL.Metal)
	makePart(model, "Chute", Vector3.new(1.2, 1.0, 1.4), CFrame.new(0, 1.35, -1.55), Palette.GoldDark, MATERIAL.Corroded)
	for i = -1, 1, 2 do
		makePart(model, "Pillar", Vector3.new(0.36, 2.0, 0.36), CFrame.new(i * 1.6, 1.45, 1.5), Palette.GoldDark, MATERIAL.Metal)
	end
	makePart(model, "Crate", Vector3.new(0.9, 0.9, 0.9), CFrame.new(1.35, 0.95, -1.2), Palette.SteelDark, MATERIAL.Wood)
	local moving = makePart(model, "Moving", Vector3.new(1.0, 0.3, 1.0), CFrame.new(0, 1.85, -1.6), Palette.White, MATERIAL.Metal)
	moving.CastShadow = false
	glow(model, Vector3.new(3.4, 0.22, 3.4), CFrame.new(0, 3.05, 0), Palette.White)
	levelLabel(model, 3.45)
end

builders.seller = function(model: Model)
	local accent = Palette.Gold
	deck(model, accent)
	makePart(model, "Counter", Vector3.new(3.2, 1.2, 2.4), CFrame.new(0, 1.15, 0.4), Palette.SteelLight, MATERIAL.Metal)
	makePart(model, "Screen", Vector3.new(2.4, 0.9, 0.16), CFrame.new(0, 1.85, 1.62), Palette.Ink, MATERIAL.Metal)
	glow(model, Vector3.new(2.1, 0.6, 0.1), CFrame.new(0, 1.85, 1.72), Palette.Gold, "ScreenGlow")
	makePart(model, "Drawer", Vector3.new(3.0, 0.55, 1.0), CFrame.new(0, 0.8, -0.95), Palette.GoldDark, MATERIAL.Metal)
	makePart(model, "Awning", Vector3.new(3.5, 0.22, 1.2), CFrame.new(0, 2.6, -0.4), Palette.Teal, MATERIAL.Metal)
	makePart(model, "Crate", Vector3.new(0.8, 0.8, 0.8), CFrame.new(-1.5, 0.9, 1.45), Palette.SteelDark, MATERIAL.Wood)
	local moving = makePart(model, "Moving", Vector3.new(1.6, 0.18, 0.9), CFrame.new(0, 1.78, -0.2), Palette.Gold, MATERIAL.Metal)
	moving.CastShadow = false
	glow(model, Vector3.new(2.4, 0.12, 0.3), CFrame.new(0, 0.56, -1.9), Palette.Gold)
	levelLabel(model, 3.0)
end

builders.collector = function(model: Model)
	local accent = Palette.Teal
	deck(model, accent)
	makePart(model, "Post", Vector3.new(0.6, 1.6, 0.6), CFrame.new(0, 1.35, 0), Palette.SteelDark, MATERIAL.Metal)
	makePart(model, "Head", Vector3.new(1.2, 0.8, 1.2), CFrame.new(0, 2.35, 0), Palette.SteelLight, MATERIAL.Metal)
	glow(model, Vector3.new(0.7, 0.3, 0.12), CFrame.new(0, 2.4, -0.62), Palette.Teal, "Eye")
	makePart(model, "ArmL", Vector3.new(0.9, 0.25, 0.25), CFrame.new(-0.95, 1.85, 0), accent, MATERIAL.Metal)
	makePart(model, "ArmR", Vector3.new(0.9, 0.25, 0.25), CFrame.new(0.95, 1.85, 0), accent, MATERIAL.Metal)
	local moving = makePart(model, "Moving", Vector3.new(0.6, 0.5, 0.6), CFrame.new(0, 1.3, -0.9), Palette.Gold, MATERIAL.Metal)
	moving.CastShadow = false
	glow(model, Vector3.new(2.4, 0.12, 2.4), CFrame.new(0, 0.56, 0), accent)
	levelLabel(model, 2.95)
end

builders.storage = function(model: Model)
	local accent = Palette.SteelLight
	deck(model, accent)
	makePart(model, "Silo", Vector3.new(2.6, 2.6, 2.6), CFrame.new(0, 2.0, 0), Palette.SteelLight, MATERIAL.Metal)
	makePart(model, "HoopA", Vector3.new(2.75, 0.2, 2.75), CFrame.new(0, 1.3, 0), Palette.SteelDark, MATERIAL.Metal)
	makePart(model, "HoopB", Vector3.new(2.75, 0.2, 2.75), CFrame.new(0, 2.5, 0), Palette.SteelDark, MATERIAL.Metal)
	makePart(model, "Roof", Vector3.new(2.9, 0.3, 2.9), CFrame.new(0, 3.4, 0), Palette.Panel, MATERIAL.Metal)
	glow(model, Vector3.new(0.9, 1.4, 0.12), CFrame.new(0, 1.9, -1.33), Palette.Gold, "Window")
	makePart(model, "Pipe", Vector3.new(0.3, 1.6, 0.3), CFrame.new(1.5, 0.95, -1.3), Palette.Teal, MATERIAL.Corroded)
	local moving = makePart(model, "Moving", Vector3.new(1.0, 0.16, 0.7), CFrame.new(0, 3.55, 0), Palette.Gold, MATERIAL.Metal)
	moving.CastShadow = false
	glow(model, Vector3.new(2.2, 0.12, 0.3), CFrame.new(0, 0.56, 1.9), Palette.SteelLight)
	levelLabel(model, 3.8)
end

local function press(model: Model, accent: Color3, labelY: number)
	deck(model, accent)
	makePart(model, "Press", Vector3.new(2.8, 1.6, 2.6), CFrame.new(0, 1.6, 0), Palette.PanelLight, MATERIAL.Metal)
	makePart(model, "Anvil", Vector3.new(2.6, 0.35, 1.0), CFrame.new(0, 1.0, 0), Palette.SteelLight, MATERIAL.Metal)
	for i = -1, 1, 2 do
		makePart(model, "Piston", Vector3.new(0.42, 1.7, 0.42), CFrame.new(i * 1.0, 2.1, 0.8), Palette.Steel, MATERIAL.Metal)
	end
	local moving = makePart(model, "Moving", Vector3.new(1.9, 0.5, 1.2), CFrame.new(0, 2.35, 0), Palette.SteelLight, MATERIAL.Metal)
	moving.CastShadow = false
	glow(model, Vector3.new(2.2, 0.22, 0.5), CFrame.new(0, 1.45, -1.32), accent)
	levelLabel(model, labelY)
end

builders.upgrader2 = function(model: Model)
	press(model, Palette.Teal, 3.2)
end

builders.upgrader5 = function(model: Model)
	local accent = Palette.Gold
	deck(model, accent)
	makePart(model, "Frame", Vector3.new(3.1, 0.4, 3.0), CFrame.new(0, 1.1, 0), Palette.SteelDark, MATERIAL.Metal)
	for i = -1, 1, 2 do
		makePart(model, "Pillar", Vector3.new(0.5, 2.6, 0.6), CFrame.new(i * 1.4, 2.0, 0), Palette.Steel, MATERIAL.Metal)
	end
	makePart(model, "Top", Vector3.new(3.2, 0.5, 0.8), CFrame.new(0, 3.1, 0), Palette.SteelDark, MATERIAL.Metal)
	makePart(model, "Core", Vector3.new(1.5, 1.2, 1.4), CFrame.new(0, 1.9, 0), shade(accent, 0.5), MATERIAL.Metal)
	local moving = makePart(model, "Moving", Vector3.new(1.2, 0.16, 1.2), CFrame.new(0, 2.4, 0), accent, MATERIAL.Neon)
	moving.CastShadow = false
	glow(model, Vector3.new(2.4, 0.14, 2.4), CFrame.new(0, 1.32, 0), accent)
	levelLabel(model, 3.45)
end

builders.upgrader10 = function(model: Model)
	local accent = Palette.Teal
	deck(model, accent)
	makePart(model, "Chamber", Vector3.new(2.6, 2.2, 2.6), CFrame.new(0, 1.9, 0), Palette.Panel, MATERIAL.Metal)
	makePart(model, "Lid", Vector3.new(3.0, 0.3, 3.0), CFrame.new(0, 3.15, 0), Palette.SteelLight, MATERIAL.Metal)
	for i = -1, 1, 2 do
		makePart(model, "Leg", Vector3.new(0.56, 0.9, 0.56), CFrame.new(i * 1.1, 0.85, 0.9), Palette.SteelDark, MATERIAL.Metal)
	end
	local moving = makePart(model, "Moving", Vector3.new(1.6, 0.22, 1.6), CFrame.new(0, 2.2, 0), accent, MATERIAL.Metal)
	moving.CastShadow = false
	glow(model, Vector3.new(2.1, 1.4, 2.1), CFrame.new(0, 1.9, 0), accent, "Glass")
	glow(model, Vector3.new(2.6, 0.12, 2.6), CFrame.new(0, 3.32, 0), Palette.White, "LidGlow")
	levelLabel(model, 3.5)
end

builders.furnace = function(model: Model)
	local accent = Palette.Orange
	deck(model, accent)
	makePart(model, "Furnace", Vector3.new(2.8, 2.0, 2.6), CFrame.new(0, 1.6, 0.2), Palette.SteelDark, MATERIAL.Corroded)
	makePart(model, "Mouth", Vector3.new(1.7, 0.3, 0.9), CFrame.new(0, 1.45, -0.95), Palette.Ink, MATERIAL.Metal)
	makePart(model, "Chimney", Vector3.new(0.8, 1.8, 0.8), CFrame.new(0.9, 3.1, 0.5), Palette.SteelDark, MATERIAL.Corroded)
	makePart(model, "Pipe", Vector3.new(0.35, 1.4, 0.35), CFrame.new(-1.3, 1.3, 0.9), Palette.Steel, MATERIAL.Corroded)
	local moving = makePart(model, "Moving", Vector3.new(1.5, 0.5, 0.16), CFrame.new(0, 1.45, -1.02), Palette.Gold, MATERIAL.Metal)
	moving.CastShadow = false
	glow(model, Vector3.new(1.1, 0.55, 0.5), CFrame.new(0, 1.55, -0.9), accent, "Fire")
	glow(model, Vector3.new(0.95, 0.2, 0.95), CFrame.new(0.9, 4.05, 0.5), Palette.Gold, "ChimneyGlow")
	levelLabel(model, 4.25)
end

builders.washer = function(model: Model)
	local accent = Palette.Teal
	deck(model, accent)
	makePart(model, "Tank", Vector3.new(2.7, 1.6, 2.7), CFrame.new(0, 1.3, 0), Palette.SteelLight, MATERIAL.Metal)
	makePart(model, "Lid", Vector3.new(2.9, 0.2, 2.9), CFrame.new(0, 2.2, 0), Palette.SteelDark, MATERIAL.Metal)
	for i = -1, 1, 2 do
		makePart(model, "Brush", Vector3.new(0.36, 0.8, 0.36), CFrame.new(i * 0.9, 2.4, 0), Palette.Steel, MATERIAL.Metal)
	end
	makePart(model, "Pipe", Vector3.new(0.35, 1.3, 0.35), CFrame.new(-1.4, 0.85, -1.2), Palette.Teal, MATERIAL.Corroded)
	local moving = makePart(model, "Moving", Vector3.new(1.4, 0.14, 0.3), CFrame.new(0, 2.05, 0), Palette.Teal, MATERIAL.Metal)
	moving.CastShadow = false
	glow(model, Vector3.new(2.3, 0.3, 2.3), CFrame.new(0, 1.9, 0), accent, "Water")
	levelLabel(model, 2.75)
end

builders.painter = function(model: Model)
	local accent = Palette.Red
	deck(model, accent)
	makePart(model, "Gantry", Vector3.new(3.1, 0.4, 1.0), CFrame.new(0, 2.9, 0), Palette.SteelDark, MATERIAL.Metal)
	for i = -1, 1, 2 do
		makePart(model, "Post", Vector3.new(0.35, 2.5, 0.35), CFrame.new(i * 1.45, 1.8, 0), Palette.Steel, MATERIAL.Metal)
	end
	makePart(model, "Spray", Vector3.new(1.6, 0.5, 0.9), CFrame.new(0, 2.55, 0), shade(accent, 0.8), MATERIAL.Metal)
	for i = -1, 1 do
		makePart(model, "PaintCan", Vector3.new(0.5, 0.7, 0.5), CFrame.new(i * 1.6, 0.95, 1.2), i == -1 and Palette.Red or Palette.Teal, MATERIAL.Metal)
	end
	local moving = makePart(model, "Moving", Vector3.new(0.9, 0.3, 0.9), CFrame.new(0, 2.2, 0), Palette.White, MATERIAL.Metal)
	moving.CastShadow = false
	glow(model, Vector3.new(1.2, 0.45, 0.5), CFrame.new(0, 2.1, 0), accent, "SprayGlow")
	glow(model, Vector3.new(2.6, 0.12, 0.4), CFrame.new(0, 0.56, -1.85), accent)
	levelLabel(model, 3.25)
end

builders.booster = function(model: Model)
	local accent = Palette.Teal
	deck(model, accent)
	makePart(model, "Pylon", Vector3.new(0.7, 2.4, 0.7), CFrame.new(0, 1.75, 0), Palette.SteelDark, MATERIAL.Metal)
	makePart(model, "Core", Vector3.new(0.9, 0.9, 0.9), CFrame.new(0, 3.0, 0), shade(accent, 0.6), MATERIAL.Metal)
	makePart(model, "Cap", Vector3.new(0.5, 0.4, 0.5), CFrame.new(0, 3.9, 0), Palette.SteelLight, MATERIAL.Metal)
	makePart(model, "RingB", Vector3.new(1.5, 0.16, 1.5), CFrame.new(0, 3.5, 0), Palette.Gold, MATERIAL.Neon)
	local moving = makePart(model, "Moving", Vector3.new(2.2, 0.18, 2.2), CFrame.new(0, 2.55, 0), accent, MATERIAL.Neon)
	moving.CastShadow = false
	glow(model, Vector3.new(0.5, 0.5, 0.5), CFrame.new(0, 4.15, 0), Palette.White, "Tip")
	glow(model, Vector3.new(2.6, 0.12, 2.6), CFrame.new(0, 0.56, 0), accent)
	levelLabel(model, 4.3)
end

builders.splitter = function(model: Model)
	local accent = Palette.Teal
	deck(model, accent)
	makePart(model, "Anvil", Vector3.new(2.4, 0.5, 2.4), CFrame.new(0, 0.9, 0), Palette.SteelDark, MATERIAL.Metal)
	for i = -1, 1, 2 do
		makePart(model, "Blade", Vector3.new(0.22, 1.3, 2.2), CFrame.new(i * 0.55, 1.7, 0), Palette.SteelLight, MATERIAL.Metal)
		makePart(model, "Guard", Vector3.new(0.5, 0.35, 2.3), CFrame.new(i * 1.15, 2.15, 0), shade(accent, 0.8), MATERIAL.Metal)
	end
	makePart(model, "ChuteA", Vector3.new(0.7, 0.5, 1.0), CFrame.new(-1.2, 1.25, -1.1), Palette.Steel, MATERIAL.Metal)
	makePart(model, "ChuteB", Vector3.new(0.7, 0.5, 1.0), CFrame.new(1.2, 1.25, -1.1), Palette.Steel, MATERIAL.Metal)
	local moving = makePart(model, "Moving", Vector3.new(1.5, 0.16, 0.3), CFrame.new(0, 1.55, 0), Palette.White, MATERIAL.Metal)
	moving.CastShadow = false
	glow(model, Vector3.new(0.3, 0.9, 0.3), CFrame.new(0, 1.75, -1.15), accent, "Guide")
	glow(model, Vector3.new(2.0, 0.12, 2.0), CFrame.new(0, 0.58, 0), accent)
	levelLabel(model, 2.5)
end

builders.compactor = function(model: Model)
	local accent = Palette.SteelLight
	deck(model, accent)
	for i = -1, 1, 2 do
		makePart(model, "Column", Vector3.new(0.5, 2.8, 0.7), CFrame.new(i * 1.35, 1.9, 0), Palette.SteelDark, MATERIAL.Metal)
	end
	makePart(model, "Crossbeam", Vector3.new(3.1, 0.5, 0.8), CFrame.new(0, 3.15, 0), Palette.SteelDark, MATERIAL.Metal)
	makePart(model, "Anvil", Vector3.new(2.5, 0.5, 2.4), CFrame.new(0, 0.85, 0), Palette.Steel, MATERIAL.Metal)
	makePart(model, "Piston", Vector3.new(0.5, 1.0, 0.5), CFrame.new(0, 2.6, 0), Palette.Orange, MATERIAL.Metal)
	local moving = makePart(model, "Moving", Vector3.new(2.2, 0.4, 2.2), CFrame.new(0, 2.25, 0), Palette.White, MATERIAL.Metal)
	moving.CastShadow = false
	glow(model, Vector3.new(2.3, 0.1, 2.3), CFrame.new(0, 1.15, 0), Palette.Orange, "Heat")
	levelLabel(model, 3.5)
end

builders.qualityLab = function(model: Model)
	local accent = Palette.White
	deck(model, accent)
	makePart(model, "Bench", Vector3.new(3.0, 0.7, 1.6), CFrame.new(0, 1.05, 0.8), Palette.SteelLight, MATERIAL.Metal)
	makePart(model, "Ark", Vector3.new(1.0, 2.0, 1.0), CFrame.new(-1.25, 2.2, 0.8), Palette.Panel, MATERIAL.Metal)
	makePart(model, "Monitor", Vector3.new(0.12, 0.6, 0.9), CFrame.new(-0.7, 2.4, 0.8), Palette.Teal, MATERIAL.Neon)
	for i = -1, 1, 2 do
		makePart(model, "Post", Vector3.new(0.3, 2.6, 0.3), CFrame.new(i * 1.4, 1.9, -0.7), Palette.SteelDark, MATERIAL.Metal)
	end
	makePart(model, "Header", Vector3.new(3.1, 0.35, 0.6), CFrame.new(0, 3.15, -0.7), Palette.SteelDark, MATERIAL.Metal)
	local moving = makePart(model, "Moving", Vector3.new(2.1, 0.14, 0.3), CFrame.new(0, 2.2, -0.7), Palette.Teal, MATERIAL.Neon)
	moving.CastShadow = false
	glow(model, Vector3.new(2.4, 0.6, 0.12), CFrame.new(0, 1.7, -0.55), accent, "Scan")
	glow(model, Vector3.new(2.6, 0.1, 2.6), CFrame.new(0, 0.58, 0), accent)
	levelLabel(model, 3.4)
end

builders.recycler = function(model: Model)
	local accent = Palette.Green
	deck(model, accent)
	makePart(model, "Drum", Vector3.new(2.3, 1.8, 2.3), CFrame.new(0, 1.6, 0), Palette.SteelDark, MATERIAL.Corroded)
	makePart(model, "Hopper", Vector3.new(2.9, 0.7, 2.9), CFrame.new(0, 2.7, 0), Palette.SteelLight, MATERIAL.Metal)
	makePart(model, "Mouth", Vector3.new(2.0, 0.8, 2.0), CFrame.new(0, 2.55, 0), Palette.Ink, MATERIAL.Metal)
	makePart(model, "Pipe", Vector3.new(0.35, 1.1, 0.35), CFrame.new(1.3, 0.9, 1.2), Palette.Green, MATERIAL.Corroded)
	for i = -1, 1, 2 do
		makePart(model, "Tooth", Vector3.new(0.4, 0.3, 0.4), CFrame.new(i * 0.9, 1.9, -1.15), Palette.SteelLight, MATERIAL.Metal)
	end
	local moving = makePart(model, "Moving", Vector3.new(1.7, 0.2, 0.5), CFrame.new(0, 1.75, 1.1), Palette.Green, MATERIAL.Metal)
	moving.CastShadow = false
	glow(model, Vector3.new(1.2, 0.14, 0.14), CFrame.new(0, 2.15, -1.18), accent, "Blade")
	levelLabel(model, 3.35)
end

builders.autoRepair = function(model: Model)
	local accent = Palette.Orange
	deck(model, accent)
	makePart(model, "Cabinet", Vector3.new(1.6, 1.8, 1.4), CFrame.new(-0.9, 1.4, 0.6), Palette.SteelDark, MATERIAL.Metal)
	makePart(model, "Door", Vector3.new(1.2, 1.2, 0.12), CFrame.new(-0.9, 1.5, -0.12), Palette.Orange, MATERIAL.Metal)
	makePart(model, "Column", Vector3.new(0.6, 2.6, 0.6), CFrame.new(1.1, 1.8, 0.6), Palette.Steel, MATERIAL.Metal)
	makePart(model, "Elbow", Vector3.new(1.5, 0.5, 0.5), CFrame.new(0.5, 3.0, 0.6), Palette.Steel, MATERIAL.Metal)
	local moving = makePart(model, "Moving", Vector3.new(0.45, 0.45, 1.5), CFrame.new(0.2, 2.75, -0.1), Palette.Gold, MATERIAL.Metal)
	moving.CastShadow = false
	glow(model, Vector3.new(0.4, 0.16, 0.4), CFrame.new(-1.2, 2.4, 0.4), accent, "Lamp")
	glow(model, Vector3.new(2.6, 0.1, 2.6), CFrame.new(0, 0.58, 0), accent)
	levelLabel(model, 3.55)
end

builders.upgrader20 = function(model: Model)
	local accent = Palette.Gold
	deck(model, accent)
	makePart(model, "Chamber", Vector3.new(2.7, 2.4, 2.7), CFrame.new(0, 2.0, 0), Palette.Panel, MATERIAL.Metal)
	makePart(model, "Lid", Vector3.new(3.0, 0.3, 3.0), CFrame.new(0, 3.45, 0), Palette.SteelLight, MATERIAL.Metal)
	for _, y in ipairs({ 1.3, 2.2 }) do
		glow(model, Vector3.new(3.0, 0.1, 3.0), CFrame.new(0, y, 0), accent, "Ring")
	end
	for i = -1, 1, 2 do
		makePart(model, "Fin", Vector3.new(0.3, 1.4, 1.2), CFrame.new(i * 1.45, 2.0, 0), Palette.Gold, MATERIAL.Metal)
	end
	local moving = makePart(model, "Moving", Vector3.new(1.8, 0.3, 1.8), CFrame.new(0, 2.85, 0), Palette.Gold, MATERIAL.Neon)
	moving.CastShadow = false
	glow(model, Vector3.new(1.4, 0.5, 1.4), CFrame.new(0, 3.6, 0), Palette.White, "Core")
	levelLabel(model, 3.95)
end

builders.megaFurnace = function(model: Model)
	local accent = Palette.Orange
	deck(model, accent)
	makePart(model, "Shell", Vector3.new(3.4, 2.6, 3.2), CFrame.new(0, 1.9, 0.1), Palette.SteelDark, MATERIAL.Corroded)
	makePart(model, "Mouth", Vector3.new(2.0, 0.5, 0.9), CFrame.new(0, 1.4, -1.4), Palette.Ink, MATERIAL.Metal)
	glow(model, Vector3.new(1.7, 0.55, 0.3), CFrame.new(0, 1.45, -1.45), accent, "Fire")
	makePart(model, "StackA", Vector3.new(0.9, 2.2, 0.9), CFrame.new(-0.95, 3.6, 0.7), Palette.SteelDark, MATERIAL.Corroded)
	makePart(model, "StackB", Vector3.new(0.7, 1.5, 0.7), CFrame.new(0.95, 3.25, 0.7), Palette.SteelDark, MATERIAL.Corroded)
	glow(model, Vector3.new(1.0, 0.2, 1.0), CFrame.new(-0.95, 4.75, 0.7), Palette.Gold, "Smoke")
	for i = -1, 1, 2 do
		makePart(model, "Brace", Vector3.new(0.25, 2.4, 0.25), CFrame.new(i * 1.7, 1.8, 1.35), Palette.Steel, MATERIAL.Metal)
	end
	local moving = makePart(model, "Moving", Vector3.new(2.4, 0.35, 0.3), CFrame.new(0, 1.7, -1.5), Palette.Gold, MATERIAL.Metal)
	moving.CastShadow = false
	levelLabel(model, 3.3)
end

local MOTION = {
	conveyor = "slide",
	dropper = "pump",
	premiumDropper = "pump",
	seller = "slide",
	collector = "sweep",
	storage = "pump",
	upgrader2 = "pump",
	upgrader5 = "spin",
	upgrader10 = "spin",
	furnace = "door",
	washer = "spin",
	painter = "sweep",
	booster = "spin",
	splitter = "pump",
	compactor = "pump",
	qualityLab = "sweep",
	recycler = "spin",
	autoRepair = "sweep",
	upgrader20 = "spin",
	megaFurnace = "door",
}

function MachineModel.getDef(machineType: string)
	return Config.Machines[machineType]
end

-- Adds the tags and attributes the client animator reads.
local function decorate(model: Model, machineType: string, accent: Color3)
	model:SetAttribute("Running", false)
	model:SetAttribute("Ghost", false)
	model:SetAttribute("Motion", MOTION[machineType] or "slide")
	model:SetAttribute("Accent", accent)
	pcall(function()
		CollectionService:AddTag(model, TAG_MACHINE)
	end)
end

-- Returns a fresh Model with its base bottom at y = 0. The caller parents it.
function MachineModel.build(machineType: string, cframe: CFrame, level: number?): Model?
	local builder = builders[machineType]
	local def = Config.Machines[machineType]
	if not builder or not def then
		warn("[PFT] No model for machine type " .. tostring(machineType))
		return nil
	end
	local model = Instance.new("Model")
	model.Name = def.name

	builder(model)
	-- frame, riveted panel, pipe, vent, lamp and name plate (look pass)
	FactoryLook.dressMachine(model, machineType, def, Palette[def.color] or Palette.Gold)

	local base = model:FindFirstChild("Base")
	model.PrimaryPart = base :: BasePart
	-- pivot at the floor so the base sits ON the plot, not half inside it
	model.WorldPivot = CFrame.new(0, 0, 0)

	-- move every part into the requested world position / rotation
	model:PivotTo(cframe)

	MachineModel.setLevel(model, level or 1)
	decorate(model, machineType, Palette[def.color] or Palette.Gold)
	return model
end

-- Updates the little "Lv N" plate.
function MachineModel.setLevel(model: Model, level: number)
	local plate = model:FindFirstChild("LevelPlate")
	local gui = plate and plate:FindFirstChild("LevelGui")
	local label = gui and gui:FindFirstChild("LevelText")
	if label and label:IsA("TextLabel") then
		label.Text = "Lv " .. tostring(level)
		label.TextColor3 = level >= 10 and Config.Palette.Orange or Config.Palette.Gold
	end
end

-- Ghost copies for the placement preview: no collision, no text, translucent.
function MachineModel.makeGhost(machineType: string, cframe: CFrame): Model?
	local model = MachineModel.build(machineType, cframe, 1)
	if not model then
		return nil
	end
	pcall(function()
		CollectionService:RemoveTag(model, TAG_MACHINE)
	end)
	model:SetAttribute("Ghost", true)
	for _, descendant in ipairs(model:GetDescendants()) do
		if descendant:IsA("BasePart") then
			descendant.CanCollide = false
			descendant.CanQuery = false
			descendant.Transparency = 0.45
		elseif descendant:IsA("SurfaceGui") or descendant:IsA("BillboardGui") then
			descendant.Enabled = false
		end
	end
	return model
end

return MachineModel
