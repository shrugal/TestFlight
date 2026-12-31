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
--           Everforged Helm
---------------------------------------

-- The simulator knows this recipe, but not its qualities and crafting numbers. They are added here.
-- The skill formula follows the game: better reagents add up to 40% of the difficulty, by weight.

Sim.RECIPE = 450224
Sim.DIFFICULTY = 400
Sim.BASE_SKILL = 180

-- A recipe with qualities, but without reagents that change the skill
Sim.FIXED_SKILL_RECIPE = 1229598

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

local GetRecipeInfo = C_TradeSkillUI.GetRecipeInfo
function C_TradeSkillUI.GetRecipeInfo(recipeID, ...)
    local info = GetRecipeInfo(recipeID, ...)
    if info and (recipeID == Sim.RECIPE or recipeID == Sim.FIXED_SKILL_RECIPE) then
        info.supportsQualities, info.supportsCraftingStats = true, true
        info.maxQuality, info.qualityIDs = 5, QUALITY_IDS
        info.learned = true
    end
    return info
end

local GetRecipeSchematic = C_TradeSkillUI.GetRecipeSchematic
function C_TradeSkillUI.GetRecipeSchematic(recipeID, ...)
    -- The addon uses this recipe as a template for reagent allocations. The simulator doesn't know it, but any other recipe will do.
    if recipeID == 898 then recipeID = Sim.RECIPE end

    local recipe = GetRecipeSchematic(recipeID, ...)
    if recipe and recipeID == Sim.RECIPE then
        recipe.hasCraftingOperationInfo = true
        recipe.recipeType = Enum.TradeskillRecipeType.Item
        for i, slot in ipairs(recipe.reagentSlotSchematics) do
            slot.dataSlotType = Enum.TradeskillSlotDataType.ModifiedReagent
            slot.reagents = {}
            for j, itemID in ipairs(REAGENTS[i].items) do slot.reagents[j] = { itemID = itemID } end
        end
    elseif recipe and recipeID == Sim.FIXED_SKILL_RECIPE then
        recipe.hasCraftingOperationInfo = true
        recipe.recipeType = Enum.TradeskillRecipeType.Item
    end
    return recipe
end

function C_TradeSkillUI.GetCraftingOperationInfo(recipeID, reagents)
    if recipeID ~= Sim.RECIPE and recipeID ~= Sim.FIXED_SKILL_RECIPE then return end

    local weight = 0
    for _, info in ipairs(reagents) do
        local item = ranks[info.reagent.itemID]
        weight = weight + info.quantity * item.weight * (item.rank - 1)
    end

    local bonusSkill = Sim.DIFFICULTY * REAGENT_SKILL * weight / maxWeight
    local progress = (Sim.BASE_SKILL + bonusSkill) / Sim.DIFFICULTY
    local quality = #BREAKPOINTS
    while progress < BREAKPOINTS[quality] do quality = quality - 1 end
    local lower, upper = BREAKPOINTS[quality], BREAKPOINTS[quality + 1] or 1

    return {
        recipeID = recipeID,
        baseDifficulty = Sim.DIFFICULTY, bonusDifficulty = 0,
        baseSkill = Sim.BASE_SKILL, bonusSkill = bonusSkill,
        isQualityCraft = true,
        quality = quality + (upper > lower and (progress - lower) / (upper - lower) or 0),
        craftingQuality = quality, craftingQualityID = QUALITY_IDS[quality], guaranteedCraftingQualityID = QUALITY_IDS[quality],
        lowerSkillThreshold = lower * Sim.DIFFICULTY, upperSkillTreshold = upper * Sim.DIFFICULTY,
        craftingDataID = 1, concentrationCurrencyID = 0, concentrationCost = 0, ingenuityRefund = 0,
        bonusStats = {},
    }
end

---------------------------------------
--              Helpers
---------------------------------------

---Open the crafting window with the test recipe selected, without an experiment and with no reagents from an earlier test.
---@return table form TestFlight's crafting form
function Sim.OpenRecipe()
    if not ProfessionsFrame:IsShown() then
        C_TradeSkillUI.OpenTradeSkill(164)
        Sim.Tick(20)
    end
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
