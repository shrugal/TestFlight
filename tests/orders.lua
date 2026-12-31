local T = TestFlight
local Orders, Recipes, Optimization = T.Orders, T.Recipes, T.Optimization
local Page = T.GUI.OrdersPage

---------------------------------------
--              Tracking
---------------------------------------

test("tracking an order also tracks its recipe", function()
    local order = Sim.CreateOrder(1)
    assertFalse(Orders:IsTracked(order))

    Orders:SetTracked(order)
    assertTrue(Orders:HasTracked())
    assertTrue(Orders:IsTracked(order))
    assertEquals(order, Orders:GetTrackedByOrderID(1))
    assertTrue(Recipes:IsTracked(Sim.RECIPE))
    -- The order counts instead of the recipe
    assertEquals(0, Recipes:GetTrackedAmount(Sim.RECIPE))

    Orders:SetTracked(order, false)
    assertFalse(Orders:HasTracked())
    assertFalse(Recipes:IsTracked(Sim.RECIPE))
end)

test("a recipe stays tracked until its last order is removed", function()
    local a, b = Sim.CreateOrder(1), Sim.CreateOrder(2)
    Orders:SetTracked(a)
    Orders:SetTracked(b)
    assertEquals(2, Orders:GetTrackedAmount(a))

    Orders:SetTracked(a, false)
    assertTrue(Recipes:IsTracked(Sim.RECIPE))
    Orders:SetTracked(b, false)
    assertFalse(Recipes:IsTracked(Sim.RECIPE))
end)

test("a recipe that was tracked before stays tracked without its order", function()
    local order = Sim.CreateOrder(1)
    Recipes:SetTracked(Sim.RECIPE)
    Orders:SetTracked(order)
    Orders:SetTracked(order, false)
    assertEquals(1, Recipes:GetTrackedAmount(Sim.RECIPE))
end)

test("removing the recipe removes all of its orders", function()
    for id = 1, 3 do Orders:SetTracked(Sim.CreateOrder(id)) end
    C_TradeSkillUI.SetRecipeTracked(Sim.RECIPE, false, false)
    Sim.Tick(2)
    assertFalse(Orders:HasTracked())
end)

test("a fulfilled order is no longer tracked", function()
    Orders:SetTracked(Sim.CreateOrder(1))
    A_Admin.FireEvent("CRAFTINGORDERS_FULFILL_ORDER_RESPONSE", Enum.CraftingOrderResult.InvalidTarget or -1, 1)
    assertTrue(Orders:HasTracked())
    A_Admin.FireEvent("CRAFTINGORDERS_FULFILL_ORDER_RESPONSE", Enum.CraftingOrderResult.Ok, 1)
    assertFalse(Orders:HasTracked())
end)

test("reagents of an order are split between crafter and customer", function()
    local slot = Sim.GetRecipe().reagentSlotSchematics[1]
    Orders:SetTracked(Sim.CreateOrder(1, { reagents = {
        { slotIndex = 1, reagentInfo = { reagent = { itemID = 222425 }, dataSlotIndex = slot.dataSlotIndex, quantity = 6 } }
    } }))
    local reagents, provided = Orders:GetTrackedReagentAmounts()
    assertTableEquals({ [222426] = 12 }, reagents)
    assertTableEquals({ [222425] = 6 }, provided)
end)

test("the result of an order that is being placed is looked up by quality ID", function()
    Sim.Stub(C_TradeSkillUI, "GetRecipeOutputItemData", function(_, _, _, qualityID) return { itemID = 100 + (qualityID or 0) } end)
    Orders:SetTracked(Sim.CreateOrder(nil, { minQuality = 3 }))
    assertTableEquals({ [106] = 1 }, Orders:GetTrackedResultAmounts())
end)

test("rewards are counted by type", function()
    local knowledgeID, points = next(T.Constants.KNOWLEDGE_POINTS)
    local order = Sim.CreateOrder(1, { npcOrderRewards = {
        { itemLink = "item:" .. knowledgeID, count = 2 }, { itemLink = "item:210814", count = 3 },
        { currencyType = 3256, count = 4 }, { itemLink = "item:227713", count = 1 }
    } })
    local knowledge, currency, payout = Orders:GetNumNpcRewards(order)
    assertEquals(2 * points, knowledge)
    assertEquals(7, currency)
    assertEquals(1, payout)

    order.orderType = Enum.CraftingOrderType.Public
    assertEquals(0, (Orders:GetNumNpcRewards(order)))
end)

test("only open orders of other players can be claimed", function()
    assertTrue(Orders:IsClaimable(Sim.CreateOrder(1)))
    assertFalse(Orders:IsClaimable(Sim.CreateOrder(1, { orderState = Enum.CraftingOrderState.Claimed })))
    assertFalse(Orders:IsClaimable(Sim.CreateOrder(1, { customerGuid = UnitGUID("player") })))
end)

---------------------------------------
--             Allocation
---------------------------------------

test("an order gets the cheapest reagents for its minimum quality", function()
    for quality, price in pairs({ [1] = 120000, [3] = 144000 }) do
        local operation = Optimization:GetOrderAllocation(Sim.CreateOrder(quality, { minQuality = quality }))
        assertEquals(price, operation:GetReagentPrice())
        assertTrue(operation:GetQuality() >= quality)
    end
    -- The skill is too low
    assertNil(Optimization:GetOrderAllocation(Sim.CreateOrder(5, { minQuality = 5 })))
end)

test("crafting info for an order that isn't placed yet doesn't need an order ID", function()
    local operation = T.Operation:Create(Sim.GetRecipe(), nil, Sim.CreateOrder(nil))
    assertEquals(2, operation:GetQuality())
end)

---------------------------------------
--             Orders page
---------------------------------------

