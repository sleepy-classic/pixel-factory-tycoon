--[[
	Theme
	-----
	Pixel-art UI kit: flat ink panels, gold strokes, hard shadows, Arcade text,
	large touch targets. Every control is a plain Frame/TextButton with no images.
]]

local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.PixelFactoryTycoon.Config)
local P = Config.Palette

local Theme = {}

Theme.P = P
Theme.font = Enum.Font.Arcade

local function tween(gui: Instance, info: TweenInfo, goals: { [string]: any })
	local t = TweenService:Create(gui, info, goals)
	t:Play()
	return t
end

Theme.tween = tween

function Theme.stroke(gui: GuiObject, color: Color3?, thickness: number?)
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = color or P.Ink
	stroke.Thickness = thickness or 2
	stroke.LineJoinMode = Enum.LineJoinMode.Miter
	stroke.Parent = gui
	return stroke
end

function Theme.padding(gui: GuiObject, all: number?, top: number?, bottom: number?, left: number?, right: number?)
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, top or all or 0)
	pad.PaddingBottom = UDim.new(0, bottom or all or 0)
	pad.PaddingLeft = UDim.new(0, left or all or 0)
	pad.PaddingRight = UDim.new(0, right or all or 0)
	pad.Parent = gui
	return pad
end

-- A flat panel with a hard drop shadow and a bright border.
-- props: name, size, position, anchorPoint, color, stroke, strokeWidth,
--        transparency, zIndex, shadow, parent
function Theme.panel(props: { [string]: any }): Frame
	local parent = props.parent
	local frame = Instance.new("Frame")
	frame.Name = props.name or "Panel"
	frame.Size = props.size or UDim2.fromOffset(200, 100)
	frame.Position = props.position or UDim2.fromOffset(0, 0)
	frame.AnchorPoint = props.anchorPoint or Vector2.new(0, 0)
	frame.BackgroundColor3 = props.color or P.InkSoft
	frame.BackgroundTransparency = props.transparency or 0
	frame.BorderSizePixel = 0
	frame.ClipsDescendants = props.clips == true
	frame.ZIndex = props.zIndex or 2
	if props.layoutOrder then
		frame.LayoutOrder = props.layoutOrder
	end

	-- Pixel UI uses hard borders, not soft shadows. A child shadow would be
	-- drawn over the panel background under Sibling z-index, so keep it clean.
	Theme.stroke(frame, props.stroke or P.Gold, props.strokeWidth or 2)
	frame.Parent = parent
	return frame
end

-- props: text, size, position, color, textSize, align, font, parent, zIndex, transparency, wrap
function Theme.label(props: { [string]: any }): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = props.name or "Label"
	label.BackgroundTransparency = 1
	label.Size = props.size or UDim2.fromScale(1, 1)
	label.Position = props.position or UDim2.fromOffset(0, 0)
	label.AnchorPoint = props.anchorPoint or Vector2.new(0, 0)
	label.Font = props.font or Theme.font
	label.Text = props.text or ""
	label.TextColor3 = props.color or P.White
	label.TextTransparency = props.transparency or 0
	label.TextXAlignment = props.align or Enum.TextXAlignment.Left
	label.TextYAlignment = props.valign or Enum.TextYAlignment.Center
	label.TextWrapped = props.wrap == true
	if props.zIndex then
		label.ZIndex = props.zIndex
	elseif props.parent and props.parent:IsA("GuiObject") then
		label.ZIndex = props.parent.ZIndex + 1
	else
		label.ZIndex = 3
	end
	if props.rotation then
		label.Rotation = props.rotation
	end

	if props.textScaled == false then
		label.TextSize = props.textSize or 18
		label.TextScaled = false
	else
		label.TextScaled = true
		local constraint = Instance.new("UITextSizeConstraint")
		constraint.MaxTextSize = props.textSize or 24
		constraint.MinTextSize = 8
		constraint.Parent = label
	end

	label.Parent = props.parent
	return label
end

