local T = TestFlight
local Recipes, Restock, Method = T.Recipes, T.Restock, T.Optimization.Method
local Page = T.GUI.RecipeFormContainer.CraftingPage
local Filter = Page.Filter

---Open a filter and wait for its list.
---@return table[] rows
local function OpenFilter(filter, sort)
    Page:SetFilterSelected(filter, sort)
    Sim.Tick(100)
    assertNil(Page.filterJob, "The filter is still loading")

    local rows = {}
    for _, node in Page.dataProvider:EnumerateEntireRange() do tinsert(rows, node:GetData()) end
    return rows
end

local function Setup()
    Sim.OpenRecipe()
    RECrystallize_Prices[Sim.RESULT] = 1000000
    Sim.Stub(C_TradeSkillUI, "GetFilteredRecipeIDs", function() return { Sim.FIXED_SKILL_RECIPE, Sim.RECIPE } end)
    Sim.Stub(C_TradeSkillUI, "IsRecipeInSkillLine", function() return true end)
end

---@param owned number Of each reagent
local function OwnReagents(owned)
    Sim.Stub(ProfessionsUtil, "GetReagentQuantityInPossession", function() return owned end)
    Sim.Stub(ItemUtil, "GetCraftingReagentCount", function() return owned end)
end

test("the scan filter lists the profit of all sellable recipes", function()
    Setup()
    local rows = OpenFilter(Filter.Scan)
    -- One row per quality. The other recipe has no price.
    assertCount(3, rows)
    for _, row in ipairs(rows) do assertEquals(Sim.RECIPE, row.recipeInfo.recipeID) end
    assertEquals(2, rows[1].quality)
    assertEquals(950000 - 120000, rows[1].value)
    assertEquals(3, rows[2].quality)
    assertEquals(950000 - 144000, rows[2].value)
    assertFalse(Page.craftRestockBtn:IsShown())
end)

test("the scan filter can sort by cost", function()
    Setup()
    RECrystallize_Prices[238018] = 1
    local rows = OpenFilter(Filter.Scan, Method.Cost)
    for i = 2, #rows do assertTrue(rows[i - 1].value <= rows[i].value) end
    assertEquals(Method.Cost, T.GUI.RecipeForm.CraftingForm.optimizationMethod)
    T.GUI.RecipeForm.CraftingForm:SetOptimizationMethod(Method.Profit)
end)

test("closing the filter brings the normal list back", function()
    Setup()
    OpenFilter(Filter.Scan)
    assertTrue(Page.prevFilterBtn:IsShown())
    Page.prevFilterBtn:Click()
    assertNil(Page.filter)
    assertFalse(Page.prevFilterBtn:IsShown())
    assertTrue(Page.dataProvider:IsEmpty())
end)

test("the arrow buttons switch between filters", function()
    Setup()
    OpenFilter(Filter.Scan)
    Page.nextFilterBtn:Click()
    assertEquals(Filter.Queue, Page.filter)
    Page.nextFilterBtn:Click()
    assertEquals(Filter.Restock, Page.filter)
    assertFalse(Page.nextFilterBtn:IsEnabled())
    Page.prevFilterBtn:Click()
    assertEquals(Filter.Queue, Page.filter)
end)

test("the queue lists tracked recipes and follows changes", function()
    Setup()
    assertCount(0, OpenFilter(Filter.Queue))
    assertEquals("Queue", Page.craftRestockBtn:GetText())

    OwnReagents(0)
    Recipes:SetTracked(Sim.RECIPE)
    Recipes:SetTrackedAmount(Sim.RECIPE, 3)
    Sim.Tick(100)
    local rows = OpenFilter(Filter.Queue)
    assertCount(1, rows)
    assertEquals(3, rows[1].amount)
    assertEquals("Buy mats", Page.craftRestockBtn:GetText())
    assertFalse(Page.craftRestockBtn:IsEnabled())
end)

test("the queue crafts what the reagents allow", function()
    Setup()
    OwnReagents(24)
    Recipes:SetTracked(Sim.RECIPE)
    Recipes:SetTrackedAmount(Sim.RECIPE, 3)
    OpenFilter(Filter.Queue)
    assertEquals("Create Next", Page.craftRestockBtn:GetText())

    local recipeID, amount
    Sim.Stub(Page, "CraftOperation", function(_, operation, n) recipeID, amount = operation.recipe.recipeID, n end)
    Page.craftRestockBtn:Click()
    assertEquals(Sim.RECIPE, recipeID)
    -- 24 / 12 of the second reagent
    assertEquals(2, amount)
end)

test("the restock button tracks all missing items", function()
    Setup()
    Restock:SetTracked(Sim.RECIPE, 2, 5)
    Restock:SetTracked(Sim.RECIPE, 3, 2)
    Sim.Stub(C_Item, "GetItemCount", function() return 1 end)
    assertCount(2, OpenFilter(Filter.Restock))

    assertEquals("Restock", Page.craftRestockBtn:GetText())
    Page.craftRestockBtn:Click()
    assertEquals(4, Recipes:GetTrackedAmount(Sim.RECIPE, 2))
    assertEquals(1, Recipes:GetTrackedAmount(Sim.RECIPE, 3))
    assertEquals(3, Recipes:GetTrackedAllocation(Sim.RECIPE, 3):GetQuality())
end)

test("restocking pauses below the minimum profit", function()
    Setup()
    Restock:SetTracked(Sim.RECIPE, 2, 5)
    Restock:SetTrackedMinProfit(Sim.RECIPE, 2, 900000)
    local rows = OpenFilter(Filter.Restock)
    assertEquals(0, rows[1].amount)
    assertEquals(5, rows[1].amountShown)
    assertFalse(Page.craftRestockBtn:IsEnabled())
end)
