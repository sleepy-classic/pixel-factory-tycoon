--[[
	Config
	------
	One place for every tunable number in Pixel Factory Tycoon.
	The server and the client both read this module, so it never holds state.
	Money values are plain numbers. Roblox has no 64 bit integer limit issues in Luau
	(floats are doubles), so large coin totals are safe up to 2^53.
]]

local Config = {}

Config.Version = "1.0.0"
Config.DataStoreName = "PixelFactoryTycoon_v1"
Config.LeaderboardStoreName = "PixelFactoryTycoon_Top_v1"

-- Saving / loading ----------------------------------------------------------
Config.SaveInterval = 60           -- seconds between automatic saves
Config.SessionLockTimeout = 240    -- a lock older than this counts as stale
Config.SessionLockWait = 8         -- seconds to wait for a busy session before giving up
Config.OfflineCapSeconds = 8 * 3600
Config.OfflineEfficiency = 0.5     -- player earns half of the estimate while away
Config.OfflineMinSeconds = 300     -- do not pay a reward for very short gaps

-- Progression ---------------------------------------------------------------
Config.MaxRebirths = 40
Config.RebirthMultiplier = 1.5     -- permanent coin multiplier per rebirth
Config.MaxPlotTier = 6

-- World ---------------------------------------------------------------------
Config.CellSize = 4                -- studs per build grid cell
Config.PlotGap = 10                -- studs between plot pads
Config.PlotSpacingX = 110
Config.PlotSpacingZ = 80
Config.BaseY = 12                  -- top of the floor / baseplate height

-- Economy caps --------------------------------------------------------------
Config.MaxPartsPerPlot = 200
Config.MaxPartsGlobal = 600
Config.PartLifetime = 32           -- idle seconds before a stray part is recycled
Config.PartCleanupRadius = 400

-- Part simulation -----------------------------------------------------------
Config.SimHz = 20                  -- server part simulation rate
Config.SyncHz = 8                  -- snapshots sent to clients per second
Config.PartSize = 1.3
Config.PartY = 1.2                 -- height of a part above the plot floor
Config.PartValueColors = {
	Color3.fromRGB(255, 196, 64),  -- base gold
	Color3.fromRGB(255, 138, 61),  -- orange
	Color3.fromRGB(77, 216, 199),  -- teal
	Color3.fromRGB(108, 196, 255), -- blue
	Color3.fromRGB(190, 126, 255), -- purple
	Color3.fromRGB(255, 94, 130),  -- pink
	Color3.fromRGB(126, 240, 130), -- green
	Color3.fromRGB(255, 246, 214), -- white hot
}
Config.PartColorStep = 12          -- value steps per colour tier

-- Palette (shared by the world builder and the UI) --------------------------
Config.Palette = {
	Ink = Color3.fromRGB(16, 17, 24),
	InkSoft = Color3.fromRGB(24, 26, 36),
	Panel = Color3.fromRGB(33, 36, 50),
	PanelLight = Color3.fromRGB(46, 50, 68),
	Gold = Color3.fromRGB(255, 196, 64),
	GoldDark = Color3.fromRGB(184, 132, 32),
	Orange = Color3.fromRGB(255, 138, 61),
	Teal = Color3.fromRGB(77, 216, 199),
	Steel = Color3.fromRGB(120, 128, 145),
	SteelDark = Color3.fromRGB(70, 76, 90),
	SteelLight = Color3.fromRGB(168, 176, 192),
	Red = Color3.fromRGB(255, 94, 110),
	Green = Color3.fromRGB(120, 226, 130),
	White = Color3.fromRGB(245, 246, 252),
	Grey = Color3.fromRGB(150, 156, 170),
}

