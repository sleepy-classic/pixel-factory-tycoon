--[[
	PartService
	-----------
	Server authoritative factory simulation.

	* Parts are plain Lua tables, pooled and reused. No Humanoids, no physics.
	* A part moves in straight CFrame steps along the plot grid. Every new cell
	  is checked once per machine, so a loop of conveyors cannot farm an upgrader.
	* The server never creates a part Instance. Clients render the parts from a
	  compact snapshot (id, x, y, z, colour, plot) at Config.SyncHz.

	Machine effects:
	  conveyor -> changes direction and speed
	  processor/booster -> multiplies value once
	  seller -> pays coins now
	  storage -> wipes the part into a queue and pays slowly
	  collector -> revives stray parts
]]

local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.PixelFactoryTycoon.Config)
local Remotes = require(ReplicatedStorage.PixelFactoryTycoon.Remotes)
local Util = require(ReplicatedStorage.PixelFactoryTycoon.Util)
local Progression = require(ReplicatedStorage.PixelFactoryTycoon.Progression)
local WorldService = require(script.Parent.WorldService)
local EconomyService = require(script.Parent.EconomyService)
local DataService = require(script.Parent.DataService)

local PartService = {}

PartService.activePlots = {}   -- [plotIndex] = plot
PartService.globalCount = 0
PartService.pool = {}
PartService.nextId = 0
PartService.saleQueues = {}    -- [userId] = array of sale fx
PartService.fxQueues = {}      -- [userId] = array of misc fx

local syncAccumulator = 0
local productionAccumulator = 0
local autoCollectAccumulator = 0

local function dirVector(dirName: string): (number, number)
	local vector = Config.Directions[dirName] or Config.Directions.north
	return vector[1], vector[2]
end

