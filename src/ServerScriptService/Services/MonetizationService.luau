--[[
	MonetizationService
	-------------------
	Hooks only: a 2x Coins pass, Auto-Collect pass, VIP pass and a coin pack
	product. All IDs live in Config.Monetization.

	If an ID is 0 that purchase is disabled: no prompt, no receipt handling and
	no error. Receipts are processed on the server and are idempotent per
	PurchaseId, so a retried receipt can never grant twice.
]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage.PixelFactoryTycoon.Config)
local Util = require(ReplicatedStorage.PixelFactoryTycoon.Util)
local Remotes = require(ReplicatedStorage.PixelFactoryTycoon.Remotes)

local DataService = require(script.Parent.DataService)
local EconomyService = require(script.Parent.EconomyService)
local PlotService = require(script.Parent.PlotService)

local MonetizationService = {}

local function productKeyForId(productId: number): string?
	for key, id in pairs(Config.Monetization.Products) do
		if id == productId and id > 0 then
			return key
		end
	end
	return nil
end

-- Verifies passes from Roblox and stores the result on the profile.
-- API failure leaves the saved value alone instead of revoking a purchase.
function MonetizationService.verifyPasses(player: Player, profile: any)
	for key, passId in pairs(Config.Monetization.GamePasses) do
		if passId > 0 then
			local ok, owns = pcall(function()
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, passId)
			end)
			if ok then
				profile.passes[key] = owns == true
			else
				profile.passes[key] = profile.passes[key] == true
			end
		else
			profile.passes[key] = profile.passes[key] == true
		end
	end
end

function MonetizationService.grantProduct(player: Player, key: string): (boolean, string)
	local profile = DataService.get(player)
	if not profile then
		return false, "Profile not ready."
	end
	if key == "CoinPack" then
		local amount = Config.Monetization.CoinPackAmount
		EconomyService.grantCoins(player, amount, nil)
		EconomyService.pushState(player, true)
		local notify = Remotes.get("Notify")
		notify:FireClient(player, { title = "THANK YOU!", text = "+" .. Util.formatNumber(amount) .. " coins", kind = "gold" })
		return true, "granted"
	end
	return false, "Unknown product."
end

function MonetizationService.init()
	local hasProducts = false
	for _, id in pairs(Config.Monetization.Products) do
		if id > 0 then
			hasProducts = true
		end
	end

	local hasPasses = false
	for _, id in pairs(Config.Monetization.GamePasses) do
		if id > 0 then
			hasPasses = true
		end
	end

	-- Passes can be bought while playing. Re-check once a minute so a purchase
	-- turns on without a rejoin. No API calls at all when every id is 0.
	if hasPasses then
		task.spawn(function()
			while true do
				task.wait(60)
				for _, player in ipairs(Players:GetPlayers()) do
					local profile = DataService.get(player)
					if profile then
						local before = Util.deepCopy(profile.passes or {})
						MonetizationService.verifyPasses(player, profile)
						if before.DoubleCoins ~= profile.passes.DoubleCoins
							or before.AutoCollect ~= profile.passes.AutoCollect
							or before.VIP ~= profile.passes.VIP then
							PlotService.refreshPasses(player)
							EconomyService.pushState(player, true)
						end
					end
				end
			end
		end)
	end

	if not hasProducts then
		return -- monetization disabled cleanly, ProcessReceipt is never replaced
	end

	MarketplaceService.ProcessReceipt = function(receiptInfo)
		local player = Players:GetPlayerByUserId(receiptInfo.PlayerId)
		if not player then
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
		local profile = DataService.get(player)
		if not profile then
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end

		local receiptKey = tostring(receiptInfo.PurchaseId)
		if profile.processedReceipts[receiptKey] then
			return Enum.ProductPurchaseDecision.PurchaseGranted -- already paid, idempotent
		end

		local key = productKeyForId(receiptInfo.ProductId)
		if not key then
			warn("[PFT] Receipt for unknown product", receiptInfo.ProductId)
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end

		local ok, err = MonetizationService.grantProduct(player, key)
		if not ok then
			warn("[PFT] Could not grant product:", err)
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end

		profile.processedReceipts[receiptKey] = true
		DataService.save(player, false)
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
end

function MonetizationService.onPlayerJoined(player: Player, profile: any)
	MonetizationService.verifyPasses(player, profile)
	PlotService.refreshPasses(player)
	EconomyService.pushState(player, true)
end

return MonetizationService
