-- Shared setup for the tests and screenshots, loaded first because test files run in alphabetical order.
-- This only runs in wow-ui-sim. `A_Admin` is the simulator's API for faking game state.

-- The simulator runs Lua slower than the game, so raise the addon CPU limit.
SetCVar("luaScriptBucketThrottleMaxMsBurstRestricted", "600000")
SetCVar("luaScriptBucketThrottleMaxMsPerSecondRestricted", "600000")

-- Time only moves when a test calls Sim.Tick.
A_Admin.SetManualClock(0)

Sim = {}

---Advance the game by n frames of 50 ms.
---@param n number
function Sim.Tick(n)
    for _ = 1, n do A_Admin.AdvanceTime(0.05) end
end

---------------------------------------
--               Reset
---------------------------------------

local stubs = {}

---Replace a function or value until the end of the test.
---@param tbl table
---@param key any
---@param value any
function Sim.Stub(tbl, key, value)
    table.insert(stubs, { tbl, key, rawget(tbl, key) })
    tbl[key] = value
end

---Count how often an event is triggered, and keep its last arguments.
---@param registry table
---@param event string
---@return table calls `n` is the number of calls, followed by the last arguments
function Sim.Listen(registry, event)
    local calls = { n = 0 }
    registry:RegisterCallback(event, function(_, ...)
        local n = calls.n + 1
        wipe(calls)
        calls.n = n
        for i = 1, select("#", ...) do calls[i] = (select(i, ...)) end
    end, calls)
    table.insert(stubs, function() registry:UnregisterCallback(event, calls) end)
    return calls
end

local basePrices
local accountDefaults = CopyTable(TestFlightDB)

function Sim.OpenWindow()
    if ProfessionsFrame:IsShown() then return ProfessionsFrame:SetTab(ProfessionsFrame.recipesTabID) end
    C_TradeSkillUI.OpenTradeSkill(164)
    Sim.Tick(20)
end

---Go back to a player without experiments, tracked recipes, buffs or a filter, and with the default settings and prices.
function Sim.Reset()
    for i = #stubs, 1, -1 do
        local stub = table.remove(stubs)
        if type(stub) == "function" then stub() else rawset(stub[1], stub[2], stub[3]) end
    end

    -- The crafting window stays open during all tests
    Sim.OpenWindow()

    local T = TestFlight
    T:Disable()
    -- The form saves its quality and reagents for a tracked recipe, so it must not show the one that tests track
    local recipe = T.GUI.RecipeForm.CraftingForm:GetRecipe()
    if recipe and recipe.recipeID ~= Sim.FIXED_SKILL_RECIPE then
        C_TradeSkillUI.OpenRecipe(Sim.FIXED_SKILL_RECIPE)
        Sim.Tick(5)
    end
    T.GUI.RecipeFormContainer.CraftingPage:SetFilterSelected(nil)

    for _, isRecraft in ipairs({ false, true }) do
        for _, recipeID in ipairs(CopyTable(C_TradeSkillUI.GetRecipesTracked(isRecraft))) do
            C_TradeSkillUI.SetRecipeTracked(recipeID, false, isRecraft)
        end
        for _, tbl in ipairs({
            T.Recipes.trackedAllocations, T.Orders.tracked, T.Orders.trackedAllocations, T.Orders.creatingProvided,
            TestFlightCharDB.tracked, TestFlightCharDB.qualities
        }) do
            wipe(tbl[isRecraft])
        end
    end
    wipe(T.Orders.trackedAmounts)
    wipe(TestFlightCharDB.restock)
    wipe(TestFlightCharDB.restockMinProfits)
    wipe(TestFlightCharDB.costs)

    -- The settings keep a reference to the table
    wipe(TestFlightDB)
    for key, value in pairs(CopyTable(accountDefaults)) do TestFlightDB[key] = value end

    wipe(RECrystallize_Prices)
    for itemID, price in pairs(basePrices) do RECrystallize_Prices[itemID] = price end
    T.Prices.SOURCE = nil

    A_Admin.ClearBuffs()
    A_Admin.ClearBags()
    T.Cache:ClearAll()
    Sim.Tick(2)
end

-- Every test starts and ends with a reset
local originalTest = test
function test(name, fn)
    originalTest(name, function()
        Sim.Reset()
        local success, message = xpcall(fn, function(message) return message end)
        Sim.Reset()
        if not success then error(message, 0) end
    end)
end

---------------------------------------
--           Everforged Helm
---------------------------------------

-- The simulator knows this recipe, but not its qualities and crafting numbers. They are added here.
-- The skill formula follows the game: better reagents add up to 40% of the difficulty, by weight.

Sim.RECIPE = 450224
Sim.DIFFICULTY = 400
Sim.BASE_SKILL = 180

-- A recipe with qualities, but without reagents that change the skill
Sim.FIXED_SKILL_RECIPE = 1229598

Sim.RESULT = 222433

