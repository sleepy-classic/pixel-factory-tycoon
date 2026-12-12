--[[
	Tutorial
	--------
	The first minute for a new player.

	A 3 step card points a gold arrow at the thing to use and shows one short
	line. It can be skipped at any time. After it finishes (or is skipped) a
	small goal chip stays under the top bar and advances on its own:

	  BUY A DROPPER  ->  EARN 100 COINS  ->  REBUILD ONCE  ->  KEEP BUILDING

	Every button here is 56 px tall or more, and the overlay uses the device
	safe area so the Roblox top bar and the phone home bar never cover it.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local GuiService = game:GetService("GuiService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.PixelFactoryTycoon.Config)
local Theme = require(script.Parent.Theme)
local Hud = require(script.Parent.Hud)

local P = Config.Palette

local Tutorial = {}

local app = nil
local player = Players.LocalPlayer
local gui: ScreenGui? = nil
local overlay: Frame? = nil
local arrow: Frame? = nil
local card: Frame? = nil
local cardText: TextLabel? = nil
local skipButton: TextButton? = nil
local goalChip: Frame? = nil
local goalText: TextLabel? = nil

local step = 1
local active = false
local started = false
local doneSent = false
local dropperBaseline = 0
local coinBaseline = 0

local STEPS = {
	{ text = "Tap your plot to select a machine.", target = "plot" },
	{ text = "Buy a dropper: open SHOP, then tap BUY.", target = "shop" },
	{ text = "Watch it sell: gold coins fly to the counter.", target = "plot" },
}

local function safeInsets(): Vector2
	local ok, inset = pcall(function()
		return GuiService:GetGuiInset()
	end)
	if ok and typeof(inset) == "Vector2" then
		return inset
	end
	return Vector2.new(0, 36)
end

-- World point -> point in this ScreenGui's space. The ScreenGui keeps the
-- Roblox inset off (IgnoreGuiInset = false) and its content origin sits above
-- the screen by the inset, so the inset is added once here.
local function worldToGui(position: Vector3): Vector2?
	local camera = Workspace.CurrentCamera
	if not camera then
		return nil
	end
	local point, onScreen = camera:WorldToViewportPoint(position)
	if not onScreen then
		return nil
	end
	local inset = safeInsets()
	return Vector2.new(point.X, point.Y + inset.Y)
end

local function screenBounds(): Vector2
	if overlay then
		local size = overlay.AbsoluteSize
		if size.X > 0 and size.Y > 0 then
			return size
		end
	end
	local camera = Workspace.CurrentCamera
	return camera and camera.ViewportSize or Vector2.new(392, 844)
end

local function targetPoint(): Vector2?
	local stepDef = STEPS[step]
	if not stepDef then
		return nil
	end
	if stepDef.target == "shop" then
		return Hud.tabScreenPosition("shop")
	end
	local plot = app and app.plot
	if not plot or not plot.originX then
		return nil
	end
	return worldToGui(Vector3.new(plot.originX, (plot.floorY or 14) + 5, plot.originZ))
end

local function updateArrow()
	if not active or not arrow or not card or not cardText or not overlay then
		return
	end
	local stepDef = STEPS[step]
	if not stepDef then
		return
	end
	cardText.Text = string.format("%d/%d  %s", step, #STEPS, stepDef.text)

	local target = targetPoint()
	local bounds = screenBounds()
	if not target then
		arrow.Visible = false
		card.Visible = false
		return
	end

	local x = math.clamp(target.X, 60, bounds.X - 60)
	-- keep the card and its skip button clear of the bottom bar
	local y = math.clamp(target.Y, 200, bounds.Y - 300)
	arrow.Visible = true
	card.Visible = true
	arrow.Position = UDim2.fromOffset(x, y - 26)
	card.Position = UDim2.fromOffset(math.clamp(x, 110, bounds.X - 110), math.min(y + 30, bounds.Y - 300))
	local pulse = 0.85 + 0.15 * math.sin(os.clock() * 5)
	arrow.Size = UDim2.fromOffset(46 * pulse, 46 * pulse)
end

local function setGoalText()
	if not goalText then
		return
	end
	local state = (app and app.state) or {}
	local plot = (app and app.plot) or {}
	local droppers = (plot.counts and plot.counts.dropper) or 0
	local earned = (state.stats and state.stats.coinsEarned) or state.coins or 0
	local goal = "KEEP BUILDING"
	if droppers < 1 then
		goal = "BUY A DROPPER"
	elseif earned < 100 then
		goal = "EARN 100 COINS"
	elseif (state.rebirths or 0) < 1 then
		goal = "REBUILD ONCE"
	end
	goalText.Text = "GOAL: " .. goal
end

local function finish(reason: string)
	if not active then
		return
	end
	active = false
	-- The flag is saved on the server so the tutorial opens once, not on every
	-- join. The Settings panel can clear it again.
	if not doneSent and app then
		doneSent = true
		task.spawn(function()
			pcall(function()
				app.request("SetTutorialDone", true)
			end)
		end)
	end
	if overlay then
		overlay.Visible = false
	end
	if goalChip then
		goalChip.Visible = true
	end
	setGoalText()
	if reason == "done" then
		Hud.toast("GOOD START", "Your factory is running. Next: buy more machines.", "gold")
	end
end

local function advance()
	if not active then
		return
	end
	if step >= #STEPS then
		finish("done")
		return
	end
	step += 1
	if step == 2 then
		local counts = app.plot and app.plot.counts or {}
		dropperBaseline = counts.dropper or 0
	elseif step == 3 then
		coinBaseline = (app.state and app.state.coins) or 0
	end
	updateArrow()
end

local function onSelect(machineId)
	if active and step == 1 and machineId then
		advance()
	end
end

local function onPlot(plot)
	if not active then
		setGoalText()
		return
	end
	if step == 2 then
		local droppers = (plot.counts and plot.counts.dropper) or 0
		if droppers > dropperBaseline then
			advance()
		end
	end
	setGoalText()
end

local function start()
	if not overlay then
		return
	end
	active = true
	step = 1
	doneSent = false
	overlay.Visible = true
	if goalChip then
		goalChip.Visible = false
	end
	if cardText then
		cardText.Text = STEPS[1].text
	end
	updateArrow()
end

local function onState(state)
	-- Wait for the first real state, then show only when the save says so.
	if not started then
		started = true
		if state.tutorialDone == true then
			active = false
			if overlay then
				overlay.Visible = false
			end
			if goalChip then
				goalChip.Visible = true
			end
		else
			start()
		end
		setGoalText()
		return
	end
	if not active then
		setGoalText()
		return
	end
	if step == 3 and (state.coins or 0) > coinBaseline + 0.5 then
		advance()
	end
	setGoalText()
end

local function buildUi()
	-- StarterGui holds this ScreenGui, so it exists in the built place and in
	-- PlayerGui before this code runs. Reuse it; create one only as a fallback.
	local playerGui = player:WaitForChild("PlayerGui")
	local existing = playerGui:FindFirstChild("PixelFactoryTutorial")
	if existing and existing:IsA("ScreenGui") then
		gui = existing
	else
		gui = Instance.new("ScreenGui")
		gui.Name = "PixelFactoryTutorial"
		gui.Parent = playerGui
	end
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false
	gui.DisplayOrder = 30
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	pcall(function()
		gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
		gui.ClipToDeviceSafeArea = true
	end)

	overlay = Instance.new("Frame")
	overlay.Name = "TutorialOverlay"
	overlay.BackgroundTransparency = 1
	overlay.Size = UDim2.fromScale(1, 1)
	overlay.Parent = gui

	arrow = Instance.new("Frame")
	arrow.Name = "TutorialArrow"
	arrow.AnchorPoint = Vector2.new(0.5, 1)
	arrow.Rotation = 45
	arrow.Size = UDim2.fromOffset(46, 46)
	arrow.BackgroundColor3 = P.Gold
	arrow.BorderSizePixel = 0
	arrow.ZIndex = 5
	arrow.Parent = overlay
	Theme.stroke(arrow, P.Ink, 3)

	card = Theme.panel({
		name = "TutorialCard",
		size = UDim2.fromOffset(220, 116),
		position = UDim2.fromOffset(0, 0),
		anchorPoint = Vector2.new(0.5, 0),
		parent = overlay,
		color = P.Ink,
		stroke = P.Gold,
		zIndex = 5,
	})
	local constraint = Instance.new("UISizeConstraint")
	constraint.MaxSize = Vector2.new(220, 116)
	constraint.MinSize = Vector2.new(180, 116)
	constraint.Parent = card

	cardText = Theme.label({
		name = "Text",
		text = "",
		size = UDim2.new(1, -20, 0, 54),
		position = UDim2.fromOffset(10, 8),
		color = P.White,
		textSize = 15,
		textScaled = false,
		wrap = true,
		valign = Enum.TextYAlignment.Top,
		parent = card,
	})

	skipButton = Theme.button({
		name = "Skip",
		text = "SKIP",
		size = UDim2.fromOffset(120, 56),
		position = UDim2.new(0.5, 0, 1, -6),
		anchorPoint = Vector2.new(0.5, 1),
		color = P.PanelLight,
		textColor = P.White,
		textSize = 18,
		parent = card,
		onActivate = function()
			finish("skip")
		end,
	})

	goalChip = Theme.panel({
		name = "GoalChip",
		size = UDim2.fromOffset(250, 34),
		position = UDim2.new(0, 8, 1, -250),
		anchorPoint = Vector2.new(0, 0),
		parent = gui,
		color = P.Ink,
		stroke = P.GoldDark,
		zIndex = 4,
	})
	local goalConstraint = Instance.new("UISizeConstraint")
	goalConstraint.MaxSize = Vector2.new(320, 34)
	goalConstraint.MinSize = Vector2.new(160, 34)
	goalConstraint.Parent = goalChip

	goalText = Theme.label({
		name = "GoalText",
		text = "GOAL: BUY A DROPPER",
		size = UDim2.new(1, -12, 1, 0),
		color = P.Gold,
		textSize = 12,
		textScaled = false,
		align = Enum.TextXAlignment.Center,
		parent = goalChip,
	})
	goalChip.Visible = false
end

function Tutorial.init(appRef: any)
	app = appRef
	buildUi()
	setGoalText()

	app.onSelect:Connect(onSelect)
	app.onPlot:Connect(onPlot)
	app.onState:Connect(onState)

	-- Hidden until the first state arrives, so a returning player never sees a
	-- frame of the tutorial.
	if overlay then
		overlay.Visible = false
	end
	active = false

	RunService.RenderStepped:Connect(function()
		updateArrow()
	end)
end

-- Settings -> SHOW TUTORIAL AGAIN. The flag is cleared first so a skip or a
-- finish writes true again normally.
function Tutorial.replay()
	if not app then
		return
	end
	started = true
	doneSent = false
	step = 1
	if app.plot and app.plot.counts then
		dropperBaseline = app.plot.counts.dropper or 0
	end
	coinBaseline = (app.state and app.state.coins) or 0
	start()
end

return Tutorial
