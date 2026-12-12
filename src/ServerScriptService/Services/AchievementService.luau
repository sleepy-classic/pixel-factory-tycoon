--[[
	AchievementService
	------------------
	Twelve permanent achievements, checked against lifetime stats. Unlocks are
	stored by id in the profile and paid once.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.PixelFactoryTycoon.Config)

local AchievementService = {}

-- Returns a list of newly unlocked definitions. Does not pay the reward itself;
-- the caller (EconomyService) grants the coins so there is one place that owns money.
function AchievementService.check(profile: any): { any }
	local unlocked = {}
	for _, def in ipairs(Config.Achievements) do
		if not profile.achievements[def.id] then
			local value = profile.stats[def.stat] or 0
			if value >= def.need then
				profile.achievements[def.id] = true
				table.insert(unlocked, def)
			end
		end
	end
	return unlocked
end

function AchievementService.snapshot(profile: any)
	local list = {}
	for _, def in ipairs(Config.Achievements) do
		local value = profile.stats[def.stat] or 0
		table.insert(list, {
			id = def.id,
			name = def.name,
			text = def.text,
			need = def.need,
			value = math.min(value, def.need),
			reward = def.reward,
			unlocked = profile.achievements[def.id] == true,
		})
	end
	return list
end

function AchievementService.count(profile: any): number
	local count = 0
	for _, def in ipairs(Config.Achievements) do
		if profile.achievements[def.id] then
			count += 1
		end
	end
	return count
end

return AchievementService
