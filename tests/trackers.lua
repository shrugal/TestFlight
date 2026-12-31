local T = TestFlight
local Recipes, Orders = T.Recipes, T.Orders
local ReagentsTracker = T.GUI.ObjectiveTracker.ReagentsTracker

local function Update()
    Sim.Tick(5)
    ObjectiveTrackerFrame:Update()
    Sim.Tick(20)
end

---@return table<string, string[]> lines by header
local function GetBlocks(module)
    local blocks = {}
    for _, block in pairs(module.usedBlocks[module.blockTemplate] or {}) do
        local lines = {}
        for _, line in pairs(block.usedLines) do
            if line.Text and line.Text:GetText() then tinsert(lines, line.Text:GetText()) end
        end
        blocks[block.HeaderText:GetText()] = lines
    end
    return blocks
end

test("the recipe tracker shows the amount and all needed reagents", function()
    Recipes:SetTracked(Sim.RECIPE)
    Recipes:SetTrackedAmount(Sim.RECIPE, 2)
    Update()

    local text = table.concat(GetBlocks(ProfessionsRecipeTracker)["2 Everforged Helm"], "\n")
    assertContains(text, "0/12")
    assertContains(text, "0/24")
end)

test("the recipe tracker counts orders", function()
    Orders:SetTracked(Sim.CreateOrder(1))
    Orders:SetTracked(Sim.CreateOrder(2))
    Recipes:SetTrackedAmount(Sim.RECIPE, 1)
    Update()
    assertNotNil(GetBlocks(ProfessionsRecipeTracker)["3 Everforged Helm"])
end)

test("the reagents tracker lists missing and owned reagents above the recipes", function()
    Sim.Stub(ItemUtil, "GetCraftingReagentCount", function(itemID) return itemID == 222423 and 5 or 0 end)
    Recipes:SetTracked(Sim.RECIPE)
    Recipes:SetTrackedAmount(Sim.RECIPE, 2)
    Update()

    local blocks = GetBlocks(ReagentsTracker.module)
    assertCount(2, blocks[ADDON_MISSING])
    assertContains(table.concat(blocks[ADDON_MISSING], "\n"), "7 Sanctified Alloy")
    assertContains(blocks.Owned[1], "5/12")
    assertTrue(ReagentsTracker.module:GetTop() > ProfessionsRecipeTracker:GetTop())
end)

test("the reagents tracker can be turned off", function()
    Recipes:SetTracked(Sim.RECIPE)
    Update()
    assertTrue(ReagentsTracker.module:IsVisible())

    local setting = Settings.GetSetting("reagents")
    setting:SetValue(false)
    local visible = ReagentsTracker.module:IsVisible()
    setting:SetValue(true)
    assertFalse(visible)
    assertTrue(ReagentsTracker.module:IsVisible())
end)

test("clicking a reagent that is being crafted opens its recipe", function()
    local line = { itemID = Sim.RESULT, itemName = "Everforged Helm" }
    local button = { GetParent = function() return line end }
    local opened
    Sim.Stub(C_TradeSkillUI, "OpenRecipe", function(recipeID) opened = recipeID end)
    Sim.Stub(C_TradeSkillUI, "IsRecipeProfessionLearned", function() return true end)
    Recipes:SetTracked(Sim.RECIPE)
    ReagentsTracker.module:LineOnClick(button, "LeftButton")
    assertEquals(Sim.RECIPE, opened)
end)

---------------------------------------
--         World Quest Tracker
---------------------------------------

test("the addon World Quest Tracker is placed below the reagents tracker", function()
    local point
    Sim.Stub(_G, "WorldQuestTrackerAddon", { TrackerHeight = 100, db = { profile = { tracker_attach_to_questlog = true } } })
    Sim.Stub(_G, "WorldQuestTrackerScreenPanel", { IsVisible = function() return true end, SetPoint = function(_, ...) point = { ... } end })
    Sim.Stub(T.GUI.ObjectiveTracker.ReagentsTracker, "module", { IsVisible = function() return true end, GetHeight = function() return 50 end })
    Sim.Stub(ObjectiveTrackerFrame, "GetPoint", function() return "TOPRIGHT", UIParent, "TOPRIGHT", -5, -10 end)

    T.GUI.ObjectiveTracker.WorldQuestTracker:RefreshTrackerAnchor()
    assertEquals(-15, point[4])
    assertEquals(-180, point[5])

    point = nil
    WorldQuestTrackerAddon.db.profile.tracker_attach_to_questlog = false
    T.GUI.ObjectiveTracker.WorldQuestTracker:RefreshTrackerAnchor()
    assertNil(point)
end)
