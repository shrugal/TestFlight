local T = TestFlight
local Recipes, Orders = T.Recipes, T.Orders

---------------------------------------
--           Crafting window
---------------------------------------

test("the amount next to the checkbox changes the tracked amount", function()
    local form = Sim.OpenRecipe()
    assertFalse(form.amountSpinner:IsShown())
    Recipes:SetTracked(Sim.RECIPE)
    Sim.Tick(2)
    assertTrue(form.amountSpinner:IsShown())
    form.amountSpinner:SetValue(5)
    assertEquals(5, Recipes:GetTrackedAmount(Sim.RECIPE))
end)

test("the checkbox for separate qualities keeps the amount", function()
    local form = Sim.OpenRecipe()
    Recipes:SetTracked(Sim.RECIPE)
    Recipes:SetTrackedAmount(Sim.RECIPE, 3)
    Sim.Tick(2)

    form.trackQualiyCheckbox:Click()
    assertTrue(Recipes:IsTrackedPerQuality(Sim.RECIPE))
    assertEquals(3, Recipes:GetTrackedAmount(Sim.RECIPE, 2))

    form.trackQualiyCheckbox:Click()
    assertFalse(Recipes:IsTrackedPerQuality(Sim.RECIPE))
    assertEquals(3, Recipes:GetTrackedAmount(Sim.RECIPE))
end)

local function Craft()
    A_Admin.FireEvent("TRADE_SKILL_CRAFT_BEGIN", Sim.RECIPE)
    A_Admin.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", Sim.RECIPE)
    Sim.Tick(1)
end

test("every craft lowers the tracked amount", function()
    Sim.OpenRecipe()
    Recipes:SetTracked(Sim.RECIPE)
    Recipes:SetTrackedAmount(Sim.RECIPE, 2)

    A_Admin.FireEvent("TRADE_SKILL_CRAFT_BEGIN", Sim.RECIPE)
    A_Admin.FireEvent("UNIT_SPELLCAST_INTERRUPTED", "player", "Cast-0", Sim.RECIPE)
    A_Admin.FireEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-0", Sim.RECIPE)
    assertEquals(2, Recipes:GetTrackedAmount(Sim.RECIPE))

    Craft()
    assertEquals(1, Recipes:GetTrackedAmount(Sim.RECIPE))
    Craft()
    assertFalse(Recipes:IsTracked(Sim.RECIPE))
end)

test("opening a tracked recipe restores its reagents", function()
    Recipes:SetTracked(Sim.RECIPE)
    Recipes:SetTrackedQuality(Sim.RECIPE, 3)
    Recipes:LoadAllocations()
    Sim.Tick(50)

    local form = Sim.OpenRecipe()
    assertTrue(T.enabled, "The experiment has to start, because the player has no reagents")
    assertEquals(3, form.form:GetRecipeOperationInfo().craftingQuality)
    assertEquals(144000, form:GetOperation():GetReagentPrice())
end)

test("the extra skill is limited to what the recipe needs", function()
    local form = Sim.OpenRecipe()
    assertFalse(form.skillSpinner:IsShown())
    T:Enable()
    Sim.Tick(5)
    assertTrue(form.skillSpinner:IsShown())

    form.skillSpinner:SetValue(9999)
    Sim.Tick(5)
    assertEquals(5, form.form:GetRecipeOperationInfo().craftingQuality)
    assertTrue(T.extraSkill <= Sim.DIFFICULTY - Sim.BASE_SKILL)
end)

test("the details show costs and profit with their breakdown", function()
    RECrystallize_Prices[Sim.RESULT] = 1000000
    local form = Sim.OpenRecipe()
    form.form:UpdateDetailsStats()

    local lines = {}
    for line in form.form.Details.statLinePool:EnumerateActive() do lines[line.LeftLabel:GetText()] = line end
    local cost, profit = lines[(COSTS_LABEL:gsub(":", ""))], lines.Profit
    assertEquals(T.Util:NumCurrencyString(120000), cost.RightLabel:GetText())
    assertEquals(T.Util:NumCurrencyString(830000), profit.RightLabel:GetText())

    ---@return table<string, string> values by label
    local function GetTooltip(line)
        line:GetScript("OnEnter")(line)
        local values = {}
        for i = 1, GameTooltip:NumLines() do
            local value = _G["GameTooltipTextRight" .. i]
            values[_G["GameTooltipTextLeft" .. i]:GetText() or ""] = value and value:GetText() or ""
        end
        GameTooltip:Hide()
        return values
    end

    assertEquals(T.Util:NumCurrencyString(120000), GetTooltip(cost)[(COSTS_LABEL:gsub(":", ""))])
    local values = GetTooltip(profit)
    assertEquals(T.Util:NumCurrencyString(1000000), values["Sell price"])
    assertEquals(T.Util:NumCurrencyString(-50000), values["Auction fee"])
end)

---------------------------------------
--           Placing an order
---------------------------------------

