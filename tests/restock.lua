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