-- These start out empty. Change them with Sim.Stub.
-- The most concentration a craft can cost. The cost falls to a quarter as the skill rises to the next quality.
Sim.maxConcentration = 0
-- Resourcefulness, multicraft and ingenuity of the player
Sim.bonusStats = {}
-- Item IDs for an optional finishing slot
Sim.finishingReagents = nil

local QUALITY_IDS = { 4, 5, 6, 7, 8 }
local QUALITY_RECORD = [[{
    "quality": #, "icon": "Professions-Icon-Quality-Tier#", "iconSmall": "Professions-Icon-Quality-Tier#-Small",
    "iconInventory": "Professions-Icon-Quality-Tier#-Inv", "iconMixed": "Professions-Icon-Quality-Mixed",
    "iconChat": "Professions-ChatIcon-Quality-Tier#", "iconAppear": "GemAppear_T#_Flipbook", "iconDissolve": "GemDissolve_T#_Flipbook",
    "barFill": "Skillbar_Fill_Flipbook_Blacksmithing", "barHighlight": "Professions-QualityBar-Highlight-T#",
    "barBackground": "Professions-QualityBar-BarBGx2-Tier#", "barBackgroundCap": "Professions-QualityBar-BarBGx2-Tier5Cap"
}]]
local BREAKPOINTS = { 0, 0.2, 0.5, 0.8, 1 }
local REAGENT_SKILL = 0.4

-- Item IDs by reagent quality, with weight, quantity and prices in copper
local REAGENTS = {
    { items = { 222423, 222424, 222425 }, weight = 70, quantity = 6, prices = { 10000, 20000, 90000 } },
    { items = { 222426, 222427, 222428 }, weight = 45, quantity = 12, prices = { 5000, 9000, 40000 } },
}

for quality in ipairs(QUALITY_IDS) do
    for _, recipeID in ipairs({ Sim.RECIPE, Sim.FIXED_SKILL_RECIPE }) do
        A_Admin.SetCraftingQualityRecord("recipe", recipeID, quality, (QUALITY_RECORD:gsub("#", tostring(quality))))
    end
end

local ranks, maxWeight = {}, 0
for _, slot in ipairs(REAGENTS) do
    maxWeight = maxWeight + slot.weight * slot.quantity * 2
    for rank, itemID in ipairs(slot.items) do
        ranks[itemID] = { rank = rank, weight = slot.weight }
        RECrystallize_Prices[itemID] = slot.prices[rank]
        A_Admin.SetCraftingQualityRecord("reagent", itemID, nil, (QUALITY_RECORD:gsub("#", tostring(rank))))
    end
end

basePrices = CopyTable(RECrystallize_Prices)

-- The simulator doesn't know the recipes of the buffs or the selected expansion of a profession
local auraRecipes = {}
for _, info in pairs(TestFlight.Constants.AURAS) do
    if info.RECIPE then auraRecipes[info.RECIPE] = true end
end

function C_TradeSkillUI.GetProfessionChildSkillLineID()
    return C_TradeSkillUI.GetChildProfessionInfo().professionID
end

local GetRecipeInfo = C_TradeSkillUI.GetRecipeInfo
function C_TradeSkillUI.GetRecipeInfo(recipeID, ...)
    local info = GetRecipeInfo(recipeID, ...)
    if info and (recipeID == Sim.RECIPE or recipeID == Sim.FIXED_SKILL_RECIPE) then
        info.supportsQualities, info.supportsCraftingStats = true, true
        info.maxQuality, info.qualityIDs = 5, QUALITY_IDS
        info.learned = true
    end
    if not info and auraRecipes[recipeID] then info = { recipeID = recipeID, name = "Buff", learned = false } end
    return info
end

local GetRecipeSchematic = C_TradeSkillUI.GetRecipeSchematic
function C_TradeSkillUI.GetRecipeSchematic(recipeID, ...)
    -- The addon uses this recipe as a template for reagent allocations. The simulator doesn't know it, but any other recipe will do.
    if recipeID == 898 then recipeID = Sim.RECIPE end

    local recipe = GetRecipeSchematic(recipeID, ...)
    if recipe then recipe.isRecraft = (...) == true end
    if recipe and recipeID == Sim.RECIPE then
        recipe.hasCraftingOperationInfo = true
        recipe.recipeType = Enum.TradeskillRecipeType.Item
        for i, slot in ipairs(recipe.reagentSlotSchematics) do
            slot.dataSlotType = Enum.TradeskillSlotDataType.ModifiedReagent
            slot.reagents = {}
            for j, itemID in ipairs(REAGENTS[i].items) do slot.reagents[j] = { itemID = itemID } end
        end
        if Sim.finishingReagents then
            local slot = CopyTable(recipe.reagentSlotSchematics[1])
            slot.slotIndex, slot.dataSlotIndex = 3, 3
            slot.reagentType, slot.required, slot.quantityRequired = Enum.CraftingReagentType.Finishing, false, 1
            slot.reagents = {}
            for j, itemID in ipairs(Sim.finishingReagents) do slot.reagents[j] = { itemID = itemID } end
            recipe.reagentSlotSchematics[3] = slot
        end
    elseif recipe and recipeID == Sim.FIXED_SKILL_RECIPE then
        recipe.hasCraftingOperationInfo = true
        recipe.recipeType = Enum.TradeskillRecipeType.Item
    elseif not recipe and auraRecipes[recipeID] then
        recipe = {
            recipeID = recipeID, name = "Buff", isRecraft = false, recipeType = Enum.TradeskillRecipeType.Item, outputItemID = Sim.RESULT,
            hasCraftingOperationInfo = false, reagentSlotSchematics = {}, quantityMin = 1, quantityMax = 1
        }
    end
    return recipe
