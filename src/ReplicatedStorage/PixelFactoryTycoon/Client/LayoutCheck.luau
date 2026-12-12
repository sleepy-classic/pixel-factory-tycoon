--[[
	LayoutCheck
	-----------
	Client side proof that the HUD fits the real screen and that it exists.

	It waits for a real viewport (both sides above 100) and for the HUD
	ScreenGui under PlayerGui with at least one visible child, up to 15 s. Then,
	about 3 s after join, it prints:

	  [PFT Layout] ScreenGui "PixelFactoryHUD" parent PlayerGui, 41 children
	  [PFT Layout] skipped 12 scrolling, 4 overlay
	  [PFT Layout] PASS: 57 objects inside 392x739

	or, when fewer than 10 objects are on screen:

	  [PFT Layout] FAIL: only 0 objects - HUD missing or not built

	It also fails per object that is more than 2 px outside its ScreenGui, and
	per overlapping pair of buttons. It runs again on viewport change, once per
	viewport. If the HUD never appears:

	  [PFT Layout] HUD not found: Players.LocalPlayer.PlayerGui.PixelFactoryHUD
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local LayoutCheck = {}

local HUD_NAME = "PixelFactoryHUD"
local MIN_OBJECTS = 10
local MAX_WAIT = 15

-- Only the screens this game creates. Roblox's own Chat, BubbleChat, Freecam
-- and similar ScreenGuis are not ours and are never reported.
local LOCAL_SCREENS = {
	PixelFactoryHUD = true,
	PixelFactoryTutorial = true,
}

local SKIP_NAMES = {
	ModalLayer = true,
	Flash = true,
	FlyLayer = true,
	CoinFly = true,
	TutorialOverlay = true,
	TutorialArrow = true,
	Block = true,
	ToastScrim = true,
}

local lastReported: Vector2? = nil

local function viewportReady(): (boolean, Vector2)
	local camera = Workspace.CurrentCamera
	if not camera then
		return false, Vector2.new(0, 0)
	end
	local viewport = camera.ViewportSize
	return viewport.X > 100 and viewport.Y > 100, viewport
end

local function insideScroller(object: GuiObject): boolean
	local node = object.Parent
	while node and node ~= game do
		if node:IsA("ScrollingFrame") then
			return true
		end
		node = node.Parent
	end
	return false
end

local function insideSkipped(object: GuiObject): boolean
	local node = object.Parent
	while node and node ~= game do
		if SKIP_NAMES[node.Name] then
			return true
		end
		node = node.Parent
	end
	return false
end

-- Pure verdict, so the rule can be tested without Roblox.
-- Any problem makes it FAIL, even when the object count is healthy.
function LayoutCheck.verdict(count: number, width: number, height: number, problems: number?): string
	if count < MIN_OBJECTS then
		return string.format("[PFT Layout] FAIL: only %d objects - HUD missing or not built", count)
	end
	if (problems or 0) > 0 then
		return string.format("[PFT Layout] FAIL: %d problems inside %dx%d", problems, width, height)
	end
	return string.format("[PFT Layout] PASS: %d objects inside %dx%d", count, width, height)
end

local function checkScreen(gui: ScreenGui): (number, { string }, number, number)
	local bounds = gui.AbsoluteSize
	local objects = {}
	local scrolling, overlay = 0, 0

	for _, descendant in ipairs(gui:GetDescendants()) do
		if descendant:IsA("GuiObject") and descendant.Visible and not SKIP_NAMES[descendant.Name] then
			local size = descendant.AbsoluteSize
			if size.X > 0 and size.Y > 0 then
				if insideScroller(descendant) then
					scrolling += 1
				elseif insideSkipped(descendant) then
					overlay += 1
				else
					table.insert(objects, descendant)
				end
			end
		elseif descendant:IsA("GuiObject") and not descendant.Visible then
			overlay += 1
		end
	end

	local problems = {}
	for _, object in ipairs(objects) do
		local pos = object.AbsolutePosition
		local size = object.AbsoluteSize
		if
			pos.X < -2
			or pos.Y < -2
			or pos.X + size.X > bounds.X + 2
			or pos.Y + size.Y > bounds.Y + 2
		then
			table.insert(
				problems,
				string.format(
					"off-screen %s at %.0f,%.0f size %.0fx%.0f (screen %.0fx%.0f)",
					object:GetFullName(),
					pos.X,
					pos.Y,
					size.X,
					size.Y,
					bounds.X,
					bounds.Y
				)
			)
		end
	end

	local buttons = {}
	for _, object in ipairs(objects) do
		if object:IsA("GuiButton") then
			table.insert(buttons, object)
		end
	end
	local reported = 0
	for i = 1, #buttons do
		local a = buttons[i]
		local ap, as = a.AbsolutePosition, a.AbsoluteSize
		for j = i + 1, #buttons do
			local b = buttons[j]
			local bp, bs = b.AbsolutePosition, b.AbsoluteSize
			local overlapX = math.min(ap.X + as.X, bp.X + bs.X) - math.max(ap.X, bp.X)
			local overlapY = math.min(ap.Y + as.Y, bp.Y + bs.Y) - math.max(ap.Y, bp.Y)
			if a ~= b and overlapX > 4 and overlapY > 4 and reported < 8 then
				reported += 1
				table.insert(problems, string.format("overlap %s and %s", a:GetFullName(), b:GetFullName()))
			end
		end
	end

	local childCount = #gui:GetChildren()
	print(string.format('[PFT Layout] ScreenGui "%s" parent %s, %d children', gui.Name, tostring(gui.Parent and gui.Parent.Name), childCount))
	print(string.format("[PFT Layout] skipped %d scrolling, %d overlay", scrolling, overlay))
	return #objects, problems, scrolling, overlay
end

local function playerGui(): PlayerGui?
	local player = Players.LocalPlayer
	if not player then
		return nil
	end
	local gui = player:FindFirstChildOfClass("PlayerGui")
	if gui then
		return gui
	end
	local ok, found = pcall(function()
		return player:WaitForChild("PlayerGui", 2)
	end)
	return ok and found or nil
end

local function hudReady(gui: PlayerGui?): boolean
	if not gui then
		return false
	end
	local hud = gui:FindFirstChild(HUD_NAME)
	if not hud or not hud:IsA("ScreenGui") or not hud.Enabled then
		return false
	end
	local visible = 0
	for _, descendant in ipairs(hud:GetDescendants()) do
		if descendant:IsA("GuiObject") and descendant.Visible then
			visible += 1
			if visible > 0 then
				return true
			end
		end
	end
	return visible > 0
end

function LayoutCheck.run(reason: string?, force: boolean?): boolean
	local ready, viewport = viewportReady()
	if not ready then
		print("[PFT Layout] SKIP: no real viewport yet")
		return false
	end

	local gui = playerGui()
	if not gui then
		print("[PFT Layout] HUD not found: Players.LocalPlayer.PlayerGui")
		return false
	end

	local hud = gui:FindFirstChild(HUD_NAME)
	if not (hud and hud:IsA("ScreenGui")) then
		print("[PFT Layout] HUD not found: Players.LocalPlayer.PlayerGui." .. HUD_NAME)
		return false
	end

	if not force and lastReported and math.abs(lastReported.X - viewport.X) < 1 and math.abs(lastReported.Y - viewport.Y) < 1 then
		return true
	end
	lastReported = viewport

	print(string.format("[PFT Layout] run (%s)", reason or "check"))
	local checked = 0
	local problems = {}
	for _, screen in ipairs(gui:GetChildren()) do
		if screen:IsA("ScreenGui") and screen.Enabled and LOCAL_SCREENS[screen.Name] then
			local count, found = checkScreen(screen)
			checked += count
			for _, line in ipairs(found) do
				table.insert(problems, line)
			end
		end
	end

	for _, line in ipairs(problems) do
		print("[PFT Layout]   " .. line)
	end
	print(LayoutCheck.verdict(checked, viewport.X, viewport.Y, #problems))
	return #problems == 0 and checked >= MIN_OBJECTS
end

function LayoutCheck.init()
	-- Wait for a real viewport and a built HUD.
	task.spawn(function()
		local deadline = os.clock() + MAX_WAIT
		while os.clock() < deadline do
			local ready = viewportReady()
			if ready and hudReady(playerGui()) then
				task.wait(3)
				LayoutCheck.run("join", true)
				return
			end
			task.wait(0.25)
		end
		print("[PFT Layout] HUD not found: Players.LocalPlayer.PlayerGui." .. HUD_NAME)
	end)

	-- One report per viewport. The first real viewport is reported by the join
	-- run above, so the first frame only records it.
	local lastViewport: Vector2? = nil
	local pending = 0
	RunService.RenderStepped:Connect(function()
		local ready, viewport = viewportReady()
		if not ready then
			return
		end
		if not lastViewport then
			lastViewport = viewport
			return
		end
		if math.abs(viewport.X - lastViewport.X) < 1 and math.abs(viewport.Y - lastViewport.Y) < 1 then
			return
		end
		lastViewport = viewport
		pending += 1
		local token = pending
		task.delay(0.6, function()
			if token == pending then
				LayoutCheck.run("viewport change", false)
			end
		end)
	end)
end

return LayoutCheck
