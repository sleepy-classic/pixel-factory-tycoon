--[[
	Hud
	---
	All game UI, built in code from parts-free primitives (Frames, TextLabels,
	TextButtons, UIStroke). No uploaded images anywhere.

	Layout:
	  * top left  : coins, coins/min, multiplier, rebirths
	  * top right : leaderboard + achievements
	  * bottom    : Shop / Upgrades / Rebirth / Quests / Settings bar
	  * bottom sheet panels above the bar
	  * build bar when placing a machine
	  * pooled toasts, modal dialogs, offline reward card

	Every button is a large touch target (44 px or more) and Selectable for
	gamepad navigation. Nothing here trusts the data it shows; the server is
	the source of truth and every action goes through App.request.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local MarketplaceService = game:GetService("MarketplaceService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.PixelFactoryTycoon.Config)
local Util = require(ReplicatedStorage.PixelFactoryTycoon.Util)
local Theme = require(script.Parent.Theme)
local Effects = require(script.Parent.Effects)
local Sfx = require(script.Parent.Sfx)
local PixelIcon = require(script.Parent.PixelIcon)

local P = Config.Palette

local Hud = {}

local app = nil
local player = Players.LocalPlayer
local playerGui = nil
local screenGui = nil
local root = nil

local coinCard, coinValue, coinSub, multCard, multValue, rebirthCard, rebirthValue
local topRight, plotLabel
local bottomBar = nil
local tabButtons = {}
local activeTab = nil

local panel, panelTitle, panelBody, panelClose
local currentPanel = nil
local panelRefresh = nil

local toastStack = nil
local buildBar, buildText, buildDir = nil, nil, nil
local modalLayer, modalPanel = nil, nil
local flash = nil

local flyLayer = nil
local lastFlyAt = 0
local displayCoins = 0
local coinShown = 0
local lastRebirths = nil
local panelRebuildAt = 0
local panelSelectedRefresh = nil
local panelConnection = nil

-- Celebrations and sound state.
local banner, bannerTitle, bannerSub = nil, nil, nil
local bannerToken = 0
local contractReady = {}
local contractSeen = false

local PANEL_TITLES = {
	shop = "MACHINE SHOP",
	upgrades = "UPGRADES",
	rebirth = "REBIRTH",
	quests = "QUESTS",
	settings = "SETTINGS",
	leaderboard = "TOP FACTORIES",
	achievements = "ACHIEVEMENTS",
	help = "HOW TO PLAY",
}

local TAB_ORDER = {
	{ id = "shop", label = "SHOP" },
	{ id = "upgrades", label = "UPGRADES" },
	{ id = "rebirth", label = "REBIRTH" },
	{ id = "quests", label = "QUESTS" },
	{ id = "settings", label = "SETTINGS" },
}

-- Track the last input type through the real API: GetLastInputType() returns
-- the current value and LastInputTypeChanged fires when it changes.
local lastInputType = Enum.UserInputType.MouseMovement
pcall(function()
	lastInputType = UserInputService:GetLastInputType()
	UserInputService.LastInputTypeChanged:Connect(function(inputType)
		lastInputType = inputType
	end)
end)

local function isGamepad(): boolean
	return lastInputType == Enum.UserInputType.Gamepad1
		or lastInputType == Enum.UserInputType.Gamepad2
		or lastInputType == Enum.UserInputType.Gamepad3
		or lastInputType == Enum.UserInputType.Gamepad4
end

-- One broken property must never stop the rest of the HUD from drawing.
local function safePart(name: string, fn: () -> ())
	local ok, err = pcall(fn)
	if not ok then
		warn("HUD part failed: " .. name .. ": " .. tostring(err))
	end
end

local function setButton(button: TextButton, text: string, color: Color3, textColor: Color3)
	local label = button:FindFirstChild("Text")
	if label and label:IsA("TextLabel") then
		label.Text = text
		label.TextColor3 = textColor
	end
	button.BackgroundColor3 = color
end

local function row(parent: Instance, height: number, order: number, strokeColor: Color3?): Frame
	return Theme.panel({
		name = "Row",
		size = UDim2.new(1, 0, 0, height),
		parent = parent,
		color = P.InkSoft,
		stroke = strokeColor or P.SteelDark,
		strokeWidth = 2,
		layoutOrder = order,
		zIndex = 3,
	})
end

local function sectionTitle(parent: Instance, text: string, order: number): TextLabel
	return Theme.label({
		name = "Section",
		text = text,
		size = UDim2.new(1, 0, 0, 26),
		color = P.Teal,
		textSize = 18,
		layoutOrder = order,
		parent = parent,
	})
end

local function statLabel(parent: Instance, name: string, order: number): (Frame, TextLabel)
	local card = Theme.panel({
		name = "Stat",
		size = UDim2.new(1, 0, 0, 36),
		parent = parent,
		color = P.InkSoft,
		stroke = P.SteelDark,
		shadow = false,
		layoutOrder = order,
	})
	local nameLabel = Theme.label({
		text = name,
		size = UDim2.new(1, -20, 1, 0),
		position = UDim2.fromOffset(10, 0),
		color = P.Grey,
		textSize = 16,
		parent = card,
	})
	local valueLabel = Theme.label({
		text = "-",
		size = UDim2.new(1, -20, 1, 0),
		position = UDim2.fromOffset(10, 0),
		color = P.White,
		textSize = 16,
		align = Enum.TextXAlignment.Right,
		parent = card,
	})
	return card, valueLabel
end

local function effectText(machine: any): string
	local def = Config.Machines[machine.type]
	if not def then
		return ""
	end
	local level = machine.level or 1
	if def.kind == "spawner" then
		local interval = math.max(0.12, (def.rate or 2.4) * ((def.rateStep or 0.94) ^ (level - 1)))
		return string.format("Part every %.2fs", interval)
	elseif def.kind == "conveyor" then
		return string.format("Belt speed %.1f", (def.speed or 9) * (1 + 0.06 * (level - 1)))
	elseif def.kind == "processor" or def.kind == "booster" then
		return string.format("x%.1f value on pass", (def.multiplier or 2) * (1 + 0.1 * (level - 1)))
	elseif def.kind == "seller" then
		return "Sells parts for coins"
	elseif def.kind == "collector" then
		return string.format("Collects within %d studs", math.floor((def.range or 14) + 1.5 * (level - 1)))
	elseif def.kind == "storage" then
		return string.format("Holds %d parts", math.floor((def.capacity or 25) + (def.capacityStep or 6) * (level - 1)))
	elseif def.kind == "splitter" then
		return string.format("Cuts 1 part into 2 at %d%% each", math.floor((def.splitValue or 0.62) * 100))
	elseif def.kind == "compactor" then
		return string.format("x%.1f value, belt slows to %d", (def.multiplier or 2.5) * (1 + 0.1 * (level - 1)), def.slowSpeed or 5)
	elseif def.kind == "lab" then
		return string.format("+1 colour tier, x%.1f value", (def.multiplier or 4) * (1 + 0.1 * (level - 1)))
	elseif def.kind == "recycler" then
		return string.format("Scraps idle parts for %d%% value", math.floor((def.scrapValue or 0.5) * 100))
	elseif def.kind == "repair" then
		return string.format("Revives stuck parts every %.1fs", math.max(0.6, (def.interval or 1.8) - 0.05 * (level - 1)))
	end
	return ""
end

-- Rough per machine income, used by the machine info panel. It is the plot
-- average, clearly labelled, because the server owns the real numbers.
local function machineInfo(machine: any): (string, string, string)
	local def = Config.Machines[machine.type]
	if not def then
		return "-", "-", "-"
	end
	local count = math.max(#((app and app.plot and app.plot.machines) or {}), 1)
	local perMinute = ((app and app.state and app.state.production) or 0) / count
	local perSecond = perMinute / 60
	local income = perMinute >= 1 and (Util.formatNumber(math.floor(perMinute)) .. " / MIN AVG") or "-"
	local payback = "-"
	local maxed = machine.level >= (def.maxLevel or 25)
	if not maxed and perSecond > 0.01 then
		payback = Util.formatClock(Config.MachineUpgradeCost(machine.type, machine.level) / perSecond)
	end
	local nextCost = maxed and "MAX LEVEL" or (Util.formatNumber(Config.MachineUpgradeCost(machine.type, machine.level)) .. " COINS")
	return income, payback, nextCost
end

local function machineAt(x: number, z: number)
	for _, machine in ipairs(app.plot.machines or {}) do
		if machine.x == x and machine.z == z then
			return machine
		end
	end
	return nil
end

-- ---------------------------------------------------------------------------
-- Toasts
-- ---------------------------------------------------------------------------
function Hud.toast(title: string, text: string, kind: string?)
	if not toastStack then
		return
	end
	if #toastStack:GetChildren() > 5 then
		for _, child in ipairs(toastStack:GetChildren()) do
			if child:IsA("Frame") then
				child:Destroy()
				break
			end
		end
	end

	local color = P.Teal
	if kind == "gold" then
		color = P.Gold
	elseif kind == "orange" then
		color = P.Orange
	elseif kind == "info" then
		color = P.SteelLight
	end

	local toast = Theme.panel({
		name = "Toast",
		size = UDim2.new(1, 0, 0, 60),
		parent = toastStack,
		color = P.Ink,
		stroke = color,
		transparency = 1,
		zIndex = 40,
	})
	local titleLabel = Theme.label({
		text = title,
		size = UDim2.new(1, -16, 0, 24),
		position = UDim2.fromOffset(8, 4),
		color = color,
		textSize = 20,
		parent = toast,
		transparency = 1,
	})
	local textLabel = Theme.label({
		text = text,
		size = UDim2.new(1, -16, 0, 26),
		position = UDim2.fromOffset(8, 26),
		color = P.White,
		textSize = 15,
		textScaled = false,
		wrap = true,
		parent = toast,
		transparency = 1,
	})
	toast.BackgroundTransparency = 1
	titleLabel.TextTransparency = 1
	textLabel.TextTransparency = 1
	local stroke = toast:FindFirstChildOfClass("UIStroke")

	TweenService:Create(toast, TweenInfo.new(0.15), { BackgroundTransparency = 0.05 }):Play()
	TweenService:Create(titleLabel, TweenInfo.new(0.15), { TextTransparency = 0 }):Play()
	TweenService:Create(textLabel, TweenInfo.new(0.15), { TextTransparency = 0 }):Play()
	if stroke then
		stroke.Transparency = 0
	end

	task.delay(3.6, function()
		if not toast.Parent then
			return
		end
		TweenService:Create(toast, TweenInfo.new(0.25), { BackgroundTransparency = 1 }):Play()
		TweenService:Create(titleLabel, TweenInfo.new(0.25), { TextTransparency = 1 }):Play()
		TweenService:Create(textLabel, TweenInfo.new(0.25), { TextTransparency = 1 }):Play()
		task.wait(0.28)
		toast:Destroy()
	end)
end

-- ---------------------------------------------------------------------------
-- Modal
-- ---------------------------------------------------------------------------
local function hideModal()
	if modalLayer then
		modalLayer.Visible = false
	end
end

Hud.hideModal = hideModal

local function showModalUnsafe(opts: any)
	if not modalLayer then
		return
	end
	local layer = modalLayer
	layer.Visible = true

	if modalPanel then
		modalPanel:Destroy()
	end
	local card = Theme.panel({
		name = "ModalCard",
		size = UDim2.new(0.9, 0, 0, 260),
		position = UDim2.fromScale(0.5, 0.5),
		anchorPoint = Vector2.new(0.5, 0.5),
		parent = layer,
		color = P.Ink,
		stroke = opts.color or P.Gold,
		zIndex = 52,
	})
	local constraint = Instance.new("UISizeConstraint")
	constraint.MaxSize = Vector2.new(520, 260)
	constraint.MinSize = Vector2.new(240, 260)
	constraint.Parent = card
	modalPanel = card

	Theme.label({
		text = opts.title or "ARE YOU SURE?",
		size = UDim2.new(1, -24, 0, 40),
		position = UDim2.fromOffset(12, 10),
		color = opts.color or P.Gold,
		textSize = 24,
		align = Enum.TextXAlignment.Center,
		parent = card,
	})
	Theme.label({
		text = opts.text or "",
		size = UDim2.new(1, -32, 0, 92),
		position = UDim2.fromOffset(16, 54),
		color = P.White,
		textSize = 16,
		textScaled = false,
		wrap = true,
		align = Enum.TextXAlignment.Center,
		valign = Enum.TextYAlignment.Top,
		parent = card,
	})

	local cancel = Theme.button({
		text = opts.cancelText or "CANCEL",
		size = UDim2.new(0.44, 0, 0, 56),
		position = UDim2.new(0.04, 0, 1, -66),
		color = P.PanelLight,
		textColor = P.White,
		textSize = 18,
		parent = card,
		onActivate = function()
			hideModal()
		end,
	})

	local confirm = Theme.button({
		text = opts.confirmText or "YES",
		size = UDim2.new(0.44, 0, 0, 56),
		position = UDim2.new(0.52, 0, 1, -66),
		color = opts.confirmColor or P.Gold,
		textColor = P.Ink,
		textSize = 18,
		parent = card,
		onActivate = function()
			hideModal()
			if opts.onConfirm then
				opts.onConfirm()
			end
		end,
	})

	if opts.hideCancel then
		cancel.Visible = false
		confirm.Size = UDim2.new(0.92, 0, 0, 56)
		confirm.Position = UDim2.new(0.04, 0, 1, -66)
	end

	if isGamepad() then
		GuiService.SelectedObject = confirm
	end
end

function Hud.showModal(opts: any)
	local ok, err = pcall(showModalUnsafe, opts)
	if ok then
		return
	end
	warn("HUD part failed: modal: " .. tostring(err))
	-- never leave the full screen blocker up when the card failed to build
	if modalLayer then
		modalLayer.Visible = false
	end
end

function Hud.showOffline(info: any)
	local coins = info.coins or 0
	safePart("offline modal", function()
		Hud.showModal({
			title = "WELCOME BACK",
			text = "Your factory ran for " .. Util.formatClock(info.seconds or 0) .. ".\nYou earned " .. Util.formatNumber(coins) .. " coins.",
			confirmText = "COLLECT",
			hideCancel = true,
			onConfirm = function()
				Hud.toast("OFFLINE EARNINGS", "+" .. Util.formatNumber(coins) .. " coins", "gold")
			end,
		})
	end)
end

-- ---------------------------------------------------------------------------
-- Panel shell
-- ---------------------------------------------------------------------------
function Hud.closePanel()
	if not panel then
		return
	end
	panel.Visible = false
	currentPanel = nil
	panelRefresh = nil
	if activeTab and tabButtons[activeTab] then
		Hud.highlightTab(nil)
		if isGamepad() then
			GuiService.SelectedObject = tabButtons[activeTab]
		end
	end
end

function Hud.highlightTab(id: string?)
	activeTab = id
	for key, button in pairs(tabButtons) do
		if key == id then
			setButton(button, string.upper(key), P.Gold, P.Ink)
		else
			setButton(button, string.upper(key), P.Panel, P.Grey)
		end
	end
end

local buildPanel

function Hud.openPanel(name: string)
	if not panel then
		return
	end
	local builder = buildPanel[name]
	if not builder then
		return
	end
	if app and app.buildType then
		app.setBuildMode(nil)
	end
	currentPanel = name
	panelTitle.Text = PANEL_TITLES[name] or string.upper(name)
	Theme.clear(panelBody)
	local built, refresh = pcall(builder, panelBody)
	if built then
		panelRefresh = refresh
	else
		warn("HUD part failed: panel " .. tostring(name) .. ": " .. tostring(refresh))
		panelRefresh = nil
	end
	panel.Visible = true
	panelBody.CanvasPosition = Vector2.new(0, 0)
	Hud.highlightTab(buildPanel[name] and name or nil)
	Hud.refresh()

	if isGamepad() then
		local first = nil
		for _, descendant in ipairs(panel:GetDescendants()) do
			if descendant:IsA("GuiButton") and descendant.Visible and descendant.Selectable then
				first = descendant
				break
			end
		end
		if first then
			GuiService.SelectedObject = first
		end
	end
end

function Hud.togglePanel(name: string)
	if currentPanel == name then
		Hud.closePanel()
	else
		Hud.openPanel(name)
	end
end

function Hud.setBuildBar(machineType: string?)
	if not buildBar then
		return
	end
	if not machineType then
		buildBar.Visible = false
		return
	end
	local def = Config.Machines[machineType]
	buildBar.Visible = true
	buildText.Text = "PLACE " .. string.upper(def.name) .. "  -  TAP A CELL"
	buildDir.Text = "EAST"
	if isGamepad() then
		GuiService.SelectedObject = buildBar:FindFirstChild("Rotate")
	end
end

function Hud.setBuildDirection(dir: string)
	if buildDir then
		buildDir.Text = string.upper(dir)
	end
end

-- ---------------------------------------------------------------------------
-- Panel builders
-- ---------------------------------------------------------------------------
local function buildShop(parent: Instance)
	sectionTitle(parent, "MACHINES", 1)
	Theme.label({
		text = "Tap BUY, then tap a grid cell on your plot. Tap R or ROTATE to turn a machine.",
		size = UDim2.new(1, 0, 0, 42),
		color = P.Grey,
		textSize = 14,
		textScaled = false,
		wrap = true,
		layoutOrder = 2,
		parent = parent,
	})

	local rows = {}
	for index, machineType in ipairs(Config.MachineOrder) do
		local def = Config.Machines[machineType]
		local card = row(parent, 100, index + 2, P.SteelDark)
		local accent = P[def.color] or P.Gold

		local iconBox = Theme.panel({
			name = "Icon",
			size = UDim2.fromOffset(52, 52),
			position = UDim2.fromOffset(10, 24),
			parent = card,
			color = P.Ink,
			shadow = false,
			stroke = accent,
		})
		-- Each machine has its own 6x6 mosaic icon, readable at 40 px.
		PixelIcon.draw(iconBox, machineType, 40, accent)

		Theme.label({
			text = string.upper(def.name),
			size = UDim2.new(1, -210, 0, 24),
			position = UDim2.fromOffset(74, 10),
			color = P.White,
			textSize = 20,
			parent = card,
		})
		Theme.label({
			text = def.desc,
			size = UDim2.new(1, -216, 0, 48),
			position = UDim2.fromOffset(74, 36),
			color = P.Grey,
			textSize = 13,
			textScaled = false,
			wrap = true,
			valign = Enum.TextYAlignment.Top,
			parent = card,
		})

		local buy = Theme.button({
			name = "Buy",
			text = "BUY",
			size = UDim2.fromOffset(112, 56),
			position = UDim2.new(1, -122, 0, 10),
			color = P.Gold,
			textColor = P.Ink,
			textSize = 19,
			parent = card,
		})
		local ownedLabel = Theme.label({
			text = "OWNED 0",
			size = UDim2.fromOffset(112, 20),
			position = UDim2.new(1, -122, 0, 72),
			color = P.Teal,
			textSize = 14,
			align = Enum.TextXAlignment.Center,
			parent = card,
		})

		buy.Activated:Connect(function()
			local price = app.priceFor(machineType)
			if (app.state.coins or 0) < price then
				Hud.toast("COINS", "You need " .. Util.formatNumber(price) .. " coins.", "info")
				return
			end
			if not app.plot.isOwner then
				Hud.toast("PLOT", "Claim a plot first.", "info")
				return
			end
			app.setBuildMode(machineType)
			Hud.toast("BUILD", "Tap a cell to place " .. def.name .. ".", "teal")
		end)

		table.insert(rows, { type = machineType, buy = buy, owned = ownedLabel, def = def })
	end

	return function()
		for _, entry in ipairs(rows) do
			local price = app.priceFor(entry.type)
			local owned = (app.plot.counts and app.plot.counts[entry.type]) or 0
			local affordable = (app.state.coins or 0) >= price
			setButton(entry.buy, "BUY " .. Util.formatNumber(price), affordable and P.Gold or P.PanelLight, affordable and P.Ink or P.Grey)
			entry.owned.Text = "OWNED " .. owned
		end
	end
end

local function buildUpgrades(parent: Instance)
	panelSelectedRefresh = nil
	local selected = app.getMachine(app.selectedMachineId)
	local order = 1

	-- Plot growth: one pad column per level. The button is always shown when
	-- the player owns the plot, even with no machine selected.
	local widenButton = nil
	if app.plot and app.plot.isOwner then
		widenButton = Theme.button({
			name = "Widen",
			text = "WIDEN PLOT",
			size = UDim2.new(1, 0, 0, 56),
			color = P.Teal,
			textColor = P.Ink,
			textSize = 18,
			layoutOrder = order,
			parent = parent,
		})
		order += 1
		widenButton.Activated:Connect(function()
			local ok, result = app.request("ExpandPlot")
			if ok then
				Sfx.play("buy")
				Hud.toast("PLOT", (result and result.message) or "Plot widened.", "gold")
				Hud.openPanel("upgrades")
			end
		end)
	end

	local function refreshWiden()
		if not widenButton then
			return
		end
		local cost = (app.plot and app.plot.upgradeCost) or math.huge
		if cost == math.huge or cost == nil then
			setButton(widenButton, "PLOT FULLY WIDENED", P.PanelLight, P.Grey)
		else
			local can = (app.state.coins or 0) >= cost
			setButton(widenButton, "WIDEN PLOT  " .. Util.formatNumber(cost), can and P.Teal or P.PanelLight, can and P.Ink or P.Grey)
		end
	end
	refreshWiden()

	if selected then
		local def = Config.Machines[selected.type]
		local card = Theme.panel({
			name = "Selected",
			size = UDim2.new(1, 0, 0, 206),
			parent = parent,
			color = P.InkSoft,
			stroke = P.Gold,
			layoutOrder = order,
		})
		order += 1
		Theme.label({
			text = string.upper(def.name) .. "  LV " .. selected.level,
			size = UDim2.new(1, -20, 0, 28),
			position = UDim2.fromOffset(10, 8),
			color = P.Gold,
			textSize = 22,
			parent = card,
		})
		local details = Theme.label({
			text = effectText(selected) .. "  |  cell " .. selected.x .. "," .. selected.z,
			size = UDim2.new(1, -20, 0, 22),
			position = UDim2.fromOffset(10, 36),
			color = P.Teal,
			textSize = 15,
			textScaled = false,
			parent = card,
		})
		local incomeLine = Theme.label({
			text = "",
			size = UDim2.new(1, -20, 0, 18),
			position = UDim2.fromOffset(10, 58),
			color = P.White,
			textSize = 13,
			textScaled = false,
			parent = card,
		})
		local infoLine = Theme.label({
			text = "",
			size = UDim2.new(1, -20, 0, 18),
			position = UDim2.fromOffset(10, 78),
			color = P.Gold,
			textSize = 13,
			textScaled = false,
			parent = card,
		})
		local maxed = selected.level >= (def.maxLevel or 25)
		local upgradeCost = Config.MachineUpgradeCost(selected.type, selected.level)
		local upgradeButton = Theme.button({
			name = "Upgrade",
			text = maxed and "MAX LEVEL" or ("UPGRADE " .. Util.formatNumber(upgradeCost)),
			size = UDim2.new(0.58, -14, 0, 56),
			position = UDim2.fromOffset(10, 104),
			color = P.Teal,
			textColor = P.Ink,
			textSize = 18,
			parent = card,
		})
		local removeButton = Theme.button({
			name = "Remove",
			text = "REMOVE",
			size = UDim2.new(0.4, -12, 0, 56),
			position = UDim2.new(0.6, 2, 0, 104),
			color = P.PanelLight,
			textColor = P.Red,
			textSize = 17,
			parent = card,
		})
		Theme.label({
			text = "Sell refunds half of the machine price.",
			size = UDim2.new(1, -20, 0, 18),
			position = UDim2.fromOffset(10, 166),
			color = P.Grey,
			textSize = 12,
			textScaled = false,
			parent = card,
		})

		upgradeButton.Activated:Connect(function()
			if maxed then
				return
			end
			local ok = app.request("UpgradeMachine", selected.id)
			if ok then
				Sfx.play("upgrade")
				Hud.openPanel("upgrades")
			end
		end)

		removeButton.Activated:Connect(function()
			Hud.showModal({
				title = "REMOVE MACHINE?",
				text = "You get half of the price back. You can build it again later.",
				confirmText = "REMOVE",
				confirmColor = P.Red,
				onConfirm = function()
					local ok = app.request("SellMachine", selected.id)
					if ok then
						app.selectedMachineId = nil
						Hud.openPanel("upgrades")
					end
				end,
			})
		end)

		local function refreshSelected()
			local current = app.getMachine(selected.id)
			if not current then
				return
			end
			local cost = Config.MachineUpgradeCost(current.type, current.level)
			local can = (app.state.coins or 0) >= cost
			details.Text = effectText(current) .. "  |  cell " .. current.x .. "," .. current.z
			local income, payback, nextText = machineInfo(current)
			incomeLine.Text = "INCOME " .. income .. "   PAYBACK " .. payback
			infoLine.Text = "NEXT UPGRADE " .. nextText
			if current.level >= (Config.Machines[current.type].maxLevel or 25) then
				setButton(upgradeButton, "MAX LEVEL", P.PanelLight, P.Grey)
			else
				setButton(upgradeButton, "UPGRADE " .. Util.formatNumber(cost), can and P.Teal or P.PanelLight, can and P.Ink or P.Grey)
			end
		end
		refreshSelected()
		panelSelectedRefresh = refreshSelected
	end

	local function refreshPanel()
		refreshWiden()
		if panelSelectedRefresh then
			panelSelectedRefresh()
		end
	end

	sectionTitle(parent, "YOUR MACHINES", order)
	order += 1

	if not app.plot.isOwner then
		Theme.label({
			text = "You do not have a plot on this server.",
			size = UDim2.new(1, 0, 0, 40),
			color = P.Grey,
			textSize = 16,
			textScaled = false,
			layoutOrder = order,
			parent = parent,
		})
		return refreshPanel
	end

	if #(app.plot.machines or {}) == 0 then
		Theme.label({
			text = "No machines yet. Open the shop and place a dropper.",
			size = UDim2.new(1, 0, 0, 40),
			color = P.Grey,
			textSize = 16,
			textScaled = false,
			layoutOrder = order,
			parent = parent,
		})
		return refreshPanel
	end

	local list = {}
	for _, machine in ipairs(app.plot.machines) do
		table.insert(list, machine)
	end
	table.sort(list, function(a, b)
		if a.type == b.type then
			return a.id < b.id
		end
		return a.type < b.type
	end)

	local rows = {}
	for index, machine in ipairs(list) do
		if index > 40 then
			break
		end
		local card = row(parent, 78, order + index, P.SteelDark)
		local label = Theme.label({
			text = string.upper(Config.Machines[machine.type].name) .. "  LV " .. machine.level,
			size = UDim2.new(1, -150, 0, 24),
			position = UDim2.fromOffset(10, 8),
			color = P.White,
			textSize = 18,
			parent = card,
		})
		card.Active = true -- Frames only raise input events while Active
		local effect = Theme.label({
			text = effectText(machine),
			size = UDim2.new(1, -150, 0, 20),
			position = UDim2.fromOffset(10, 34),
			color = P.Teal,
			textSize = 14,
			textScaled = false,
			parent = card,
		})
		local upgrade = Theme.button({
			name = "UpgradeRow",
			text = "UPGRADE",
			size = UDim2.fromOffset(124, 56),
			position = UDim2.new(1, -132, 0, 10),
			color = P.Gold,
			textColor = P.Ink,
			textSize = 15,
			parent = card,
		})

		local def = Config.Machines[machine.type]
		upgrade.Activated:Connect(function()
			local ok = app.request("UpgradeMachine", machine.id)
			if ok then
				Hud.openPanel("upgrades")
			end
		end)
		card.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				app.selectedMachineId = machine.id
				app.onSelect:Fire(machine.id)
			end
		end)

		table.insert(rows, { card = card, machine = machine, label = label, effect = effect, upgrade = upgrade, def = def })
	end

	return function()
		for _, entry in ipairs(rows) do
			local current = app.getMachine(entry.machine.id)
			if current then
				local cost = Config.MachineUpgradeCost(current.type, current.level)
				local can = (app.state.coins or 0) >= cost and current.level < (entry.def.maxLevel or 25)
				entry.label.Text = string.upper(entry.def.name) .. "  LV " .. current.level
				entry.effect.Text = effectText(current)
				if current.level >= (entry.def.maxLevel or 25) then
					setButton(entry.upgrade, "MAXED", P.PanelLight, P.Grey)
				else
					setButton(entry.upgrade, "UP " .. Util.formatNumber(cost), can and P.Gold or P.PanelLight, can and P.Ink or P.Grey)
				end
			end
		end
		refreshPanel()
	end
end

local function buildRebirth(parent: Instance)
	local state = app.state
	local multiplier = state.multiplier or 1
	local rebirths = state.rebirths or 0
	local cost = state.nextRebirthCost or Config.RebirthCost(rebirths)
	local maxed = rebirths >= (state.maxRebirths or Config.MaxRebirths)

	local card = Theme.panel({
		name = "RebirthCard",
		size = UDim2.new(1, 0, 0, 176),
		parent = parent,
		color = P.InkSoft,
		stroke = P.Orange,
		layoutOrder = 1,
	})
	Theme.label({
		text = "PERMANENT COIN BONUS",
		size = UDim2.new(1, -20, 0, 22),
		position = UDim2.fromOffset(10, 8),
		color = P.Grey,
		textSize = 14,
		textScaled = false,
		parent = card,
	})
	local multLabel = Theme.label({
		text = "x" .. string.format("%.2f", multiplier),
		size = UDim2.new(1, -20, 0, 46),
		position = UDim2.fromOffset(10, 28),
		color = P.Gold,
		textSize = 40,
		parent = card,
	})
	local infoLabel = Theme.label({
		text = "",
		size = UDim2.new(1, -20, 0, 40),
		position = UDim2.fromOffset(10, 76),
		color = P.Teal,
		textSize = 15,
		textScaled = false,
		wrap = true,
		valign = Enum.TextYAlignment.Top,
		parent = card,
	})
	local rebirthButton = Theme.button({
		name = "Rebirth",
		text = maxed and "MAX REBIRTH" or ("REBIRTH  " .. Util.formatNumber(cost)),
		size = UDim2.new(1, -20, 0, 56),
		position = UDim2.fromOffset(10, 116),
		color = P.Orange,
		textColor = P.Ink,
		textSize = 20,
		parent = card,
	})

	rebirthButton.Activated:Connect(function()
		if maxed then
			return
		end
		if (app.state.coins or 0) < cost then
			Hud.toast("COINS", "You need " .. Util.formatNumber(cost) .. " coins.", "info")
			return
		end
		Hud.showModal({
			title = "REBIRTH " .. (rebirths + 1) .. "?",
			text = "This resets your coins and all machines. You keep plots, quests and achievements. You gain a permanent x" .. string.format("%.2f", Config.RebirthMultiplierFor(rebirths + 1)) .. " coin bonus.",
			confirmText = "REBIRTH",
			confirmColor = P.Orange,
			onConfirm = function()
				local ok = app.request("Rebirth")
				if ok then
					Hud.openPanel("rebirth")
				end
			end,
		})
	end)

	local function refreshRebirth()
		local r = app.state.rebirths or 0
		local nextCost = app.state.nextRebirthCost or Config.RebirthCost(r)
		local isMax = r >= (app.state.maxRebirths or Config.MaxRebirths)
		multLabel.Text = "x" .. string.format("%.2f", app.state.multiplier or 1)
		infoLabel.Text = string.format(
			"Rebirth %d / %d\nNext bonus x%.2f for %s coins",
			r,
			app.state.maxRebirths or Config.MaxRebirths,
			Config.RebirthMultiplierFor(math.min(r + 1, Config.MaxRebirths)),
			Util.formatNumber(nextCost)
		)
		if isMax then
			setButton(rebirthButton, "MAX REBIRTH", P.PanelLight, P.Grey)
		else
			local can = (app.state.coins or 0) >= nextCost
			setButton(rebirthButton, "REBIRTH  " .. Util.formatNumber(nextCost), can and P.Orange or P.PanelLight, can and P.Ink or P.Grey)
		end
	end
	refreshRebirth()

	sectionTitle(parent, "PLOTS - UNLOCK WITH COINS", 2)
	local plotRows = {}
	local available = app.plot.available or {}
	for index, info in ipairs(available) do
		local cardRow = row(parent, 82, 2 + index, P.SteelDark)
		Theme.label({
			text = string.upper(info.name) .. "  " .. info.grid .. "x" .. info.grid,
			size = UDim2.new(1, -150, 0, 22),
			position = UDim2.fromOffset(10, 8),
			color = info.owned and P.White or P.Grey,
			textSize = 18,
			parent = cardRow,
		})
		Theme.label({
			text = string.format(
			"BONUS x%.2f  |  %s",
			info.bonus,
			info.owned and "OWNED" or (info.cost > 0 and ("BUY " .. Util.formatNumber(info.cost)) or "FREE")
		),
			size = UDim2.new(1, -150, 0, 20),
			position = UDim2.fromOffset(10, 32),
			color = P.Teal,
			textSize = 14,
			textScaled = false,
			parent = cardRow,
		})
		local status = Theme.label({
			text = "",
			size = UDim2.new(1, -150, 0, 18),
			position = UDim2.fromOffset(10, 54),
			color = P.Grey,
			textSize = 12,
			textScaled = false,
			parent = cardRow,
		})
		local action = Theme.button({
			name = "PlotAction",
			text = "USE",
			size = UDim2.fromOffset(124, 56),
			position = UDim2.new(1, -132, 0, 12),
			color = P.Teal,
			textColor = P.Ink,
			textSize = 16,
			parent = cardRow,
		})
		action.Activated:Connect(function()
			local ok = app.request("ClaimPlot", info.index)
			if ok then
				Sfx.play("buy")
				Hud.closePanel()
				Hud.openPanel("rebirth")
			end
		end)
		table.insert(plotRows, { info = info, status = status, action = action, row = cardRow })
	end

	return function()
		refreshRebirth()
		for _, entry in ipairs(plotRows) do
			local info = entry.info
			local taken = info.taken
			local owned = info.owned
			if info.current then
				entry.status.Text = "YOU ARE HERE"
				setButton(entry.action, "ACTIVE", P.PanelLight, P.Grey)
			elseif taken then
				entry.status.Text = (info.ownerName or "ANOTHER PLAYER") .. " IS ON THIS PLOT"
				setButton(entry.action, "TAKEN", P.PanelLight, P.Grey)
			elseif owned then
				entry.status.Text = "READY TO USE"
				setButton(entry.action, "MOVE", P.Teal, P.Ink)
			elseif (app.state.coins or 0) >= info.cost then
				entry.status.Text = "CAN UNLOCK NOW"
				setButton(entry.action, "UNLOCK", P.Gold, P.Ink)
			else
				entry.status.Text = "NEED " .. Util.formatNumber(info.cost) .. " COINS"
				setButton(entry.action, "LOCKED", P.PanelLight, P.Grey)
			end
		end
	end
end

local function buildQuests(parent: Instance)
	local state = app.state
	local daily = state.daily or {}

	-- One tap for every idle part on your plot. The server keeps the same
	-- checks as walking over them (owner, part cap, cooldown).
	local collectCard = Theme.panel({
		name = "Collect",
		size = UDim2.new(1, 0, 0, 84),
		parent = parent,
		color = P.InkSoft,
		stroke = P.Teal,
		layoutOrder = 1,
	})
	local collectButton = Theme.button({
		name = "CollectAll",
		text = "COLLECT ALL",
		size = UDim2.new(1, -20, 0, 56),
		position = UDim2.fromOffset(10, 14),
		color = P.Teal,
		textColor = P.Ink,
		textSize = 20,
		parent = collectCard,
	})
	collectButton.Activated:Connect(function()
		local ok, result = app.request("CollectAll")
		if ok then
			Sfx.play("collect")
			Hud.toast("COLLECT", (result and result.message) or "Parts collected.", "gold")
		end
	end)

	local card = Theme.panel({
		name = "Daily",
		size = UDim2.new(1, 0, 0, 152),
		parent = parent,
		color = P.InkSoft,
		stroke = P.Gold,
		layoutOrder = 2,
	})
	Theme.label({
		text = "DAILY REWARD",
		size = UDim2.new(1, -20, 0, 22),
		position = UDim2.fromOffset(10, 6),
		color = P.Gold,
		textSize = 18,
		parent = card,
	})
	local strip = Instance.new("Frame")
	strip.BackgroundTransparency = 1
	strip.Size = UDim2.new(1, -20, 0, 34)
	strip.Position = UDim2.fromOffset(10, 30)
	strip.Parent = card
	local stripLayout = Instance.new("UIListLayout")
	stripLayout.FillDirection = Enum.FillDirection.Horizontal
	stripLayout.Padding = UDim.new(0, 4)
	stripLayout.Parent = strip

	local dayBoxes = {}
	for day = 1, 7 do
		local box = Theme.panel({
			name = "Day" .. day,
			size = UDim2.new(1 / 7, -4, 1, 0),
			parent = strip,
			color = P.Panel,
			stroke = P.SteelDark,
			shadow = false,
		})
		Theme.label({
			text = tostring(day),
			size = UDim2.fromScale(1, 1),
			color = P.Grey,
			textSize = 16,
			align = Enum.TextXAlignment.Center,
			parent = box,
		})
		table.insert(dayBoxes, box)
	end

	local countdown = Theme.label({
		text = "",
		size = UDim2.new(1, -150, 0, 22),
		position = UDim2.fromOffset(10, 70),
		color = P.Grey,
		textSize = 14,
		textScaled = false,
		parent = card,
	})
	local claimButton = Theme.button({
		name = "ClaimDaily",
		text = "CLAIM",
					size = UDim2.fromOffset(124, 56),
			position = UDim2.new(1, -134, 0, 64),
		color = P.Gold,
		textColor = P.Ink,
		textSize = 18,
		parent = card,
	})
	Theme.label({
		text = "Come back each day. Seven days in a row gives the biggest reward.",
		size = UDim2.new(1, -20, 0, 34),
		position = UDim2.fromOffset(10, 112),
		color = P.Grey,
		textSize = 12,
		textScaled = false,
		wrap = true,
		parent = card,
	})

	claimButton.Activated:Connect(function()
		local ok = app.request("ClaimDaily")
		if ok then
			Sfx.play("claim")
			Hud.openPanel("quests")
		end
	end)

	sectionTitle(parent, "TODAY'S QUESTS", 3)

	local questRows = {}
	for index, quest in ipairs(state.quests and state.quests.list or {}) do
		local questCard = row(parent, 104, 4 + index, P.SteelDark)
		Theme.label({
			text = string.upper(quest.text),
			size = UDim2.new(1, -150, 0, 24),
			position = UDim2.fromOffset(10, 8),
			color = P.White,
			textSize = 17,
			parent = questCard,
		})
		local progressLabel = Theme.label({
			text = "",
			size = UDim2.new(1, -150, 0, 18),
			position = UDim2.fromOffset(10, 34),
			color = P.Teal,
			textSize = 13,
			textScaled = false,
			parent = questCard,
		})
		local bar, setBar = Theme.progress({
			size = UDim2.new(1, -150, 0, 14),
			position = UDim2.fromOffset(10, 58),
			parent = questCard,
			color = P.Teal,
		})
		local claim = Theme.button({
			name = "ClaimQuest",
			text = "CLAIM",
			size = UDim2.fromOffset(124, 56),
			position = UDim2.new(1, -132, 0, 10),
			color = P.Teal,
			textColor = P.Ink,
			textSize = 16,
			parent = questCard,
		})
		local reward = Theme.label({
			text = "+" .. Util.formatNumber(quest.reward or 0) .. " COINS",
			size = UDim2.new(1, -150, 0, 18),
			position = UDim2.fromOffset(10, 78),
			color = P.Gold,
			textSize = 13,
			textScaled = false,
			parent = questCard,
		})

		claim.Activated:Connect(function()
			local ok = app.request("ClaimQuest", quest.index)
			if ok then
				Sfx.play("claim")
				Hud.openPanel("quests")
			end
		end)

		table.insert(questRows, {
			index = quest.index,
			progress = progressLabel,
			setBar = setBar,
			claim = claim,
			reward = reward,
			quest = quest,
		})
		setBar((quest.progress or 0) / math.max(quest.target or 1, 1))
		progressLabel.Text = string.format("%d / %d", quest.progress or 0, quest.target or 1)
	end

	-- Contracts: short goals that stay until the player claims them.
	local contractList = app.state.contracts or {}
	local contractRows = {}
	sectionTitle(parent, "CONTRACTS", 9)
	for index, contract in ipairs(contractList) do
		local contractCard = row(parent, 84, 10 + index, P.SteelDark)
		local contractLabel = Theme.label({
			text = string.upper(contract.text or "CONTRACT"),
			size = UDim2.new(1, -150, 0, 22),
			position = UDim2.fromOffset(10, 6),
			color = P.White,
			textSize = 16,
			parent = contractCard,
		})
		local contractProgress = Theme.label({
			text = "",
			size = UDim2.new(1, -150, 0, 18),
			position = UDim2.fromOffset(10, 30),
			color = P.Teal,
			textSize = 13,
			textScaled = false,
			parent = contractCard,
		})
		local contractReward = Theme.label({
			text = "+" .. Util.formatNumber(contract.reward or 0) .. " COINS",
			size = UDim2.new(1, -150, 0, 18),
			position = UDim2.fromOffset(10, 52),
			color = P.Gold,
			textSize = 13,
			textScaled = false,
			parent = contractCard,
		})
		local contractClaim = Theme.button({
			name = "ClaimContract",
			text = "CLAIM",
			size = UDim2.fromOffset(124, 56),
			position = UDim2.new(1, -132, 0, 14),
			color = P.Gold,
			textColor = P.Ink,
			textSize = 16,
			parent = contractCard,
		})
		contractClaim.Activated:Connect(function()
			local ok = app.request("ClaimContract", contract.id)
			if ok then
				Sfx.play("claim")
				Hud.openPanel("quests")
			end
		end)
		table.insert(contractRows, {
			id = contract.id,
			label = contractLabel,
			progress = contractProgress,
			claim = contractClaim,
		})
	end

	return function()
		local info = app.state.daily or {}
		for day, box in ipairs(dayBoxes) do
			local active = day == (info.nextStreak or 1)
			local done = day < (info.nextStreak or 1)
			box.BackgroundColor3 = active and P.Gold or (done and P.Teal or P.Panel)
			local label = box:FindFirstChildOfClass("TextLabel")
			if label then
				label.TextColor3 = (active or done) and P.Ink or P.Grey
				label.Text = done and "X" or tostring(day)
			end
		end
		countdown.Text = info.canClaim and "Reward ready"
			or ("Next in " .. Util.formatClock(info.secondsUntilReset or 0))
		if info.canClaim then
			setButton(claimButton, "CLAIM +" .. Util.formatNumber(info.reward or 0), P.Gold, P.Ink)
		else
			setButton(claimButton, "CLAIMED", P.PanelLight, P.Grey)
		end

		for _, entry in ipairs(questRows) do
			local quest = entry.quest
			local current = quest
			for _, updated in ipairs(app.state.quests and app.state.quests.list or {}) do
				if updated.index == entry.index then
					current = updated
					break
				end
			end
			entry.progress.Text = string.format("%d / %d", current.progress or 0, current.target or 1)
			entry.setBar((current.progress or 0) / math.max(current.target or 1, 1))
			if current.claimed then
				setButton(entry.claim, "DONE", P.PanelLight, P.Grey)
				entry.setBar(1)
			elseif current.complete then
				setButton(entry.claim, "CLAIM", P.Teal, P.Ink)
			else
				setButton(entry.claim, "IN PROGRESS", P.PanelLight, P.Grey)
			end
		end

		local contracts = app.state.contracts or {}
		for _, entry in ipairs(contractRows) do
			local current = nil
			for _, item in ipairs(contracts) do
				if item.id == entry.id then
					current = item
					break
				end
			end
			if current then
				entry.progress.Text = string.format("%d / %d", current.have or 0, current.need or 1)
				if current.claimed then
					setButton(entry.claim, "DONE", P.PanelLight, P.Grey)
				elseif current.canClaim then
					setButton(entry.claim, "CLAIM", P.Gold, P.Ink)
				else
					setButton(entry.claim, "IN PROGRESS", P.PanelLight, P.Grey)
				end
			end
		end
	end
end

local function promptGamePass(passId: number)
	local ok, err = pcall(function()
		MarketplaceService:PromptGamePassPurchase(player, passId)
	end)
	if not ok then
		Hud.toast("SHOP", "Could not open the purchase window.", "info")
		warn("[PFT] PromptGamePassPurchase failed:", err)
	end
end

local function promptProduct(productId: number)
	local ok, err = pcall(function()
		MarketplaceService:PromptProductPurchase(player, productId)
	end)
	if not ok then
		Hud.toast("SHOP", "Could not open the purchase window.", "info")
		warn("[PFT] PromptProductPurchase failed:", err)
	end
end

local function buildSettings(parent: Instance)
	local buttonsRow = Theme.panel({
		name = "Links",
		size = UDim2.new(1, 0, 0, 132),
		parent = parent,
		color = P.InkSoft,
		stroke = P.SteelDark,
		layoutOrder = 1,
	})
	local linkNames = {
		{ "ACHIEVEMENTS", "achievements" },
		{ "TOP 50", "leaderboard" },
		{ "HELP", "help" },
	}
	for index, link in ipairs(linkNames) do
		local button = Theme.button({
			text = link[1],
			size = UDim2.new(1 / 3, -8, 1, -16),
			position = UDim2.new((index - 1) / 3, 5, 0, 8),
			color = P.Panel,
			textColor = P.White,
			textSize = 14,
			parent = buttonsRow,
			onActivate = function()
				Hud.openPanel(link[2])
			end,
		})
		button.Name = link[2]
	end

	-- The tutorial is stored per player, so it can be replayed on demand.
	local replay = Theme.button({
		name = "ReplayTutorial",
		text = "SHOW TUTORIAL AGAIN",
		size = UDim2.new(1, -10, 0, 56),
		position = UDim2.fromOffset(5, 72),
		color = P.Panel,
		textColor = P.White,
		textSize = 14,
		parent = buttonsRow,
	})
	replay.Activated:Connect(function()
		task.spawn(function()
			app.request("SetTutorialDone", false)
			local ok, Tutorial = pcall(require, script.Parent.Tutorial)
			if ok and type(Tutorial) == "table" and Tutorial.replay then
				Tutorial.replay()
			end
			Hud.closePanel()
		end)
	end)

	-- Sound on/off. The flag is saved on the profile, so it survives a rejoin.
	local soundCard = Theme.panel({
		name = "Sound",
		size = UDim2.new(1, 0, 0, 76),
		parent = parent,
		color = P.InkSoft,
		stroke = P.Teal,
		layoutOrder = 2,
	})
	Theme.label({
		text = "SOUND",
		size = UDim2.new(1, -150, 0, 24),
		position = UDim2.fromOffset(10, 10),
		color = P.Teal,
		textSize = 18,
		parent = soundCard,
	})
	Theme.label({
		text = "Quiet cues for buying, selling and rewards.",
		size = UDim2.new(1, -150, 0, 28),
		position = UDim2.fromOffset(10, 34),
		color = P.Grey,
		textSize = 12,
		textScaled = false,
		wrap = true,
		parent = soundCard,
	})
	local soundButton = Theme.button({
		name = "SoundToggle",
		text = "SOUND ON",
		size = UDim2.fromOffset(124, 56),
		position = UDim2.new(1, -132, 0, 10),
		color = P.Teal,
		textColor = P.Ink,
		textSize = 15,
		parent = soundCard,
	})
	local function mutedNow(): boolean
		return app.state.soundMuted == true
	end
	local function refreshSound()
		if mutedNow() then
			setButton(soundButton, "MUTED", P.PanelLight, P.Grey)
		else
			setButton(soundButton, "SOUND ON", P.Teal, P.Ink)
		end
	end
	soundButton.Activated:Connect(function()
		local nextMuted = not mutedNow()
		Sfx.setMuted(nextMuted)
		app.state.soundMuted = nextMuted
		refreshSound()
		if not nextMuted then
			Sfx.play("click")
		end
		app.request("SetSoundMuted", nextMuted)
	end)
	refreshSound()

	sectionTitle(parent, "PASSES", 3)
	local passInfo = {
		{ key = "DoubleCoins", name = "2X COINS", text = "Every sale gives double coins.", color = P.Gold },
		{ key = "AutoCollect", name = "AUTO-COLLECT", text = "Stray parts sell themselves every few seconds.", color = P.Teal },
		{ key = "VIP", name = "VIP", text = "+25% coins on every sale.", color = P.Orange },
	}
	local passRows = {}
	for index, info in ipairs(passInfo) do
		local passId = Config.Monetization.GamePasses[info.key] or 0
		local card = row(parent, 76, 4 + index, P.SteelDark)
		Theme.label({
			text = info.name,
			size = UDim2.new(1, -150, 0, 24),
			position = UDim2.fromOffset(10, 8),
			color = info.color,
			textSize = 18,
			parent = card,
		})
		Theme.label({
			text = info.text,
			size = UDim2.new(1, -150, 0, 32),
			position = UDim2.fromOffset(10, 32),
			color = P.Grey,
			textSize = 12,
			textScaled = false,
			wrap = true,
			parent = card,
		})
		local buy = Theme.button({
			name = "Pass",
			text = passId > 0 and "BUY" or "SOON",
			size = UDim2.fromOffset(124, 56),
			position = UDim2.new(1, -132, 0, 10),
			color = passId > 0 and P.Gold or P.PanelLight,
			textColor = passId > 0 and P.Ink or P.Grey,
			textSize = 16,
			parent = card,
		})
		buy.Activated:Connect(function()
			if passId <= 0 then
				Hud.toast("PASSES", "This pass is not for sale yet.", "info")
				return
			end
			promptGamePass(passId)
			Hud.toast("PASSES", "Finish the purchase. It can take up to a minute to activate.", "gold")
		end)
		table.insert(passRows, { key = info.key, button = buy, id = passId })
	end

	local productId = Config.Monetization.Products.CoinPack or 0
	local productCard = row(parent, 76, 8, P.SteelDark)
	Theme.label({
		text = "COIN PACK",
		size = UDim2.new(1, -150, 0, 24),
		position = UDim2.fromOffset(10, 8),
		color = P.Gold,
		textSize = 18,
		parent = productCard,
	})
	Theme.label({
		text = "+" .. Util.formatNumber(Config.Monetization.CoinPackAmount) .. " coins, one time.",
		size = UDim2.new(1, -150, 0, 32),
		position = UDim2.fromOffset(10, 32),
		color = P.Grey,
		textSize = 12,
		textScaled = false,
		wrap = true,
		parent = productCard,
	})
	local productButton = Theme.button({
		name = "Product",
		text = productId > 0 and "BUY" or "SOON",
					size = UDim2.fromOffset(124, 56),
			position = UDim2.new(1, -132, 0, 10),
			color = productId > 0 and P.Teal or P.PanelLight,
		textColor = productId > 0 and P.Ink or P.Grey,
		textSize = 16,
		parent = productCard,
	})
	productButton.Activated:Connect(function()
		if productId <= 0 then
			Hud.toast("COIN PACK", "The coin pack is not for sale yet.", "info")
			return
		end
		promptProduct(productId)
	end)

	sectionTitle(parent, "YOUR STATS", 9)
	local statValues = {}
	local stats = {
		{ "Parts sold", "partsSold", false },
		{ "Coins earned", "coinsEarned", true },
		{ "Machines placed", "machinesBought", false },
		{ "Upgrades bought", "upgradesBought", false },
		{ "Rebirths", "rebirths", false },
		{ "Play time", "playSeconds", "time" },
		{ "Achievements", "achievements", "achievements" },
	}
	for index, entry in ipairs(stats) do
		local card, valueLabel = statLabel(parent, entry[1], 9 + index)
		table.insert(statValues, { entry = entry, label = valueLabel })
	end

	local versionLabel = Theme.label({
		text = "PIXEL FACTORY TYCOON v" .. Config.Version,
		size = UDim2.new(1, 0, 0, 24),
		color = P.Grey,
		textSize = 12,
		textScaled = false,
		align = Enum.TextXAlignment.Center,
		layoutOrder = 30,
		parent = parent,
	})

	return function()
		refreshSound()
		for _, entry in ipairs(passRows) do
			local owned = app.state.passes and app.state.passes[entry.key]
			if owned then
				setButton(entry.button, "ACTIVE", P.Teal, P.Ink)
			elseif entry.id > 0 then
				setButton(entry.button, "BUY", P.Gold, P.Ink)
			else
				setButton(entry.button, "SOON", P.PanelLight, P.Grey)
			end
		end
		local statsState = app.state.stats or {}
		for _, entry in ipairs(statValues) do
			local key = entry.entry[2]
			local value = statsState[key] or 0
			if entry.entry[3] == "time" then
				entry.label.Text = Util.formatClock(value)
			elseif entry.entry[3] == "achievements" then
				entry.label.Text = (app.state.achievementCount or 0) .. " / " .. #Config.Achievements
			elseif entry.entry[3] then
				entry.label.Text = Util.formatNumber(value)
			else
				entry.label.Text = Util.formatNumber(value)
			end
		end
		if versionLabel then
			versionLabel.Text = "PIXEL FACTORY TYCOON v" .. (app.state.version or Config.Version)
		end
	end
end

local function buildLeaderboard(parent: Instance)
	if panelConnection then
		panelConnection:Disconnect()
		panelConnection = nil
	end
	Theme.label({
		text = "Top factories by rebirths, then coins. The server list is live; the global list updates every two minutes.",
		size = UDim2.new(1, 0, 0, 40),
		color = P.Grey,
		textSize = 13,
		textScaled = false,
		wrap = true,
		layoutOrder = 1,
		parent = parent,
	})

	sectionTitle(parent, "THIS SERVER", 2)
	local serverHolder = Theme.panel({
		name = "ServerHolder",
		size = UDim2.new(1, 0, 0, 60),
		parent = parent,
		color = P.Ink,
		stroke = P.SteelDark,
		shadow = false,
		layoutOrder = 3,
	})
	local serverLoading = Theme.label({
		text = "LOADING...",
		size = UDim2.fromScale(1, 1),
		color = P.Grey,
		textSize = 15,
		align = Enum.TextXAlignment.Center,
		parent = serverHolder,
	})

	local function renderServer(list: any)
		Theme.clear(serverHolder)
		if type(list) ~= "table" or #list == 0 then
			Theme.label({
				text = "No factories in this server yet.",
				size = UDim2.fromScale(1, 1),
				color = P.Grey,
				textSize = 15,
				align = Enum.TextXAlignment.Center,
				parent = serverHolder,
			})
			return
		end
		local count = math.min(#list, 5)
		serverHolder.Size = UDim2.new(1, 0, 0, count * 40 + 8)
		serverHolder.BackgroundTransparency = 1
		local stroke = serverHolder:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Transparency = 1
		end
		local layout = Instance.new("UIListLayout")
		layout.Padding = UDim.new(0, 3)
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Parent = serverHolder
		for index = 1, count do
			local entry = list[index]
			local rowFrame = Theme.panel({
				name = "ServerRank" .. index,
				size = UDim2.new(1, 0, 0, 37),
				parent = serverHolder,
				color = entry.userId == (player and player.UserId) and P.PanelLight or P.InkSoft,
				stroke = P.SteelDark,
				shadow = false,
				layoutOrder = index,
			})
			Theme.label({
				text = entry.name or "Player",
				size = UDim2.new(1, -150, 1, 0),
				position = UDim2.fromOffset(10, 0),
				color = P.White,
				textSize = 15,
				parent = rowFrame,
			})
			Theme.label({
				text = string.format("R%d  %s M", entry.rebirths or 0, Util.formatNumber(entry.machines or 0)),
				size = UDim2.new(1, -150, 1, 0),
				position = UDim2.fromOffset(10, 0),
				color = P.Teal,
				textSize = 14,
				align = Enum.TextXAlignment.Right,
				parent = rowFrame,
			})
		end
	end

	sectionTitle(parent, "GLOBAL TOP 50", 4)
	local listHolder = Theme.panel({
		name = "ListHolder",
		size = UDim2.new(1, 0, 0, 60),
		parent = parent,
		color = P.Ink,
		stroke = P.SteelDark,
		shadow = false,
		layoutOrder = 5,
	})
	local loading = Theme.label({
		text = "LOADING...",
		size = UDim2.fromScale(1, 1),
		color = P.Grey,
		textSize = 16,
		align = Enum.TextXAlignment.Center,
		parent = listHolder,
	})

	local function render(list: any)
		Theme.clear(listHolder)
		if type(list) ~= "table" or #list == 0 then
			local empty = Theme.label({
				text = "No scores yet. Be the first!",
				size = UDim2.fromScale(1, 1),
				color = P.Grey,
				textSize = 16,
				align = Enum.TextXAlignment.Center,
				parent = listHolder,
			})
			empty.Name = "Empty"
			return
		end

		local height = math.min(#list, 50) * 46 + 8
		listHolder.Size = UDim2.new(1, 0, 0, height)
		listHolder.BackgroundTransparency = 1
		local stroke = listHolder:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Transparency = 1
		end

		local layout = listHolder:FindFirstChildOfClass("UIListLayout")
		if not layout then
			layout = Instance.new("UIListLayout")
			layout.Padding = UDim.new(0, 3)
			layout.SortOrder = Enum.SortOrder.LayoutOrder
			layout.Parent = listHolder
		end

		for index, entry in ipairs(list) do
			if index > 50 then
				break
			end
			local isMe = player and entry.userId == player.UserId
			local rowFrame = Theme.panel({
				name = "Rank" .. index,
				size = UDim2.new(1, 0, 0, 43),
				parent = listHolder,
				color = isMe and P.PanelLight or P.InkSoft,
				stroke = isMe and P.Gold or P.SteelDark,
				shadow = false,
				layoutOrder = index,
			})
			local medalColor = P.Grey
			if index == 1 then
				medalColor = P.Gold
			elseif index == 2 then
				medalColor = P.SteelLight
			elseif index == 3 then
				medalColor = P.Orange
			end
			Theme.label({
				text = "#" .. index,
				size = UDim2.new(0, 48, 1, 0),
				color = medalColor,
				textSize = 18,
				align = Enum.TextXAlignment.Center,
				parent = rowFrame,
			})
			Theme.label({
				text = entry.name or "Player",
				size = UDim2.new(1, -230, 1, 0),
				position = UDim2.fromOffset(54, 0),
				color = isMe and P.Gold or P.White,
				textSize = 16,
				parent = rowFrame,
			})
			Theme.label({
				text = "R" .. (entry.rebirths or 0),
				size = UDim2.new(0, 48, 1, 0),
				position = UDim2.new(1, -176, 0, 0),
				color = P.Teal,
				textSize = 16,
				align = Enum.TextXAlignment.Center,
				parent = rowFrame,
			})
			Theme.label({
				text = Util.formatNumber(entry.coins or 0),
				size = UDim2.new(0, 118, 1, 0),
				position = UDim2.new(1, -124, 0, 0),
				color = P.Gold,
				textSize = 16,
				align = Enum.TextXAlignment.Right,
				parent = rowFrame,
			})
		end
	end

	render(app.leaderboard)
	if #(app.leaderboard or {}) == 0 then
		loading.Text = "LOADING..."
	end

	panelConnection = app.onLeaderboard:Connect(function(list)
		if currentPanel == "leaderboard" then
			render(list)
		end
	end)

	app.fetchLeaderboard()

	task.spawn(function()
		local remote = app.remotes and app.remotes.GetServerTop
		if not remote or not remote:IsA("RemoteFunction") then
			return
		end
		local ok, result = pcall(remote.InvokeServer, remote)
		if ok and type(result) == "table" and result.ok then
			renderServer(result.list)
		else
			serverLoading.Text = "Server list unavailable."
		end
	end)

	return function() end
end

local function buildAchievements(parent: Instance)
	local list = app.state.achievements or {}
	Theme.label({
		text = "12 achievements. Each one pays coins when you unlock it.",
		size = UDim2.new(1, 0, 0, 34),
		color = P.Grey,
		textSize = 13,
		textScaled = false,
		wrap = true,
		layoutOrder = 1,
		parent = parent,
	})
	for index, achievement in ipairs(list) do
		local card = row(parent, 86, 1 + index, achievement.unlocked and P.Gold or P.SteelDark)
		Theme.label({
			text = string.upper(achievement.name),
			size = UDim2.new(1, -120, 0, 22),
			position = UDim2.fromOffset(10, 6),
			color = achievement.unlocked and P.Gold or P.White,
			textSize = 18,
			parent = card,
		})
		Theme.label({
			text = achievement.text,
			size = UDim2.new(1, -120, 0, 20),
			position = UDim2.fromOffset(10, 28),
			color = P.Grey,
			textSize = 13,
			textScaled = false,
			parent = card,
		})
		Theme.label({
			text = achievement.unlocked and "UNLOCKED" or (Util.formatNumber(achievement.value) .. " / " .. Util.formatNumber(achievement.need)),
			size = UDim2.new(1, -120, 0, 18),
			position = UDim2.fromOffset(10, 50),
			color = achievement.unlocked and P.Teal or P.SteelLight,
			textSize = 12,
			textScaled = false,
			parent = card,
		})
		Theme.label({
			text = "+" .. Util.formatNumber(achievement.reward),
			size = UDim2.new(0, 104, 1, 0),
			position = UDim2.new(1, -114, 0, 0),
			color = P.Gold,
			textSize = 15,
			align = Enum.TextXAlignment.Center,
			parent = card,
		})
	end
	return function() end
end

local function buildHelp(parent: Instance)
	local lines = {
		{ "1. CLAIM A PLOT", "Step onto a plot pad and use the Claim prompt, or open REBIRTH and tap USE." },
		{ "2. PLACE MACHINES", "Open SHOP, tap BUY on a dropper, then tap a grid cell. Rotate with R or ROTATE." },
		{ "3. CONNECT THE LINE", "Put conveyors from the dropper to a seller. Parts give coins when they reach the seller." },
		{ "4. UPGRADE", "Tap any machine on your plot to open its upgrade card. Higher levels earn more." },
		{ "5. REBIRTH", "Spend coins on a rebirth for a permanent x1.5 coin bonus. Machines reset, plots stay." },
		{ "6. GO AWAY", "Your factory earns coins while you are offline. Up to 8 hours are paid on return." },
	}
	for index, entry in ipairs(lines) do
		local card = row(parent, 72, index, P.SteelDark)
		Theme.label({
			text = entry[1],
			size = UDim2.new(1, -20, 0, 22),
			position = UDim2.fromOffset(10, 6),
			color = P.Teal,
			textSize = 17,
			parent = card,
		})
		Theme.label({
			text = entry[2],
			size = UDim2.new(1, -20, 0, 36),
			position = UDim2.fromOffset(10, 28),
			color = P.White,
			textSize = 13,
			textScaled = false,
			wrap = true,
			valign = Enum.TextYAlignment.Top,
			parent = card,
		})
	end
	Theme.label({
		text = "CONTROLS: tap / click to build and select. R rotates. Esc closes. Gamepad: X rotates, A places, B closes, stick moves the build cursor.",
		size = UDim2.new(1, 0, 0, 64),
		color = P.Grey,
		textSize = 13,
		textScaled = false,
		wrap = true,
		layoutOrder = 20,
		parent = parent,
	})
	return function() end
end

buildPanel = {
	shop = buildShop,
	upgrades = buildUpgrades,
	rebirth = buildRebirth,
	quests = buildQuests,
	settings = buildSettings,
	leaderboard = buildLeaderboard,
	achievements = buildAchievements,
	help = buildHelp,
}

-- ---------------------------------------------------------------------------
-- Top bar + bottom bar
-- ---------------------------------------------------------------------------
local function buildTopBar()
	local topLeft = Instance.new("Frame")
	topLeft.Name = "TopLeft"
	topLeft.BackgroundTransparency = 1
	topLeft.Position = UDim2.fromOffset(8, 8)
	topLeft.Size = UDim2.fromOffset(0, 70)
	topLeft.AutomaticSize = Enum.AutomaticSize.X
	topLeft.Parent = root

	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.Padding = UDim.new(0, 6)
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.Parent = topLeft

	coinCard = Theme.panel({
		name = "Coins",
		size = UDim2.fromOffset(186, 62),
		parent = topLeft,
		color = P.Ink,
		stroke = P.Gold,
		layoutOrder = 1,
	})
	local coinIcon = Theme.panel({
		name = "CoinIcon",
		size = UDim2.fromOffset(30, 30),
		position = UDim2.fromOffset(9, 8),
		parent = coinCard,
		color = P.Gold,
		shadow = false,
		stroke = P.GoldDark,
	})
	Theme.label({
		text = "C",
		size = UDim2.fromScale(1, 1),
		color = P.Ink,
		textSize = 20,
		align = Enum.TextXAlignment.Center,
		parent = coinIcon,
	})
	coinValue = Theme.label({
		name = "CoinsValue",
		text = "0",
		size = UDim2.new(1, -50, 0, 28),
		position = UDim2.fromOffset(44, 4),
		color = P.Gold,
		textSize = 30,
		parent = coinCard,
	})
	coinSub = Theme.label({
		name = "CoinsSub",
		text = "0 / MIN",
		size = UDim2.new(1, -50, 0, 20),
		position = UDim2.fromOffset(44, 34),
		color = P.Grey,
		textSize = 13,
		textScaled = false,
		parent = coinCard,
	})

	multCard = Theme.panel({
		name = "Multiplier",
		size = UDim2.fromOffset(86, 62),
		parent = topLeft,
		color = P.Ink,
		stroke = P.Teal,
		layoutOrder = 2,
	})
	multValue = Theme.label({
		text = "x1.0",
		size = UDim2.new(1, 0, 0, 32),
		position = UDim2.fromOffset(0, 6),
		color = P.Teal,
		textSize = 24,
		align = Enum.TextXAlignment.Center,
		parent = multCard,
	})
	Theme.label({
		text = "BONUS",
		size = UDim2.new(1, 0, 0, 18),
		position = UDim2.fromOffset(0, 38),
		color = P.Grey,
		textSize = 11,
		textScaled = false,
		align = Enum.TextXAlignment.Center,
		parent = multCard,
	})

	rebirthCard = Theme.panel({
		name = "Rebirths",
		size = UDim2.fromOffset(76, 62),
		parent = topLeft,
		color = P.Ink,
		stroke = P.Orange,
		layoutOrder = 3,
	})
	rebirthValue = Theme.label({
		text = "R0",
		size = UDim2.new(1, 0, 0, 32),
		position = UDim2.fromOffset(0, 6),
		color = P.Orange,
		textSize = 22,
		align = Enum.TextXAlignment.Center,
		parent = rebirthCard,
	})
	Theme.label({
		text = "REBIRTH",
		size = UDim2.new(1, 0, 0, 18),
		position = UDim2.fromOffset(0, 38),
		color = P.Grey,
		textSize = 10,
		textScaled = false,
		align = Enum.TextXAlignment.Center,
		parent = rebirthCard,
	})

	plotLabel = Theme.label({
		name = "PlotName",
		text = "",
		size = UDim2.new(0, 260, 0, 18),
		position = UDim2.fromOffset(10, 76),
		color = P.SteelLight,
		textSize = 12,
		textScaled = false,
		parent = root,
	})

	topRight = Instance.new("Frame")
	topRight.Name = "TopRight"
	topRight.BackgroundTransparency = 1
	topRight.AnchorPoint = Vector2.new(1, 0)
	topRight.Position = UDim2.new(1, -8, 0, 8)
	topRight.Size = UDim2.fromOffset(0, 60)
	topRight.AutomaticSize = Enum.AutomaticSize.X
	topRight.Parent = root
	local rightLayout = Instance.new("UIListLayout")
	rightLayout.FillDirection = Enum.FillDirection.Horizontal
	rightLayout.Padding = UDim.new(0, 6)
	rightLayout.Parent = topRight

	local topButton = Theme.button({
		name = "Top",
		text = "TOP",
		size = UDim2.fromOffset(62, 56),
		color = P.Ink,
		textColor = P.Gold,
		textSize = 16,
		parent = topRight,
		layoutOrder = 1,
		onActivate = function()
			Hud.togglePanel("leaderboard")
		end,
	})
	Theme.stroke(topButton, P.Gold, 2)

	local achButton = Theme.button({
		name = "Achievements",
		text = "ACH",
		size = UDim2.fromOffset(62, 56),
		color = P.Ink,
		textColor = P.Teal,
		textSize = 16,
		parent = topRight,
		layoutOrder = 2,
		onActivate = function()
			Hud.togglePanel("achievements")
		end,
	})
	Theme.stroke(achButton, P.Teal, 2)

	local function relayout()
		local width = root.AbsoluteSize.X
		rebirthCard.Visible = width >= 700
		plotLabel.Visible = width >= 520
		achButton.Visible = width >= 560
	end
	relayout()
	root:GetPropertyChangedSignal("AbsoluteSize"):Connect(relayout)
end

local function buildBottomBar()
	bottomBar = Theme.panel({
		name = "BottomBar",
		size = UDim2.new(1, -16, 0, 78),
		position = UDim2.new(0.5, 0, 1, -8),
		anchorPoint = Vector2.new(0.5, 1),
		parent = root,
		color = P.Ink,
		stroke = P.GoldDark,
		shadow = true,
		zIndex = 10,
	})
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.Padding = UDim.new(0, 5)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.Parent = bottomBar

	for _, tab in ipairs(TAB_ORDER) do
		local button = Theme.button({
			name = tab.id,
			text = tab.label,
			size = UDim2.new(0.2, -6, 1, -16),
			color = P.Panel,
			textColor = P.Grey,
			textSize = 16,
			parent = bottomBar,
			onActivate = function()
				Hud.togglePanel(tab.id)
			end,
		})
		tabButtons[tab.id] = button
	end
	Hud.highlightTab(nil)
end

local function buildPanelShell()
	panel = Theme.panel({
		name = "Sheet",
		size = UDim2.new(0.96, 0, 0.55, 0),
		position = UDim2.new(0.5, 0, 1, -94),
		anchorPoint = Vector2.new(0.5, 1),
		parent = root,
		color = P.Ink,
		stroke = P.Gold,
		zIndex = 20,
		clips = true,
	})
	local constraint = Instance.new("UISizeConstraint")
	constraint.MaxSize = Vector2.new(620, 540)
	constraint.MinSize = Vector2.new(260, 240)
	constraint.Parent = panel

	panelTitle = Theme.label({
		name = "Title",
		text = "SHOP",
		size = UDim2.new(1, -70, 0, 44),
		position = UDim2.fromOffset(16, 6),
		color = P.Gold,
		textSize = 26,
		parent = panel,
	})

	panelClose = Theme.button({
		name = "Close",
		text = "X",
		size = UDim2.fromOffset(56, 56),
		position = UDim2.new(1, -64, 0, 6),
		color = P.Panel,
		textColor = P.White,
		textSize = 20,
		parent = panel,
		onActivate = function()
			Hud.closePanel()
		end,
	})

	local divider = Instance.new("Frame")
	divider.Name = "Divider"
	divider.Size = UDim2.new(1, -24, 0, 2)
	divider.Position = UDim2.fromOffset(12, 68)
	divider.BackgroundColor3 = P.GoldDark
	divider.BorderSizePixel = 0
	divider.ZIndex = 22
	divider.Parent = panel

	panelBody = Theme.scroller({
		name = "Body",
		size = UDim2.new(1, -8, 1, -80),
		position = UDim2.fromOffset(4, 76),
		parent = panel,
		gap = 8,
		zIndex = 21,
	})
	panel.Visible = false
end

local function buildBuildBar()
	buildBar = Theme.panel({
		name = "BuildBar",
		size = UDim2.new(0.96, 0, 0, 74),
		-- sits above the bottom bar so no tap target covers another one
		position = UDim2.new(0.5, 0, 1, -172),
		anchorPoint = Vector2.new(0.5, 1),
		parent = root,
		color = P.Ink,
		stroke = P.Teal,
		zIndex = 25,
		shadow = true,
	})
	buildText = Theme.label({
		text = "PLACE MACHINE",
		size = UDim2.new(1, -210, 1, -10),
		position = UDim2.fromOffset(12, 4),
		color = P.White,
		textSize = 18,
		parent = buildBar,
	})
	buildDir = Theme.label({
		text = "EAST",
		size = UDim2.fromOffset(90, 20),
		position = UDim2.fromOffset(12, 34),
		color = P.Teal,
		textSize = 13,
		textScaled = false,
		parent = buildBar,
	})
	local rotate = Theme.button({
		name = "Rotate",
		text = "ROTATE",
		size = UDim2.fromOffset(92, 56),
		position = UDim2.new(1, -196, 0, 9),
		color = P.Teal,
		textColor = P.Ink,
		textSize = 15,
		parent = buildBar,
		onActivate = function()
			if app then
				app.rotateBuild()
			end
		end,
	})
	local done = Theme.button({
		name = "Done",
		text = "DONE",
		size = UDim2.fromOffset(92, 56),
		position = UDim2.new(1, -98, 0, 9),
		color = P.PanelLight,
		textColor = P.White,
		textSize = 15,
		parent = buildBar,
		onActivate = function()
			if app then
				app.setBuildMode(nil)
			end
		end,
	})
	rotate.Name = "Rotate"
	done.Name = "Done"
	buildBar.Visible = false
end

local function buildToasts()
	toastStack = Instance.new("Frame")
	toastStack.Name = "Toasts"
	toastStack.BackgroundTransparency = 1
	toastStack.AnchorPoint = Vector2.new(0.5, 0)
	toastStack.Position = UDim2.new(0.5, 0, 0, 84)
	toastStack.Size = UDim2.new(0.92, 0, 0, 0)
	toastStack.AutomaticSize = Enum.AutomaticSize.Y
	toastStack.ZIndex = 40
	toastStack.Parent = root

	local constraint = Instance.new("UISizeConstraint")
	constraint.MaxSize = Vector2.new(520, 400)
	constraint.Parent = toastStack

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 5)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = toastStack
end

local function buildModal()
	modalLayer = Instance.new("Frame")
	modalLayer.Name = "ModalLayer"
	modalLayer.BackgroundColor3 = Color3.new(0, 0, 0)
	modalLayer.BackgroundTransparency = 0.45
	modalLayer.BorderSizePixel = 0
	modalLayer.Size = UDim2.fromScale(1, 1)
	modalLayer.Visible = false
	modalLayer.ZIndex = 50
	modalLayer.Parent = root

	local block = Instance.new("TextButton")
	block.Name = "Block"
	block.BackgroundTransparency = 1
	block.Size = UDim2.fromScale(1, 1)
	block.Text = ""
	block.ZIndex = 50
	block.Parent = modalLayer

	flash = Instance.new("Frame")
	flash.Name = "Flash"
	flash.BackgroundColor3 = P.Gold
	flash.BackgroundTransparency = 1
	flash.BorderSizePixel = 0
	flash.Size = UDim2.fromScale(1, 1)
	flash.ZIndex = 60
	flash.Parent = root
end

local function buildCelebrate()
	banner = Theme.panel({
		name = "Celebrate",
		size = UDim2.new(1, -40, 0, 62),
		position = UDim2.new(0.5, 0, 0, 92),
		anchorPoint = Vector2.new(0.5, 0),
		parent = root,
		color = P.Gold,
		stroke = P.Ink,
		zIndex = 52,
	})
	banner.Visible = false
	bannerTitle = Theme.label({
		name = "Title",
		text = "",
		size = UDim2.new(1, -20, 0, 32),
		position = UDim2.fromOffset(10, 5),
		color = P.Ink,
		textSize = 24,
		align = Enum.TextXAlignment.Center,
		parent = banner,
		zIndex = 53,
	})
	bannerSub = Theme.label({
		name = "Sub",
		text = "",
		size = UDim2.new(1, -20, 0, 20),
		position = UDim2.fromOffset(10, 35),
		color = P.Ink,
		textSize = 13,
		textScaled = false,
		align = Enum.TextXAlignment.Center,
		parent = banner,
		zIndex = 53,
	})
end

-- ---------------------------------------------------------------------------
-- Public
-- ---------------------------------------------------------------------------
function Hud.refresh()
	if not screenGui then
		return
	end
	local state = app.state or {}
	coinValue.Text = Util.formatNumber(math.floor(coinShown))
	coinSub.Text = "+" .. Util.formatNumber(math.floor(state.production or 0)) .. " / MIN"
	multValue.Text = "x" .. string.format("%.2f", state.multiplier or 1)
	rebirthValue.Text = "R" .. tostring(state.rebirths or 0)

	if app.plot and app.plot.tierName then
		local grid = app.plot.buildGrid or app.plot.grid
		local text = string.upper(app.plot.tierName) .. "  " .. grid .. "x" .. grid
		if not app.plot.isOwner then
			text = "WATCHING  " .. (app.plot.ownerName or "")
		end
		plotLabel.Text = text
	elseif plotLabel then
		plotLabel.Text = ""
	end

	if lastRebirths and (state.rebirths or 0) > lastRebirths then
		Hud.flash(P.Orange)
		Hud.celebrate(
			"REBIRTH " .. tostring(state.rebirths),
			"Permanent bonus x" .. string.format("%.2f", state.multiplier or 1),
			P.Orange
		)
		Sfx.play("rebirth")
	end
	lastRebirths = state.rebirths or 0

	-- A contract that just became ready gets one clear tick and a small banner.
	local contracts = state.contracts
	if type(contracts) == "table" then
		for _, contract in ipairs(contracts) do
			local id = contract.id
			if id then
				local ready = contract.canClaim == true and contract.claimed ~= true
				if ready and not contractReady[id] then
					contractReady[id] = true
					if contractSeen then
						Sfx.play("contract")
						Hud.celebrate("CONTRACT READY", contract.text or "Claim it in QUESTS", P.Gold)
					end
				elseif not ready and contract.claimed ~= true then
					contractReady[id] = nil
				end
			end
		end
		contractSeen = true
	end

	if panelRefresh and panel.Visible and os.clock() > panelRebuildAt then
		panelRebuildAt = os.clock() + 0.15
		local ok, err = pcall(panelRefresh)
		if not ok then
			warn("[PFT] Panel refresh error:", err)
		end
	end
end

function Hud.flash(color: Color3?)
	if not flash then
		return
	end
	flash.BackgroundColor3 = color or P.Gold
	flash.BackgroundTransparency = 0.6
	TweenService:Create(flash, TweenInfo.new(0.5), { BackgroundTransparency = 1 }):Play()
end

-- Screen point of the coin counter, used as the end of the coin fly.
local function coinScreenCenter(): Vector2
	if not coinValue then
		return Vector2.new(0, 0)
	end
	return coinValue.AbsolutePosition + coinValue.AbsoluteSize / 2
end

-- Gold flash on the coin counter when a flying coin lands.
local lastSaleClick = 0
local function coinFlash()
	if not coinCard then
		return
	end
	-- A very soft click, at most four per second, so selling never gets noisy.
	local now = os.clock()
	if now - lastSaleClick > 0.25 then
		lastSaleClick = now
		Sfx.play("click")
	end
	coinCard.BackgroundColor3 = P.Gold
	TweenService:Create(coinCard, TweenInfo.new(0.26, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		BackgroundColor3 = P.Ink,
	}):Play()
	Theme.pop(coinCard)
end

-- A small gold square flies from the machine to the coin counter.
-- The frames are pooled in Effects; this only throttles and converts the point.
local function flyCoin(worldPosition: Vector3)
	if not Workspace.CurrentCamera then
		return
	end
	local now = os.clock()
	if now - lastFlyAt < 0.1 then
		return
	end
	lastFlyAt = now

	local point, onScreen = Workspace.CurrentCamera:WorldToViewportPoint(worldPosition)
	if not onScreen then
		return
	end
	Effects.coinFly(Vector2.new(point.X, point.Y), coinScreenCenter())
end

function Hud.flyCoin(worldPosition: Vector3)
	flyCoin(worldPosition)
end

-- Buy feedback: a short pop on the coin card and a soft switch click.
-- The dust puff is spawned by PartView from the server's world point.
function Hud.popBuy()
	if coinCard then
		Theme.pop(coinCard)
	end
	Sfx.play("buy")
end

-- Short celebration banner, well under one second on screen.
function Hud.celebrate(title: string, sub: string, color: Color3?)
	if not banner then
		return
	end
	bannerToken += 1
	local token = bannerToken
	bannerTitle.Text = title
	bannerSub.Text = sub or ""
	banner.BackgroundColor3 = color or P.Gold
	banner.Visible = true
	banner.Size = UDim2.new(0.86, 0, 0, 62)
	TweenService:Create(banner, TweenInfo.new(0.16, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Size = UDim2.new(1, -40, 0, 62),
	}):Play()
	task.delay(0.82, function()
		if token ~= bannerToken then
			return
		end
		banner.Visible = false
	end)
end

-- Screen point of a bottom bar tab, used by the tutorial arrow.
function Hud.tabScreenPosition(id: string): Vector2?
	local button = tabButtons[id]
	if not button or not button.Visible then
		return nil
	end
	return button.AbsolutePosition + button.AbsoluteSize / 2
end

function Hud.coinScreenPosition(): Vector2
	return coinScreenCenter()
end

function Hud.init(appRef: any)
	app = appRef
	playerGui = player:WaitForChild("PlayerGui")

	-- The ScreenGui itself lives in StarterGui (PixelFactoryHUD.model.json), so
	-- Rojo puts it in the built place and Roblox copies it into PlayerGui.
	-- Reuse it when it is there; build one only as a fallback.
	local existing = playerGui:FindFirstChild("PixelFactoryHUD")
	if existing and existing:IsA("ScreenGui") then
		screenGui = existing
	else
		screenGui = Instance.new("ScreenGui")
		screenGui.Name = "PixelFactoryHUD"
		screenGui.Parent = playerGui
	end
	screenGui.ResetOnSpawn = false
	-- Keep the Roblox top bar out of the HUD, and clip to the device safe area
	-- so the phone home bar and rounded corners never cover a button.
	screenGui.IgnoreGuiInset = false
	pcall(function()
		screenGui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
		screenGui.ClipToDeviceSafeArea = true
	end)
	screenGui.DisplayOrder = 20
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling


	root = Instance.new("Frame")
	root.Name = "Root"
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.Parent = screenGui

	-- The ScreenGui keeps Roblox's top bar inset (IgnoreGuiInset = false), but
	-- on a phone its content origin sits above the screen by the inset, so a
	-- child at y = 0 lands at y = -58. Add the inset back exactly once, here.
	-- Every other part of the HUD is positioned inside Root.
	local insetY = 0
	pcall(function()
		insetY = GuiService:GetGuiInset().Y
	end)
	root.Position = UDim2.fromOffset(0, math.max(0, insetY))

	flyLayer = Instance.new("Frame")
	flyLayer.Name = "FlyLayer"
	flyLayer.BackgroundTransparency = 1
	flyLayer.Size = UDim2.fromScale(1, 1)
	flyLayer.ZIndex = 30
	flyLayer.Parent = root

	-- Pooled coin flights and dust live in Effects and ride one shared tick.
	Effects.init(flyLayer)
	Effects.onCoinArrive = coinFlash

	safePart("toasts", buildToasts)
	safePart("top bar", buildTopBar)
	safePart("bottom bar", buildBottomBar)
	safePart("panel shell", buildPanelShell)
	safePart("build bar", buildBuildBar)
	safePart("modal", buildModal)
	safePart("celebrate", buildCelebrate)

	Effects.step(function(delta)
		local target = (app.state and app.state.coins) or 0
		coinShown += (target - coinShown) * math.min(1, delta * 9)
		if math.abs(target - coinShown) < 0.5 then
			coinShown = target
		end
		if coinValue then
			coinValue.Text = Util.formatNumber(math.floor(coinShown))
		end
	end)

	Hud.refresh()
end

return Hud
