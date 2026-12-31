local T = TestFlight
local Recipes, Operation = T.Recipes, T.Operation
local FIXED = Sim.FIXED_SKILL_RECIPE

local function Track(amount)
    local recipe = Sim.GetRecipe()
    Recipes:SetTracked(recipe)
    if amount then Recipes:SetTrackedAmount(recipe, amount) end
    return recipe
end

test("a recipe is tracked once by default", function()
    local recipe = Sim.GetRecipe()
    assertFalse(Recipes:IsTracked(recipe))
    assertNil(Recipes:GetTrackedAmount(recipe))

    Track()
    assertTrue(Recipes:IsTracked(recipe))
    assertEquals(1, Recipes:GetTrackedAmount(recipe))
    assertEquals(1, Recipes:GetTrackedAmountTotal(recipe))

    Recipes:SetTracked(recipe, false)
    assertFalse(Recipes:IsTracked(recipe))
end)

test("the tracked amount is saved and forgotten with the recipe", function()
    local calls = Sim.Listen(Recipes, Recipes.Event.TrackedAmountUpdated)
    local recipe = Track(3)
    Recipes:SetTrackedAmount(recipe, 3)
    assertEquals(3, Recipes:GetTrackedAmount(recipe))
    assertEquals(3, TestFlightCharDB.tracked[false][Sim.RECIPE])
    assertEquals(1, calls.n)

    Recipes:SetTrackedAmount(recipe, -5)
    assertEquals(0, Recipes:GetTrackedAmount(recipe))

    Recipes:SetTracked(recipe, false)
    assertNil(TestFlightCharDB.tracked[false][Sim.RECIPE])
end)

test("qualities can be tracked separately", function()
    local recipe = Track(2)
    Recipes:SetTrackedQuality(recipe, 3)
    Recipes:SetTrackedPerQuality(recipe, true)
    Recipes:SetTrackedAmount(recipe, 4, 5)

    assertTrue(Recipes:IsTrackedPerQuality(Sim.RECIPE))
    assertEquals(2, Recipes:GetTrackedAmount(recipe, 3))
    assertEquals(4, Recipes:GetTrackedAmount(recipe, 5))
    assertEquals(0, Recipes:GetTrackedAmount(recipe, 1))
    assertEquals(6, Recipes:GetTrackedAmountTotal(recipe))
    assertTableEquals({ 3, 5 }, Recipes:GetTrackedQualities(recipe))

    -- Only this quality is removed
    Recipes:SetTracked(recipe, false, 5)
    assertTrue(Recipes:IsTracked(recipe))
    assertTableEquals({ 3 }, Recipes:GetTrackedQualities(recipe))
end)

test("turning off separate qualities keeps the current quality", function()
    local recipe = Track(2)
    local operation = Operation:Create(recipe)
    Recipes:SetTrackedQuality(recipe, 3)
    Recipes:SetTrackedPerQuality(recipe, true)
    Recipes:SetTrackedAmount(recipe, 4, 5)
    Recipes:SetTrackedAllocation(recipe, operation, 3)

    Recipes:SetTrackedPerQuality(recipe, false)
    assertFalse(Recipes:IsTrackedPerQuality(Sim.RECIPE))
    assertEquals(2, Recipes:GetTrackedAmount(recipe))
    assertEquals(operation, Recipes:GetTrackedAllocation(recipe))
end)

test("separate qualities work without chosen reagents", function()
    local recipe = Track(2)
    Recipes:SetTrackedQuality(recipe, 3)

    Recipes:SetTrackedPerQuality(recipe, true)
    assertNil(Recipes:GetTrackedAllocation(recipe, 3))
    assertTableEquals({ [222423] = 12, [222426] = 24 }, Recipes:GetTrackedReagentAmounts())

    Recipes:SetTrackedPerQuality(recipe, false)
    assertNil(Recipes:GetTrackedAllocation(recipe))
    assertEquals(2, Recipes:GetTrackedAmount(recipe))
end)

test("the needed reagents follow the chosen ones", function()
    local recipe = Track(2)
    assertTableEquals({ [222423] = 12, [222426] = 24 }, Recipes:GetTrackedReagentAmounts())

    local slot = recipe.reagentSlotSchematics[1]
    Recipes:SetTrackedAllocation(recipe, Operation:Create(recipe):WithQualityReagents({
        { reagent = { itemID = 222423 }, dataSlotIndex = slot.dataSlotIndex, quantity = 2 },
        { reagent = { itemID = 222425 }, dataSlotIndex = slot.dataSlotIndex, quantity = 4 },
    }))
    assertTableEquals({ [222423] = 4, [222425] = 8, [222426] = 24 }, Recipes:GetTrackedReagentAmounts())
end)

test("crafted items are looked up by quality ID", function()
    local qualityIDs = {}
    Sim.Stub(C_TradeSkillUI, "GetRecipeOutputItemData", function(_, _, _, qualityID)
        tinsert(qualityIDs, qualityID or 0)
        return { itemID = 100 + (qualityID or 0) }
    end)

    local recipe = Track(2)
    assertTableEquals({ [100] = 2 }, Recipes:GetTrackedResultAmounts())

    -- The qualities 1 to 5 of this recipe have the IDs 4 to 8
    Recipes:SetTrackedQuality(recipe, 3)
    assertTableEquals({ [106] = 2 }, Recipes:GetTrackedResultAmounts())
end)

test("the concentration of tracked crafts adds up", function()
    Sim.Stub(Sim, "maxConcentration", 100)
    local recipe = Track(2)
    assertEquals(0, Recipes:GetTrackedConcentrationCost())

    -- Quality 2 goes from 80 to 200 skill, and the player has 180
    Recipes:SetTrackedAllocation(recipe, Operation:Create(recipe, nil, nil, true))
    local professionInfo = C_TradeSkillUI.GetProfessionInfoByRecipeID(Sim.RECIPE)
    assertAlmostEquals(2 * (25 + 75 * 20 / 120), Recipes:GetTrackedConcentrationCost(professionInfo), 0.001)
    assertEquals(0, Recipes:GetTrackedConcentrationCost({ professionID = 1 }))
end)

test("tracked recipes get their cheapest reagents on login", function()
    local recipe = Track(2)
    Recipes:SetTrackedQuality(recipe, 3)
    Recipes:LoadAllocations()
    Sim.Tick(50)

    local operation = Recipes:GetTrackedAllocation(recipe)
    assertEquals(3, operation:GetQuality())
    assertEquals(144000, operation:GetReagentPrice())
end)

test("recipes and recrafts are listed separately", function()
    Track()
    Recipes:SetTracked(Sim.RECIPE, true, true)
    Recipes:SetTracked(FIXED)

    local function Count(isRecraft)
        local n = 0
        for _ in Recipes:Enumerate(isRecraft) do n = n + 1 end
        return n
    end
    assertEquals(3, Count())
    assertEquals(2, Count(false))
    assertEquals(1, Count(true))
end)

test("the result depends on the quality", function()
    local recipe = C_TradeSkillUI.GetRecipeSchematic(Sim.RECIPE, false)
    assertEquals(Sim.RESULT, C_Item.GetItemInfoInstant(Recipes:GetResult(recipe, nil, nil, 3)))

    -- Weapon enchants from Dragonflight
    assertEquals(199999, Recipes:GetResult({ recipeID = 388930 }, nil, nil, 2))
    assertNil(Recipes:GetResult({ recipeID = Sim.RECIPE, isRecraft = true }))
end)
