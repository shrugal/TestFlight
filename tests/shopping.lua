local T = TestFlight
local Recipes, Shopping = T.Recipes, T.GUI.Auctionator

-- A stand-in for the addon Auctionator, which only has what TestFlight uses

local terms

---@param term { searchString: string, tier?: number, quantity?: number | string }
local function ToSearchString(_, term)
    return ('"%s";;;;;;;;;;;%s;;%s'):format(term.searchString, term.tier or "#", term.quantity or "")
end

local function CreateFrameStub(shown)
    return { shown = shown, IsShown = function(self) return self.shown end, Hide = function(self) self.shown = false end }
end

local function Setup()
    terms = {}
    Sim.Stub(_G, "AUCTIONATOR_L_TEMPORARY_LOWER_CASE", "temporary")
    Sim.Stub(_G, "Auctionator", { API = { v1 = {
        ConvertToSearchString = ToSearchString,
        GetShoppingListItems = function() return terms end,
        DeleteShoppingListItem = function(_, _, term) tremove(terms, tIndexOf(terms, term)) end,
        AlterShoppingListItem = function(_, _, old, new) terms[tIndexOf(terms, old)] = new end,
    } } })

    local provider = { results = {}, entriesToProcess = {}, SetDirty = nop, CheckForEntriesToProcess = nop, GetCount = function(self) return #self.results end }
    Sim.Stub(_G, "AuctionatorShoppingFrame", Mixin(CreateFrameStub(true), { DataProvider = provider }))
    Sim.Stub(Shopping, "buyList", Shopping:GetShoppingListName())
    Sim.Stub(Shopping, "buyFrames", { AuctionatorShoppingFrame, CreateFrameStub(false), Mixin(CreateFrameStub(false), { DataProvider = provider }) })
    Sim.Stub(Shopping, "buyDialogs", { CreateFrameStub(false), CreateFrameStub(false), CreateFrameStub(false), CreateFrameStub(false) })
    Sim.Stub(Shopping, "buyButton", CreateFrame("Button", nil, UIParent, "UIPanelButtonTemplate"))
    return provider
end

test("the search contains all missing reagents", function()
    Setup()
    local found
    Auctionator.API.v1.MultiSearchAdvanced = function(_, list) found = list end
    Shopping:StartSearch()
    assertNil(found)

    Recipes:SetTracked(Sim.RECIPE)
    Shopping:StartSearch()
    assertCount(2, found)
    local quantities = {}
    for _, term in ipairs(found) do quantities[term.searchString] = term.quantity end
    assertEquals(6, quantities["Sanctified Alloy"])
end)

test("a purchase is removed from the shopping list", function()
    Setup()
    for _, name in ipairs({ "Sanctified Alloy", "Mote-Touched Ore (Pure)" }) do
        local GetItemInfo = C_Item.GetItemInfo
        Sim.Stub(C_Item, "GetItemInfo", function(item) if item == 222423 then return name end return GetItemInfo(item) end)
        Sim.Stub(C_TradeSkillUI, "GetItemReagentQualityByItemInfo", function() return 1 end)

        local other = ToSearchString(nil, { searchString = "Other " .. name, tier = 1, quantity = 9 })
        terms = { other, ToSearchString(nil, { searchString = name, tier = 1, quantity = 6 }) }

        assertFalse(Shopping:SubBuyAmountFromShoppingList({ itemID = 222423 }, 4))
        assertTableEquals({ other, ToSearchString(nil, { searchString = name, tier = 1, quantity = 2 }) }, terms, name)
        assertTrue(Shopping:SubBuyAmountFromShoppingList({ itemID = 222423 }, 2))
        assertTableEquals({ other }, terms, name)
        assertNil(Shopping:SubBuyAmountFromShoppingList({ itemID = 222423 }, 1))
    end
end)

test("a purchase is removed from the search results", function()
    local provider = Setup()
    provider.results = { { itemKey = { itemID = 1 }, purchaseQuantity = 5 }, { itemKey = { itemID = 2 }, purchaseQuantity = 5 } }

    Shopping.buyList = nil
    Shopping:SetBuyInfo({ itemID = 2 }, 3)
    Shopping:OnAuctionHousePurchaseCompleted()
    assertEquals(2, provider.results[2].purchaseQuantity)
    -- The purchase counts only once
    Shopping:OnAuctionHousePurchaseCompleted()
    assertEquals(2, provider.results[2].purchaseQuantity)

    Shopping:SetBuyInfo({ itemID = 2 }, 2)
    Shopping:OnAuctionHousePurchaseCompleted()
    assertCount(1, provider.results)

    Shopping:SetBuyInfo({ itemID = 1 }, 5)
    Shopping:OnAuctionHousePurchaseFailed()
    Shopping:OnAuctionHousePurchaseCompleted()
    assertCount(1, provider.results)
end)

test("the buy button shows the next step", function()
    local provider = Setup()
    local _, commodityFrame = unpack(Shopping.buyFrames)
    local function GetState()
        Shopping:UpdateBuyButton()
        return Shopping.buyButton:GetText(), Shopping.buyButton:IsEnabled()
    end

    local text, enabled = GetState()
    assertEquals("Buy Next", text)
    assertFalse(enabled)

    Recipes:SetTracked(Sim.RECIPE)
    text, enabled = GetState()
    assertEquals("TestFlight", text)
    assertTrue(enabled)

    provider.results = { {} }
    text, enabled = GetState()
    assertEquals("Buy Next", text)
    assertTrue(enabled)

    commodityFrame.shown = true
    assertEquals("Buy", (GetState()))
    Shopping.buyDialogs[1].shown = true
    assertEquals("Confirm", (GetState()))
end)
