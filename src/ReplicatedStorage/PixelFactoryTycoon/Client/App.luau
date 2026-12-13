--[[
	App
	---
	Client controller. Holds the latest server state, wraps the remotes so every
	call is safe, and links the HUD, the part renderer and the build view.

	The server owns the truth. This module only displays it and asks politely.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.PixelFactoryTycoon.Config)
local Remotes = require(ReplicatedStorage.PixelFactoryTycoon.Remotes)
local Signal = require(script.Parent.Signal)
local Hud = require(script.Parent.Hud)
local PartView = require(script.Parent.PartView)
local PlotView = require(script.Parent.PlotView)
local MachineView = require(script.Parent.MachineView)
local Tutorial = require(script.Parent.Tutorial)
local LayoutCheck = require(script.Parent.LayoutCheck)
local Sfx = require(script.Parent.Sfx)

local App = {}

App.ready = false
App.state = {
	coins = 0,
	rebirths = 0,
	multiplier = 1,
	quests = { list = {} },
	achievements = {},
	daily = {},
	passes = {},
	stats = {},
	production = 0,
}
App.plot = {
	grid = 0,
	cellSize = Config.CellSize,
	machines = {},
	counts = {},
	available = {},
	ownedPlots = {},
	isOwner = false,
}
App.leaderboard = {}
App.selectedMachineId = nil
App.buildType = nil

App.onState = Signal.new()
App.onPlot = Signal.new()
App.onSelect = Signal.new()
App.onLeaderboard = Signal.new()

App.remotes = nil

local firstState = true

local function machineIndex(plot: any)
	local map = {}
	if plot and type(plot.machines) == "table" then
		for _, machine in ipairs(plot.machines) do
			map[machine.id] = machine
		end
	end
	return map
end

function App.getMachine(machineId: number?)
	if not machineId then
		return nil
	end
	for _, machine in ipairs(App.plot.machines or {}) do
		if machine.id == machineId then
			return machine
		end
	end
	return nil
end

function App.priceFor(machineType: string): number
	local owned = (App.plot.counts and App.plot.counts[machineType]) or 0
	return Config.MachinePrice(machineType, owned)
end

function App.request(action: string, ...): (boolean, any)
	local remote = App.remotes and App.remotes[action]
	if not remote or not remote:IsA("RemoteFunction") then
		return false
	end
	local ok, result = pcall(remote.InvokeServer, remote, ...)
	if not ok then
		Hud.toast("CONNECTION", "The server did not answer. Try again.", "info")
		return false, nil
	end
	if type(result) ~= "table" then
		return false, nil
	end
	if result.ok == false then
		Hud.toast("NO", result.message or "That did not work.", "info")
		return false, result
	end
	return true, result
end

function App.toast(title: string, text: string, kind: string?)
	Hud.toast(title, text, kind)
end

function App.setBuildMode(machineType: string?)
	if machineType then
		if not App.plot or not App.plot.isOwner then
			Hud.toast("PLOT", "You need your own plot first.", "info")
			return
		end
		if not Config.Machines[machineType] then
			return
		end
	end
	App.buildType = machineType
	PlotView.setBuildMode(machineType)
	Hud.setBuildBar(machineType)
	local _, dir = PlotView.getBuildMode()
	if dir then
		Hud.setBuildDirection(dir)
	end
	if machineType then
		Hud.closePanel()
	end
end

function App.rotateBuild()
	PlotView.rotate()
end

function App.setBuildDirection(dir: string)
	Hud.setBuildDirection(dir)
end

function App.closePanel()
	Hud.closePanel()
end

function App.selectMachine(machineId: number?)
	App.selectedMachineId = machineId
	App.onSelect:Fire(machineId)
	if machineId then
		Hud.openPanel("upgrades")
	end
end

function App.fetchLeaderboard()
	local remote = App.remotes and App.remotes.GetLeaderboard
	if not remote or not remote:IsA("RemoteFunction") then
		return
	end
	task.spawn(function()
		local ok, result = pcall(remote.InvokeServer, remote)
		if ok and type(result) == "table" and result.ok and type(result.list) == "table" then
			App.leaderboard = result.list
			App.onLeaderboard:Fire(result.list)
		end
	end)
end

local function applyState(state: any)
	if type(state) ~= "table" then
		return
	end
	App.state = state
	App.ready = true
	-- The saved mute flag follows the player across servers.
	Sfx.setMuted(state.soundMuted == true)
	App.onState:Fire(state)
	Hud.refresh()

	if firstState then
		firstState = false
		if state.offline and state.offline.coins and state.offline.coins > 0 then
			Hud.showOffline(state.offline)
		end
		Hud.toast("WELCOME", "Sell parts to earn coins. Rebirth for a permanent bonus.", "teal")
	end
end

local function applyPlot(plot: any)
	if type(plot) ~= "table" then
		return
	end
	App.plot = plot
	if App.selectedMachineId and not App.getMachine(App.selectedMachineId) then
		App.selectedMachineId = nil
		App.onSelect:Fire(nil)
	end
	App.onPlot:Fire(plot)
	Hud.refresh()
end

function App.requestState()
	local remote = App.remotes and App.remotes.GetState
	if not remote then
		return false
	end
	task.spawn(function()
		for attempt = 1, 30 do
			local ok, result = pcall(remote.InvokeServer, remote)
			if ok and type(result) == "table" and result.ok then
				applyState(result.state)
				if result.plot then
					applyPlot(result.plot)
				end
				return
			end
			task.wait(1)
		end
		Hud.toast("LOADING", "Still loading your factory. Try rejoining.", "info")
	end)
end

function App.init()
	local folder = ReplicatedStorage:WaitForChild(Remotes.FolderName, 30)
	if not folder then
		warn("[PFT] Remotes folder missing")
		return
	end

	App.remotes = {}
	for name in pairs(Remotes.Definitions) do
		App.remotes[name] = folder:WaitForChild(name, 20)
	end

	Sfx.init()
	Hud.init(App)
	PartView.init(App.remotes)
	PlotView.init(App)
	MachineView.init()

	-- Sell coins fly to the counter; a bought machine pops the coin card.
	PartView.onCoinFly = Hud.flyCoin
	PartView.onBuild = Hud.popBuy

	Tutorial.init(App)
	LayoutCheck.init()

	App.remotes.StateSync.OnClientEvent:Connect(applyState)
	App.remotes.PlotSync.OnClientEvent:Connect(applyPlot)
	App.remotes.Notify.OnClientEvent:Connect(function(payload)
		if type(payload) == "table" then
			Hud.toast(payload.title or "", payload.text or "", payload.kind)
		end
	end)
	App.remotes.LeaderboardSync.OnClientEvent:Connect(function(list)
		if type(list) == "table" then
			App.leaderboard = list
			App.onLeaderboard:Fire(list)
		end
	end)

	App.requestState()
end

return App
