--[[
	EconomyService
	--------------
	The only module allowed to change coins, rebirths and rewards.
	It also owns the state snapshot sent to the client, daily rewards,
	quest claims and achievement payouts.

	Server authority: every function here takes a player, re-reads the profile
	and validates the request. The client can only ask; it cannot set a value.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.PixelFactoryTycoon.Config)
local Util = require(ReplicatedStorage.PixelFactoryTycoon.Util)
local Remotes = require(ReplicatedStorage.PixelFactoryTycoon.Remotes)
local QuestService = require(script.Parent.QuestService)
local AchievementService = require(script.Parent.AchievementService)
local DataService = require(script.Parent.DataService)
local Progression = require(ReplicatedStorage.PixelFactoryTycoon.Progression)

local EconomyService = {}

EconomyService.rebirthEvent = Instance.new("BindableEvent") -- fired with the player
EconomyService.stateDirty = {}                              -- [userId] = true
EconomyService.lastStateAt = {}                             -- [userId] = clock

local function stateRemote(): RemoteEvent
	return Remotes.get("StateSync")
end

local function notify(player: Player, title: string, text: string, kind: string?)
	local remote = Remotes.get("Notify")
	remote:FireClient(player, { title = title, text = text, kind = kind or "info" })
end

function EconomyService.saleMultiplier(profile: any): number
	local multiplier = Config.RebirthMultiplierFor(profile.rebirths or 0)
	if profile.passes and profile.passes.DoubleCoins then
		multiplier *= Config.Monetization.DoubleCoinsMultiplier
	end
	if profile.passes and profile.passes.VIP then
		multiplier *= Config.Monetization.VIPAuraMultiplier
	end
	return multiplier
end

-- Machines the player has on their current plot, read from the saved builds.
local function machineCountFor(profile: any): number
	local tier = profile.currentPlot or 1
	local builds = profile.builds and profile.builds[tier]
	local count = 0
	if type(builds) == "table" then
		for _ in pairs(builds) do
			count += 1
		end
	end
	return count
end

EconomyService.machineCountFor = machineCountFor

function EconomyService.buildState(profile: any)
	local rebirths = profile.rebirths or 0
	local cost = Config.RebirthCost(rebirths)
	local daily = EconomyService.dailyInfo(profile)
	return {
		coins = profile.coins,
		rebirths = rebirths,
		maxRebirths = Config.MaxRebirths,
		multiplier = EconomyService.saleMultiplier(profile),
		rebirthMultiplier = Config.RebirthMultiplierFor(rebirths),
		nextRebirthCost = cost,
		canRebirth = profile.coins >= cost and rebirths < Config.MaxRebirths,
		quests = QuestService.snapshot(profile),
		achievements = AchievementService.snapshot(profile),
		achievementCount = AchievementService.count(profile),
		daily = daily,
		tutorialDone = profile.tutorialDone == true,
		soundMuted = profile.soundMuted == true,
		contracts = Progression.contractsSnapshot(profile, machineCountFor(profile)),
		plotUpgrades = profile.plotUpgrades or {},
		passes = profile.passes or {},
		stats = profile.stats,
		production = profile.production or 0,
		offline = profile.lastOffline,
		version = Config.Version,
		maxMachinesPerPlot = 260,
	}
end

-- Sends (or queues) a state update. Coins tick fast while parts sell, so the
-- network is throttled; the newest snapshot always wins.
function EconomyService.pushState(player: Player, immediate: boolean?)
	local profile = DataService.get(player)
	if not profile then
		return
	end
	local userId = player.UserId
	local now = os.clock()
	local last = EconomyService.lastStateAt[userId] or 0
	if immediate or now - last >= 0.35 then
		EconomyService.lastStateAt[userId] = now
		EconomyService.stateDirty[userId] = nil
		local state = EconomyService.buildState(profile)
		stateRemote():FireClient(player, state)
		profile.lastOffline = nil
	else
		EconomyService.stateDirty[userId] = true
	end
end

function EconomyService.startTicker()
	task.spawn(function()
		while true do
			task.wait(0.2)
			for userId in pairs(EconomyService.stateDirty) do
				local player = game:GetService("Players"):GetPlayerByUserId(userId)
				if player then
					local profile = DataService.get(player)
					if profile then
						EconomyService.lastStateAt[userId] = os.clock()
						EconomyService.stateDirty[userId] = nil
						stateRemote():FireClient(player, EconomyService.buildState(profile))
					end
				else
					EconomyService.stateDirty[userId] = nil
				end
			end
		end
	end)
end

function EconomyService.dailyInfo(profile: any)
	local today = Util.dayIndex()
	local lastDay = profile.daily.lastDay or 0
	local streak = profile.daily.streak or 0

	local nextStreak: number
	if lastDay == today then
		nextStreak = math.max(1, streak)
	elseif lastDay == today - 1 then
		nextStreak = math.min(7, math.max(1, streak) + 1)
	else
		nextStreak = 1
	end

	local reward = math.floor(Config.DailyRewards[nextStreak] * Config.RebirthMultiplierFor(profile.rebirths or 0))
	return {
		streak = streak,
		claimedToday = lastDay == today,
		canClaim = lastDay ~= today,
		nextStreak = nextStreak,
		reward = reward,
		secondsUntilReset = 86400 - (os.time() % 86400),
	}
end

-- Plain coin grant (quests, achievements, daily, purchases, offline).
function EconomyService.grantCoins(player: Player, amount: number, reason: string?): number
	local profile = DataService.get(player)
	if not profile or amount <= 0 or amount ~= amount then
		return 0
	end
	amount = math.floor(amount)
	profile.coins += amount
	profile.stats.coinsEarned = (profile.stats.coinsEarned or 0) + amount
	if reason then
		EconomyService.pushState(player)
	end
	return amount
end

-- Coins from selling one part. Applies rebirth and pass multipliers and the
-- plot's bonus. Returns the coins actually paid.
function EconomyService.creditSale(player: Player, baseValue: number, plotBonus: number): number
	local profile = DataService.get(player)
	if not profile or baseValue <= 0 then
		return 0
	end
	local amount = baseValue * (plotBonus or 1) * EconomyService.saleMultiplier(profile)
	amount = math.max(0, amount)
	profile.coins += amount
	profile.stats.partsSold = (profile.stats.partsSold or 0) + 1
	profile.stats.coinsEarned = (profile.stats.coinsEarned or 0) + amount
	EconomyService.pushState(player)
	return amount
end

function EconomyService.spendCoins(player: Player, amount: number): boolean
	local profile = DataService.get(player)
	if not profile or amount < 0 then
		return false
	end
	amount = math.floor(amount)
	if profile.coins < amount then
		return false
	end
	profile.coins -= amount
	EconomyService.pushState(player)
	return true
end

function EconomyService.checkAchievements(player: Player): { any }
	local profile = DataService.get(player)
	if not profile then
		return {}
	end
	local unlocked = AchievementService.check(profile)
	if #unlocked == 0 then
		return unlocked
	end
	local total = 0
	for _, def in ipairs(unlocked) do
		profile.coins += def.reward
		profile.stats.coinsEarned = (profile.stats.coinsEarned or 0) + def.reward
		total += def.reward
		notify(player, "ACHIEVEMENT!", def.name .. "  +" .. Util.formatNumber(def.reward), "gold")
	end
	if total > 0 then
		EconomyService.pushState(player, true)
	end
	return unlocked
end

function EconomyService.claimDaily(player: Player): (boolean, string)
	local profile = DataService.get(player)
	if not profile then
		return false, "Profile not ready."
	end
	local info = EconomyService.dailyInfo(profile)
	if not info.canClaim then
		return false, "Already claimed today."
	end
	local today = Util.dayIndex()
	local newStreak = info.nextStreak
	profile.daily.lastDay = today
	profile.daily.streak = newStreak
	profile.stats.dailyClaims = (profile.stats.dailyClaims or 0) + 1
	local reward = info.reward
	EconomyService.grantCoins(player, reward, nil)
	notify(player, "DAILY REWARD", "Day " .. newStreak .. "  +" .. Util.formatNumber(reward) .. " coins", "gold")
	EconomyService.pushState(player, true)
	EconomyService.checkAchievements(player)
	task.spawn(DataService.save, player, false)
	return true, "+" .. Util.formatNumber(reward) .. " coins"
end

function EconomyService.claimQuest(player: Player, index: number): (boolean, string)
	local profile = DataService.get(player)
	if not profile then
		return false, "Profile not ready."
	end
	if type(index) ~= "number" or index % 1 ~= 0 then
		return false, "Bad quest."
	end
	local reward, err = QuestService.claim(profile, index)
	if not reward then
		return false, err or "Could not claim."
	end
	EconomyService.grantCoins(player, reward, nil)
	notify(player, "QUEST COMPLETE", "+" .. Util.formatNumber(reward) .. " coins", "teal")
	EconomyService.pushState(player, true)
	EconomyService.checkAchievements(player)
	task.spawn(DataService.save, player, false)
	return true, "+" .. Util.formatNumber(reward) .. " coins"
end

function EconomyService.rebirth(player: Player): (boolean, string)
	local profile = DataService.get(player)
	if not profile then
		return false, "Profile not ready."
	end
	local rebirths = profile.rebirths or 0
	if rebirths >= Config.MaxRebirths then
		return false, "Maximum rebirth reached."
	end
	local cost = Config.RebirthCost(rebirths)
	if profile.coins < cost then
		return false, "You need " .. Util.formatNumber(cost) .. " coins."
	end

	profile.coins = 0
	profile.rebirths = rebirths + 1
	profile.stats.rebirths = (profile.stats.rebirths or 0) + 1
	profile.builds = {}
	profile.nextMachineId = 1

	EconomyService.rebirthEvent:Fire(player)
	notify(
		player,
		"REBIRTH " .. tostring(profile.rebirths),
		"Permanent coin bonus x" .. string.format("%.2f", Config.RebirthMultiplierFor(profile.rebirths)),
		"orange"
	)
	EconomyService.pushState(player, true)
	EconomyService.checkAchievements(player)
	task.spawn(DataService.save, player, false)
	return true, "Rebirth complete"
end

function EconomyService.claimContract(player: Player, id: any): (boolean, string)
	local profile = DataService.get(player)
	if not profile then
		return false, "Profile not ready."
	end
	local reward, err = Progression.claimContract(profile, id, machineCountFor(profile))
	if not reward then
		return false, err or "Could not claim."
	end
	EconomyService.grantCoins(player, reward, nil)
	notify(player, "CONTRACT COMPLETE", "+" .. Util.formatNumber(reward) .. " coins", "gold")
	EconomyService.pushState(player, true)
	task.spawn(DataService.save, player, false)
	return true, "+" .. Util.formatNumber(reward) .. " coins"
end

-- The tutorial flag is saved like any other profile field, so it shows once.
function EconomyService.setTutorialDone(player: Player, done: any): (boolean, string)
	local profile = DataService.get(player)
	if not profile then
		return false, "Profile not ready."
	end
	profile.tutorialDone = done == true
	EconomyService.pushState(player, true)
	task.spawn(DataService.save, player, false)
	return true, done == true and "Tutorial saved." or "Tutorial will show again."
end

-- The mute flag lives on the profile, so it loads on the next join too.
function EconomyService.setSoundMuted(player: Player, muted: any): (boolean, string)
	local profile = DataService.get(player)
	if not profile then
		return false, "Profile not ready."
	end
	profile.soundMuted = muted == true
	EconomyService.pushState(player, true)
	task.spawn(DataService.save, player, false)
	return true, profile.soundMuted and "Sound muted." or "Sound on."
end

function EconomyService.init()
	EconomyService.startTicker()
end

return EconomyService
