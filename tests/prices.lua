local T = TestFlight
local Prices, Operation = T.Prices, T.Operation
local SOURCES = Prices.SOURCES

---------------------------------------
--              Sources
---------------------------------------

test("the first installed price addon is used, unless another one is selected", function()
    assertEquals(SOURCES.RECrystallize, Prices:GetSource())

    local loaded = { TradeSkillMaster = true, RECrystallize = true }
    Sim.Stub(C_AddOns, "IsAddOnLoaded", function(name) return loaded[name] or false end)
    Prices.SOURCE = nil
    TestFlightDB.priceSource = "TradeSkillMaster"
    assertEquals(SOURCES.TradeSkillMaster, Prices:GetSource())

    -- It has been uninstalled since
    Prices.SOURCE, loaded.TradeSkillMaster = nil, nil
    assertEquals(SOURCES.RECrystallize, Prices:GetSource())

    Prices.SOURCE, loaded.RECrystallize = nil, nil
    assertFalse(Prices:IsSourceInstalled())
    assertEquals(0, Prices:GetItemPrice(222423))
end)

test("prices from RECrystallize", function()
    assertEquals(10000, Prices:GetItemPrice(222423))
    assertEquals(10000, Prices:GetItemPrice((select(2, C_Item.GetItemInfo(222423)))))
    assertEquals(0, Prices:GetItemPrice(1))
    assertFalse(Prices:HasItemPrice(1))
    assertEquals(RECrystallize.Config.LastScan, Prices:GetFullScanTime())
end)

test("prices from TradeSkillMaster", function()
    local args
    Sim.Stub(_G, "TSM_API", {
        ToItemString = function(link) return "converted " .. link end,
        GetCustomPriceValue = function(...) args = { ... } return 123 end
    })
    assertTrue(SOURCES.TradeSkillMaster:IsAvailable())
    assertEquals(123, SOURCES.TradeSkillMaster:GetItemPrice(5))
    assertTableEquals({ T.Constants.TSM_PRICE_STRING, "i:5" }, args)

    TestFlightDB.tsmPriceString = "DBMarket"
    SOURCES.TradeSkillMaster:GetItemPrice("link")
    assertTableEquals({ "DBMarket", "converted link" }, args)
end)

test("prices from Auctionator prefer vendors", function()
    local api = {
        GetVendorPriceByItemID = function(_, id) return id == 1 and 10 or nil end,
        GetAuctionPriceByItemID = function() return 20 end,
        GetVendorPriceByItemLink = function() end,
        GetAuctionPriceByItemLink = function() return 30 end,
    }
    Sim.Stub(_G, "Auctionator", { API = { v1 = api }, SavedState = {} })
    assertEquals(10, SOURCES.Auctionator:GetItemPrice(1))
    assertEquals(20, SOURCES.Auctionator:GetItemPrice(2))
    assertEquals(30, SOURCES.Auctionator:GetItemPrice("link"))

    assertNil(SOURCES.Auctionator:GetFullScanTime())
    Auctionator.SavedState = { TimeOfLastGetAllScan = 5, TimeOfLastBrowseScan = 7 }
    assertEquals(7, SOURCES.Auctionator:GetFullScanTime())
end)

test("prices from OribosExchange fall back to the region", function()
    local info
    Sim.Stub(_G, "OEMarketInfo", function() return info end)
    assertNil(SOURCES.OribosExchange:GetItemPrice(1))
    info = { market = 0, region = 20 }
    assertEquals(20, SOURCES.OribosExchange:GetItemPrice(1))
    info = { market = 10, region = 20 }
    assertEquals(10, SOURCES.OribosExchange:GetItemPrice(1))
end)

test("prices from Auctioneer", function()
    local stats = { points = { { timeslice = 2 }, { timeslice = 3 } }, Best = function() return 50 end }
    Sim.Stub(C_AuctionHouse, "MakeItemKey", function(itemID) return { itemID = itemID } end)
    Sim.Stub(_G, "Auctioneer", { Statistics = function(_, key) return { ["Stats:OverTime"] = key.itemID == 222423 and stats or nil } end })
    assertEquals(50, SOURCES.Auctioneer:GetItemPrice(222423))
    assertEquals(3 * 3600, SOURCES.Auctioneer:GetItemScanTime(222423))
    assertNil(SOURCES.Auctioneer:GetItemPrice(222424))
    assertNil(SOURCES.Auctioneer:GetItemScanTime(222424))
end)