local function colorIndexFor(value: number): number
	local index = 1 + math.floor(math.log(math.max(value, 1), 10) * 1.7)
	return math.clamp(index, 1, #Config.PartValueColors)
end

local function getPart(): any
	local part = table.remove(PartService.pool)
	if part then
		return part
	end
	return {}
end

local function recyclePart(part: any)
	local plot = part.plot
	if plot then
		plot.partMap[part.id] = nil
		plot.partCount = math.max(0, (plot.partCount or 1) - 1)
	end
	PartService.globalCount = math.max(0, PartService.globalCount - 1)

	part.plot = nil
	part.moving = false
	part.idle = 0
	part.applied = nil
	part.speed = 0
	part.value = 0

	if #PartService.pool < 400 then
		table.insert(PartService.pool, part)
	end
end

-- A machine glows and animates while it works. The timestamp is cheap and
-- allowed the client to switch the light off again on its own.
local function markRunning(machine: any, seconds: number?)
	machine.runUntil = os.clock() + (seconds or 1.1)
end

local function machineMultiplier(machine: any): number
	local def = machine.def
	local base = def.multiplier or 2
	local levelBonus = 1 + 0.1 * (machine.level - 1)
	return base * levelBonus
end

local function conveyorSpeed(plot: any, machine: any): number
	local def = machine.def
	local base = def.speed or 9
	local levelBonus = 1 + 0.06 * ((machine.level or 1) - 1)
	return base * levelBonus * (1 + (plot.boosterSpeed or 0))
end

local function pushSaleFx(plot: any, position: Vector3, value: number)
	local ownerId = plot.ownerUserId
	if not ownerId then
		return
	end
	local queue = PartService.saleQueues[ownerId]
	if not queue then
		queue = {}
		PartService.saleQueues[ownerId] = queue
	end
	if #queue < 40 then
		table.insert(queue, { x = position.X, y = position.Y, z = position.Z, v = value })
	end
end

local function sellPart(plot: any, part: any, machine: any?, multiplier: number)
	local player = plot.ownerUserId and Players:GetPlayerByUserId(plot.ownerUserId)
	if not player then
		return
	end
	local value = part.value * (multiplier or 1)
	local paid = EconomyService.creditSale(player, value, plot.def.bonus)
	if paid <= 0 then
		return
	end
	plot.earnedWindow = (plot.earnedWindow or 0) + paid
	if machine then
		machine.totalSold = (machine.totalSold or 0) + 1
	end
	pushSaleFx(plot, Vector3.new(part.x, part.y, part.z), paid)
end

-- Splitter: one part becomes two cheaper parts. Both keep the machine id in
-- their applied set, so a loop of belt cannot split the same part twice.
local function splitPart(plot: any, parent: any, machine: any, share: number)
	if not plot.parts then
		return
	end
	if PartService.globalCount >= Config.MaxPartsGlobal then
		return
	end
	if (plot.partCount or 0) >= Config.MaxPartsPerPlot then
		return
	end
	local child = getPart()
	PartService.nextId += 1
	child.id = PartService.nextId
	child.plot = plot
	child.x = parent.x + (parent.dz or 0) * 1.1
	child.z = parent.z - (parent.dx or 0) * 1.1
	child.y = parent.y
	child.dx, child.dz = dirVector(machine.dir)
	child.speed = parent.speed
	child.value = parent.value * share
	child.color = colorIndexFor(child.value)
	child.applied = { [machine.id] = true }
	child.moving = true
	child.idle = 0
	child.lastCellKey = ""
	child.spawnX = machine.x
	child.spawnZ = machine.z
	plot.partMap[child.id] = child
	plot.partCount = (plot.partCount or 0) + 1
	PartService.globalCount += 1
	table.insert(plot.parts, child)
end

local function applyMachine(plot: any, part: any, machine: any)
	local def = machine.def
	local kind = def.kind

	if kind == "conveyor" then
		part.dx, part.dz = dirVector(machine.dir)
		part.speed = conveyorSpeed(plot, machine)
		markRunning(machine, 0.8)
		return
	end

	if kind == "processor" or kind == "booster" then
		if part.applied[machine.id] then
			return
		end
		part.applied[machine.id] = true
		part.value = part.value * machineMultiplier(machine)
		part.color = colorIndexFor(part.value)
		markRunning(machine, 0.9)
		return
	end

	if kind == "splitter" then
		if part.applied[machine.id] then
			return
		end
		part.applied[machine.id] = true
		local share = (def.splitValue or 0.62) * (1 + 0.05 * ((machine.level or 1) - 1))
		splitPart(plot, part, machine, share)
		part.value *= share
		part.color = colorIndexFor(part.value)
		markRunning(machine, 1.1)
		return
	end

	if kind == "compactor" then
		if part.applied[machine.id] then
			return
		end
		part.applied[machine.id] = true
		part.value = part.value * machineMultiplier(machine)
		part.color = colorIndexFor(part.value)
		-- The press is slow: every part that leaves it crawls to the seller.
		local slow = (def.slowSpeed or 5) + 0.25 * ((machine.level or 1) - 1)
		part.speed = math.min(part.speed or slow, slow)
		markRunning(machine, 0.9)
		return
	end

	if kind == "lab" then
		if part.applied[machine.id] then
			return
		end
		part.applied[machine.id] = true
		part.value = part.value * machineMultiplier(machine)
		-- A lab certifies the part one colour tier higher.
		part.color = math.clamp((part.color or 1) + 1, 1, #Config.PartValueColors)
		markRunning(machine, 1.0)
		return
	end

	if kind == "seller" then
		local multiplier = 1 + 0.08 * ((machine.level or 1) - 1)
		sellPart(plot, part, machine, multiplier)
		markRunning(machine, 0.9)
		recyclePart(part)
		return
	end

	if kind == "storage" then
		local capacity = (def.capacity or 25) + (def.capacityStep or 6) * ((machine.level or 1) - 1)
		if (machine.storedCount or 0) < capacity then
			machine.storedCount = (machine.storedCount or 0) + 1
			machine.queue = machine.queue or {}
			local multiplier = (def.multiplier or 0.85) + 0.03 * ((machine.level or 1) - 1)
			table.insert(machine.queue, { value = part.value, multiplier = multiplier })
			-- a little sparkle at the silo so the player sees parts being stored
			pushSaleFx(plot, Vector3.new(part.x, part.y, part.z), 0)
			markRunning(machine, 1.1)
			recyclePart(part)
		end
		return
	end
end

local function spawnPart(plot: any, machine: any, dt: number)
	local def = machine.def
	local level = machine.level or 1
	local interval = math.max(0.12, (def.rate or 2.4) * ((def.rateStep or 0.94) ^ (level - 1)))
	machine.accum = (machine.accum or 0) + dt

	if PartService.globalCount >= Config.MaxPartsGlobal then
		machine.accum = math.min(machine.accum, interval)
		return
	end
	if (plot.partCount or 0) >= Config.MaxPartsPerPlot then
		machine.accum = math.min(machine.accum, interval)
		return
	end

	local attempts = 0
	while machine.accum >= interval and attempts < 4 do
		machine.accum -= interval
		attempts += 1

		local dx, dz = dirVector(machine.dir)
		local base = WorldService.cellToWorld(plot, machine.x, machine.z)
		local part = getPart()
		PartService.nextId += 1
		part.id = PartService.nextId
		part.plot = plot
		part.x = base.X + dx * 1.9
		part.y = plot.origin.Y + Config.PartY
		part.z = base.Z + dz * 1.9
		part.dx = dx
		part.dz = dz
		part.speed = 8
		part.value = (def.value or 1) * (1 + 0.12 * (level - 1))
		part.color = colorIndexFor(part.value)
		part.applied = {}
		part.moving = true
		part.idle = 0
		part.lastCellKey = ""
		part.spawnX = machine.x
		part.spawnZ = machine.z

		plot.partMap[part.id] = part
		plot.partCount = (plot.partCount or 0) + 1
		PartService.globalCount += 1
		table.insert(plot.parts, part)
		markRunning(machine, 1.2)
	end
end

local function parkPart(plot: any, part: any)
	local half = plot.size / 2
	local halfX = half + math.max(0, (plot.buildGrid or plot.grid) - plot.grid) * Config.CellSize / 2
	local localX = math.clamp(part.x - plot.origin.X, -halfX + 1, halfX - 1)
	local localZ = math.clamp(part.z - plot.origin.Z, -half + 1, half - 1)
	part.x = plot.origin.X + localX
	part.z = plot.origin.Z + localZ
	part.moving = false
	part.speed = 0
	part.idle = 0
end

local function revivePart(plot: any, part: any, dx: number, dz: number)
	part.moving = true
	part.speed = 8
	part.dx = dx
	part.dz = dz
	part.idle = 0
end

local function updateCollector(plot: any, machine: any, dt: number)
	machine.collectAccum = (machine.collectAccum or 0) + dt
	local interval = math.max(0.25, (machine.def.interval or 1.2) - 0.05 * ((machine.level or 1) - 1))
	if machine.collectAccum < interval then
		return
	end
	machine.collectAccum = 0

	local range = (machine.def.range or 14) + 1.5 * ((machine.level or 1) - 1)
	local base = WorldService.cellToWorld(plot, machine.x, machine.z)
	local dx, dz = dirVector(machine.dir)
	local bestPart = nil
	local bestDistance = math.huge
	for _, part in ipairs(plot.parts) do
		if not part.moving then
			local dist = (Vector3.new(part.x, 0, part.z) - Vector3.new(base.X, 0, base.Z)).Magnitude
			if dist <= range and dist < bestDistance then
				bestDistance = dist
				bestPart = part
			end
		end
	end
	if bestPart then
		revivePart(plot, bestPart, dx, dz)
		pushSaleFx(plot, Vector3.new(bestPart.x, bestPart.y, bestPart.z), 0)
	end
end

local function updateStorage(plot: any, machine: any, dt: number)
	machine.secAccum = (machine.secAccum or 0) + dt
	local interval = math.max(0.12, 0.55 - 0.02 * ((machine.level or 1) - 1))
	if machine.secAccum < interval then
		return
	end
	machine.secAccum = 0
	local queue = machine.queue
	if queue and #queue > 0 then
		local entry = table.remove(queue, 1)
		machine.storedCount = math.max(0, (machine.storedCount or 0) - 1)
		local player = plot.ownerUserId and Players:GetPlayerByUserId(plot.ownerUserId)
		if player and entry then
			local base = WorldService.cellToWorld(plot, machine.x, machine.z)
			local paid = EconomyService.creditSale(player, entry.value * entry.multiplier, plot.def.bonus)
			plot.earnedWindow = (plot.earnedWindow or 0) + paid
			pushSaleFx(plot, Vector3.new(base.X, plot.origin.Y + 2, base.Z), paid)
		end
	end
end

local function updateRecycler(plot: any, machine: any, dt: number)
	machine.recycleAccum = (machine.recycleAccum or 0) + dt
	local interval = math.max(0.4, (machine.def.interval or 1.5) - 0.04 * ((machine.level or 1) - 1))
	if machine.recycleAccum < interval then
		return
	end
	machine.recycleAccum = 0

	local base = WorldService.cellToWorld(plot, machine.x, machine.z)
	local range = machine.def.range or 40
	local best = nil
	local bestDistance = math.huge
	for _, part in ipairs(plot.parts) do
		if not part.moving and (part.idle or 0) > 0.5 then
			local dist = (Vector3.new(part.x, 0, part.z) - Vector3.new(base.X, 0, base.Z)).Magnitude
			if dist <= range and dist < bestDistance then
				bestDistance = dist
				best = part
			end
		end
	end
	if best then
		local scrap = (machine.def.scrapValue or 0.5) * (1 + 0.05 * ((machine.level or 1) - 1))
		sellPart(plot, best, machine, scrap)
		recyclePart(best)
		for i = #plot.parts, 1, -1 do
			if plot.parts[i] == best then
				table.remove(plot.parts, i)
				break
			end
		end
	end
end

local function updateRepair(plot: any, machine: any, dt: number)
	machine.repairAccum = (machine.repairAccum or 0) + dt
	local interval = math.max(0.5, (machine.def.interval or 1.8) - 0.04 * ((machine.level or 1) - 1))
	if machine.repairAccum < interval then
		return
	end
	machine.repairAccum = 0
	local dx, dz = dirVector(machine.dir)
	local revived = 0
	for _, part in ipairs(plot.parts) do
		if revived >= 3 then
			break
		end
		if not part.moving then
			revivePart(plot, part, dx, dz)
			revived += 1
		end
	end
	if revived > 0 then
		markRunning(machine, 1.0)
	end
end

local function updatePlot(plot: any, dt: number)
	-- 1. spawners and utility machines
	for _, machine in ipairs(plot.machineList) do
		local kind = machine.def.kind
		if kind == "spawner" then
			spawnPart(plot, machine, dt)
		elseif kind == "collector" then
			updateCollector(plot, machine, dt)
		elseif kind == "storage" then
			updateStorage(plot, machine, dt)
		elseif kind == "recycler" then
			updateRecycler(plot, machine, dt)
		elseif kind == "repair" then
			updateRepair(plot, machine, dt)
		end
	end

	-- 2. move every part one step
	local grid = plot.grid
	local half = plot.size / 2
	local extra = math.max(0, (plot.buildGrid or grid) - grid) * Config.CellSize
	local halfX = half + extra / 2
	local i = 1
	while i <= #plot.parts do
		local part = plot.parts[i]
		if part.moving then
			part.x += part.dx * part.speed * dt
			part.z += part.dz * part.speed * dt

			local localX = part.x - plot.origin.X
			local localZ = part.z - plot.origin.Z
			if math.abs(localX) > halfX or math.abs(localZ) > half then
				parkPart(plot, part)
			else
				local cx, cz, inside = WorldService.worldToCell(plot, Vector3.new(part.x, 0, part.z))
				if inside then
					local key = cx .. "_" .. cz
					if key ~= part.lastCellKey then
						part.lastCellKey = key
						local machine = plot.machines[key]
						if machine then
							applyMachine(plot, part, machine)
						end
					end
				end
			end
		else
			part.idle = (part.idle or 0) + dt
		end

		-- recycle sold / expired parts; sold ones are removed from the array already
		if part.plot == nil then
			table.remove(plot.parts, i)
		elseif part.idle > Config.PartLifetime then
			recyclePart(part)
			table.remove(plot.parts, i)
		else
			i += 1
		end
	end

	if grid < 1 then
		return
	end
end

-- Auto-Collect gamepass: idle parts are sold for the player automatically.
local function autoCollect(plot: any)
	if not plot.autoCollect or not plot.ownerUserId then
		return
	end
	local player = Players:GetPlayerByUserId(plot.ownerUserId)
	if not player then
		return
	end
	local i = 1
	while i <= #plot.parts do
		local part = plot.parts[i]
		if not part.moving and (part.idle or 0) > 1.5 then
			sellPart(plot, part, nil, 0.8)
			recyclePart(part)
			table.remove(plot.parts, i)
		else
			i += 1
		end
	end
end

local function buildSnapshot(): { number }
	local data = {}
	for _, plot in pairs(PartService.activePlots) do
		for _, part in ipairs(plot.parts) do
			data[#data + 1] = part.id
			data[#data + 1] = math.floor(part.x * 20 + 0.5) / 20
			data[#data + 1] = math.floor(part.y * 20 + 0.5) / 20
			data[#data + 1] = math.floor(part.z * 20 + 0.5) / 20
			data[#data + 1] = part.color or 1
			data[#data + 1] = plot.index
		end
	end
	return data
end

local function syncMachineLights()
	local now = os.clock()
	for _, plot in pairs(PartService.activePlots) do
		for _, machine in ipairs(plot.machineList) do
			local running = (machine.runUntil or 0) > now
			if machine.running ~= running then
				machine.running = running
				if machine.model and machine.model.Parent then
					machine.model:SetAttribute("Running", running)
				end
			end
		end
	end
end

local function flushNetwork()
	local partsRemote = Remotes.get("PartsSync")
	partsRemote:FireAllClients(buildSnapshot())
	syncMachineLights()

	local fxRemote = Remotes.get("FxEvent")
	for userId, queue in pairs(PartService.saleQueues) do
		local player = Players:GetPlayerByUserId(userId)
		if player and #queue > 0 then
			fxRemote:FireClient(player, { kind = "sales", list = queue })
		end
	end
	PartService.saleQueues = {}

	for userId, queue in pairs(PartService.fxQueues) do
		local player = Players:GetPlayerByUserId(userId)
		if player and #queue > 0 then
			for _, fx in ipairs(queue) do
				fxRemote:FireClient(player, fx)
			end
		end
	end
	PartService.fxQueues = {}
end

local function updateProduction()
	for _, plot in pairs(PartService.activePlots) do
		if plot.ownerUserId then
			local player = Players:GetPlayerByUserId(plot.ownerUserId)
			local profile = player and DataService.get(player)
			if profile then
				local now = os.clock()
				local elapsed = math.max(now - (plot.windowStart or now), 0.001)
				local perMinute = ((plot.earnedWindow or 0) / elapsed) * 60
				profile.production = (profile.production or 0) * 0.6 + perMinute * 0.4
				plot.earnedWindow = 0
				plot.windowStart = now
			end
		end
	end
end

-- Manual "collect all": sells idle parts on the player's own plot, using the
-- same credit path and plot bonus as a seller. One press sells at most
-- Config.CollectAllLimit parts.
function PartService.collectAll(player: Player): any
	local plot = nil
	for _, candidate in pairs(PartService.activePlots) do
		if candidate.ownerUserId == player.UserId then
			plot = candidate
			break
		end
	end
	if not plot then
		return { ok = false, message = "You do not have a plot." }
	end

	local budget = Progression.collectBudget(#plot.parts)
	local sold = 0
	local coins = 0
	local i = #plot.parts
	while i >= 1 and sold < budget do
		local part = plot.parts[i]
		if not part.moving and (part.idle or 0) >= 0.5 then
			local paid = EconomyService.creditSale(player, part.value, plot.def.bonus)
			if paid > 0 then
				sold += 1
				coins += paid
				pushSaleFx(plot, Vector3.new(part.x, part.y, part.z), paid)
				recyclePart(part)
				table.remove(plot.parts, i)
			end
		end
		i -= 1
	end

	if sold == 0 then
		return { ok = false, message = "No parts to collect." }
	end
	return {
		ok = true,
		message = string.format("Collected %d parts for %s coins", sold, Util.formatNumber(coins)),
		parts = sold,
		coins = coins,
	}
end

function PartService.refreshPlot(plot: any)
	local boost = 0
	for _, machine in ipairs(plot.machineList) do
		if machine.def.kind == "booster" then
			boost += (machine.def.speedBonus or 0.08) * (machine.level or 1)
		elseif machine.def.kind == "repair" then
			boost += (machine.def.speedBonus or 0.05) * (machine.level or 1)
		end
	end
	plot.boosterSpeed = math.min(boost, 1.0)
end

-- Called when a player owns / stops owning a plot in this server.
function PartService.attachPlot(plot: any)
	plot.parts = {}
	plot.partMap = {}
	plot.partCount = 0
	plot.earnedWindow = 0
	plot.windowStart = os.clock()
	plot.saleEvents = {}
	plot.autoCollect = false
	PartService.activePlots[plot.index] = plot
	PartService.refreshPlot(plot)
end

function PartService.detachPlot(plot: any)
	if plot.parts then
		for _, part in ipairs(plot.parts) do
			recyclePart(part)
		end
	end
	plot.parts = {}
	plot.partMap = {}
	plot.partCount = 0
	PartService.activePlots[plot.index] = nil
end

function PartService.getPartCount(plotIndex: number): number
	local plot = PartService.activePlots[plotIndex]
	return plot and plot.partCount or 0
end

function PartService.fx(player: Player, data: any)
	if not player then
		return
	end
	local queue = PartService.fxQueues[player.UserId]
	if not queue then
		queue = {}
		PartService.fxQueues[player.UserId] = queue
	end
	table.insert(queue, data)
end

function PartService.init()
	local step = 1 / Config.SimHz
	local accumulator = 0
	local simAccumulator = 0

	RunService.Heartbeat:Connect(function(delta)
		delta = math.min(delta, 0.25)
		accumulator += delta
		syncAccumulator += delta
		productionAccumulator += delta
		autoCollectAccumulator += delta

		local steps = 0
		while accumulator >= step and steps < 6 do
			accumulator -= step
			steps += 1
			for _, plot in pairs(PartService.activePlots) do
				if plot.ownerUserId then
					updatePlot(plot, step)
				end
			end
		end

		if autoCollectAccumulator >= 1.5 then
			autoCollectAccumulator = 0
			for _, plot in pairs(PartService.activePlots) do
				if plot.ownerUserId and plot.autoCollect then
					autoCollect(plot)
				end
			end
		end

		if syncAccumulator >= 1 / Config.SyncHz then
			syncAccumulator = 0
			flushNetwork()
		end

		if productionAccumulator >= 5 then
			productionAccumulator = 0
			updateProduction()
		end

		simAccumulator += delta
	end)
end

return PartService
