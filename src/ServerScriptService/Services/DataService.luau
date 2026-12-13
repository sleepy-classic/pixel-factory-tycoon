--[[
	DataService
	-----------
	Profile storage for Pixel Factory Tycoon.

	* One DataStore entry per player: { lock = {...}, data = profile }
	* Session locking: a player's profile is locked by the server they are on,
	  so two servers can never write the same profile at the same time.
	* Every call retries with backoff. A failure never errors at the caller.
	* Autosave every Config.SaveInterval seconds, save on leave, save on
	  BindToClose. Offline time is paid out here on load.
]]

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.PixelFactoryTycoon.Config)
local Util = require(ReplicatedStorage.PixelFactoryTycoon.Util)

local DataService = {}

DataService.profiles = {}       -- [userId] = profile
DataService.ready = false
DataService.onProfileSaved = nil -- callback(userId, profile) for the leaderboard

local sessions = {}             -- [userId] = { startTime, failedSaves }
local saving = {}               -- [userId] = true while a save runs
local store: DataStore? = nil
local memoryFallback = false    -- set when the DataStore API is not available
local jobId = tostring(game.JobId)
if jobId == "" then
	jobId = "studio_" .. tostring(os.time()) .. "_" .. tostring(math.random(1, 100000))
end

local function keyFor(userId: number): string
	return "player_" .. tostring(userId)
end

local function newProfile(userId: number, name: string)
	local now = os.time()
	return {
		userId = userId,
		name = name,
		version = Config.Version,
		coins = 0,
		rebirths = 0,
		plots = { [1] = true },
		currentPlot = 1,
		builds = {},
		nextMachineId = 1,
		stats = {
			partsSold = 0,
			coinsEarned = 0,
			machinesBought = 0,
			upgradesBought = 0,
			rebirths = 0,
			playSeconds = 0,
			dailyClaims = 0,
			sessions = 0,
			plotsOwned = 1,
		},
		daily = { lastDay = 0, streak = 0 },
		quests = { day = 0, list = {} },
		tutorialDone = false,
		soundMuted = false,
		contracts = { claimed = {} },
		plotUpgrades = {},
		achievements = {},
		passes = {},
		processedReceipts = {},
		production = 0,
		lastSeen = now,
		created = now,
		lastOffline = nil,
	}
end

-- Fill in any new fields added by a game update without dropping saved data.
local function mergeDefaults(target: any, defaults: any): any
	for key, value in pairs(defaults) do
		if target[key] == nil then
			if type(value) == "table" then
				target[key] = Util.deepCopy(value)
			else
				target[key] = value
			end
		elseif type(value) == "table" and type(target[key]) == "table" then
			mergeDefaults(target[key], value)
		end
	end
	return target
end

-- Remove anything that cannot go into a DataStore.
local function sanitize(value: any, depth: number?): any
	local d = depth or 0
	if d > 12 then
		return nil
	end
	if type(value) == "table" then
		local copy = {}
		for key, inner in pairs(value) do
			local keyType = type(key)
			if keyType == "string" or keyType == "number" then
				local clean = sanitize(inner, d + 1)
				if clean ~= nil then
					copy[key] = clean
				end
			end
		end
		return copy
	elseif type(value) == "number" then
		if value ~= value or value == math.huge or value == -math.huge then
			return nil
		end
		return value
	elseif type(value) == "string" or type(value) == "boolean" then
		return value
	end
	return nil
end

local function initStore()
	if store then
		return true
	end
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(Config.DataStoreName)
	end)
	if ok and result then
		store = result
		return true
	end
	warn("[PFT] DataStore unavailable, running in memory only:", result)
	return false
end

local function acquireLock(userId: number): (boolean, any)
	if memoryFallback or not initStore() or not store then
		return true, { data = nil, lock = { jobId = jobId, time = os.time() } }
	end
	local key = keyFor(userId)
	local ok, result = pcall(function()
		return store:UpdateAsync(key, function(old)
			old = old or {}
			local lock = old.lock
			if type(lock) == "table" and lock.jobId ~= jobId then
				local age = os.time() - (tonumber(lock.time) or 0)
				if age < Config.SessionLockTimeout then
					return nil -- busy on another server
				end
			end
			old.lock = { jobId = jobId, time = os.time() }
			return old
		end)
	end)
	if not ok then
		return false, result
	end
	if result == nil then
		return false, "locked"
	end
	return true, result
end

local function writeProfile(userId: number, profile: any, releaseLock: boolean): (boolean, any)
	if memoryFallback or not initStore() or not store then
		return true, "memory"
	end
	local key = keyFor(userId)
	local payload = sanitize(profile) or {}
	local ok, result = pcall(function()
		return store:UpdateAsync(key, function(old)
			old = old or {}
			local lock = old.lock
			if type(lock) == "table" and lock.jobId ~= jobId then
				local age = os.time() - (tonumber(lock.time) or 0)
				if age < Config.SessionLockTimeout then
					return nil
				end
			end
			old.data = payload
			old.savedAt = os.time()
			if releaseLock then
				old.lock = nil
			else
				old.lock = { jobId = jobId, time = os.time() }
			end
			return old
		end)
	end)
	if not ok then
		return false, result
	end
	if result == nil then
		return false, "locked"
	end
	return true, result
end

