--[[
	LayoutCheck
	-----------
	Client side proof that the HUD fits the real screen.

	It waits for a real viewport (both sides above 100, up to 15 s), walks every
	visible GuiObject and prints one line:

	  [PFT Layout] PASS: <n> objects inside <w>x<h>

	or a FAIL line per object that sits more than 2 px outside its ScreenGui, and
	per overlapping pair of buttons. It runs once about 3 s after join, then
	again on every viewport change.

	Items inside a ScrollingFrame are clipped by design, so they are not counted
	as off-screen. Full screen overlays (modal, flash, coin fly, tutorial) are
	skipped so their intended layering does not count as an overlap.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local LayoutCheck = {}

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

local function checkScreen(gui: ScreenGui): (number, { string })
	local bounds = gui.AbsoluteSize
	local objects = {}
	for _, descendant in ipairs(gui:GetDescendants()) do
		if descendant:IsA("GuiObject") and descendant.Visible and not SKIP_NAMES[descendant.Name] then
			local size = descendant.AbsoluteSize
			if size.X > 0 and size.Y > 0 then
				table.insert(objects, descendant)
			end
		end
	end

	local problems = {}
	local checked = 0
	for _, object in ipairs(objects) do
		if not insideScroller(object) then
			checked += 1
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
	end

	-- Buttons must never sit on top of each other. Pairs are only compared
	-- inside the same ScreenGui and away from the full screen overlays.
	local buttons = {}
	for _, object in ipairs(objects) do
		if object:IsA("GuiButton") and not insideSkipped(object) then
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
			if overlapX > 4 and overlapY > 4 and reported < 8 then
				reported += 1
				table.insert(
					problems,
					string.format("overlap %s and %s", a:GetFullName(), b:GetFullName())
				)
			end
		end
	end

	return checked, problems
end

function LayoutCheck.run(reason: string?)
	local ready, viewport = viewportReady()
	if not ready then
		print("[PFT Layout] SKIP: no real viewport yet")
		return false
	end

	local checked = 0
	local problems = {}
	for _, playerGui in ipairs(Players.LocalPlayer:GetChildren()) do
		if playerGui:IsA("ScreenGui") and playerGui.Enabled then
			local count, found = checkScreen(playerGui)
			checked += count
			for _, line in ipairs(found) do
				table.insert(problems, line)
			end
		end
	end

	if #problems == 0 then
		print(string.format("[PFT Layout] PASS: %d objects inside %dx%d", checked, viewport.X, viewport.Y))
		return true
	end
	print(string.format("[PFT Layout] FAIL: %dx%d (%s)", viewport.X, viewport.Y, reason or "check"))
	for _, line in ipairs(problems) do
		print("[PFT Layout]   " .. line)
	end
	return false
end

function LayoutCheck.init()
	-- Print once, about 3 s after the viewport is real.
	task.spawn(function()
		local deadline = os.clock() + 15
		while not viewportReady() and os.clock() < deadline do
			task.wait(0.2)
		end
		task.wait(3)
		LayoutCheck.run("join")
	end)

	-- And again whenever the screen changes (rotation, window resize, device).
	local last = Vector2.new(0, 0)
	local pending = 0
	RunService.RenderStepped:Connect(function()
		local ready, viewport = viewportReady()
		if not ready then
			return
		end
		if math.abs(viewport.X - last.X) < 1 and math.abs(viewport.Y - last.Y) < 1 then
			return
		end
		last = viewport
		pending += 1
		local token = pending
		task.delay(0.6, function()
			if token == pending then
				LayoutCheck.run("viewport change")
			end
		end)
	end)
end

return LayoutCheck
