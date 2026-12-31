local T = TestFlight
local Optimization, Operation, Reagents = T.Optimization, T.Operation, T.Reagents
local Method = Optimization.Method

local WEIGHTS, QUANTITIES = { 70, 45 }, { 6, 12 }
local PRICES = { { 10000, 20000, 90000 }, { 5000, 9000, 40000 } }

---The lowest price for exactly this many quality steps in a slot
local function GetSlotPrice(slot, steps)
    local quantity, prices, best = QUANTITIES[slot], PRICES[slot], math.huge
    for q3 = 0, math.floor(steps / 2) do
        local q2 = steps - 2 * q3
        if q2 + q3 <= quantity then
            best = math.min(best, (quantity - q2 - q3) * prices[1] + q2 * prices[2] + q3 * prices[3])
        end
    end
    return best
end

---Call a function for all reagent combinations with one of the qualities
---@param fn fun(price: number, skill: number)
local function ForEachCombination(minSkill, maxSkill, fn)
    for a = 0, 12 do
        for b = 0, 24 do
            local skill = 180 + (a * WEIGHTS[1] + b * WEIGHTS[2]) / 12
            if skill >= minSkill and skill < maxSkill then fn(GetSlotPrice(1, a) + GetSlotPrice(2, b), skill) end
        end
    end
end

test("the cheapest reagents beat every other combination", function()
    local operations = Optimization:GetRecipeAllocations(Sim.GetRecipe(), Method.Cost)
    for quality, minSkill in pairs({ [2] = 0, [3] = 200, [4] = 320 }) do
        local price = math.huge
        ForEachCombination(minSkill, math.huge, function(p) price = math.min(price, p) end)
        assertEquals(price, operations[quality]:GetReagentPrice(), "quality " .. quality)
        assertEquals(quality, operations[quality]:GetQuality())
    end
    assertNil(operations[1])
    assertNil(operations[5])
end)

test("the most profitable quality wins", function()
    RECrystallize_Prices[Sim.RESULT] = 1000000
    -- All qualities sell for the same price
    assertEquals(2, Optimization:GetRecipeAllocation(Sim.GetRecipe(), Method.Profit):GetQuality())

    -- Quality 3 costs 2g 40s more, and quality 4 costs more than its better price
    Sim.Stub(T.Recipes, "GetResult", function(_, _, info, _, quality) return 900000 + (quality or info.craftingQuality) end)
    RECrystallize_Prices[900002], RECrystallize_Prices[900003], RECrystallize_Prices[900004] = 1000000, 1100000, 1110000
    T.Cache:ClearAll()
    local operation = Optimization:GetRecipeAllocation(Sim.GetRecipe(), Method.Profit)
    assertEquals(3, operation:GetQuality())
    assertEquals(1100000 * 0.95 - 144000, operation:GetProfit())
end)

test("recipes without a sell price have no profit to optimize", function()
    assertNil(Optimization:GetRecipeAllocations(Sim.GetRecipe(), Method.Profit))
    assertNotNil(Optimization:GetRecipeAllocations(Sim.GetRecipe(), Method.Profit, true))
end)

test("concentration raises the result by one quality", function()
    Sim.Stub(Sim, "maxConcentration", 100)
    local operation = Operation:Create(Sim.GetRecipe(), nil, nil, true)
    assertEquals(2, operation:GetQuality())
    assertEquals(3, operation:GetResultQuality())
    assertEquals(2, operation:WithConcentration(false):GetResultQuality())
end)

test("the concentration cost of other reagents is estimated correctly", function()
    Sim.Stub(Sim, "maxConcentration", 100)
    local operation = Operation:Create(Sim.GetRecipe(), nil, nil, true)
    assertAlmostEquals(25 + 75 * 20 / 120, operation:GetConcentrationCost(), 0.001)
    -- 120 weight adds 10 skill
    assertAlmostEquals(25 + 75 * 10 / 120, operation:GetConcentrationCost(120), 0.5)
end)

test("the best profit per concentration beats every other combination", function()
    RECrystallize_Prices[Sim.RESULT] = 1000000
    Sim.Stub(Sim, "maxConcentration", 100)
    local operations = Optimization:GetRecipeAllocations(Sim.GetRecipe(), Method.ProfitPerConcentration)

    for quality, bounds in pairs({ [2] = { 80, 200 }, [3] = { 200, 320 } }) do
        local best = 0
        ForEachCombination(bounds[1], bounds[2], function(price, skill)
            best = math.max(best, (950000 - price) / (25 + 75 * (bounds[2] - skill) / 120))
        end)
        local value = operations[quality]:GetProfitPerConcentration()
        assertEquals(quality, operations[quality]:GetQuality())
        assertAlmostEquals(1, value / best, 0.01, "quality " .. quality)
    end
end)

test("ingenuity makes concentration more valuable", function()
    RECrystallize_Prices[Sim.RESULT] = 1000000
    Sim.Stub(Sim, "maxConcentration", 100)
    Sim.Stub(Sim, "bonusStats", { Sim.CreateBonusStat("IG", 50) })
    local operation = Operation:Create(Sim.GetRecipe(), nil, nil, true)
    local value, ingenuity = operation:GetProfitPerConcentration()
    -- Half of the crafts return half of the concentration
    local plain = operation:GetProfit() / operation:GetConcentrationCost()
    assertAlmostEquals(plain / 0.75, value, 0.01)
    assertAlmostEquals(value - plain, ingenuity, 0.01)
end)

test("finishing reagents are used if they pay off", function()
    RECrystallize_Prices[Sim.RESULT] = 1000000
    Sim.Stub(Sim, "bonusStats", { Sim.CreateBonusStat("RC", 100) })
    Sim.Stub(Sim, "finishingReagents", { 222885, 222886, 222887 })
    Sim.Stub(Reagents, "IsLocked", function() return false end)
    Sim.Stub(C_TradeSkillUI, "GetItemReagentQualityByItemInfo", function(itemID) return itemID - 222884 end)

    local function GetFinishingReagent(price)
        RECrystallize_Prices[222887] = price
        T.Cache:ClearAll()
        local operation = Optimization:GetRecipeAllocation(Sim.GetRecipe(), Method.Profit)
        local reagent = operation:GetOptionalReagents()[1]
        return reagent and reagent.reagent.itemID
    end
    -- It saves another 7.5% of the reagents, which are worth 12g
    assertEquals(222887, GetFinishingReagent(8000))
    assertNil(GetFinishingReagent(10000))
end)

test("a tradable reagent with extra skill is used if it is cheaper", function()
    Sim.Stub(Sim, "finishingReagents", { 225673 })
    Sim.Stub(Reagents, "IsLocked", function() return false end)
    RECrystallize_Prices[225673] = 1000

    local operation = Optimization:GetRecipeAllocations(Sim.GetRecipe(), Method.Cost)[3]
    assertEquals(3, operation:GetQuality())
    assertEquals(121000, operation:GetReagentPrice())
end)

test("operations with the same reagents share a key", function()
    local recipe = Sim.GetRecipe()
    assertEquals(Operation:Create(recipe):GetKey(), Operation:Create(recipe, {}):GetKey())
    assertNotEquals(Operation:Create(recipe):GetKey(), Operation:Create(recipe, nil, nil, true):GetKey())
    assertNotEquals(Operation:Create(recipe):GetKey(), Operation:Create(recipe, nil, nil, nil, 10):GetKey())
end)
