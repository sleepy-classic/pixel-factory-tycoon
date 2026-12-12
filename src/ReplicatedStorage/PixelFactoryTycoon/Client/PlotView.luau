--[[
	PlotView
	--------
	Build mode and machine selection.

	* Tap / click a grid cell to place the machine chosen in the shop.
	* A ghost model and a coloured cell highlight show where it will go.
	* Tap a placed machine to select it (opens the Upgrades panel).
	* Keyboard R rotates, Escape cancels. Gamepad X rotates, B cancels,
	  A places, left stick moves the highlight.

	Nothing here is trusted: every placement goes to the server and only the
	returned result changes the game.
]]

local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local Players = game:GetService("Players")
local GuiService = game:GetService("GuiService")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.PixelFactoryTycoon.Config)
local Util = require(ReplicatedStorage.PixelFactoryTycoon.Util)
local MachineModel = require(ReplicatedStorage.PixelFactoryTycoon.MachineModel)

local PlotView = {}

local app = nil
local ghost: Model? = nil
local highlight: Part? = nil
local selectionBox: SelectionBox? = nil
local hoverX = 0
local hoverZ = 0
local buildType: string? = nil
local buildDir = "east"
local ghostAccumulator = 0
local gamepadDirectionCooldown = 0

local function getCharacter(): Model?
	local player = Players.LocalPlayer
	local character = player and player.Character
	return character
end

local function buildCFrame(x: number, z: number, dir: string): CFrame
	local plot = app.plot
	local cell = plot.cellSize
	local grid = plot.grid
	local px = plot.originX + (x - (grid + 1) / 2) * cell
	local pz = plot.originZ + (z - (grid + 1) / 2) * cell
	local vector = Config.Directions[dir] or Config.Directions.north
	local look = Vector3.new(vector[1], 0, vector[2])
	return CFrame.lookAt(Vector3.new(px, plot.floorY, pz), Vector3.new(px, plot.floorY, pz) + look)
end

-- Wide plots add columns on the +X side without moving the base grid, so
-- placement bounds use buildGrid while the cell mapping stays on grid.
local function currentGrid(): number
	local plot = app.plot
	return (plot and (plot.buildGrid or plot.grid)) or 0
end

local function ensureHighlight(): Part
	if highlight and highlight.Parent then
		return highlight
	end
	local part = Instance.new("Part")
	part.Name = "PFT_BuildHighlight"
	part.Size = Vector3.new(3.7, 0.16, 3.7)
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.Neon
	part.Color = Config.Palette.Teal
	part.Transparency = 0.55
	part.Parent = Workspace
	highlight = part
	return part
end

local function destroyGhost()
	if ghost then
		ghost:Destroy()
		ghost = nil
	end
end

local function rebuildGhost()
	destroyGhost()
	if not buildType then
		return
	end
	local cf = buildCFrame(hoverX, hoverZ, buildDir)
	local model = MachineModel.makeGhost(buildType, cf)
	if model then
		model.Name = "PFT_GhostMachine"
		model.Parent = Workspace
		ghost = model
	end
end

local function machineBusy(x: number, z: number): boolean
	local plot = app.plot
	if not plot or not plot.machines then
		return false
	end
	for _, machine in ipairs(plot.machines) do
		if machine.x == x and machine.z == z then
			return true
		end
	end
	return false
end

local function canAfford(typeName: string): boolean
	local plot = app.plot
	if not plot then
		return false
	end
	local owned = (plot.counts and plot.counts[typeName]) or 0
	local price = Config.MachinePrice(typeName, owned)
	return (app.state.coins or 0) >= price, price
end

