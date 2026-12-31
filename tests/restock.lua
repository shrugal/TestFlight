local Restock = TestFlight.Restock
local CraftingPage = TestFlight.GUI.RecipeFormContainer.CraftingPage

test("the restock filter lists recipes whose reagents don't change the skill", function()
    Sim.OpenRecipe()

    -- Results need a price, otherwise the filter leaves them out
    RECrystallize_Prices[222433] = 5000000
    RECrystallize_Prices[238018] = 5000000

    Restock:SetTracked(Sim.FIXED_SKILL_RECIPE, 2, 1)
    Restock:SetTracked(Sim.RECIPE, 3, 1)

    -- An error in the first recipe must not hide the second one
    local GetFilteredRecipeIDs = C_TradeSkillUI.GetFilteredRecipeIDs
    C_TradeSkillUI.GetFilteredRecipeIDs = function() return { Sim.FIXED_SKILL_RECIPE, Sim.RECIPE } end

    CraftingPage:SetFilterSelected(CraftingPage.Filter.Restock)
    Sim.Tick(100)

    local qualities = {}
    for _, node in CraftingPage.dataProvider:EnumerateEntireRange() do
        local data = node:GetData()
        qualities[data.recipeInfo.recipeID] = data.quality
    end

    C_TradeSkillUI.GetFilteredRecipeIDs = GetFilteredRecipeIDs
    CraftingPage:SetFilterSelected(nil)
    Restock:SetTracked(Sim.FIXED_SKILL_RECIPE, 2, nil)
    Restock:SetTracked(Sim.RECIPE, 3, nil)

    assertTableEquals({ [Sim.FIXED_SKILL_RECIPE] = 2, [Sim.RECIPE] = 3 }, qualities)
end)

test("extra skill raises the quality of recipes whose reagents don't change the skill", function()
    local recipe = C_TradeSkillUI.GetRecipeSchematic(Sim.FIXED_SKILL_RECIPE, false)
    local method = TestFlight.Optimization.Method.Cost

    for extraSkill, quality in pairs({ [0] = 2, [40] = 3, [220] = 5 }) do
        local operations = TestFlight.Optimization:GetTransactionAllocations(recipe, method, nil, nil, extraSkill)
        assertEquals(quality, next(operations))
        assertNil(next(operations, quality))

        local canDecrease, canIncrease = operations[quality]:CanChangeQuality()
        assertFalse(canDecrease)
        assertFalse(canIncrease)
    end
end)

---------------------------------------
--              Tracking
---------------------------------------

test("restock amounts are saved by quality", function()
    local calls = Sim.Listen(Restock, Restock.Event.TrackedUpdated)
    Restock:SetTracked(Sim.RECIPE, 2, 5)
    Restock:SetTracked(Sim.RECIPE, 3, 1)
    Restock:SetTracked(Sim.RECIPE, 3, 1)
    assertEquals(2, calls.n)

    assertTrue(Restock:IsTracked(Sim.RECIPE))
    assertTrue(Restock:IsTracked(Sim.RECIPE, 2))
    assertFalse(Restock:IsTracked(Sim.RECIPE, 1))
    assertEquals(5, Restock:GetTrackedAmount(Sim.RECIPE, 2))
    assertEquals(6, Restock:GetTrackedAmount(Sim.RECIPE))
    assertTableEquals({ Sim.RECIPE }, Restock:GetTrackedIDs())

    Restock:SetTracked(Sim.RECIPE, 2, 0)
    Restock:SetTracked(Sim.RECIPE, 3)
    assertFalse(Restock:IsTracked(Sim.RECIPE))
    assertTableEquals({}, TestFlightCharDB.restock)
end)

test("the minimum profit is saved by quality and limited", function()
    Restock:SetTrackedMinProfit(Sim.RECIPE, 2, 100)
    assertNil(Restock:GetTrackedMinProfit(Sim.RECIPE, 2))

    Restock:SetTracked(Sim.RECIPE, 2, 1)
    assertEquals(0, Restock:GetTrackedMinProfit(Sim.RECIPE, 2))
    Restock:SetTrackedMinProfit(Sim.RECIPE, 2, 100)
    assertEquals(100, Restock:GetTrackedMinProfit(Sim.RECIPE, 2))
    Restock:SetTrackedMinProfit(Sim.RECIPE, 2, -math.huge)
    assertEquals(-Restock.MAX_PROFIT, Restock:GetTrackedMinProfit(Sim.RECIPE, 2))
    Restock:SetTrackedMinProfit(Sim.RECIPE, 2, 0)
    assertTableEquals({}, TestFlightCharDB.restockMinProfits)
end)