-- Plots ---------------------------------------------------------------------
-- grid = cells per side. The plot pad is grid * Config.CellSize studs wide.
Config.Plots = {
	{ index = 1, name = "Scrap Yard",  grid = 8,  unlockCost = 0,         bonus = 1.00, tint = "SteelDark" },
	{ index = 2, name = "Steel Shed",  grid = 9,  unlockCost = 2500,      bonus = 1.10, tint = "Steel" },
	{ index = 3, name = "Orange Line", grid = 10, unlockCost = 30000,     bonus = 1.25, tint = "Orange" },
	{ index = 4, name = "Teal Plant",  grid = 11, unlockCost = 400000,    bonus = 1.45, tint = "Teal" },
	{ index = 5, name = "Gold Works",  grid = 12, unlockCost = 6000000,   bonus = 1.70, tint = "Gold" },
	{ index = 6, name = "Pixel Mega",  grid = 13, unlockCost = 90000000,  bonus = 2.00, tint = "White" },
}

-- Machines ------------------------------------------------------------------
-- kind:
--   spawner   -> drops parts in front of itself
--   conveyor  -> moves parts along its facing
--   processor -> multiplies the value of parts that pass over it
--   seller    -> turns parts into coins
--   collector -> picks up stray parts and feeds them back to the track
--   storage   -> slow, high capacity seller (a silo)
--   booster   -> plot wide conveyor speed and a small value bonus
Config.MachineOrder = {
	"conveyor", "dropper", "seller", "collector", "storage",
	"upgrader2", "furnace", "washer", "painter", "upgrader5",
	"booster", "upgrader10", "premiumDropper",
	"splitter", "compactor", "qualityLab", "recycler",
	"autoRepair", "upgrader20", "megaFurnace",
}

