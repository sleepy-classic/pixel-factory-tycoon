--[[
	Signal
	------
	Tiny event object used inside the client so the HUD, plot view and part
	renderer can listen to state changes without touching each other.
]]

local Signal = {}
Signal.__index = Signal

function Signal.new()
	return setmetatable({ handlers = {} }, Signal)
end

function Signal:Connect(fn: (...any) -> ())
	local handlers = self.handlers
	table.insert(handlers, fn)
	local connected = true
	return {
		Disconnect = function()
			if not connected then
				return
			end
			connected = false
			for index, handler in ipairs(handlers) do
				if handler == fn then
					table.remove(handlers, index)
					break
				end
			end
		end,
	}
end

function Signal:Fire(...)
	local snapshot = table.clone(self.handlers)
	for _, fn in ipairs(snapshot) do
		local ok, err = pcall(fn, ...)
		if not ok then
			warn("[PFT] UI handler error:", err)
		end
	end
end

return Signal
