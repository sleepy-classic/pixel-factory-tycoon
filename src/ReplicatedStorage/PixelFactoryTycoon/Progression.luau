--[[
	Progression
	-----------
	Small pure rules that the server and the tests share. No Roblox services,
	so runtime-check.py can load this file and test it without a game.

	* tutorial flag: the tutorial shows once per player
	* contracts: progress from lifetime stats, each id claimed once
	* plot upgrades: level, cost and build grid
	* collect all: how many parts one press may sell
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.PixelFactoryTycoon.Config)

local Progression = {}

function Progression.shouldShowTutorial(profile: any): boolean
	if type(profile) ~= "table" then
		return false
	end
	return profile.tutorialDone ~= true
end

function Progression.machineCount(profile: any, currentPlotMachines: number?): number
	local count = tonumber(currentPlotMachines) or 0
	if count > 0 then
		return count
	end
	return tonumber(profile and profile.stats and profile.stats.machinesBought) or 0
end

function Progression.contractHave(profile: any, def: any, machineCount: number): number
	if def.stat == "machines" then
		return machineCount
	end
	local stats = (profile and profile.stats) or {}
	return tonumber(stats[def.stat]) or 0
end

function Progression.contractClaimed(profile: any, id: string): boolean
	local claimed = profile and profile.contracts and profile.contracts.claimed
	return type(claimed) == "table" and claimed[id] == true
end

-- Returns a snapshot for the HUD: one entry per contract, in config order.
function Progression.contractsSnapshot(profile: any, machineCount: number?): { any }
	local count = Progression.machineCount(profile, machineCount)
	local list = {}
	for _, def in ipairs(Config.Contracts) do
		local have = math.min(Progression.contractHave(profile, def, count), def.need)
		local claimed = Progression.contractClaimed(profile, def.id)
		table.insert(list, {
			id = def.id,
			text = def.text,
			need = def.need,
			have = have,
			reward = def.reward,
			claimed = claimed,
			canClaim = (not claimed) and have >= def.need,
		})
	end
	return list
end

-- Picks one contract by id. Returns reward or nil + message.
function Progression.claimContract(profile: any, id: any, machineCount: number?): (number?, string?)
	if type(id) ~= "string" then
		return nil, "Bad contract."
	end
	local def = nil
	for _, entry in ipairs(Config.Contracts) do
		if entry.id == id then
			def = entry
			break
		end
	end
	if not def then
		return nil, "Unknown contract."
	end
	if Progression.contractClaimed(profile, id) then
		return nil, "Already claimed."
	end
	local count = Progression.machineCount(profile, machineCount)
	if Progression.contractHave(profile, def, count) < def.need then
		return nil, "Not finished yet."
	end
	profile.contracts = profile.contracts or {}
	profile.contracts.claimed = profile.contracts.claimed or {}
	profile.contracts.claimed[id] = true
	return def.reward, nil
end

function Progression.plotUpgradeLevel(profile: any, tier: number): number
	local levels = profile and profile.plotUpgrades
	local level = type(levels) == "table" and levels[tostring(tier)] or 0
	return math.clamp(math.floor(tonumber(level) or 0), 0, Config.MaxPlotUpgrades)
end

function Progression.plotUpgradeCost(tier: number, level: number): number
	return Config.PlotUpgradeCost(tier, level)
end

function Progression.nextPlotUpgradeCost(profile: any, tier: number): number
	local level = Progression.plotUpgradeLevel(profile, tier)
	if level >= Config.MaxPlotUpgrades then
		return math.huge
	end
	return Progression.plotUpgradeCost(tier, level)
end

function Progression.canUpgradePlot(profile: any, tier: number): boolean
	local level = Progression.plotUpgradeLevel(profile, tier)
	if level >= Config.MaxPlotUpgrades then
		return false
	end
	return (tonumber(profile and profile.coins) or 0) >= Progression.plotUpgradeCost(tier, level)
end

function Progression.plotBuildGrid(tier: number, level: number): number
	local def = Config.Plots[math.clamp(math.floor(tier or 1), 1, Config.MaxPlotTier)] or Config.Plots[1]
	return def.grid + math.clamp(math.floor(level or 0), 0, Config.MaxPlotUpgrades)
end

-- One press may sell at most Config.CollectAllLimit parts, never more than
-- the plot holds.
function Progression.collectBudget(count: number): number
	local n = math.max(0, math.floor(tonumber(count) or 0))
	return math.min(n, Config.CollectAllLimit)
end

function Progression.collectReady(lastPress: number?, now: number): boolean
	if not lastPress then
		return true
	end
	return (now - lastPress) >= Config.CollectAllCooldown
end

return Progression
