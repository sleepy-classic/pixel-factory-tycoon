--[[
	LeaderboardService
	------------------
	Global top 50 by rebirths, then coins.

	OrderedDataStore only stores one integer per key, so the score packs both:
	    score = rebirths * 1e12 + min(coins, 1e12 - 1)
	Names are kept in a second DataStore, written when a player is seen.
]]

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.PixelFactoryTycoon.Config)
local Remotes = require(ReplicatedStorage.PixelFactoryTycoon.Remotes)
local DataService = require(script.Parent.DataService)

local LeaderboardService = {}

local SCALE = 1e12
local ordered: OrderedDataStore? = nil
local names: DataStore? = nil
local cache = { list = {}, fetchedAt = 0, names = {} }
local lastWrite = {} -- [userId] = clock

local function initStores()
	if ordered then
		return true
	end
	local ok, result = pcall(function()
		return DataStoreService:GetOrderedDataStore(Config.LeaderboardStoreName)
	end)
	if ok and result then
		ordered = result
	end
	local okNames, nameStore = pcall(function()
		return DataStoreService:GetDataStore(Config.LeaderboardStoreName .. "_Names")
	end)
	if okNames and nameStore then
		names = nameStore
	end
	return ordered ~= nil
end

local function scoreFor(profile: any): number
	local rebirths = math.clamp(math.floor(tonumber(profile.rebirths) or 0), 0, Config.MaxRebirths)
	local coins = math.clamp(math.floor(tonumber(profile.coins) or 0), 0, SCALE - 1)
	return rebirths * SCALE + coins
end

function LeaderboardService.submit(profile: any)
	if not initStores() or not ordered then
		return
	end
	local userId = profile.userId
	local now = os.clock()
	if lastWrite[userId] and now - lastWrite[userId] < 30 then
		return
	end
	lastWrite[userId] = now

	local score = scoreFor(profile)
	task.spawn(function()
		local ok, err = pcall(function()
			ordered:SetAsync(tostring(userId), score)
		end)
		if not ok then
			warn("[PFT] Leaderboard write failed:", err)
		end
	end)

	if names then
		task.spawn(function()
			pcall(function()
				names:SetAsync("name_" .. tostring(userId), profile.name or "Player")
			end)
		end)
	end
end

local function fetchName(userId: number, allowFetch: boolean?): string
	if cache.names[userId] then
		return cache.names[userId]
	end
	local player = Players:GetPlayerByUserId(userId)
	if player then
		cache.names[userId] = player.Name
		return player.Name
	end
	if names and allowFetch then
		local ok, value = pcall(function()
			return names:GetAsync("name_" .. tostring(userId))
		end)
		if ok and type(value) == "string" then
			cache.names[userId] = value
			return value
		end
	end
	return "Player " .. tostring(userId)
end

function LeaderboardService.fetch(): { any }
	if not initStores() or not ordered then
		return cache.list
	end
	if #cache.list > 0 and os.clock() - cache.fetchedAt < 20 then
		return cache.list
	end
	local ok, pages = pcall(function()
		return ordered:GetSortedAsync(false, Config.LeaderboardSize)
	end)
	if not ok or not pages then
		warn("[PFT] Leaderboard read failed:", pages)
		return cache.list
	end

	local list = {}
	local nameLookups = 0
	local okPage, entries = pcall(function()
		return pages:GetCurrentPage()
	end)
	if okPage and type(entries) == "table" then
		for rank, entry in ipairs(entries) do
			local userId = tonumber(entry.key)
			local score = tonumber(entry.value) or 0
			if userId then
				local rebirths = math.floor(score / SCALE)
				local coins = score - rebirths * SCALE
				local allowFetch = nameLookups < 5
				if allowFetch and not cache.names[userId] and not Players:GetPlayerByUserId(userId) then
					nameLookups += 1
				end
				table.insert(list, {
					rank = rank,
					userId = userId,
					name = fetchName(userId, allowFetch),
					rebirths = rebirths,
					coins = coins,
				})
			end
		end
	end
	cache.list = list
	cache.fetchedAt = os.clock()
	return list
end

-- Top factories in this server only, read from live profiles.
function LeaderboardService.serverTop(count: number?): { any }
	local limit = math.clamp(math.floor(tonumber(count) or 5), 1, 20)
	local list = {}
	for _, player in ipairs(Players:GetPlayers()) do
		local profile = DataService.get(player)
		if profile then
			local machines = 0
			local builds = profile.builds and profile.builds[profile.currentPlot or 1]
			if type(builds) == "table" then
				for _ in pairs(builds) do
					machines += 1
				end
			end
			table.insert(list, {
				userId = player.UserId,
				name = player.DisplayName or player.Name,
				rebirths = math.floor(tonumber(profile.rebirths) or 0),
				coins = math.floor(tonumber(profile.coins) or 0),
				machines = machines,
			})
		end
	end
	table.sort(list, function(a, b)
		if a.rebirths ~= b.rebirths then
			return a.rebirths > b.rebirths
		end
		return a.coins > b.coins
	end)
	while #list > limit do
		table.remove(list)
	end
	return list
end

function LeaderboardService.broadcast()
	local list = LeaderboardService.fetch()
	local remote = Remotes.get("LeaderboardSync")
	remote:FireAllClients(list)
end

function LeaderboardService.init()
	DataService.onProfileSaved = function(_userId: number, profile: any)
		LeaderboardService.submit(profile)
	end

	task.spawn(function()
		task.wait(5)
		LeaderboardService.broadcast()
		while true do
			task.wait(Config.LeaderboardRefresh)
			LeaderboardService.broadcast()
		end
	end)
end

return LeaderboardService
