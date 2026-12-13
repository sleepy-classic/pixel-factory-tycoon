--[[
	Main
	----
	Server bootstrap for Pixel Factory Tycoon.

	* Starts every service in dependency order.
	* Creates the remotes and installs rate limited, validated handlers.
	* Loads a profile when a player joins, claims a plot, then talks to the client.
	* Saves on leave and on BindToClose.

	Every RemoteFunction handler returns a table {ok, message}; it never errors
	back to the client, even if the request is nonsense.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.PixelFactoryTycoon.Config)
local Util = require(ReplicatedStorage.PixelFactoryTycoon.Util)
local Progression = require(ReplicatedStorage.PixelFactoryTycoon.Progression)
local Remotes = require(ReplicatedStorage.PixelFactoryTycoon.Remotes)

local Services = script.Parent.Services
local DataService = require(Services.DataService)
local WorldService = require(Services.WorldService)
local EconomyService = require(Services.EconomyService)
local PlotService = require(Services.PlotService)
local PartService = require(Services.PartService)
local MonetizationService = require(Services.MonetizationService)
local LeaderboardService = require(Services.LeaderboardService)

local limiter = Util.newRateLimiter(Config.RateLimits)
local joined = {} -- [userId] = true once a session is fully started
local lastCollect = {} -- [userId] = clock of the last collect-all press

local function notify(player: Player, title: string, text: string, kind: string?)
	local remote = Remotes.get("Notify")
	remote:FireClient(player, { title = title, text = text, kind = kind or "info" })
end

-- Wraps a handler with a rate limit, a loaded-profile check and pcall.
local function handler(name: string, fn: (Player, any, ...any) -> any)
	local remote = Remotes.get(name)
	remote.OnServerInvoke = function(player: Player, ...)
		if not player or not player.Parent then
			return { ok = false, message = "No player." }
		end
		if not limiter:allow(player.UserId, name) then
			return { ok = false, message = "Slow down a moment." }
		end
		local profile = DataService.get(player)
		if not profile then
			return { ok = false, message = "Your factory is still loading." }
		end
		local args = table.pack(...)
		local ok, result = pcall(fn, player, profile, table.unpack(args, 1, args.n))
		if not ok then
			warn("[PFT] Remote " .. name .. " failed:", result)
			return { ok = false, message = "Something went wrong." }
		end
		return result
	end
end

local function installHandlers()
	handler("GetState", function(player: Player, profile: any)
		return {
			ok = true,
			state = EconomyService.buildState(profile),
			plot = PlotService.snapshot(player),
		}
	end)

	handler("BuyMachine", function(player: Player, _profile: any, machineType: any, x: any, z: any, dir: any)
		local ok, message = PlotService.buyMachine(player, machineType, x, z, dir)
		return { ok = ok, message = message }
	end)

	handler("UpgradeMachine", function(player: Player, _profile: any, machineId: any)
		local ok, message = PlotService.upgradeMachine(player, machineId)
		return { ok = ok, message = message }
	end)

	handler("SellMachine", function(player: Player, _profile: any, machineId: any)
		local ok, message = PlotService.removeMachine(player, machineId)
		return { ok = ok, message = message }
	end)

	handler("Rebirth", function(player: Player, _profile: any)
		local ok, message = EconomyService.rebirth(player)
		return { ok = ok, message = message }
	end)

	handler("ClaimPlot", function(player: Player, _profile: any, index: any)
		local ok, message = PlotService.claimPlot(player, index)
		return { ok = ok, message = message }
	end)

	handler("ClaimDaily", function(player: Player, _profile: any)
		local ok, message = EconomyService.claimDaily(player)
		return { ok = ok, message = message }
	end)

	handler("ClaimQuest", function(player: Player, _profile: any, index: any)
		local ok, message = EconomyService.claimQuest(player, index)
		return { ok = ok, message = message }
	end)

	handler("ClaimContract", function(player: Player, _profile: any, id: any)
		local ok, message = EconomyService.claimContract(player, id)
		return { ok = ok, message = message }
	end)

	handler("ExpandPlot", function(player: Player, _profile: any)
		local ok, message = PlotService.expandPlot(player)
		return { ok = ok, message = message }
	end)

	handler("CollectAll", function(player: Player, _profile: any)
		local now = os.clock()
		if not Progression.collectReady(lastCollect[player.UserId], now) then
			return { ok = false, message = "Wait a moment before collecting again." }
		end
		lastCollect[player.UserId] = now
		local result = PartService.collectAll(player)
		if not result.ok then
			return { ok = false, message = result.message }
		end
		EconomyService.pushState(player, true)
		return { ok = true, message = result.message, parts = result.parts, coins = result.coins }
	end)

	handler("SetTutorialDone", function(player: Player, _profile: any, done: any)
		local ok, message = EconomyService.setTutorialDone(player, done)
		return { ok = ok, message = message }
	end)

	handler("SetSoundMuted", function(player: Player, _profile: any, muted: any)
		local ok, message = EconomyService.setSoundMuted(player, muted)
		return { ok = ok, message = message }
	end)

	handler("GetServerTop", function(_player: Player, _profile: any)
		return { ok = true, list = LeaderboardService.serverTop(5) }
	end)

	handler("GetLeaderboard", function(_player: Player, _profile: any)
		return { ok = true, list = LeaderboardService.fetch() }
	end)
end

local function setupCharacter(player: Player)
	local function apply(character: Model)
		local humanoid = character:WaitForChild("Humanoid", 10)
		if humanoid and humanoid:IsA("Humanoid") then
			humanoid.WalkSpeed = 20
			humanoid.JumpPower = 54
			humanoid.UseJumpPower = true
		end
	end
	if player.Character then
		task.spawn(apply, player.Character)
	end
	player.CharacterAdded:Connect(apply)
end

local function onPlayerAdded(player: Player)
	if joined[player.UserId] then
		return
	end
	joined[player.UserId] = true
	setupCharacter(player)

	local profile, offlineInfo = DataService.load(player)
	if not profile then
		joined[player.UserId] = nil
		player:Kick("Your factory data is busy on another server.\nPlease rejoin in one minute.")
		return
	end
	if not player.Parent then
		-- left while loading: write once so the session lock is released
		DataService.release(player)
		joined[player.UserId] = nil
		return
	end

	PlotService.assignPlayer(player, profile)

	EconomyService.pushState(player, true)
	PlotService.pushPlot(player)
	LeaderboardService.submit(profile)

	task.spawn(function()
		MonetizationService.onPlayerJoined(player, profile)
	end)

	if offlineInfo and offlineInfo.coins > 0 then
		notify(
			player,
			"WELCOME BACK",
			"+" .. Util.formatNumber(offlineInfo.coins) .. " coins from " .. Util.formatClock(offlineInfo.seconds) .. " away",
			"gold"
		)
	end
end

Players.PlayerRemoving:Connect(function(player)
	joined[player.UserId] = nil
	lastCollect[player.UserId] = nil
	limiter:clear(player.UserId)
	local profile = DataService.get(player)
	if profile then
		LeaderboardService.submit(profile)
	end
	PlotService.releasePlayer(player)
	DataService.release(player)
end)

-- Periodic achievement sweep: stats like parts sold and play time change
-- without a purchase event.
task.spawn(function()
	while true do
		task.wait(3)
		for _, player in ipairs(Players:GetPlayers()) do
			if DataService.get(player) then
				EconomyService.checkAchievements(player)
			end
		end
	end
end)

-- Start services ------------------------------------------------------------
Remotes.init()
WorldService.init()
EconomyService.init()
PlotService.init()
PartService.init()
MonetizationService.init()
LeaderboardService.init()
DataService.startAutosave()
DataService.bindToClose()
installHandlers()

-- Join handling starts only after every service is up.
Players.PlayerAdded:Connect(function(player)
	task.spawn(onPlayerAdded, player)
end)
for _, player in ipairs(Players:GetPlayers()) do
	task.spawn(onPlayerAdded, player)
end

print(string.format("[PFT] Pixel Factory Tycoon %s ready. Plots: %d", Config.Version, #WorldService.getOfficialPlots()))
