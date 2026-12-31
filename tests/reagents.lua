local T = TestFlight
local Reagents, Recipes, Orders, Operation = T.Reagents, T.Recipes, T.Orders, T.Operation

---@param owned table<number, number>
local function Own(owned)
    Sim.Stub(ItemUtil, "GetCraftingReagentCount", function(itemID) return owned[itemID] or 0 end)
    Sim.Stub(ProfessionsUtil, "GetReagentQuantityInPossession", function(reagent) return owned[reagent.itemID] or 0 end)
end

test("weights decide how much skill reagents add", function()
    local recipe = Sim.GetRecipe()
    local slots = Reagents:GetQualitySlots(recipe)
    assertCount(2, slots)
    assertEquals(1920, Reagents:GetMaxWeight(slots))
    assertEquals(0, Reagents:GetCheapestWeight(slots))

    local base, range = Reagents:GetSkillBounds(recipe)
    assertEquals(180, base)
    assertEquals(160, range)
    assertEquals(12, Reagents:GetWeightPerSkill(recipe))

    -- The second quality of the first reagent is the cheapest now
    RECrystallize_Prices[222424] = 5000
    assertEquals(6 * 70, Reagents:GetCheapestWeight(slots))
end)

test("a chosen reagent with extra skill raises the skill range", function()
    -- 225673 gives 40 skill and has no price
    Sim.Stub(Sim, "finishingReagents", { 225673 })
    local recipe = Sim.GetRecipe()
    assertEquals(180, (Reagents:GetSkillBounds(recipe)))
    assertEquals(220, (Reagents:GetSkillBounds(recipe, nil, { { reagent = { itemID = 225673 }, dataSlotIndex = 3, quantity = 1 } })))
    assertEquals(180, (Reagents:GetSkillBounds(recipe)))
end)

test("the number of possible crafts follows the scarcest reagent", function()
    local recipe = Sim.GetRecipe()
    local operation = Operation:Create(recipe)
    Own({ [222423] = 20, [222426] = 30 })
    assertEquals(2, operation:GetMaxCraftAmount())
    assertTrue(operation:IsCraftable())

    Own({ [222423] = 20, [222426] = 11 })
    assertEquals(0, operation:GetMaxCraftAmount())
    assertFalse(operation:HasAllReagents())
end)

test("needed reagents are missing, owned or crafted", function()
    Own({ [222423] = 5 })
    Recipes:SetTracked(Sim.RECIPE)
    Recipes:SetTrackedAmount(Sim.RECIPE, 2)

    -- Another recipe makes 4 of the second reagent
    Recipes:SetTracked(Sim.FIXED_SKILL_RECIPE)
    local empty = { recipeID = Sim.FIXED_SKILL_RECIPE, reagentSlotSchematics = {}, quantityMin = 4 }
    local GetRecipeSchematic = C_TradeSkillUI.GetRecipeSchematic
    Sim.Stub(C_TradeSkillUI, "GetRecipeSchematic", function(recipeID, ...)
        return recipeID == Sim.FIXED_SKILL_RECIPE and empty or GetRecipeSchematic(recipeID, ...)
    end)
    Sim.Stub(C_TradeSkillUI, "GetRecipeOutputItemData", function(recipeID)
        return { itemID = recipeID == Sim.FIXED_SKILL_RECIPE and 222426 or Sim.RESULT }
    end)

    local reagents, missing, owned, crafting, provided = Reagents:GetTrackedBySource()
    assertTableEquals({ [222423] = 12, [222426] = 24 }, reagents)
    assertTableEquals({ [222423] = 7, [222426] = 20 }, missing)
    assertTableEquals({ [222423] = 5 }, owned)
    assertTableEquals({ [222426] = 4 }, crafting)
    assertTableEquals({}, provided)
end)

test("recipes and orders share the owned reagents", function()
    Own({ [222423] = 10 })
    Recipes:SetTracked(Sim.RECIPE)
    Orders:SetTracked(Sim.CreateOrder(1))
    local reagents, missing = Reagents:GetTrackedBySource()
    assertEquals(12, reagents[222423])
    assertEquals(2, missing[222423])
end)

test("a customer provides reagents of an order", function()
    local slot = Sim.GetRecipe().reagentSlotSchematics[1]
    local order = Sim.CreateOrder(1, { reagents = { { slotIndex = 1, reagentInfo = { reagent = { itemID = 222425 }, dataSlotIndex = slot.dataSlotIndex, quantity = 6 } } } })
    assertTrue(Reagents:IsProvided(slot, order))
    assertFalse(Reagents:IsProvided(Sim.GetRecipe().reagentSlotSchematics[2], order))
    assertFalse(Reagents:IsProvided(slot))
    assertEquals(6 * 2 * 70, Reagents:GetMaxWeight({ slot }))
    assertCount(1, Reagents:GetQualitySlots(Sim.GetRecipe(), order))

    -- The rank 3 reagents of the customer add 70 skill
    assertEquals(250, (Reagents:GetSkillBounds(Sim.GetRecipe(), Reagents:GetQualitySlots(Sim.GetRecipe(), order), nil, order)))
end)

test("the tooltip shows the skill of a reagent", function()
    Sim.OpenRecipe()
    local function GetLines(itemID)
        local lines = {}
        local link = select(2, C_Item.GetItemInfo(itemID))
        Sim.Stub(C_TradeSkillUI, "GetItemReagentQualityByItemInfo", function() return itemID - 222422 end)
        T.GUI:TooltipPostCall({ GetItem = function() return "", link end, AddDoubleLine = function(_, label, value) lines[label] = value end })
        return lines
    end
    assertTableEquals({}, GetLines(222424))

    TestFlightDB.tooltip = true
    -- 160 skill * 70 / 1920
    assertTableEquals({ ["Craft weight"] = "70 (70)", ["Craft skill"] = 5.8 }, GetLines(222424))
end)