---@param values? table
local function OpenOrderForm(values)
    C_AddOns.LoadAddOn("Blizzard_ProfessionsCustomerOrders")
    -- The simulator only knows the professions of its own catalog
    Sim.Stub(C_TradeSkillUI, "GetProfessionNameForSkillLineAbility", function() return "Blacksmithing" end)
    Sim.Stub(C_CraftingOrders, "CalculateCraftingOrderPostingFee", function() return 50000 end)
    local form = T.GUI.RecipeForm.CustomerOrderForm
    ShowUIPanel(ProfessionsCustomerOrdersFrame)
    form.form:Init(Sim.CreateOrder(nil, Mixin({ orderType = Enum.CraftingOrderType.Public, minQuality = 1 }, values or {})))
    form.form:Show()
    Sim.Tick(5)
    return form
end

test("the order form shows the price of the reagents", function()
    local form = OpenOrderForm()
    assertTrue(form.experimentBox:IsVisible())
    assertEquals(120000, form.costValue.rawCopper)
    HideUIPanel(ProfessionsCustomerOrdersFrame)
end)

test("an order can be tracked before it is placed", function()
    local form = OpenOrderForm()
    local order = form.form.order
    assertFalse(form.trackOrderBox:IsShown())

    Recipes:SetTracked(Sim.RECIPE)
    Sim.Tick(2)
    assertTrue(form.trackOrderBox:IsShown())
    form.trackOrderBox:Click()
    assertTrue(Orders:IsTracked(order))
    form.amountSpinner:SetValue(3)
    assertEquals(3, Orders:GetTrackedAmount(order))
    Orders:SetTracked(order, false)
    HideUIPanel(ProfessionsCustomerOrdersFrame)
end)

test("an order can't be placed during an experiment", function()
    local form = OpenOrderForm()
    T:Enable()
    Sim.Tick(5)
    local button = form.form.PaymentContainer.ListOrderButton
    assertFalse(button:IsEnabled())
    button:GetScript("OnEnter")(button)
    assertEquals("Experimentation mode is enabled.", GameTooltipTextLeft1:GetText())
    GameTooltip:Hide()
    HideUIPanel(ProfessionsCustomerOrdersFrame)
end)

---------------------------------------
--          Crafter's order view
---------------------------------------

---@param values? table
local function OpenOrder(values)
    -- The tab needs a crafting table nearby
    Sim.Stub(C_TradeSkillUI, "IsNearProfessionSpellFocus", function() return true end)
    Sim.Stub(C_CraftingOrders, "ShouldShowCraftingOrderTab", function() return true end)
    local order = Sim.CreateOrder(7, Mixin({ customerNotes = "" }, values or {}))
    ProfessionsFrame:SetTab(ProfessionsFrame.craftingOrdersTabID)
    ProfessionsFrame.OrdersPage:ViewOrder(order)
    Sim.Tick(10)
    return T.GUI.RecipeForm.OrdersForm, order
end

test("an order can be tracked in its order view", function()
    local form, order = OpenOrder()
    assertTrue(form.form:IsVisible())
    assertTrue(form.experimentBox:IsVisible())
    assertFalse(form.trackOrderBox:IsShown())

    Recipes:SetTracked(Sim.RECIPE)
    assertTrue(form.trackOrderBox:IsShown())
    form.trackOrderBox:Click()
    assertTrue(Orders:IsTracked(order))
    Orders:SetTracked(order, false)
    assertFalse(form.trackOrderBox:GetChecked())
end)

test("tracking the recipe in the order view tracks the order only", function()
    local form, order = OpenOrder()
    form.form.TrackRecipeCheckbox:Click()
    assertTrue(Orders:IsTracked(order))
    assertEquals(0, Recipes:GetTrackedAmount(form:GetRecipe()))
end)

test("the order view aims for the quality of the order", function()
    local form = OpenOrder({ minQuality = 3 })
    assertEquals(3, form:GetQuality())
end)

test("an order that isn't started has no quality buttons", function()
    local form = OpenOrder()
    assertFalse(form.optimizeBtn:IsShown())
    form = OpenOrder({ orderState = Enum.CraftingOrderState.Claimed, claimEndTime = C_CraftingOrders.GetCraftingOrderTime() + 1000 })
    assertTrue(form.optimizeBtn:IsShown())
end)

---------------------------------------
--              Buffs
---------------------------------------

test("a simulated buff has to be active before crafting", function()
    local form = Sim.OpenRecipe()
    local button = ProfessionsFrame.CraftingPage.CreateButton
    T:Enable()
    Sim.Tick(5)
    assertTrue(form.auraSlots[T.Buffs.AuraSlot.Phial]:IsVisible())
    assertNil(form:GetMissingAura())

    -- Phial of Concentrated Ingenuity. The simulator doesn't know its item, so another one takes its place.
    Sim.Stub(T.Buffs, "GetAuraItem", function() return Sim.RESULT end)
    form:SetAura(432306, 2)
    assertEquals(432306, (form:GetAura(T.Buffs.AuraSlot.Phial)))
    assertEquals(432306, (form:GetMissingAura()))
    assertEquals(T.Buffs:GetAuraActionLabel((form:GetAuraAction())), button:GetText())

    form:SetAuras()
    assertNil(form:GetMissingAura())
    assertFalse(button:IsEnabled())
end)
