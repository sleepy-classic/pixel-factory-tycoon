--[[
	MachineModel
	------------
	Builds the chunky pixel/voxel machine models from plain Parts.
	No uploaded images, no meshes: boxes, neon accents and a surface text label.

	Local space convention: +X is right, -Z is forward (the way parts travel).
	Call build(type, cframe) where cframe is rotated so -Z points along the
	machine's facing. Every model is anchored; the server owns the real copies.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.PixelFactoryTycoon.Config)
local Palette = Config.Palette

local MachineModel = {}

local function color(name: string): Color3
	return Palette[name] or Palette.Steel
end

local function makePart(
	model: Model,
	partName: string,
	size: Vector3,
	offset: CFrame,
	partColor: Color3,
	material: Enum.Material?,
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
	part.CastShadow = false
	part.Material = material or Enum.Material.SmoothPlastic
	part.Color = partColor
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	if shape then
		part.Shape = shape
	end
	part.Parent = model
	return part
end

local function plateBase(model: Model, accent: Color3)
	makePart(model, "Base", Vector3.new(3.9, 0.5, 3.9), CFrame.new(0, 0.25, 0), Palette.SteelDark, Enum.Material.Metal)
	makePart(model, "Belt", Vector3.new(3.9, 0.14, 3.9), CFrame.new(0, 0.55, 0), accent, Enum.Material.SmoothPlastic)
	-- four hard corner bolts give the chunky voxel read
	for _, offset in ipairs({
		Vector3.new(-1.65, 0.62, -1.65),
		Vector3.new(1.65, 0.62, -1.65),
		Vector3.new(-1.65, 0.62, 1.65),
		Vector3.new(1.65, 0.62, 1.65),
	}) do
		makePart(model, "Bolt", Vector3.new(0.36, 0.18, 0.36), CFrame.new(offset), Palette.SteelLight)
	end
end

local function levelLabel(model: Model, topY: number)
	local signPart = makePart(
		model,
		"LevelPlate",
		Vector3.new(1.7, 0.62, 0.16),
		CFrame.new(0, topY, 1.8),
		Palette.Ink,
		Enum.Material.SmoothPlastic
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
	plateBase(model, Palette.Steel)
	makePart(model, "BeltSurface", Vector3.new(3.2, 0.12, 3.5), CFrame.new(0, 0.66, 0), Palette.SteelDark, Enum.Material.Metal)
	makePart(model, "RailL", Vector3.new(0.22, 0.4, 3.9), CFrame.new(-1.8, 0.85, 0), Palette.SteelLight)
	makePart(model, "RailR", Vector3.new(0.22, 0.4, 3.9), CFrame.new(1.8, 0.85, 0), Palette.SteelLight)
	for i = -1, 1 do
		makePart(model, "Chevron", Vector3.new(1.9, 0.1, 0.34), CFrame.new(0, 0.74, i * 1.05), Palette.Gold, Enum.Material.Neon)
	end
	levelLabel(model, 1.35)
end

builders.dropper = function(model: Model)
	plateBase(model, Palette.Orange)
	-- hopper: two stacked blocky boxes, narrower at the bottom
	makePart(model, "HopperTop", Vector3.new(3.0, 1.1, 3.0), CFrame.new(0, 2.35, 0), Palette.Orange)
	makePart(model, "HopperMid", Vector3.new(2.3, 0.7, 2.3), CFrame.new(0, 1.45, 0), Palette.Orange)
	makePart(model, "HopperLip", Vector3.new(3.2, 0.2, 3.2), CFrame.new(0, 2.95, 0), Palette.Gold, Enum.Material.Neon)
	makePart(model, "Chute", Vector3.new(1.15, 1.0, 1.3), CFrame.new(0, 1.5, -1.45), Palette.SteelDark)
	makePart(model, "ChuteGlow", Vector3.new(0.85, 0.2, 0.95), CFrame.new(0, 1.05, -1.5), Palette.Gold, Enum.Material.Neon)
	makePart(model, "LegL", Vector3.new(0.3, 1.2, 0.3), CFrame.new(-1.55, 1.15, -1.2), Palette.SteelDark)
	makePart(model, "LegR", Vector3.new(0.3, 1.2, 0.3), CFrame.new(1.55, 1.15, -1.2), Palette.SteelDark)
	levelLabel(model, 3.35)
end

builders.premiumDropper = function(model: Model)
	plateBase(model, Palette.Gold)
	makePart(model, "HopperTop", Vector3.new(3.2, 1.3, 3.2), CFrame.new(0, 2.5, 0), Palette.Gold)
	makePart(model, "HopperMid", Vector3.new(2.4, 0.8, 2.4), CFrame.new(0, 1.45, 0), Palette.GoldDark)
	makePart(model, "Crown", Vector3.new(3.4, 0.24, 3.4), CFrame.new(0, 3.2, 0), Palette.White, Enum.Material.Neon)
	makePart(model, "Chute", Vector3.new(1.2, 1.1, 1.4), CFrame.new(0, 1.55, -1.5), Palette.GoldDark)
	makePart(model, "ChuteGlow", Vector3.new(0.9, 0.22, 1.0), CFrame.new(0, 1.05, -1.55), Palette.White, Enum.Material.Neon)
	for i = -1, 1, 2 do
		makePart(model, "Pillar", Vector3.new(0.4, 2.2, 0.4), CFrame.new(i * 1.7, 1.55, 1.6), Palette.GoldDark)
	end
	levelLabel(model, 3.6)
end

builders.seller = function(model: Model)
	plateBase(model, Palette.Gold)
	makePart(model, "Counter", Vector3.new(3.2, 1.2, 2.4), CFrame.new(0, 1.25, 0.4), Palette.SteelLight)
	makePart(model, "Screen", Vector3.new(2.4, 0.9, 0.16), CFrame.new(0, 1.9, 1.62), Palette.Ink)
	makePart(model, "ScreenGlow", Vector3.new(2.1, 0.6, 0.1), CFrame.new(0, 1.9, 1.72), Palette.Gold, Enum.Material.Neon)
	makePart(model, "Drawer", Vector3.new(3.0, 0.55, 1.0), CFrame.new(0, 0.85, -0.95), Palette.GoldDark, Enum.Material.Metal)
	makePart(model, "Awning", Vector3.new(3.5, 0.22, 1.2), CFrame.new(0, 2.75, -0.4), Palette.Teal, Enum.Material.Neon)
	levelLabel(model, 3.15)
end

local processorBuilders = {}

processorBuilders.upgrader2 = function(model: Model, accent: Color3)
	makePart(model, "Press", Vector3.new(2.8, 1.6, 2.6), CFrame.new(0, 1.6, 0), Palette.PanelLight)
	makePart(model, "PressGlow", Vector3.new(2.2, 0.28, 0.6), CFrame.new(0, 1.55, 0), accent, Enum.Material.Neon)
	makePart(model, "Anvil", Vector3.new(2.6, 0.35, 1.0), CFrame.new(0, 1.05, 0), Palette.SteelLight, Enum.Material.Metal)
	for i = -1, 1, 2 do
		makePart(model, "Piston", Vector3.new(0.5, 1.9, 0.5), CFrame.new(i * 1.0, 2.4, 0.8), Palette.Steel)
	end
end

processorBuilders.upgrader5 = function(model: Model, accent: Color3)
	makePart(model, "Frame", Vector3.new(3.1, 0.4, 3.0), CFrame.new(0, 1.2, 0), Palette.SteelDark, Enum.Material.Metal)
	for i = -1, 1, 2 do
		makePart(model, "Pillar", Vector3.new(0.5, 2.6, 0.6), CFrame.new(i * 1.4, 2.1, 0), Palette.Steel)
	end
	makePart(model, "Top", Vector3.new(3.2, 0.5, 0.8), CFrame.new(0, 3.2, 0), Palette.SteelDark, Enum.Material.Metal)
	makePart(model, "Core", Vector3.new(1.5, 1.2, 1.4), CFrame.new(0, 2.0, 0), accent, Enum.Material.Neon)
	makePart(model, "Wrap", Vector3.new(2.4, 0.16, 2.4), CFrame.new(0, 1.05, 0), Palette.GoldDark)
end

processorBuilders.upgrader10 = function(model: Model, accent: Color3)
	makePart(model, "Chamber", Vector3.new(2.6, 2.4, 2.6), CFrame.new(0, 2.0, 0), Palette.Panel)
	makePart(model, "Glass", Vector3.new(2.1, 1.6, 2.1), CFrame.new(0, 2.1, 0), accent, Enum.Material.Neon)
	makePart(model, "Lid", Vector3.new(3.0, 0.3, 3.0), CFrame.new(0, 3.3, 0), Palette.SteelLight, Enum.Material.Metal)
	makePart(model, "LidGlow", Vector3.new(2.6, 0.12, 2.6), CFrame.new(0, 3.5, 0), Palette.White, Enum.Material.Neon)
	for i = -1, 1, 2 do
		makePart(model, "Leg", Vector3.new(0.6, 1.0, 0.6), CFrame.new(i * 1.1, 0.9, 0.9), Palette.SteelDark)
	end
end

processorBuilders.furnace = function(model: Model, accent: Color3)
	makePart(model, "Furnace", Vector3.new(2.8, 2.0, 2.6), CFrame.new(0, 1.7, 0.2), Palette.SteelDark, Enum.Material.Metal)
	makePart(model, "Mouth", Vector3.new(1.7, 0.25, 0.9), CFrame.new(0, 1.55, -0.95), Palette.Ink)
	makePart(model, "Fire", Vector3.new(1.5, 0.7, 0.7), CFrame.new(0, 1.45, -0.85), accent, Enum.Material.Neon)
	makePart(model, "Chimney", Vector3.new(0.8, 1.8, 0.8), CFrame.new(0.9, 3.2, 0.5), Palette.SteelDark, Enum.Material.Metal)
	makePart(model, "ChimneyGlow", Vector3.new(0.95, 0.2, 0.95), CFrame.new(0.9, 4.15, 0.5), Palette.Gold, Enum.Material.Neon)
end

processorBuilders.washer = function(model: Model, accent: Color3)
	makePart(model, "Tank", Vector3.new(2.7, 1.6, 2.7), CFrame.new(0, 1.4, 0), Palette.SteelLight)
	makePart(model, "Water", Vector3.new(2.3, 0.55, 2.3), CFrame.new(0, 2.0, 0), accent, Enum.Material.Neon)
	makePart(model, "Lid", Vector3.new(2.9, 0.2, 2.9), CFrame.new(0, 2.35, 0), Palette.SteelDark, Enum.Material.Metal)
	for i = -1, 1, 2 do
		makePart(model, "Brush", Vector3.new(0.4, 0.9, 0.4), CFrame.new(i * 0.9, 2.6, 0), Palette.Steel)
	end
	makePart(model, "Pipe", Vector3.new(0.35, 1.3, 0.35), CFrame.new(-1.4, 0.9, -1.2), Palette.Teal, Enum.Material.Metal)
end

processorBuilders.painter = function(model: Model, accent: Color3)
	makePart(model, "Gantry", Vector3.new(3.1, 0.4, 1.0), CFrame.new(0, 3.0, 0), Palette.SteelDark, Enum.Material.Metal)
	for i = -1, 1, 2 do
		makePart(model, "Post", Vector3.new(0.35, 2.6, 0.35), CFrame.new(i * 1.45, 1.9, 0), Palette.Steel)
	end
	makePart(model, "Spray", Vector3.new(1.6, 0.5, 0.9), CFrame.new(0, 2.6, 0), accent)
	makePart(model, "SprayGlow", Vector3.new(1.2, 0.5, 0.5), CFrame.new(0, 2.15, 0), accent, Enum.Material.Neon)
	for i = -1, 1 do
		makePart(model, "PaintCan", Vector3.new(0.5, 0.7, 0.5), CFrame.new(i * 1.6, 1.05, 1.2), i == 0 and Palette.Red or Palette.Teal)
	end
end

builders.furnace = function(model: Model)
	plateBase(model, Palette.Orange)
	processorBuilders.furnace(model, Palette.Orange)
	levelLabel(model, 4.4)
end

builders.washer = function(model: Model)
	plateBase(model, Palette.Teal)
	processorBuilders.washer(model, Palette.Teal)
	levelLabel(model, 3.0)
end

builders.painter = function(model: Model)
	plateBase(model, Palette.Red)
	processorBuilders.painter(model, Palette.Red)
	levelLabel(model, 3.4)
end

builders.upgrader2 = function(model: Model)
	plateBase(model, Palette.Teal)
	processorBuilders.upgrader2(model, Palette.Teal)
	levelLabel(model, 3.3)
end

builders.upgrader5 = function(model: Model)
	plateBase(model, Palette.Gold)
	processorBuilders.upgrader5(model, Palette.Gold)
	levelLabel(model, 3.6)
end

builders.upgrader10 = function(model: Model)
	plateBase(model, Palette.Teal)
	processorBuilders.upgrader10(model, Palette.Teal)
	levelLabel(model, 3.8)
end

builders.collector = function(model: Model)
	plateBase(model, Palette.Teal)
	makePart(model, "Post", Vector3.new(0.6, 1.6, 0.6), CFrame.new(0, 1.5, 0), Palette.SteelDark, Enum.Material.Metal)
	makePart(model, "Head", Vector3.new(1.2, 0.8, 1.2), CFrame.new(0, 2.5, 0), Palette.SteelLight)
	makePart(model, "Eye", Vector3.new(0.7, 0.3, 0.12), CFrame.new(0, 2.55, -0.62), Palette.Teal, Enum.Material.Neon)
	for i = -1, 1, 2 do
		makePart(model, "Arm", Vector3.new(0.9, 0.25, 0.25), CFrame.new(i * 0.95, 1.9, 0), Palette.Teal, Enum.Material.Metal)
		makePart(model, "Claw", Vector3.new(0.25, 0.6, 0.25), CFrame.new(i * 1.35, 1.6, 0), Palette.Gold, Enum.Material.Neon)
	end
	levelLabel(model, 3.1)
end

builders.storage = function(model: Model)
	plateBase(model, Palette.SteelLight)
	makePart(model, "Silo", Vector3.new(2.6, 2.6, 2.6), CFrame.new(0, 2.1, 0), Palette.SteelLight)
	makePart(model, "Hoops", Vector3.new(2.75, 0.2, 2.75), CFrame.new(0, 1.4, 0), Palette.SteelDark, Enum.Material.Metal)
	makePart(model, "Hoops2", Vector3.new(2.75, 0.2, 2.75), CFrame.new(0, 2.6, 0), Palette.SteelDark, Enum.Material.Metal)
	makePart(model, "Window", Vector3.new(0.9, 1.4, 0.12), CFrame.new(0, 2.0, -1.33), Palette.Gold, Enum.Material.Neon)
	makePart(model, "Roof", Vector3.new(2.9, 0.3, 2.9), CFrame.new(0, 3.5, 0), Palette.Panel)
	levelLabel(model, 3.9)
end

builders.booster = function(model: Model)
	plateBase(model, Palette.Teal)
	makePart(model, "Pylon", Vector3.new(0.7, 2.4, 0.7), CFrame.new(0, 1.8, 0), Palette.SteelDark, Enum.Material.Metal)
	makePart(model, "Core", Vector3.new(0.9, 0.9, 0.9), CFrame.new(0, 3.1, 0), Palette.Teal, Enum.Material.Neon)
	makePart(model, "RingA", Vector3.new(2.2, 0.16, 2.2), CFrame.new(0, 2.6, 0), Palette.Teal, Enum.Material.Neon)
	makePart(model, "RingB", Vector3.new(1.5, 0.16, 1.5), CFrame.new(0, 3.6, 0), Palette.Gold, Enum.Material.Neon)
	makePart(model, "Cap", Vector3.new(0.5, 0.4, 0.5), CFrame.new(0, 4.0, 0), Palette.White, Enum.Material.Neon)
	levelLabel(model, 4.4)
end

function MachineModel.getDef(machineType: string)
	return Config.Machines[machineType]
end

-- Returns a fresh Model. The caller parents it.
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

	local base = model:FindFirstChild("Base")
	model.PrimaryPart = base :: BasePart
	-- pivot at the floor so the base sits ON the plot, not half inside it
	model.WorldPivot = CFrame.new(0, 0, 0)

	-- move every part into the requested world position / rotation
	model:PivotTo(cframe)

	MachineModel.setLevel(model, level or 1)
	return model
end

-- Updates the little "Lv N" plate. Also grows the neon accent a little.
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
