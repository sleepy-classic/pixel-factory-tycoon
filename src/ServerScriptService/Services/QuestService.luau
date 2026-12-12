--[[
	QuestService
	------------
	Three daily quests per player. The set is generated from the UTC day and the
	player's id, so it is stable for the whole day and is rebuilt after midnight.

	Progress is derived from lifetime stats: each quest stores the stat value when
	it was issued, so progress is simply (current - start). No extra counters to
	trust or to desync.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.PixelFactoryTycoon.Config)
local Util = require(ReplicatedStorage.PixelFactoryTycoon.Util)

local QuestService = {}

local function roundNice(value: number): number
	if value >= 100000 then
		return math.floor(value / 5000) * 5000
	elseif value >= 1000 then
		return math.floor(value / 100) * 100
	elseif value >= 100 then
		return math.floor(value / 10) * 10
	end
	return math.max(1, math.floor(value))
end

local function targetFor(template: any, rebirths: number): number
	if template.id == "rebirth" then
		return template.base
	end
	if template.id == "daily" then
		return 1
	end
	return roundNice(template.base * (template.scale ^ math.min(rebirths, 12)))
end

function QuestService.ensure(profile: any)
	local day = Util.dayIndex()
	if profile.quests.day == day and type(profile.quests.list) == "table" and #profile.quests.list == Config.QuestCount then
		return
	end

	local rng = Random.new(day * 7919 + (profile.userId or 1))
	local pool = {}
	for index, template in ipairs(Config.QuestPool) do
		pool[index] = template
	end
	-- Fisher-Yates with a per-day seed
	for i = #pool, 2, -1 do
		local j = rng:NextInteger(1, i)
		pool[i], pool[j] = pool[j], pool[i]
	end

	local list = {}
	local used = {}
	for _, template in ipairs(pool) do
		if #list >= Config.QuestCount then
			break
		end
		if not used[template.id] then
			used[template.id] = true
			local target = targetFor(template, profile.rebirths or 0)
			table.insert(list, {
				id = template.id,
				text = string.format(template.text, target),
				stat = template.stat,
				target = target,
				start = (profile.stats[template.stat] or 0),
				claimed = false,
				reward = math.floor(template.reward * (1 + (profile.rebirths or 0) * 0.35)),
			})
		end
	end

	profile.quests = { day = day, list = list }
end

function QuestService.progress(profile: any, entry: any): number
	local total = profile.stats[entry.stat] or 0
	return math.clamp(total - (entry.start or 0), 0, entry.target)
end

function QuestService.isComplete(profile: any, entry: any): boolean
	return QuestService.progress(profile, entry) >= entry.target
end

-- Returns reward amount, or nil + reason.
function QuestService.claim(profile: any, index: number): (number?, string?)
	QuestService.ensure(profile)
	local entry = profile.quests.list[index]
	if not entry then
		return nil, "That quest does not exist."
	end
	if entry.claimed then
		return nil, "Quest already claimed."
	end
	if not QuestService.isComplete(profile, entry) then
		return nil, "Quest is not finished yet."
	end
	entry.claimed = true
	return entry.reward, nil
end

-- Ready to show in the UI. progress values, never functions.
function QuestService.snapshot(profile: any)
	QuestService.ensure(profile)
	local list = {}
	for index, entry in ipairs(profile.quests.list) do
		table.insert(list, {
			index = index,
			id = entry.id,
			text = entry.text,
			progress = QuestService.progress(profile, entry),
			target = entry.target,
			claimed = entry.claimed,
			complete = QuestService.isComplete(profile, entry),
			reward = entry.reward,
		})
	end
	return { day = profile.quests.day, list = list, resetsIn = 86400 - (os.time() % 86400) }
end

return QuestService
