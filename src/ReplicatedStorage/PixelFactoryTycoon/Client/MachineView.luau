--[[
	MachineView
	-----------
	Client-side life for the machine models.

	The server never moves machine parts: it only flips the "Running" attribute
	when a machine does work. This module finds every model tagged PFT_Machine,
	animates its one "Moving" part and switches its "Glow" part on and off.

	Everything is local, so a phone pays no network cost for the animation.
	Models are collected once from CollectionService; the render loop walks a
	flat array of a few dozen entries.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Effects = require(script.Parent.Effects)

local MachineView = {}

local TAG = "PFT_Machine"
local OFF_COLOR = Color3.fromRGB(34, 36, 44)

local entries = {}          -- array of entry tables
local byModel = {}          -- [Model] = entry

local function applyGlow(entry: any)
	local glow = entry.glow
	if not glow then
		return
	end
	if entry.running then
		glow.Material = entry.glowMaterial or Enum.Material.Neon
		glow.Color = entry.glowColor
		glow.Transparency = 0
	else
		glow.Material = Enum.Material.SmoothPlastic
		glow.Color = OFF_COLOR
	end
end

local function applyRunning(entry: any)
	entry.running = entry.model:GetAttribute("Running") == true
	applyGlow(entry)
end

local function watch(model: Instance)
	if byModel[model] or model:GetAttribute("Ghost") == true then
		return
	end
	local moving = model:FindFirstChild("Moving")
	if not (moving and moving:IsA("BasePart")) then
		return
	end
	local glow = model:FindFirstChild("Glow")
	if glow and not glow:IsA("BasePart") then
		glow = nil
	end

	local entry = {
		model = model,
		moving = moving,
		base = moving.CFrame,
		baseSize = moving.Size,
		motion = model:GetAttribute("Motion") or "slide",
		glow = glow,
		glowColor = glow and glow.Color or Color3.new(1, 1, 1),
		glowMaterial = glow and glow.Material or Enum.Material.Neon,
		running = false,
		phase = math.random() * 6.28,
	}
	byModel[model] = entry
	table.insert(entries, entry)
	applyRunning(entry)

	model:GetAttributeChangedSignal("Running"):Connect(function()
		if byModel[model] == entry then
			applyRunning(entry)
		end
	end)
end

local function unwatch(model: Instance)
	local entry = byModel[model]
	if not entry then
		return
	end
	byModel[model] = nil
	for i = #entries, 1, -1 do
		if entries[i] == entry then
			table.remove(entries, i)
			break
		end
	end
end

local function animate(entry: any)
	local moving = entry.moving
	if not (moving and moving.Parent) then
		return
	end
	local glow = entry.glow
	if not entry.running then
		moving.CFrame = entry.base
		if glow then
			glow.Transparency = 0
		end
		return
	end
	local t = Effects.time() + entry.phase
	local motion = entry.motion
	if motion == "spin" then
		moving.CFrame = entry.base * CFrame.Angles(0, t * 3.2, 0)
	elseif motion == "pump" then
		moving.CFrame = entry.base * CFrame.new(0, -math.abs(math.sin(t * 4.5)) * 0.34, 0)
	elseif motion == "sweep" then
		moving.CFrame = entry.base * CFrame.Angles(0, math.sin(t * 2.6) * 0.55, 0)
	elseif motion == "door" then
		-- furnace door: swings open and shut on its hinge
		moving.CFrame = entry.base * CFrame.Angles(-math.abs(math.sin(t * 2.2)) * 1.0, 0, 0)
	else -- slide: a belt that scrolls along its length
		moving.CFrame = entry.base * CFrame.new(0, 0, math.sin(t * 5) * 0.55)
	end
	if glow then
		-- one shared pulse: the neon part breathes while the machine works
		glow.Transparency = 0.04 + 0.16 * (0.5 + 0.5 * math.sin(t * 4.2))
	end
end

function MachineView.init()
	for _, model in ipairs(CollectionService:GetTagged(TAG)) do
		watch(model)
	end

	CollectionService:GetInstanceAddedSignal(TAG):Connect(watch)
	CollectionService:GetInstanceRemovedSignal(TAG):Connect(unwatch)

	-- The one shared tick from Effects drives every machine. No per-machine loop.
	Effects.step(function(_delta)
		for _, entry in ipairs(entries) do
			animate(entry)
		end
	end)
end

-- For tests: how many machines are animated right now.
function MachineView.count(): number
	return #entries
end

return MachineView