local function updateHighlight()
	if not buildType then
		if highlight then
			highlight.Transparency = 1
		end
		return
	end
	local plot = app.plot
	if not plot or currentGrid() < 1 then
		return
	end
	local part = ensureHighlight()
	part.Size = Vector3.new(plot.cellSize - 0.3, 0.16, plot.cellSize - 0.3)
	local cf = buildCFrame(hoverX, hoverZ, buildDir)
	part.CFrame = CFrame.new(cf.Position + Vector3.new(0, 0.08, 0))
	local occupied = machineBusy(hoverX, hoverZ)
	local afford = canAfford(buildType)
	part.Color = (occupied or not afford) and Config.Palette.Red or Config.Palette.Teal
	part.Transparency = 0.5
end

local function setHoverCell(x: number, z: number)
	local plot = app.plot
	if not plot or currentGrid() < 1 then
		return
	end
	hoverX = math.clamp(x, 1, currentGrid())
	hoverZ = math.clamp(z, 1, plot.grid or currentGrid())
	local cf = buildCFrame(hoverX, hoverZ, buildDir)
	if ghost then
		ghost:PivotTo(cf)
	end
	updateHighlight()
end

local function cellFromPosition(position: Vector3): (number?, number?)
	local plot = app.plot
	if not plot or not plot.grid or plot.grid < 1 then
		return nil, nil
	end
	local cell = plot.cellSize
	local grid = plot.grid
	local buildGrid = plot.buildGrid or grid
	local half = grid * cell / 2
	local localX = position.X - plot.originX
	local localZ = position.Z - plot.originZ
	-- Extra columns sit past +X only; the back edge of the pad stays put.
	local maxX = (grid / 2 + (buildGrid - grid)) * cell
	if localX < -half or localX > maxX or math.abs(localZ) > half then
		return nil, nil
	end
	local cx = math.floor(localX / cell + (grid + 1) / 2 - 0.5) + 1
	local cz = math.floor(localZ / cell + (grid + 1) / 2 - 0.5) + 1
	if cx < 1 or cx > buildGrid or cz < 1 or cz > grid then
		return nil, nil
	end
	return cx, cz
end