---@param ... table orders
local function ShowOrders(...)
    local orders = { ... }
    for _, order in ipairs(orders) do order.spellID = order.spellID or Sim.RECIPE end
    Sim.Stub(C_CraftingOrders, "GetCrafterOrders", function() return orders end)
    Page.profitCache:Clear()
    Page:OnOrderListUpdated()
    Sim.Tick(50)
end

test("orders are only worth it with profit or enough rewards", function()
    local knowledgeID, points = next(T.Constants.KNOWLEDGE_POINTS)
    local profitable = Sim.CreateOrder(1)
    -- Costs 14g 40s without a commission
    local rewarding = Sim.CreateOrder(2, { tipAmount = 0, consortiumCut = 0, npcOrderRewards = { { itemLink = "item:" .. knowledgeID, count = 1 } } })
    ShowOrders(profitable, rewarding)
    assertEquals(1000000 - 50000 - 144000, Page:GetOrderProfit(profitable):Result())
    assertTrue(Page:ShouldTrackOrder(profitable))
    assertFalse(Page:ShouldTrackOrder(rewarding))

    T:SetKnowledgeCost(math.ceil(144000 / points) - 1)
    assertFalse(Page:ShouldTrackOrder(rewarding))
    T:SetKnowledgeCost(math.ceil(144000 / points))
    assertTrue(Page:ShouldTrackOrder(rewarding))
end)

test("the checkbox tracks and untracks all matching orders", function()
    local good, bad = Sim.CreateOrder(1), Sim.CreateOrder(2, { tipAmount = 0 })
    ShowOrders(good, bad)
    assertTrue(Page.trackAllOrdersBox:IsEnabled())
    assertFalse(Page.trackAllOrdersBox:GetChecked())
    assertFalse(Page.claimOrderBtn:IsEnabled())

    Page.trackAllOrdersBox:Click()
    Sim.Tick(10)
    assertTrue(Orders:IsTracked(good))
    assertFalse(Orders:IsTracked(bad))
    assertTrue(Page.trackAllOrdersBox:GetChecked())
    assertEquals(144000, Orders:GetTrackedAllocation(good):GetReagentPrice())

    Page.trackAllOrdersBox:Click()
    Sim.Tick(10)
    assertFalse(Orders:HasTracked())
end)

test("orders that can't be crafted are not tracked", function()
    ShowOrders(Sim.CreateOrder(1, { minQuality = 5 }))
    assertFalse(Page.trackAllOrdersBox:IsEnabled())
end)

test("the next order is the tracked one that expires first", function()
    local a, b, c = Sim.CreateOrder(1), Sim.CreateOrder(2, { expirationTime = 500 }), Sim.CreateOrder(3, { expirationTime = 100 })
    ShowOrders(a, b, c)
    Orders:SetTracked(a)
    Orders:SetTracked(b)
    assertEquals(b, Page:GetNextOrder())
    assertTrue(Page.claimOrderBtn:IsEnabled())
    assertEquals("Start Next", Page.claimOrderBtn:GetText())

    local claimed
    Sim.Stub(Page, "ClaimOrder", function(_, order) claimed = order end)
    Page.claimOrderBtn:Click()
    assertEquals(b, claimed)
end)

test("the button searches for orders while the list is empty", function()
    ShowOrders()
    assertEquals("Search", Page.claimOrderBtn:GetText())
    local searched = false
    Sim.Stub(Page.frame, "StartDefaultSearch", function() searched = true end)
    Page.claimOrderBtn:Click()
    assertTrue(searched)
end)

test("the reward costs can be changed for one character", function()
    Page.frame.orderType = Enum.CraftingOrderType.Npc
    Page:UpdateTrackAllFilters()
    Page.trackAllFilterPerCharBox:Click()
    Page.trackAllKnowledgeFilter:SetValue(5)
    Page.trackAllCurrencyFilter:SetValue(6)
    Page.trackAllPayoutFilter:SetValue(7)

    assertTableEquals({ knowledgeCost = 50000, currencyCost = 60000, payoutCost = 70000 }, T:GetCosts())
    assertEquals(0, TestFlightDB.knowledgeCost)
    assertTrue(Page.trackAllFilterPerCharBox:GetChecked())

    Page.trackAllFilterPerCharBox:Click()
    assertEquals(0, Page.trackAllKnowledgeFilter:GetValue())
end)

test("each row in the order list can be tracked", function()
    local order = Sim.CreateOrder(1)
    ShowOrders(order)
    local row = CreateFrame("Frame", nil, UIParent)
    row.OnLineEnter, row.OnLineLeave = nop, nop
    local cell = CreateFrame("Frame", nil, row, "ProfessionsCrafterTableCellItemNameTemplate")
    cell.rowData = { option = order }
    cell:Populate(cell.rowData, 2)
    assertFalse(cell.TrackBox:GetChecked())

    cell.TrackBox:Click()
    assertTrue(Orders:IsTracked(order))
    Orders:SetTracked(order, false)
    assertFalse(cell.TrackBox:GetChecked())
end)

test("the commission column shows the profit", function()
    local cell = CreateFrame("Frame", nil, UIParent, "ProfessionsCrafterTableCellActualCommissionTemplate")
    local gain, loss = Sim.CreateOrder(1), Sim.CreateOrder(2, { tipAmount = 0 })
    ShowOrders(gain, loss)

    cell:Populate({ option = gain }, 2)
    Sim.Tick(5)
    -- 80g 60s, rounded to gold
    assertEquals("81", cell.TipMoneyDisplayFrame.GoldDisplay.Text:GetText())

    cell:Populate({ option = loss }, 2)
    Sim.Tick(5)
    assertContains(cell.TipMoneyDisplayFrame.GoldDisplay.Text:GetText(), "-19")
end)