Config.Machines = {
	conveyor = {
		name = "Conveyor",
		kind = "conveyor",
		desc = "Moves parts forward. Place a line of these from a dropper to a seller.",
		price = 25,
		growth = 1.12,
		speed = 9,
		maxLevel = 25,
		upgradeGrowth = 1.55,
		icon = ">>",
		color = "Steel",
	},
	dropper = {
		name = "Dropper",
		kind = "spawner",
		desc = "Drops a pixel part every few seconds. The start of every factory.",
		price = 50,
		growth = 1.16,
		rate = 1.8,          -- seconds per part at level 1
		rateStep = 0.93,     -- rate multiplier per level
		value = 2,
		maxLevel = 25,
		upgradeGrowth = 1.5,
		icon = "[]",
		color = "Orange",
	},
	premiumDropper = {
		name = "Premium Dropper",
		kind = "spawner",
		desc = "Drops rare gold parts worth 40 coins each. Very fast.",
		price = 2500000,
		growth = 1.22,
		rate = 1.4,
		rateStep = 0.94,
		value = 45,
		maxLevel = 25,
		upgradeGrowth = 1.5,
		icon = "##",
		color = "Gold",
		premium = true,
	},
	seller = {
		name = "Seller",
		kind = "seller",
		desc = "Turns every part that reaches it into coins. The end of the line.",
		price = 150,
		growth = 1.15,
		multiplier = 1,
		maxLevel = 25,
		upgradeGrowth = 1.6,
		icon = "$",
		color = "Gold",
	},
	collector = {
		name = "Auto-Collector",
		kind = "collector",
		desc = "Picks up stray parts nearby and puts them back on the nearest conveyor.",
		price = 400,
		growth = 1.18,
		range = 14,
		interval = 1.2,
		maxLevel = 20,
		upgradeGrowth = 1.6,
		icon = "()",
		color = "Teal",
	},
	storage = {
		name = "Storage Silo",
		kind = "storage",
		desc = "Holds parts and sells them slowly with a small bonus. Works without a seller.",
		price = 600,
		growth = 1.18,
		capacity = 25,
		capacityStep = 6,
		multiplier = 0.85,
		maxLevel = 20,
		upgradeGrowth = 1.6,
		icon = "||",
		color = "SteelLight",
	},
	upgrader2 = {
		name = "Upgrader x2",
		kind = "processor",
		desc = "Doubles the value of each part that rolls over it.",
		price = 750,
		growth = 1.2,
		multiplier = 2,
		maxLevel = 20,
		upgradeGrowth = 1.65,
		icon = "x2",
		color = "Teal",
	},
	furnace = {
		name = "Furnace",
		kind = "processor",
		desc = "Melts parts into hot ingots for x3 value.",
		price = 1400,
		growth = 1.2,
		multiplier = 3,
		maxLevel = 20,
		upgradeGrowth = 1.65,
		icon = "**",
		color = "Orange",
	},
	washer = {
		name = "Washer",
		kind = "processor",
		desc = "Scrubs parts clean for x4 value.",
		price = 4500,
		growth = 1.21,
		multiplier = 4,
		maxLevel = 20,
		upgradeGrowth = 1.65,
		icon = "~~",
		color = "Teal",
	},
	painter = {
		name = "Painter",
		kind = "processor",
		desc = "Sprays parts in factory colours for x6 value.",
		price = 18000,
		growth = 1.22,
		multiplier = 6,
		maxLevel = 20,
		upgradeGrowth = 1.65,
		icon = "++",
		color = "Red",
	},
	upgrader5 = {
		name = "Upgrader x5",
		kind = "processor",
		desc = "A heavy press that multiplies each part by 5.",
		price = 12000,
		growth = 1.22,
		multiplier = 5,
		maxLevel = 20,
		upgradeGrowth = 1.65,
		icon = "x5",
		color = "Gold",
	},
	booster = {
		name = "Booster",
		kind = "booster",
		desc = "Speeds up every conveyor on the plot and adds x1.3 part value.",
		price = 60000,
		growth = 1.25,
		multiplier = 1.3,
		speedBonus = 0.08,
		maxLevel = 15,
		upgradeGrowth = 1.7,
		icon = "<<",
		color = "Teal",
	},
	upgrader10 = {
		name = "Upgrader x10",
		kind = "processor",
		desc = "A fusion chamber that multiplies each part by 10.",
		price = 250000,
		growth = 1.25,
		multiplier = 10,
		maxLevel = 20,
		upgradeGrowth = 1.65,
		icon = "x10",
		color = "Teal",
	},
	-- Second wave: each one does something the first thirteen cannot.
	splitter = {
		name = "Splitter",
		kind = "splitter",
		desc = "Cuts one part into two cheaper parts. More parts on the line.",
		price = 9000,
		growth = 1.22,
		splitValue = 0.62,   -- each half is worth this much of the parent
		maxLevel = 20,
		upgradeGrowth = 1.6,
		icon = "<>",
		color = "Teal",
	},
	compactor = {
		name = "Compactor",
		kind = "compactor",
		desc = "Presses parts for x2.5 value, but the line moves slower.",
		price = 35000,
		growth = 1.24,
		multiplier = 2.5,
		slowSpeed = 5,       -- parts move this fast after the press
		maxLevel = 20,
		upgradeGrowth = 1.65,
		icon = "[]",
		color = "SteelLight",
	},
	qualityLab = {
		name = "Quality Lab",
		kind = "lab",
		desc = "Tests parts and moves them up one colour tier for x4 value.",
		price = 150000,
		growth = 1.26,
		multiplier = 4,
		maxLevel = 20,
		upgradeGrowth = 1.65,
		icon = "++",
		color = "White",
	},
	recycler = {
		name = "Recycler",
		kind = "recycler",
		desc = "Scraps idle parts on the plot for half their value, from anywhere.",
		price = 500000,
		growth = 1.27,
		range = 40,
		interval = 1.5,
		scrapValue = 0.5,
		maxLevel = 20,
		upgradeGrowth = 1.6,
		icon = "%%",
		color = "Green",
	},
	autoRepair = {
		name = "Auto-Repair",
		kind = "repair",
		desc = "Pushes stuck parts back onto the line and keeps conveyors quick.",
		price = 1200000,
		growth = 1.28,
		interval = 1.8,
		speedBonus = 0.05,
		maxLevel = 20,
		upgradeGrowth = 1.6,
		icon = "++",
		color = "Orange",
	},
	upgrader20 = {
		name = "Second-Tier Upgrader x20",
		kind = "processor",
		desc = "The next rung after x10: multiplies each part by 20.",
		price = 4000000,
		growth = 1.29,
		multiplier = 20,
		maxLevel = 25,
		upgradeGrowth = 1.65,
		icon = "x20",
		color = "Gold",
	},
	megaFurnace = {
		name = "Mega Furnace",
		kind = "processor",
		desc = "The end of the upgrade chain: melts parts for x50 value.",
		price = 20000000,
		growth = 1.30,
		multiplier = 50,
		maxLevel = 25,
		upgradeGrowth = 1.65,
		icon = "XX",
		color = "Orange",
	},
}