test("owned items don't need to be crafted", function()
    local owned = 3
    Sim.Stub(C_Item, "GetItemCount", function() return owned end)
    local recipe = Sim.GetRecipe()
    Restock:SetTracked(recipe, 2, 5)
    assertEquals(3, Restock:GetTrackedOwned(recipe, 2))
    assertEquals(2, Restock:GetTrackedMissing(recipe, 2))
    owned = 8
    assertEquals(0, Restock:GetTrackedMissing(recipe, 2))
end)

---@param ... string Addon names
local function StubAddons(...)
    local loaded = tInvert({ ... })
    Sim.Stub(C_AddOns, "IsAddOnLoaded", function(name) return loaded[name] ~= nil end)
    Sim.Stub(C_Item, "GetItemCount", function() return 1 end)
end

test("items are counted with TradeSkillMaster", function()
    StubAddons("TradeSkillMaster")
    Sim.Stub(_G, "TSM_API", {
        GetAuctionQuantity = function() return 10 end, GetMailQuantity = function() return 100 end,
        GetPlayerTotals = function() return 0, 1000, 0, 10000 end
    })
    assertEquals(111, Restock:GetItemCount(Sim.RESULT))
    assertEquals(11111, Restock:GetItemCount(Sim.RESULT, true))
end)

test("items are counted with Syndicator", function()
    StubAddons("Syndicator")
    local name, realm = UnitName("player"), GetNormalizedRealmName()
    Sim.Stub(_G, "Syndicator", { API = {
        IsReady = function() return true end,
        GetInventoryInfoByItemID = function() return { characters = {
            { character = "Other", realmNormalized = realm, auctions = 1000, mail = 2000, bags = 3000, bank = 4000 },
            -- The bags of this character are counted already
            { character = name, realmNormalized = realm, auctions = 10, mail = 20, bags = 1, bank = 0 },
        } } end
    } })
    assertEquals(31, Restock:GetItemCount(Sim.RESULT))
    assertEquals(10031, Restock:GetItemCount(Sim.RESULT, true))
end)

test("items are counted with Altoholic", function()
    StubAddons("DataStore_Auctions", "DataStore_Mails")
    local function Count(own, other) return function(_, key) return key == "me" and own or other end end
    Sim.Stub(_G, "DataStore", {
        ThisCharKey = "me", GetCharacters = function() return { "me", "alt" } end,
        GetAuctionHouseItemCount = Count(10, 1000), GetMailItemCount = Count(20, 2000),
        GetInventoryItemCount = Count(5, 3000), GetPlayerBankItemCount = Count(5, 4000)
    })
    assertEquals(31, Restock:GetItemCount(Sim.RESULT))
    assertEquals(10031, Restock:GetItemCount(Sim.RESULT, true))
end)

---------------------------------------
--           Crafting window
---------------------------------------

test("the restock controls save amount and minimum profit", function()
    RECrystallize_Prices[Sim.RESULT] = 5000000
    local form = Sim.OpenRecipe()
    form:UpdateRestockElements()
    assertFalse(form.restockAmountSpinner:IsShown())

    form.restockCheckbox:Click()
    assertTrue(form.restockAmountSpinner:IsShown())
    assertEquals(1, Restock:GetTrackedAmount(Sim.RECIPE, 2))

    form.restockAmountSpinner:SetValue(4)
    form.restockMinProfitSpinner:SetValue(-20)
    assertEquals(4, Restock:GetTrackedAmount(Sim.RECIPE, 2))
    assertEquals(-200000, Restock:GetTrackedMinProfit(Sim.RECIPE, 2))

    form.restockCheckbox:Click()
    assertFalse(Restock:IsTracked(Sim.RECIPE))
end)

test("items without a price can't be restocked", function()
    local form = Sim.OpenRecipe()
    form:UpdateRestockElements()
    assertFalse(form.restockCheckbox:IsShown())
end)