-- Large touch target button. props: text, size, position, color, textColor,
-- stroke, textSize, anchorPoint, zIndex, layoutOrder, onActivate, parent, name
function Theme.button(props: { [string]: any }): TextButton
	local button = Instance.new("TextButton")
	button.Name = props.name or "Button"
	button.Size = props.size or UDim2.fromOffset(120, 48)
	button.Position = props.position or UDim2.fromOffset(0, 0)
	button.AnchorPoint = props.anchorPoint or Vector2.new(0, 0)
	button.BackgroundColor3 = props.color or P.Gold
	button.BorderSizePixel = 0
	button.AutoButtonColor = false
	button.Selectable = true
	button.Text = ""
	button.ZIndex = props.zIndex or 4
	if props.layoutOrder then
		button.LayoutOrder = props.layoutOrder
	end

	Theme.stroke(button, props.stroke or P.Ink, 2)

	local label = Theme.label({
		name = "Text",
		text = props.text or "",
		size = UDim2.fromScale(1, 1),
		color = props.textColor or P.Ink,
		textSize = props.textSize or 22,
		align = Enum.TextXAlignment.Center,
		parent = button,
		zIndex = button.ZIndex + 1,
		wrap = false,
	})
	label.Size = UDim2.new(1, -10, 1, -6)

	-- keep the label from eating clicks
	label.Active = false

	if props.onActivate then
		button.Activated:Connect(function()
			props.onActivate(button)
		end)
	end

	-- gold pressed state: darker fill and a 2 px push down, the classic arcade feel
	local baseColor = props.color or P.Gold
	local pressedColor = baseColor:Lerp(P.Ink, 0.3)
	local basePosition = button.Position
	local function press()
		button.Position = basePosition + UDim2.fromOffset(0, 2)
		button.BackgroundColor3 = pressedColor
	end
	local function release()
		button.Position = basePosition
		button.BackgroundColor3 = baseColor
	end
	button.MouseButton1Down:Connect(press)
	button.MouseButton1Up:Connect(release)
	button.MouseLeave:Connect(release)

	button.Parent = props.parent
	return button
end

-- Progress bar with a chunky pixel fill. Returns the frame and a setter.
function Theme.progress(props: { [string]: any }): (Frame, (number) -> ())
	local parent = props.parent
	local root = Instance.new("Frame")
	root.Name = props.name or "Progress"
	root.Size = props.size or UDim2.new(1, 0, 0, 16)
	root.Position = props.position or UDim2.fromOffset(0, 0)
	root.BackgroundColor3 = P.Ink
	root.BorderSizePixel = 0
	root.ZIndex = props.zIndex or 4
	root.Parent = parent
	Theme.stroke(root, P.Ink, 2)

	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(0, 1)
	fill.BackgroundColor3 = props.color or P.Gold
	fill.BorderSizePixel = 0
	fill.ZIndex = root.ZIndex + 1
	fill.Parent = root

	local setter = function(alpha: number)
		alpha = math.clamp(alpha, 0, 1)
		tween(fill, TweenInfo.new(0.18, Enum.EasingStyle.Quad), { Size = UDim2.fromScale(alpha, 1) })
	end
	return root, setter
end

-- Vertical scroll area with a list layout and a small pixel scrollbar.
function Theme.scroller(props: { [string]: any }): ScrollingFrame
	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = props.name or "Scroller"
	scroll.Size = props.size or UDim2.fromScale(1, 1)
	scroll.Position = props.position or UDim2.fromOffset(0, 0)
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.ScrollBarThickness = 7
	scroll.ScrollBarImageColor3 = P.GoldDark
	scroll.CanvasSize = UDim2.fromOffset(0, 0)
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.ScrollingDirection = Enum.ScrollingDirection.Y
	scroll.ZIndex = props.zIndex or 3

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, props.gap or 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = scroll

	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 6)
	pad.PaddingRight = UDim.new(0, 6)
	pad.PaddingTop = UDim.new(0, 4)
	pad.PaddingBottom = UDim.new(0, 8)
	pad.Parent = scroll

	scroll.Parent = props.parent
	return scroll
end

-- Short squish used when a machine is bought. Under 0.3 s total.
function Theme.pop(gui: GuiObject)
	local base = gui.Size
	local grow = UDim2.new(base.X.Scale, base.X.Offset + 10, base.Y.Scale, base.Y.Offset + 6)
	local up = TweenService:Create(gui, TweenInfo.new(0.11, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Size = grow })
	up:Play()
	up.Completed:Connect(function()
		tween(gui, TweenInfo.new(0.13, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = base })
	end)
end

function Theme.clear(parent: Instance)
	for _, child in ipairs(parent:GetChildren()) do
		if not child:IsA("UIListLayout") and not child:IsA("UIPadding") and not child:IsA("UIGridLayout") then
			child:Destroy()
		end
	end
end

return Theme
