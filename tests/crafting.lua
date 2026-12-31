---@return number quality
local function GetQuality(form)
    return form.form:GetRecipeOperationInfo().craftingQuality
end

---@return table<number, number> quantities by item ID
local function GetReagents(form)
    local quantities = {}
    for slotIndex in ipairs(form:GetRecipe().reagentSlotSchematics) do
        for _, alloc in form.form.transaction:EnumerateAllocations(slotIndex) do
            quantities[alloc.reagent.itemID] = alloc.quantity
        end
    end
    return quantities
end

test("adds its controls to the crafting window", function()
    local form = Sim.OpenRecipe()
    assertTrue(form.experimentBox:IsVisible(), "The experiment box is not visible")
    assertFalse(form.experimentBox:GetChecked())
    assertFalse(TestFlight.enabled)
end)

test("puts the experiment box next to the best quality checkbox", function()
    local form = Sim.OpenRecipe()
    for _, name in ipairs({ "CraftingForm", "OrdersForm" }) do
        local form = TestFlight.GUI.RecipeForm[name]
        local _, anchor = form.experimentBox:GetPoint(1)
        assertEquals(form.form.AllocateBestQualityCheckbox.Text, anchor, name)
    end

    local gap = form.experimentBox:GetLeft() - form.form.AllocateBestQualityCheckbox.Text:GetRight()
    assertTrue(gap > 0 and gap < 40, "The experiment box is " .. gap .. " away from the label")
end)

test("the disabled create button explains that an experiment is active", function()
    Sim.OpenRecipe()
    TestFlight:Enable()
    Sim.Tick(5)

    local button = ProfessionsFrame.CraftingPage.CreateButton
    assertFalse(button:IsEnabled())
    assertTrue(button:GetMotionScriptsWhileDisabled(), "The create button has no tooltip while it is disabled")

    button:GetScript("OnEnter")(button)
    assertEquals("Experimentation mode is enabled.", GameTooltipTextLeft1:GetText())

    GameTooltip:Hide()
    TestFlight:Disable()
end)

test("experimenting unlocks reagents that the player doesn't have", function()
    local form = Sim.OpenRecipe()
    assertEquals(2, GetQuality(form))
    assertTableEquals({}, GetReagents(form))

    form.experimentBox:Click()
    Sim.Tick(5)
    assertTrue(TestFlight.enabled)
    assertEquals(4, GetQuality(form))
    assertTableEquals({ [222425] = 6, [222428] = 12 }, GetReagents(form))

    form.experimentBox:Click()
    Sim.Tick(5)
    assertFalse(TestFlight.enabled)
    assertEquals(2, GetQuality(form))
end)

test("the quality buttons pick the cheapest reagents", function()
    local form = Sim.OpenRecipe()
    TestFlight:Enable()
    Sim.Tick(5)
    assertEquals(4, GetQuality(form))

    -- Quality 3 needs 20 more skill. Six of the cheaper reagent at rank 2 give 22.5 for the lowest price.
    form.decreaseBtn:Click()
    Sim.Tick(20)
    assertEquals(3, GetQuality(form))
    assertTableEquals({ [222423] = 6, [222426] = 6, [222427] = 6 }, GetReagents(form))

    form.increaseBtn:Click()
    Sim.Tick(20)
    assertEquals(4, GetQuality(form))

    TestFlight:Disable()
end)

test("extra skill raises the quality", function()
    local form = Sim.OpenRecipe()
    TestFlight:Enable()
    TestFlight:SetExtraSkill(60)
    Sim.Tick(5)
    assertEquals(5, GetQuality(form))

    -- Extra skill ends with the experiment
    TestFlight:Disable()
    Sim.Tick(5)
    assertEquals(0, TestFlight.extraSkill)
end)

test("its checkboxes match the ones next to them", function()
    local crafting, orders = TestFlight.GUI.RecipeForm.CraftingForm, TestFlight.GUI.RecipeForm.OrdersForm
    local inputs = {
        [crafting] = { crafting.experimentBox, crafting.restockCheckbox, crafting.trackQualiyCheckbox },
        [orders] = { orders.experimentBox, orders.trackOrderBox },
    }

    for form, boxes in pairs(inputs) do
        for _, box in ipairs(boxes) do
            assertEquals("checkbox-minimal", box:GetNormalTexture():GetAtlas())
            assertEquals(form.form.TrackRecipeCheckbox:GetWidth(), box:GetWidth())
        end
    end
end)

test("its number inputs are as high as the checkboxes next to them", function()
    RECrystallize_Prices[222433] = 5000000
    local form = Sim.OpenRecipe()
    TestFlight.Restock:SetTracked(Sim.RECIPE, 2, 1)
    TestFlight.Recipes:SetTracked(form:GetRecipe(), true)
    Sim.Tick(20)

    for _, input in ipairs({ form.amountSpinner, form.restockAmountSpinner, form.restockMinProfitSpinner }) do
        assertTrue(input:IsVisible())
        assertAlmostEquals(form.restockCheckbox:GetHeight(), input:GetHeight() * input:GetScale(), 2)
        -- The arrow fills about 80% of its button
        for _, button in ipairs({ input.DecrementButton, input.IncrementButton }) do
            assertAlmostEquals(form.restockCheckbox:GetHeight(), button:GetHeight() * input:GetScale() * 0.8, 2)
        end
    end

    TestFlight.Recipes:SetTracked(form:GetRecipe(), false)
    TestFlight.Restock:SetTracked(Sim.RECIPE, 2, nil)
end)

test("the checkbox for separate qualities shows the icon of the highest quality", function()
    local form = Sim.OpenRecipe()
    TestFlight.Recipes:SetTracked(form:GetRecipe(), true)

    local GetRecipeInfo, GetQualityInfo = C_TradeSkillUI.GetRecipeInfo, C_TradeSkillUI.GetRecipeItemQualityInfo
    local GetFormRecipeInfo = form.form.GetRecipeInfo
    local texts = {}
    for _, maxQuality in ipairs({ 2, 3, 5 }) do
        form.form.GetRecipeInfo = function() return Mixin(GetRecipeInfo(Sim.RECIPE), { maxQuality = maxQuality }) end
        C_TradeSkillUI.GetRecipeItemQualityInfo = function(_, quality)
            if quality <= maxQuality then return { iconChat = "Professions-ChatIcon-Quality-Tier" .. quality } end
        end
        form:UpdateTrackQualityCheckbox()
        texts[maxQuality] = form.trackQualiyCheckbox.Text:GetText()
    end

    form.form.GetRecipeInfo = GetFormRecipeInfo
    C_TradeSkillUI.GetRecipeItemQualityInfo = GetQualityInfo
    TestFlight.Recipes:SetTracked(form:GetRecipe(), false)

    for _, maxQuality in ipairs({ 2, 3, 5 }) do
        assertTrue((texts[maxQuality] or ""):find("Tier" .. maxQuality, 1, true) ~= nil, "No icon for " .. maxQuality .. " qualities")
    end
end)
