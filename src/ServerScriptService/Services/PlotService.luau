--[[
	PlotService
	-----------
	Owns everything a player builds on:

	* which plot pad a player uses in this server
	* machine placement, upgrade and removal (all validated, all paid for)
	* the saved build layout per plot tier
	* the starter factory that every player receives once
	* clearing the plot on rebirth

	A profile stores builds per plot TIER, not per world pad, because the pad a
	player gets depends on which pads are free in the server.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.PixelFactoryTycoon.Config)
local Remotes = require(ReplicatedStorage.PixelFactoryTycoon.Remotes)
local Util = require(ReplicatedStorage.PixelFactoryTycoon.Util)
local MachineModel = require(ReplicatedStorage.PixelFactoryTycoon.MachineModel)
local Progression = require(ReplicatedStorage.PixelFactoryTycoon.Progression)

local WorldService = require(script.Parent.WorldService)
local PartService = require(script.Parent.PartService)
local EconomyService = require(script.Parent.EconomyService)
local DataService = require(script.Parent.DataService)

local PlotService = {}

PlotService.playerPlots = {}   -- [userId] = plot
local saveTimers = {}          -- [userId] = token

local function cellKey(x: number, z: number): string
	return x .. "_" .. z
end

local function dirOk(dir: any): string
	if type(dir) == "string" and Config.Directions[dir] then
		return dir
	end
	return "north"
end

local function countOwnedType(plot: any, machineType: string): number
	local count = 0
	for _, machine in ipairs(plot.machineList) do
		if machine.type == machineType then
			count += 1
		end
	end
	return count
end

local function buildsFor(profile: any, tier: number)
	profile.builds[tier] = profile.builds[tier] or {}
	return profile.builds[tier]
end

local function requestSave(player: Player)
	local userId = player.UserId
	local token = (saveTimers[userId] or 0) + 1
	saveTimers[userId] = token
	task.delay(4, function()
		if saveTimers[userId] == token then
			saveTimers[userId] = nil
			local profile = DataService.get(player)
			if profile then
				DataService.save(player, false)
			end
		end
	end)
end

-- Applies the saved plot width to this pad. Existing machine cells never move
-- because the base grid (the coordinate mapping) does not change.
local function applyBuildGrid(plot: any, profile: any)
	local level = Progression.plotUpgradeLevel(profile, plot.tier)
	plot.buildGrid = Progression.plotBuildGrid(plot.tier, level)
	plot.upgradeLevel = level
	if level > 0 then
		WorldService.widenPlot(plot, level)
	end
end

local function plotStateFor(player: Player, profile: any)
	local plot = PlotService.playerPlots[player.UserId]
	local available = {}
	for _, official in ipairs(WorldService.getOfficialPlots()) do
		table.insert(available, {
			index = official.index,
			tier = official.tier,
			name = official.def.name,
			grid = official.grid,
			cost = official.def.unlockCost,
			bonus = official.def.bonus,
			owned = profile.plots[official.tier] == true,
			taken = official.ownerUserId ~= nil and official.ownerUserId ~= player.UserId,
			ownerName = official.ownerName,
			current = official == plot,
		})
	end

	if not plot then
		return {
			plotIndex = nil,
			grid = 0,
			buildGrid = 0,
			upgradeLevel = 0,
			upgradeCost = 0,
			maxUpgrades = Config.MaxPlotUpgrades,
			cellSize = Config.CellSize,
			machines = {},
			counts = {},
			available = available,
			ownedPlots = {},
			isOwner = false,
		}
	end

	local machines = {}
	local counts = {}
	for _, machine in ipairs(plot.machineList) do
		table.insert(machines, {
			id = machine.id,
			type = machine.type,
			level = machine.level,
			x = machine.x,
			z = machine.z,
			dir = machine.dir,
		})
		counts[machine.type] = (counts[machine.type] or 0) + 1
	end

	local ownedPlots = {}
	for tier = 1, Config.MaxPlotTier do
		ownedPlots[tier] = profile.plots[tier] == true
	end

	local upgradeLevel = Progression.plotUpgradeLevel(profile, plot.tier)
	return {
		plotIndex = plot.index,
		tier = plot.tier,
		tierName = plot.def.name,
		grid = plot.grid,
		buildGrid = plot.buildGrid or plot.grid,
		upgradeLevel = upgradeLevel,
		upgradeCost = Progression.nextPlotUpgradeCost(profile, plot.tier),
		maxUpgrades = Config.MaxPlotUpgrades,
		cellSize = Config.CellSize,
		originX = plot.origin.X,
		originZ = plot.origin.Z,
		floorY = plot.origin.Y,
		size = plot.size,
		bonus = plot.def.bonus,
		machines = machines,
		counts = counts,
		available = available,
		ownedPlots = ownedPlots,
		isOwner = plot.ownerUserId == player.UserId,
		ownerName = plot.ownerName,
		parts = plot.partCount or 0,
		boosterSpeed = plot.boosterSpeed or 0,
		autoCollect = plot.autoCollect == true,
	}
end

function PlotService.snapshot(player: Player)
	local profile = DataService.get(player)
	if not profile then
		return nil
	end
	return plotStateFor(player, profile)
end

function PlotService.pushPlot(player: Player)
	local profile = DataService.get(player)
	if not profile then
		return
	end
	local remote = Remotes.get("PlotSync")
	remote:FireClient(player, plotStateFor(player, profile))
end

function PlotService.getPlot(player: Player)
	return PlotService.playerPlots[player.UserId]
end

-- Build the machine instances that are saved in the profile for this plot tier.
local function spawnSavedMachines(player: Player, profile: any, plot: any)
	local builds = buildsFor(profile, plot.tier)
	local highestId = 0
	for _, data in pairs(builds) do
		if type(data) == "table" then
			highestId = math.max(highestId, tonumber(data.id) or 0)
		end
	end
	for key, data in pairs(builds) do
		if type(data) == "table" and Config.Machines[data.type] then
			local x = tonumber(data.x) or 0
			local z = tonumber(data.z) or 0
			local maxX = plot.buildGrid or plot.grid
			if x >= 1 and x <= maxX and z >= 1 and z <= plot.grid and not plot.machines[key] then
				local dir = dirOk(data.dir)
				local model = MachineModel.build(data.type, WorldService.machineCFrame(plot, x, z, dir), data.level or 1)
				if model then
					model.Parent = plot.model
					model.Name = "Machine_" .. tostring(data.id or profile.nextMachineId)
					local machine = {
						id = data.id or profile.nextMachineId,
						type = data.type,
						level = math.clamp(math.floor(tonumber(data.level) or 1), 1, Config.Machines[data.type].maxLevel or 25),
						x = x,
						z = z,
						dir = dir,
						def = Config.Machines[data.type],
						model = model,
						plot = plot,
						accum = 0,
						totalSold = 0,
						queue = {},
						storedCount = 0,
					}
					plot.machines[key] = machine
					table.insert(plot.machineList, machine)
				end
			end
		end
	end
	profile.nextMachineId = math.max(profile.nextMachineId or 1, highestId + 1, #plot.machineList + 1)
end

-- Connects the claim prompt of one pad (also used for overflow pads).
local function connectPrompt(plot: any)
	if not plot or plot.promptConnected then
		return
	end
	plot.promptConnected = true
	plot.prompt.Triggered:Connect(function(player)
		local ok, message = PlotService.claimPlot(player, plot.index)
		local notify = Remotes.get("Notify")
		notify:FireClient(player, {
			title = ok and "PLOT CLAIMED" or "PLOT",
			text = message,
			kind = ok and "teal" or "info",
		})
	end)
end

-- The free starter line: dropper -> conveyors -> seller, straight through the
-- middle of the plot. Granted once (plus once per rebirth).
local function placeStarterKit(player: Player, profile: any, plot: any): boolean
	local grants = profile.starterGrants or 0
	if grants >= (profile.rebirths or 0) + 1 then
		return false
	end
	local builds = buildsFor(profile, plot.tier)
	local grid = plot.grid
	local row = math.floor((grid + 1) / 2)
	local startX = 2
	if grid < 5 then
		return false
	end
	profile.starterGrants = grants + 1

	local function addStarter(machineType: string, x: number, z: number, dir: string)
		local machineId = profile.nextMachineId
		profile.nextMachineId += 1
		local key = cellKey(x, z)
		builds[key] = { id = machineId, type = machineType, level = 1, x = x, z = z, dir = dir }
		local model = MachineModel.build(machineType, WorldService.machineCFrame(plot, x, z, dir), 1)
		if model then
			model.Parent = plot.model
			model.Name = "Machine_" .. tostring(machineId)
		end
		local machine = {
			id = machineId,
			type = machineType,
			level = 1,
			x = x,
			z = z,
			dir = dir,
			def = Config.Machines[machineType],
			model = model,
			plot = plot,
			accum = 0,
			queue = {},
		}
		plot.machines[key] = machine
		table.insert(plot.machineList, machine)
		profile.stats.machinesBought = (profile.stats.machinesBought or 0) + 1
	end

	addStarter("dropper", startX, row, "east")
	for x = startX + 1, grid - 2 do
		addStarter("conveyor", x, row, "east")
	end
	addStarter("seller", grid - 1, row, "east")
	return true
end

local function clearMachines(plot: any)
	for _, machine in ipairs(plot.machineList) do
		if machine.model then
			machine.model:Destroy()
		end
	end
	plot.machines = {}
	plot.machineList = {}
	plot.partCount = 0
end

local function claimInternal(player: Player, profile: any, plot: any)
	local previous = PlotService.playerPlots[player.UserId]
	if previous and previous ~= plot then
		PlotService.releasePlot(player, true)
	end

	plot.ownerUserId = player.UserId
	plot.ownerName = player.Name
	PlotService.playerPlots[player.UserId] = plot
	profile.currentPlot = plot.index
	profile.currentTier = plot.tier

	applyBuildGrid(plot, profile)
	spawnSavedMachines(player, profile, plot)
	placeStarterKit(player, profile, plot)

	plot.autoCollect = profile.passes and profile.passes.AutoCollect == true
	PartService.attachPlot(plot)
	WorldService.updatePlotSign(plot)
	PlotService.pushPlot(player)
	requestSave(player)
end

-- Releases the pad but keeps the saved build for that tier.
function PlotService.releasePlot(player: Player, removeFromMap: boolean?)
	local plot = PlotService.playerPlots[player.UserId]
	if not plot then
		return
	end
	if plot.ownerUserId == player.UserId then
		plot.ownerUserId = nil
		plot.ownerName = nil
		PartService.detachPlot(plot)
		clearMachines(plot)
		WorldService.updatePlotSign(plot)
	end
	PlotService.playerPlots[player.UserId] = nil

	if removeFromMap ~= false and plot.isOverflow then
		if plot.model then
			plot.model:Destroy()
		end
		WorldService.plots[plot.index] = nil
	end
end

local function findFreeOfficialPlot(profile: any): any
	local preferred = profile.currentPlot or 1
	local preferredPlot = WorldService.getPlot(preferred)
	if preferredPlot and not preferredPlot.ownerUserId and profile.plots[preferredPlot.tier] then
		return preferredPlot
	end
	for tier = 1, Config.MaxPlotTier do
		if profile.plots[tier] then
			for _, plot in ipairs(WorldService.getOfficialPlots()) do
				if plot.tier == tier and not plot.ownerUserId then
					return plot
				end
			end
		end
	end
	return nil
end

function PlotService.assignPlayer(player: Player, profile: any)
	if PlotService.playerPlots[player.UserId] then
		PlotService.pushPlot(player)
		return
	end
	local plot = findFreeOfficialPlot(profile)
	if not plot then
		plot = WorldService.createOverflowPlot()
	end
	connectPrompt(plot)
	claimInternal(player, profile, plot)
end

function PlotService.releasePlayer(player: Player)
	local plot = PlotService.playerPlots[player.UserId]
	if plot then
		PlotService.releasePlot(player, true)
	end
end

-- Switch to / unlock a plot. Called by the claim prompt and by the UI.
function PlotService.claimPlot(player: Player, index: any): (boolean, string)
	local profile = DataService.get(player)
	if not profile then
		return false, "Profile not ready."
	end
	local indexNumber = tonumber(index)
	if not indexNumber or indexNumber % 1 ~= 0 then
		return false, "Bad plot."
	end
	local plot = WorldService.getPlot(indexNumber)
	if not plot then
		return false, "That plot does not exist."
	end
	if plot.ownerUserId and plot.ownerUserId ~= player.UserId then
		return false, "That plot is taken on this server."
	end
	if plot.tier > 1 and not profile.plots[plot.tier] then
		local cost = plot.def.unlockCost
		if (profile.coins or 0) < cost then
			return false, "You need " .. Util.formatNumber(cost) .. " coins to unlock this plot."
		end
		if not EconomyService.spendCoins(player, cost) then
			return false, "Not enough coins."
		end
		profile.plots[plot.tier] = true
		profile.stats.plotsOwned = Util.countKeys(profile.plots)
		EconomyService.pushState(player, true)
	end
	if PlotService.playerPlots[player.UserId] == plot then
		return false, "You are already on this plot."
	end
	claimInternal(player, profile, plot)
	EconomyService.checkAchievements(player)
	task.spawn(DataService.save, player, false)
	return true, "Plot claimed: " .. plot.def.name
end

function PlotService.buyMachine(player: Player, machineType: any, x: any, z: any, dir: any): (boolean, string)
	local profile = DataService.get(player)
	if not profile then
		return false, "Profile not ready."
	end
	local plot = PlotService.playerPlots[player.UserId]
	if not plot or plot.ownerUserId ~= player.UserId then
		return false, "You do not have a plot."
	end
	if type(machineType) ~= "string" or not Config.Machines[machineType] then
		return false, "Unknown machine."
	end
	local cellX = tonumber(x)
	local cellZ = tonumber(z)
	if not cellX or not cellZ then
		return false, "Bad position."
	end
	cellX = math.floor(cellX)
	cellZ = math.floor(cellZ)
	local maxX = plot.buildGrid or plot.grid
	if cellX < 1 or cellX > maxX or cellZ < 1 or cellZ > plot.grid then
		return false, "Outside the plot."
	end
	local key = cellKey(cellX, cellZ)
	if plot.machines[key] then
		return false, "That cell is already used."
	end
	if #plot.machineList >= 260 then
		return false, "Plot is full."
	end

	local cost = Config.MachinePrice(machineType, countOwnedType(plot, machineType))
	if (profile.coins or 0) < cost then
		return false, "Need " .. Util.formatNumber(cost) .. " coins."
	end
	if not EconomyService.spendCoins(player, cost) then
		return false, "Not enough coins."
	end

	local facing = dirOk(dir)
	local machineId = profile.nextMachineId
	profile.nextMachineId += 1
	local def = Config.Machines[machineType]
	local model = MachineModel.build(machineType, WorldService.machineCFrame(plot, cellX, cellZ, facing), 1)
	if model then
		model.Parent = plot.model
		model.Name = "Machine_" .. tostring(machineId)
	end
	local machine = {
		id = machineId,
		type = machineType,
		level = 1,
		x = cellX,
		z = cellZ,
		dir = facing,
		def = def,
		model = model,
		plot = plot,
		accum = 0,
		queue = {},
	}
	plot.machines[key] = machine
	table.insert(plot.machineList, machine)
	buildsFor(profile, plot.tier)[key] = { id = machineId, type = machineType, level = 1, x = cellX, z = cellZ, dir = facing }

	profile.stats.machinesBought = (profile.stats.machinesBought or 0) + 1
	PartService.refreshPlot(plot)
	local buildWorld = WorldService.cellToWorld(plot, cellX, cellZ)
	PartService.fx(player, {
		kind = "build",
		x = cellX,
		z = cellZ,
		wx = buildWorld.X,
		wy = plot.origin.Y + 0.9,
		wz = buildWorld.Z,
	})
	PlotService.pushPlot(player)
	EconomyService.pushState(player)
	EconomyService.checkAchievements(player)
	requestSave(player)
	return true, def.name .. " placed"
end

-- Spend coins to add one pad column. Saved per plot tier, so the next join
-- rebuilds the same width.
function PlotService.expandPlot(player: Player): (boolean, string)
	local profile = DataService.get(player)
	if not profile then
		return false, "Profile not ready."
	end
	local plot = PlotService.playerPlots[player.UserId]
	if not plot or plot.ownerUserId ~= player.UserId then
		return false, "You do not have a plot."
	end
	local tier = plot.tier
	local level = Progression.plotUpgradeLevel(profile, tier)
	if level >= Config.MaxPlotUpgrades then
		return false, "This plot is fully widened."
	end
	local cost = Progression.plotUpgradeCost(tier, level)
	if (profile.coins or 0) < cost then
		return false, "Need " .. Util.formatNumber(cost) .. " coins."
	end
	if not EconomyService.spendCoins(player, cost) then
		return false, "Not enough coins."
	end

	profile.plotUpgrades = profile.plotUpgrades or {}
	profile.plotUpgrades[tostring(tier)] = level + 1
	plot.buildGrid = Progression.plotBuildGrid(tier, level + 1)
	plot.upgradeLevel = level + 1
	WorldService.widenPlot(plot, level + 1)
	local widenWorld = WorldService.cellToWorld(plot, plot.buildGrid, 1)
	PartService.fx(player, {
		kind = "build",
		x = plot.buildGrid,
		z = 1,
		wx = widenWorld.X,
		wy = plot.origin.Y + 0.9,
		wz = widenWorld.Z,
	})
	PlotService.pushPlot(player)
	EconomyService.pushState(player, true)
	requestSave(player)
	return true, "Plot widened: " .. tostring(plot.buildGrid) .. " columns"
end

local function machineById(plot: any, machineId: any): any
	local id = tonumber(machineId)
	if not id then
		return nil
	end
	for _, machine in ipairs(plot.machineList) do
		if machine.id == id then
			return machine
		end
	end
	return nil
end

function PlotService.upgradeMachine(player: Player, machineId: any): (boolean, string)
	local profile = DataService.get(player)
	if not profile then
		return false, "Profile not ready."
	end
	local plot = PlotService.playerPlots[player.UserId]
	if not plot then
		return false, "You do not have a plot."
	end
	local machine = machineById(plot, machineId)
	if not machine then
		return false, "Machine not found."
	end
	local def = machine.def
	if machine.level >= (def.maxLevel or 25) then
		return false, "Already at max level."
	end
	local cost = Config.MachineUpgradeCost(machine.type, machine.level)
	if (profile.coins or 0) < cost then
		return false, "Need " .. Util.formatNumber(cost) .. " coins."
	end
	if not EconomyService.spendCoins(player, cost) then
		return false, "Not enough coins."
	end

	machine.level += 1
	profile.stats.upgradesBought = (profile.stats.upgradesBought or 0) + 1
	local builds = buildsFor(profile, plot.tier)
	local key = cellKey(machine.x, machine.z)
	if builds[key] then
		builds[key].level = machine.level
	end
	if machine.model then
		MachineModel.setLevel(machine.model, machine.level)
	end
	PartService.refreshPlot(plot)
	PlotService.pushPlot(player)
	EconomyService.pushState(player)
	EconomyService.checkAchievements(player)
	requestSave(player)
	return true, def.name .. " upgraded to Lv " .. machine.level
end

function PlotService.removeMachine(player: Player, machineId: any): (boolean, string)
	local profile = DataService.get(player)
	if not profile then
		return false, "Profile not ready."
	end
	local plot = PlotService.playerPlots[player.UserId]
	if not plot then
		return false, "You do not have a plot."
	end
	local machine = machineById(plot, machineId)
	if not machine then
		return false, "Machine not found."
	end

	local key = cellKey(machine.x, machine.z)
	plot.machines[key] = nil
	for i, entry in ipairs(plot.machineList) do
		if entry == machine then
			table.remove(plot.machineList, i)
			break
		end
	end
	if machine.model then
		machine.model:Destroy()
	end
	local builds = buildsFor(profile, plot.tier)
	builds[key] = nil

	local refund = math.floor((Config.Machines[machine.type].price or 0) * 0.5)
	if refund > 0 then
		EconomyService.grantCoins(player, refund, nil)
	end
	PartService.refreshPlot(plot)
	PlotService.pushPlot(player)
	EconomyService.pushState(player)
	requestSave(player)
	return true, "Removed. Refund " .. Util.formatNumber(refund) .. " coins"
end

-- On rebirth the machines are wiped but the plot stays claimed.
function PlotService.onRebirth(player: Player)
	local profile = DataService.get(player)
	local plot = PlotService.playerPlots[player.UserId]
	if not profile or not plot then
		return
	end
	PartService.detachPlot(plot)
	clearMachines(plot)
	profile.builds = {}
	profile.nextMachineId = 1
	-- let the rebirth grant a fresh starter line
	profile.starterGrants = math.max(0, (profile.starterGrants or 1) - 1)
	placeStarterKit(player, profile, plot)
	PartService.attachPlot(plot)
	WorldService.updatePlotSign(plot)
	PlotService.pushPlot(player)
	requestSave(player)
end

function PlotService.refreshPasses(player: Player)
	local profile = DataService.get(player)
	local plot = PlotService.playerPlots[player.UserId]
	if not profile or not plot then
		return
	end
	plot.autoCollect = profile.passes and profile.passes.AutoCollect == true
	PlotService.pushPlot(player)
end

function PlotService.init()
	-- claim prompts on the six official pads
	for _, plot in ipairs(WorldService.getOfficialPlots()) do
		connectPrompt(plot)
	end

	EconomyService.rebirthEvent.Event:Connect(function(player)
		if player and player.Parent then
			PlotService.onRebirth(player)
		end
	end)
end

return PlotService
