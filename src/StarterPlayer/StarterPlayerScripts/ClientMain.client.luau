--[[
	ClientMain
	----------
	The single LocalScript entry point. It starts the client controller, which
	builds the HUD and the part renderer.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local appModule = ReplicatedStorage:WaitForChild("PixelFactoryTycoon"):WaitForChild("Client"):WaitForChild("App")
local App = require(appModule)

App.init()
