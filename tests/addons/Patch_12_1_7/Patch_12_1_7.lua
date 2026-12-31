-- The simulator loads the UI code of 12.1.5. This applies changes of 12.1.7 before TestFlight adds its controls.
-- It only takes things away, so what works here also works in 12.1.5. Remove it once the simulator has moved to 12.1.7.

C_AddOns.LoadAddOn("Blizzard_Professions")

local craftingPage = ProfessionsFrame.CraftingPage

-- The checkboxes use CheckboxWithLabelTemplate, which has a "Text" key but no "text" alias
for _, form in ipairs({ craftingPage.SchematicForm, ProfessionsFrame.OrdersPage.OrderView.OrderDetails.SchematicForm }) do
    form.AllocateBestQualityCheckbox.text = nil
    form.TrackRecipeCheckbox.text = nil
end

-- The buttons are created without motionScriptsWhileDisabled, so they have no tooltip while disabled
craftingPage.CreateButton:SetMotionScriptsWhileDisabled(false)
craftingPage.CreateAllButton:SetMotionScriptsWhileDisabled(false)