local function raycastScreen(screenPosition: Vector2): (RaycastResult?, Vector3?)
	local camera = Workspace.CurrentCamera
	if not camera then
		return nil, nil
	end
	local ray = camera:ViewportPointToRay(screenPosition.X, screenPosition.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local exclude = {}
	local character = getCharacter()
	if character then
		table.insert(exclude, character)
	end
	if ghost then
		table.insert(exclude, ghost)
	end
	params.FilterDescendantsInstances = exclude
	local result = Workspace:Raycast(ray.Origin, ray.Direction * 600, params)
	if result then
		return result, result.Position
	end

	-- fall back to the plot plane so a tap on a far cell still lands
	local plot = app.plot
	if plot and plot.floorY then
		local planeY = plot.floorY + 0.6
		if math.abs(ray.Direction.Y) > 0.0001 then
			local t = (planeY - ray.Origin.Y) / ray.Direction.Y
			if t > 0 then
				return nil, ray.Origin + ray.Direction * t
			end
		end
	end
	return nil, nil
end

local function plotIndexFromModel(model: Instance?): number?
	local current = model
	while current do
		local name = current.Name
		local index = string.match(name, "^Plot_(%d+)_")
		if index then
			return tonumber(index)
		end
		current = current.Parent
	end
	return nil
end

local function machineIdFromPart(part: Instance?): (number?, number?)
	local current = part
	while current do
		local match = string.match(current.Name, "^Machine_(%d+)$")
		if match then
			local plotIndex = plotIndexFromModel(current)
			return tonumber(match), plotIndex
		end
		current = current.Parent
	end
	return nil, nil
end

local function placeAt(x: number, z: number)
	if not buildType then
		return
	end
	local plot = app.plot
	if not plot or not plot.isOwner then
		app.toast("PLOT", "You can only build on your own plot.", "info")
		return
	end
	if machineBusy(x, z) then
		app.toast("BLOCKED", "That cell already has a machine.", "info")
		return
	end
	local afford, price = canAfford(buildType)
	if not afford then
		app.toast("COINS", "You need " .. Util.formatNumber(price) .. " coins.", "info")
		return
	end

	local typeName = buildType
	local direction = buildDir
	local ok = app.request("BuyMachine", typeName, x, z, direction)
	if ok then
		-- keep building while the player can still pay for one more
		task.defer(function()
			if not canAfford(typeName) then
				app.setBuildMode(nil)
			end
		end)
	end
end

local function handleWorldTap(screenPosition: Vector2)
	local result, position = raycastScreen(screenPosition)
	if not position then
		return
	end
	local plot = app.plot

	if buildType then
		local x, z = cellFromPosition(position)
		if not x then
			return
		end
		if plot and not plot.isOwner then
			app.toast("PLOT", "You can only build on your own plot.", "info")
			return
		end
		setHoverCell(x, z)
		placeAt(x, z)
		return
	end

	-- selection
	local machineId, plotIndex = machineIdFromPart(result and result.Instance)
	if machineId then
		if plot and plotIndex and plot.plotIndex and plotIndex ~= plot.plotIndex then
			app.toast("PLOT", "That machine is on another plot.", "info")
			return
		end
		app.selectMachine(machineId)
		return
	end

	local tappedPlot = plotIndexFromModel(result and result.Instance)
	if tappedPlot and plot and plot.plotIndex and tappedPlot ~= plot.plotIndex then
		app.selectMachine(nil)
		return
	end
	app.selectMachine(nil)
end

local function updateSelection()
	if selectionBox then
		selectionBox:Destroy()
		selectionBox = nil
	end
	local plot = app.plot
	if not plot or not app.selectedMachineId then
		return
	end
	for _, machine in ipairs(plot.machines or {}) do
		if machine.id == app.selectedMachineId then
			local world = Workspace:FindFirstChild("PixelFactoryWorld")
			local plotModel = nil
			local target = nil
			if world then
				for _, child in ipairs(world:GetChildren()) do
					if child:IsA("Model") and plotIndexFromModel(child) == plot.plotIndex then
						plotModel = child
						break
					end
				end
			end
			if plotModel then
				for _, child in ipairs(plotModel:GetChildren()) do
					if child.Name == "Machine_" .. tostring(machine.id) then
						target = child
						break
					end
				end
			end
			if target and target:IsA("Model") and target.PrimaryPart then
				local box = Instance.new("SelectionBox")
				box.Name = "PFT_Selection"
				box.Adornee = target.PrimaryPart
				box.LineThickness = 0.04
				box.Color3 = Config.Palette.Gold
				box.SurfaceColor3 = Config.Palette.Gold
				box.SurfaceTransparency = 0.85
				box.Parent = Workspace
				selectionBox = box
			end
			break
		end
	end
end

local function setBuildMode(typeName: string?)
	buildType = typeName
	if typeName then
		local plot = app.plot
		if plot and plot.grid then
			hoverX = math.floor((plot.grid + 1) / 2)
			hoverZ = hoverX
		end
		rebuildGhost()
		updateHighlight()
		if ghost then
			ghost:PivotTo(buildCFrame(hoverX, hoverZ, buildDir))
		end
	else
		destroyGhost()
		if highlight then
			highlight.Transparency = 1
		end
	end
end

local function rotateBuild()
	local order = Config.DirectionOrder
	local index = 1
	for i, name in ipairs(order) do
		if name == buildDir then
			index = i
			break
		end
	end
	buildDir = order[(index % #order) + 1]
	if ghost then
		ghost:PivotTo(buildCFrame(hoverX, hoverZ, buildDir))
	end
	updateHighlight()
	if app.setBuildDirection then
		app.setBuildDirection(buildDir)
	end
	app.toast("ROTATE", "Facing " .. buildDir:upper() .. ". Tap a cell to place.", "info")
end

function PlotView.init(appRef: any)
	app = appRef

	UserInputService.TouchTapInWorld:Connect(function(position: Vector2, processed: boolean)
		if processed then
			return
		end
		handleWorldTap(position)
	end)

	UserInputService.InputBegan:Connect(function(input, processed)
		if processed then
			return
		end

		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			handleWorldTap(UserInputService:GetMouseLocation())
			return
		end

		if input.KeyCode == Enum.KeyCode.R then
			if buildType then
				rotateBuild()
			end
			return
		end

		if input.KeyCode == Enum.KeyCode.Escape then
			if buildType then
				app.setBuildMode(nil)
			else
				app.selectMachine(nil)
				app.closePanel()
			end
			return
		end

		if input.KeyCode == Enum.KeyCode.ButtonX and buildType then
			rotateBuild()
			return
		end

		if input.KeyCode == Enum.KeyCode.ButtonB then
			if buildType then
				app.setBuildMode(nil)
			else
				app.selectMachine(nil)
				app.closePanel()
			end
			return
		end

		if input.KeyCode == Enum.KeyCode.ButtonA and buildType then
			placeAt(hoverX, hoverZ)
			return
		end

		-- gamepad d-pad moves the build cursor one cell at a time
		if buildType then
			local dx, dz = 0, 0
			if input.KeyCode == Enum.KeyCode.DPadUp then
				dz = -1
			elseif input.KeyCode == Enum.KeyCode.DPadDown then
				dz = 1
			elseif input.KeyCode == Enum.KeyCode.DPadLeft then
				dx = -1
			elseif input.KeyCode == Enum.KeyCode.DPadRight then
				dx = 1
			end
			if dx ~= 0 or dz ~= 0 then
				setHoverCell(hoverX + dx, hoverZ + dz)
				if ghost then
					ghost:PivotTo(buildCFrame(hoverX, hoverZ, buildDir))
				end
			end
		end
	end)

	-- gamepad highlight movement
	UserInputService.InputChanged:Connect(function(input)
		if not buildType then
			return
		end
		local x, z = 0, 0
		if input.KeyCode == Enum.KeyCode.Thumbstick1 then
			local position = input.Position
			if math.abs(position.X) > 0.5 and math.abs(position.X) > math.abs(position.Y) then
				x = position.X > 0 and 1 or -1
			elseif math.abs(position.Y) > 0.5 then
				z = position.Y > 0 and -1 or 1
			end
		end
		if x ~= 0 or z ~= 0 then
			local now = os.clock()
			if now - gamepadDirectionCooldown < 0.18 then
				return
			end
			gamepadDirectionCooldown = now
			setHoverCell(hoverX + x, hoverZ + z)
			if ghost then
				ghost:PivotTo(buildCFrame(hoverX, hoverZ, buildDir))
			end
		end
	end)

	-- mouse follow while building
	RunService.RenderStepped:Connect(function(delta)
		if not buildType then
			return
		end
		if UserInputService.MouseEnabled then
			ghostAccumulator += delta
			if ghostAccumulator < 0.05 then
				return
			end
			ghostAccumulator = 0
			local position = UserInputService:GetMouseLocation()
			local _, hit = raycastScreen(position)
			if hit then
				local x, z = cellFromPosition(hit)
				if x and (x ~= hoverX or z ~= hoverZ) then
					setHoverCell(x, z)
				end
			end
		end
	end)

	app.onPlot:Connect(function()
		updateSelection()
		if buildType then
			local plot = app.plot
			if plot and plot.grid then
				setHoverCell(hoverX, hoverZ)
			end
		end
	end)
	app.onSelect:Connect(updateSelection)
end

function PlotView.setBuildMode(typeName: string?)
	setBuildMode(typeName)
end

function PlotView.rotate()
	rotateBuild()
end

function PlotView.cancel()
	setBuildMode(nil)
end

function PlotView.getBuildMode()
	return buildType, buildDir
end

return PlotView
