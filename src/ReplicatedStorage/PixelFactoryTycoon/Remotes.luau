--[[
	Remotes
	-------
	Creates (once, on the server) and fetches (on both sides) the RemoteEvent
	and RemoteFunction folder. Keeping the list in one module means the client
	and server can never disagree about a name.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Remotes = {}

Remotes.FolderName = "PixelFactoryRemotes"

-- name -> "Event" | "Function"
Remotes.Definitions = {
	-- Client -> server actions (RemoteFunction: single validated result)
	GetState = "Function",
	BuyMachine = "Function",
	UpgradeMachine = "Function",
	SellMachine = "Function",
	Rebirth = "Function",
	ClaimPlot = "Function",
	ClaimDaily = "Function",
	ClaimQuest = "Function",
	ClaimContract = "Function",
	ExpandPlot = "Function",
	CollectAll = "Function",
	SetTutorialDone = "Function",
	SetSoundMuted = "Function",
	GetServerTop = "Function",
	GetLeaderboard = "Function",
	-- Server -> client
	StateSync = "Event",
	PartsSync = "Event",
	PlotSync = "Event",
	FxEvent = "Event",
	Notify = "Event",
	LeaderboardSync = "Event",
}

local function getFolder(): Folder
	local existing = ReplicatedStorage:FindFirstChild(Remotes.FolderName)
	if existing and existing:IsA("Folder") then
		return existing
	end
	if RunService:IsServer() then
		local folder = Instance.new("Folder")
		folder.Name = Remotes.FolderName
		folder.Parent = ReplicatedStorage
		return folder
	end
	return ReplicatedStorage:WaitForChild(Remotes.FolderName, 20) :: Folder
end

-- Server only: creates every remote. Safe to call twice.
function Remotes.init()
	assert(RunService:IsServer(), "Remotes.init is server only")
	local folder = getFolder()
	for name, kind in pairs(Remotes.Definitions) do
		if not folder:FindFirstChild(name) then
			local remote: Instance
			if kind == "Function" then
				remote = Instance.new("RemoteFunction")
			else
				remote = Instance.new("RemoteEvent")
			end
			remote.Name = name
			remote.Parent = folder
		end
	end
	return folder
end

function Remotes.get(name: string): any
	local folder = getFolder()
	local remote = folder:WaitForChild(name, 20)
	if not remote then
		error("Missing remote: " .. name)
	end
	return remote
end

return Remotes