-- Writes the profile now. Retries, never throws.
function DataService.save(player: Player, releaseLock: boolean?): boolean
	local userId = player.UserId
	local profile = DataService.profiles[userId]
	if not profile or saving[userId] then
		return false
	end
	saving[userId] = true

	local session = sessions[userId]
	if session then
		local now = os.time()
		profile.stats.playSeconds = (profile.stats.playSeconds or 0) + math.max(0, now - session.startTime)
		session.startTime = now
	end
	profile.lastSeen = os.time()
	profile.name = player.Name

	local ok = false
	local lastError = nil
	for attempt = 1, 4 do
		local written, err = writeProfile(userId, profile, releaseLock == true)
		if written then
			ok = true
			break
		end
		lastError = err
		if releaseLock then
			break -- do not hold the server open for retries
		end
		task.wait(0.6 * attempt)
	end

	saving[userId] = nil
	DataService.ready = true
	if not ok then
		warn("[PFT] Save failed for", player.Name, lastError)
		if session then
			session.failedSaves = (session.failedSaves or 0) + 1
		end
		return false
	end
	if DataService.onProfileSaved then
		task.spawn(DataService.onProfileSaved, userId, profile)
	end
	return true
end

-- Loads a profile, acquiring the session lock. Returns profile, offlineInfo or nil, reason.
function DataService.load(player: Player): (any, any)
	local userId = player.UserId
	if DataService.profiles[userId] then
		return DataService.profiles[userId], nil
	end

	local acquired = false
	local entry = nil
	local lastReason = "DataStore error"
	local errors = 0
	local deadline = os.clock() + Config.SessionLockWait
	while os.clock() < deadline do
		local ok, result = acquireLock(userId)
		if ok then
			acquired = true
			entry = result
			break
		end
		lastReason = tostring(result)
		if lastReason ~= "locked" then
			errors += 1
			if errors >= 3 then
				-- Studio without API access, or a DataStore outage. Play on in
				-- memory instead of blocking the player; nothing is written.
				memoryFallback = true
				warn("[PFT] DataStore unavailable, memory-only session:", lastReason)
				acquired = true
				entry = { data = nil }
				break
			end
			lastReason = "DataStore error"
		end
		task.wait(1)
	end

	if not acquired then
		return nil, lastReason
	end

	local profile = newProfile(userId, player.Name)
	if entry and type(entry.data) == "table" then
		profile = mergeDefaults(entry.data, profile)
		profile.userId = userId
		profile.name = player.Name
		profile.version = Config.Version
	end

	-- make sure the very old / missing parts of the schema are sound
	profile.coins = math.max(0, tonumber(profile.coins) or 0)
	profile.rebirths = math.clamp(tonumber(profile.rebirths) or 0, 0, Config.MaxRebirths)
	profile.soundMuted = profile.soundMuted == true
	if type(profile.builds) ~= "table" then
		profile.builds = {}
	end
	if type(profile.plots) ~= "table" then
		profile.plots = { [1] = true }
	end
	profile.plots[1] = true
	profile.stats.plotsOwned = Util.countKeys(profile.plots)
	profile.stats.sessions = (profile.stats.sessions or 0) + 1

	-- offline earnings, capped at 8 hours
	local offlineInfo = nil
	local now = os.time()
	local away = now - (tonumber(profile.lastSeen) or now)
	local rate = math.max(0, tonumber(profile.production) or 0) -- coins per minute
	if away >= Config.OfflineMinSeconds and rate > 0 then
		local effective = math.min(away, Config.OfflineCapSeconds)
		local reward = math.floor((effective / 60) * rate * Config.OfflineEfficiency)
		if reward > 0 then
			profile.coins += reward
			profile.lastOffline = { seconds = effective, coins = reward }
			offlineInfo = { seconds = effective, coins = reward }
		end
	end

	profile.lastSeen = now
	sessions[userId] = { startTime = now, failedSaves = 0 }
	DataService.profiles[userId] = profile
	DataService.ready = true

	task.spawn(function()
		DataService.save(player, false)
	end)
	return profile, offlineInfo
end

function DataService.get(player: Player)
	return DataService.profiles[player.UserId]
end

function DataService.getByUserId(userId: number)
	return DataService.profiles[userId]
end

function DataService.getAll()
	return DataService.profiles
end

function DataService.release(player: Player)
	local userId = player.UserId
	DataService.save(player, true)
	sessions[userId] = nil
	DataService.profiles[userId] = nil
end

function DataService.isMemoryOnly(): boolean
	return memoryFallback
end

function DataService.startAutosave()
	task.spawn(function()
		while true do
			task.wait(Config.SaveInterval)
			for _, player in ipairs(Players:GetPlayers()) do
				if DataService.profiles[player.UserId] then
					task.spawn(DataService.save, player, false)
				end
			end
		end
	end)
end

function DataService.bindToClose()
	game:BindToClose(function()
		local threads = {}
		for _, player in ipairs(Players:GetPlayers()) do
			if DataService.profiles[player.UserId] then
				table.insert(
					threads,
					task.spawn(function()
						DataService.save(player, true)
					end)
				)
			end
		end
		local deadline = os.clock() + 20
		for _, thread in ipairs(threads) do
			while coroutine.status(thread) ~= "dead" and os.clock() < deadline do
				task.wait(0.1)
			end
		end
	end)
end

return DataService