-- Placement grid helpers ----------------------------------------------------
Config.Directions = {
	north = { 0, -1 },
	east = { 1, 0 },
	south = { 0, 1 },
	west = { -1, 0 },
}
Config.DirectionOrder = { "north", "east", "south", "west" }

-- Rebirth -------------------------------------------------------------------
-- Cost in coins to rebirth at a given rebirth count (0 based).
function Config.RebirthCost(rebirths: number): number
	if rebirths >= Config.MaxRebirths then
		return math.huge
	end
	-- Past rebirth 20 the cost still rises, but slower, so late rebirths stay
	-- reachable while the multiplier keeps growing.
	local head = math.min(rebirths, 20)
	local tail = math.max(0, rebirths - 20)
	return math.floor(5000 * (8 ^ head) * (3 ^ tail))
end

function Config.RebirthMultiplierFor(rebirths: number): number
	return Config.RebirthMultiplier ^ math.clamp(rebirths, 0, Config.MaxRebirths)
end

function Config.MachineUpgradeCost(machineType: string, level: number): number
	local def = Config.Machines[machineType]
	if not def then
		return math.huge
	end
	local growth = def.upgradeGrowth or 1.6
	return math.floor(def.price * 0.8 * (growth ^ math.max(level - 1, 0)))
end

function Config.MachinePrice(machineType: string, owned: number): number
	local def = Config.Machines[machineType]
	if not def then
		return math.huge
	end
	return math.floor(def.price * ((def.growth or 1.15) ^ math.max(owned, 0)))
end

-- Daily rewards -------------------------------------------------------------
Config.DailyRewards = { 400, 900, 1800, 3600, 8000, 18000, 50000 }

-- Quests --------------------------------------------------------------------
-- Every template gets a target that scales with the player's rebirth count.
Config.QuestPool = {
	{ id = "sell_parts", text = "Sell %d parts", base = 60, scale = 1.6, reward = 900, stat = "partsSold" },
	{ id = "earn_coins", text = "Earn %d coins", base = 2500, scale = 2.4, reward = 1400, stat = "coinsEarned" },
	{ id = "buy_machines", text = "Place %d machines", base = 4, scale = 1.2, reward = 800, stat = "machinesBought" },
	{ id = "upgrade_machines", text = "Upgrade machines %d times", base = 3, scale = 1.2, reward = 1100, stat = "upgradesBought" },
	{ id = "rebirth", text = "Rebirth %d time(s)", base = 1, scale = 1.0, reward = 2500, stat = "rebirths" },
	{ id = "daily", text = "Claim the daily reward", base = 1, scale = 1.0, reward = 600, stat = "dailyClaims" },
}
Config.QuestCount = 3
Config.QuestRewardMultiplier = 1.0

