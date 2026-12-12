--[[
	Util
	----
	Small helpers shared by server and client:
	number formatting, safe printing, table helpers and a token bucket rate limiter.
]]

local Util = {}

local SUFFIXES = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }

-- 1234567 -> "1.23M"
function Util.formatNumber(value: number): string
	if value ~= value then
		return "0"
	end
	if value < 0 then
		return "-" .. Util.formatNumber(-value)
	end
	if value < 1000 then
		if value % 1 == 0 then
			return tostring(math.floor(value))
		end
		return string.format("%.1f", value)
	end
	local tier = math.floor(math.log(value, 1000))
	tier = math.clamp(tier, 1, #SUFFIXES - 1)
	local scaled = value / (1000 ^ tier)
	if scaled >= 100 then
		return string.format("%d%s", math.floor(scaled), SUFFIXES[tier + 1])
	elseif scaled >= 10 then
		return string.format("%.1f%s", scaled, SUFFIXES[tier + 1])
	end
	return string.format("%.2f%s", scaled, SUFFIXES[tier + 1])
end

-- "1:05" style time for daily / offline messages.
function Util.formatClock(seconds: number): string
	seconds = math.max(0, math.floor(seconds))
	local h = math.floor(seconds / 3600)
	local m = math.floor((seconds % 3600) / 60)
	local s = seconds % 60
	if h > 0 then
		return string.format("%dh %dm", h, m)
	elseif m > 0 then
		return string.format("%dm %ds", m, s)
	end
	return string.format("%ds", s)
end

function Util.dayIndex(timestamp: number?): number
	return math.floor((timestamp or os.time()) / 86400)
end

function Util.deepCopy(source: any): any
	if type(source) ~= "table" then
		return source
	end
	local copy = {}
	for key, value in pairs(source) do
		copy[key] = Util.deepCopy(value)
	end
	return copy
end

function Util.countKeys(dict: { [any]: any }): number
	local count = 0
	for _ in pairs(dict) do
		count += 1
	end
	return count
end

function Util.safeSpawn(fn: (...any) -> (), ...)
	local thread = coroutine.create(fn)
	local ok, err = coroutine.resume(thread, ...)
	if not ok then
		warn("[PFT] task error:", err)
	end
end

-- Retries fn up to attempts times with a growing delay. Returns ok, result.
function Util.retry(attempts: number, delay: number, fn: (attempt: number) -> (boolean, any)): (boolean, any)
	local lastResult: any = nil
	for attempt = 1, attempts do
		local ok, result = fn(attempt)
		if ok then
			return true, result
		end
		lastResult = result
		if attempt < attempts then
			task.wait(delay * attempt)
		end
	end
	return false, lastResult
end

--[[
	RateLimiter
	Per player, per action token buckets. Never trust the client:
	the server owns the only limiter instances.
]]
local RateLimiter = {}
RateLimiter.__index = RateLimiter

function Util.newRateLimiter(config: { [string]: { max: number, window: number } })
	return setmetatable({ config = config, buckets = {} }, RateLimiter)
end

function RateLimiter:allow(userId: number, action: string): boolean
	local config = self.config[action]
	if not config then
		return true
	end
	local playerBuckets = self.buckets[userId]
	if not playerBuckets then
		playerBuckets = {}
		self.buckets[userId] = playerBuckets
	end
	local bucket = playerBuckets[action]
	local now = os.clock()
	if not bucket then
		bucket = { count = 0, reset = now + config.window }
		playerBuckets[action] = bucket
	end
	if now >= bucket.reset then
		bucket.count = 0
		bucket.reset = now + config.window
	end
	if bucket.count >= config.max then
		return false
	end
	bucket.count += 1
	return true
end

function RateLimiter:clear(userId: number)
	self.buckets[userId] = nil
end

return Util
