local T = TestFlight

test("costs are saved and can't be negative", function()
    local calls = Sim.Listen(T, T.Event.KnowledgeCostUpdated)
    T:SetKnowledgeCost(50000)
    T:SetKnowledgeCost(50000)
    assertEquals(50000, TestFlightDB.knowledgeCost)
    assertEquals(1, calls.n)

    T:SetCurrencyCost(-1)
    T:SetPayoutCost(20000)
    T:SetConcentrationCost(30000)
    assertEquals(0, TestFlightDB.currencyCost)
    assertEquals(20000, TestFlightDB.payoutCost)
    assertEquals(30000, TestFlightDB.concentrationCost)
end)

test("costs can be separate for a character and profession", function()
    T:SetKnowledgeCost(10000)
    T:SetCostsPerCharacter(true)
    T:SetKnowledgeCost(20000)

    assertEquals(20000, T:GetCosts().knowledgeCost)
    assertEquals(10000, T:GetCosts(Enum.Profession.Alchemy).knowledgeCost)
    assertEquals(10000, TestFlightDB.knowledgeCost)

    T:SetCostsPerCharacter(false)
    assertEquals(10000, T:GetCosts().knowledgeCost)
end)

test("ending an experiment removes the extra skill", function()
    local calls = Sim.Listen(T, T.Event.Toggled)
    T:Toggle()
    T:SetExtraSkill(10)
    assertTrue(T.enabled)

    T:Toggle()
    assertFalse(T.enabled)
    assertEquals(0, T.extraSkill)
    assertEquals(2, calls.n)
end)

test("old saved settings are upgraded", function()
    local tracked = { [false] = { [1] = 2 }, [true] = {} }
    local db = { Account = {}, Char = { v = 1, amounts = tracked } }
    T.Migrate({ DB = db })

    assertEquals(7, db.Account.v)
    assertEquals(4, db.Char.v)
    assertEquals(tracked, db.Char.tracked)
    assertNil(db.Char.amounts)

    -- Every setting needs a value after the upgrade
    for _, key in ipairs({ "reagents", "restock", "autoEnable" }) do assertTrue(db.Account[key], key) end
    for _, key in ipairs({ "knowledgeCost", "currencyCost", "payoutCost" }) do assertEquals(0, db.Account[key], key) end
    assertEquals(50000, db.Account.concentrationCost)
    for _, key in ipairs({ "restock", "restockMinProfits", "costs" }) do assertTableEquals({}, db.Char[key]) end
end)

test("the upgrade keeps settings that already exist", function()
    local db = { Account = { v = 6, payoutCost = 5, concentrationCost = 6, autoEnable = false }, Char = { v = 4, costs = { 1 } } }
    T.Migrate({ DB = db })
    assertEquals(5, db.Account.payoutCost)
    assertEquals(6, db.Account.concentrationCost)
    assertFalse(db.Account.autoEnable)
    assertTableEquals({ 1 }, db.Char.costs)
end)

---------------------------------------
--           Slash command
---------------------------------------

local function RunCommand(input)
    local lines = {}
    Sim.Stub(_G, "print", function(line) tinsert(lines, line) end)
    SlashCmdList.TESTFLIGHT(input)
    return table.concat(lines, "\n")
end

test("/tf lists the options", function()
    local output = RunCommand("")
    assertContains(output, "config")
    assertContains(output, "recraft")
end)

test("/tf config opens the settings", function()
    local category
    Sim.Stub(Settings, "OpenToCategory", function(id) category = id end)
    RunCommand("config")
    assertEquals(T.Options.category:GetID(), category)
end)

test("/tf recraft needs an item link", function()
    assertContains(RunCommand("recraft"), "must be an item link")
    assertFalse(T.enabled)
end)

test("/tf recraft previews an item from a link", function()
    local form, recipeID, itemLink = T.GUI.RecipeForm.CraftingForm, nil, nil
    Sim.Stub(form, "SetRecraftRecipe", function(_, id, link) recipeID, itemLink = id, link end)
    Sim.Stub(C_TradeSkillUI, "GetAllRecipeIDs", function() return { Sim.FIXED_SKILL_RECIPE, Sim.RECIPE } end)

    -- The name in a link has spaces, which also separate the arguments
    local link = select(2, C_Item.GetItemInfo(Sim.RESULT))
    RunCommand("rc " .. link)

    assertEquals(Sim.RECIPE, recipeID)
    assertEquals(link, itemLink)
    assertTrue(T.enabled)
end)

---------------------------------------
--              Options
---------------------------------------

test("turning off restocking hides its controls and filter", function()
    local form = Sim.OpenRecipe()
    local page = T.GUI.RecipeFormContainer.CraftingPage
    RECrystallize_Prices[Sim.RESULT] = 5000000
    form:UpdateRestockElements()
    assertTrue(form.restockCheckbox:IsShown())

    local setting = Settings.GetSetting("restock")
    setting:SetValue(false)
    local shown, filters = form.restockCheckbox:IsShown(), #page.filterList
    setting:SetValue(true)

    assertFalse(shown)
    assertEquals(2, filters)
    assertTableEquals({ "SCAN", "QUEUE", "RESTOCK" }, page.filterList)
    assertTrue(form.restockCheckbox:IsShown())
end)

test("the price source is saved unless it is automatic", function()
    local setting = Settings.GetSetting("priceSource")
    assertEquals("auto", setting:GetValue())
    setting:SetValue("RECrystallize")
    assertEquals("RECrystallize", TestFlightDB.priceSource)
    setting:SetValue("auto")
    assertNil(TestFlightDB.priceSource)
end)