-- Achievements --------------------------------------------------------------
-- check receives the profile stats table. Threshold based, no code execution.
Config.Achievements = {
	{ id = "first_sale", name = "First Sale", text = "Sell 1 part", stat = "partsSold", need = 1, reward = 250 },
	{ id = "hundred", name = "Hundred Club", text = "Sell 100 parts", stat = "partsSold", need = 100, reward = 1000 },
	{ id = "thousand", name = "Part Machine", text = "Sell 1,000 parts", stat = "partsSold", need = 1000, reward = 8000 },
	{ id = "ten_k", name = "Mass Producer", text = "Sell 10,000 parts", stat = "partsSold", need = 10000, reward = 60000 },
	{ id = "builder", name = "Builder", text = "Place 10 machines", stat = "machinesBought", need = 10, reward = 1200 },
	{ id = "industrialist", name = "Industrialist", text = "Place 50 machines", stat = "machinesBought", need = 50, reward = 12000 },
	{ id = "engineer", name = "Engineer", text = "Upgrade machines 10 times", stat = "upgradesBought", need = 10, reward = 3000 },
	{ id = "first_rebirth", name = "New Cycle", text = "Rebirth once", stat = "rebirths", need = 1, reward = 5000 },
	{ id = "rebirth_five", name = "Cycle Master", text = "Rebirth 5 times", stat = "rebirths", need = 5, reward = 50000 },
	{ id = "rebirth_max", name = "Factory Legend", text = "Reach rebirth 20", stat = "rebirths", need = 20, reward = 1000000 },
	{ id = "plots", name = "Land Owner", text = "Unlock all 6 plots", stat = "plotsOwned", need = 6, reward = 250000 },
	{ id = "marathon", name = "Shift Worker", text = "Play for 1 hour", stat = "playSeconds", need = 3600, reward = 15000 },
}

-- Monetization --------------------------------------------------------------
-- Set the real IDs here. A value of 0 disables that purchase cleanly: the UI
-- hides the button and no purchase code runs, so nothing can error.
Config.Monetization = {
	GamePasses = {
		DoubleCoins = 0,
		AutoCollect = 0,
		VIP = 0,
	},
	Products = {
		CoinPack = 0,
	},
	CoinPackAmount = 250000,
	DoubleCoinsMultiplier = 2,
	VIPAuraMultiplier = 1.25,
	GamePassNames = {
		DoubleCoins = "2x Coins",
		AutoCollect = "Auto-Collect",
		VIP = "VIP",
	},
}

-- Contracts ----------------------------------------------------------------
-- Short goals on the plot. Progress is read from lifetime stats, so a claim
-- can never be repeated: the id is written into profile.contracts.claimed.
Config.Contracts = {
	{ id = "parts500", text = "Produce 500 parts", stat = "partsSold", need = 500, reward = 5000 },
	{ id = "coins10k", text = "Sell 10,000 coins", stat = "coinsEarned", need = 10000, reward = 15000 },
	{ id = "machines8", text = "Own 8 machines", stat = "machines", need = 8, reward = 25000 },
}

-- Plot upgrades -------------------------------------------------------------
-- Each level adds one column of pad on the +X side of the plot.
Config.MaxPlotUpgrades = 2
function Config.PlotUpgradeCost(tier: number, level: number): number
	local t = math.clamp(math.floor(tier or 1), 1, Config.MaxPlotTier)
	local l = math.max(0, math.floor(level or 0))
	return math.floor(12000 * (6 ^ (t - 1)) * (10 ^ l))
end

-- Collect all ---------------------------------------------------------------
Config.CollectAllLimit = 60          -- most parts one press may sell
Config.CollectAllCooldown = 2        -- seconds between presses

-- Rate limits (requests per window per player) ------------------------------
Config.RateLimits = {
	BuyMachine = { max = 20, window = 5 },
	UpgradeMachine = { max = 20, window = 5 },
	SellMachine = { max = 12, window = 5 },
	Rebirth = { max = 3, window = 5 },
	ClaimPlot = { max = 5, window = 5 },
	ClaimDaily = { max = 3, window = 5 },
	ClaimQuest = { max = 6, window = 5 },
	ClaimContract = { max = 4, window = 5 },
	ExpandPlot = { max = 2, window = 5 },
	CollectAll = { max = 2, window = 5 },
	SetTutorialDone = { max = 4, window = 5 },
	SetSoundMuted = { max = 4, window = 5 },
	GetServerTop = { max = 4, window = 5 },
	GetState = { max = 12, window = 5 },
}

-- Session / server tuning ---------------------------------------------------
Config.MaxServerPlayersForPlots = 6
Config.LeaderboardRefresh = 120
Config.LeaderboardSize = 50

return Config