---------------------------------------
--              Recipes
---------------------------------------

test("the profit is the sell price without reagents and the auction house cut", function()
    RECrystallize_Prices[Sim.RESULT] = 1000000
    local operation = Operation:Create(Sim.GetRecipe())

    -- 6 * 1g + 12 * 50s
    assertEquals(120000, operation:GetReagentPrice())
    local profit, revenue, resourcefulness, multicraft, rewards, cut = operation:GetProfit()
    assertEquals(1000000, revenue)
    assertEquals(50000, cut)
    assertEquals(0, resourcefulness + multicraft + rewards)
    assertEquals(1000000 - 120000 - 50000, profit)
end)

test("results without a price have no profit", function()
    local operation = Operation:Create(Sim.GetRecipe())
    assertFalse(operation:HasProfit())
    local reagentPrice, resultPrice, profit = Prices:GetRecipePrices(operation.recipe, operation:GetOperationInfo(), operation.allocation)
    assertEquals(120000, reagentPrice)
    assertEquals(0, resultPrice)
    assertNil(profit)
end)

test("resourcefulness and multicraft add to the profit", function()
    RECrystallize_Prices[Sim.RESULT] = 1000000
    Sim.Stub(Sim, "bonusStats", { Sim.CreateBonusStat("RC", 20), Sim.CreateBonusStat("MC", 10) })

    local _, _, resourcefulness, multicraft = Operation:Create(Sim.GetRecipe()):GetProfit()
    -- 20% chance to save 30% of the reagents
    assertAlmostEquals(120000 * 0.2 * 0.3, resourcefulness, 0.01)
    -- 10% chance for (1 + 2.1) / 2 more items
    assertAlmostEquals(950000 * 0.1 * 1.55, multicraft, 0.01)
end)

test("finishing reagents and specializations improve resourcefulness and multicraft", function()
    local recipe = Sim.GetRecipe()
    local info = { bonusStats = { Sim.CreateBonusStat("RC", 100), Sim.CreateBonusStat("MC", 100) } }
    -- 222887 gives 25% more resources, 222881 gives 25% more items
    assertAlmostEquals(0.3 * 1.25, T.Recipes:GetResourcefulnessFactor(recipe, info, { { reagent = { itemID = 222887 } } }), 0.0001)
    assertAlmostEquals((1 + 2.1 * 1.25) / 2, T.Recipes:GetMulticraftFactor(recipe, info, { { reagent = { itemID = 222881 } } }), 0.0001)

    Sim.Stub(T.Constants.TRAITS.RECIPES, Sim.RECIPE, { 97623, 97625 })
    Sim.Stub(C_ProfSpecs, "GetConfigIDForSkillLine", function() return 1 end)
    Sim.Stub(C_ProfSpecs, "GetStateForPerk", function(perkID)
        return perkID == 97623 and Enum.ProfessionsSpecPerkState.Earned or Enum.ProfessionsSpecPerkState.Unearned
    end)
    assertAlmostEquals(0.3 * 1.25, T.Recipes:GetResourcefulnessFactor(recipe, info), 0.0001)
end)

test("an order pays a commission and rewards instead of the sell price", function()
    RECrystallize_Prices[Sim.RESULT] = 9000000
    RECrystallize_Prices[222424] = 20000
    local order = Sim.CreateOrder(1, { npcOrderRewards = { { itemLink = select(2, C_Item.GetItemInfo(222424)), count = 2 }, { currencyType = 3256, count = 5 } } })

    local profit, revenue, _, multicraft, rewards, cut = Operation:Create(Sim.GetRecipe(), nil, order):GetProfit()
    assertEquals(1000000, revenue)
    assertEquals(40000, rewards)
    assertEquals(50000, cut)
    assertEquals(0, multicraft)
    assertEquals(1000000 + 40000 - 50000 - 120000, profit)
end)

test("reagents from the customer are free", function()
    local reagentInfo = { reagent = { itemID = 222423 }, dataSlotIndex = Sim.GetRecipe().reagentSlotSchematics[1].dataSlotIndex, quantity = 6 }
    local order = Sim.CreateOrder(1, { reagents = { { slotIndex = 1, reagentInfo = reagentInfo } } })
    assertEquals(60000, Operation:Create(Sim.GetRecipe(), nil, order):GetReagentPrice())
end)