end

function C_TradeSkillUI.GetCraftingOperationInfo(recipeID, reagents)
    if recipeID ~= Sim.RECIPE and recipeID ~= Sim.FIXED_SKILL_RECIPE then return end

    local weight, bonusSkill = 0, 0
    for _, info in ipairs(reagents) do
        local item = ranks[info.reagent.itemID]
        if item then
            weight = weight + info.quantity * item.weight * (item.rank - 1)
        else
            bonusSkill = bonusSkill + TestFlight.Reagents:GetStatBonus(info.reagent, "SK")
        end
    end

    bonusSkill = bonusSkill + Sim.DIFFICULTY * REAGENT_SKILL * weight / maxWeight
    local progress = (Sim.BASE_SKILL + bonusSkill) / Sim.DIFFICULTY
    local quality = #BREAKPOINTS
    while progress < BREAKPOINTS[quality] do quality = quality - 1 end
    local lower, upper = BREAKPOINTS[quality], BREAKPOINTS[quality + 1] or 1
    local concentration = upper > lower and Sim.maxConcentration * (0.25 + 0.75 * (upper - progress) / (upper - lower)) or 0

    return {
        recipeID = recipeID,
        baseDifficulty = Sim.DIFFICULTY, bonusDifficulty = 0,
        baseSkill = Sim.BASE_SKILL, bonusSkill = bonusSkill,
        isQualityCraft = true,
        quality = quality + (upper > lower and (progress - lower) / (upper - lower) or 0),
        craftingQuality = quality, craftingQualityID = QUALITY_IDS[quality], guaranteedCraftingQualityID = QUALITY_IDS[quality],
        lowerSkillThreshold = lower * Sim.DIFFICULTY, upperSkillTreshold = upper * Sim.DIFFICULTY,
        craftingDataID = 1, concentrationCurrencyID = 0, concentrationCost = concentration, ingenuityRefund = concentration / 2,
        bonusStats = CopyTable(Sim.bonusStats),
    }
end

function C_TradeSkillUI.GetCraftingOperationInfoForOrder(recipeID, reagents, orderID)
    -- The game raises an error here, too
    assert(type(orderID) == "number", "bad argument #3 to 'GetCraftingOperationInfoForOrder'")
    return C_TradeSkillUI.GetCraftingOperationInfo(recipeID, reagents)
end

---------------------------------------
--              Helpers
---------------------------------------

---@param stat string Key in TestFlight's Constants.STATS
---@param percent number
---@return table bonusStat For Sim.bonusStats
function Sim.CreateBonusStat(stat, percent)
    return {
        bonusStatName = TestFlight.Constants.STATS[stat].NAME, bonusStatValue = percent * 10,
        ratingPct = percent, bonusRatingPct = percent, ratingDescription = ("Gives you a %.1f%% chance."):format(percent)
    }
end

---A patron order for the test recipe. The crafter provides all reagents.
---@param orderID? number
---@param values? table
function Sim.CreateOrder(orderID, values)
    return Mixin({
        orderID = orderID, spellID = Sim.RECIPE, skillLineAbilityID = 1, isRecraft = false, itemID = Sim.RESULT,
        orderType = Enum.CraftingOrderType.Npc, orderState = Enum.CraftingOrderState.Created,
        minQuality = 3, tipAmount = 1000000, consortiumCut = 50000, expirationTime = 1000,
        reagents = {}, npcOrderRewards = {}, isFulfillable = false, customerGuid = "Creature-0-1", customerName = "Patron",
    }, values or {})
end

---@return table recipe
function Sim.GetRecipe()
    return C_TradeSkillUI.GetRecipeSchematic(Sim.RECIPE, false)
end

---Select the test recipe in the crafting window, without an experiment and with no reagents from an earlier test.
---@return table form TestFlight's crafting form
function Sim.OpenRecipe()
    Sim.OpenWindow()
    TestFlight:Disable()
    C_TradeSkillUI.OpenRecipe(Sim.FIXED_SKILL_RECIPE)
    Sim.Tick(5)
    C_TradeSkillUI.OpenRecipe(Sim.RECIPE)
    Sim.Tick(20)

    local form = TestFlight.GUI.RecipeForm.CraftingForm
    local recipe = form:GetRecipe()
    assert(recipe and recipe.recipeID == Sim.RECIPE, "The test recipe is not selected")
    return form
end
