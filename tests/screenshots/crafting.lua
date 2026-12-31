Sim.OpenRecipe()
TestFlight:Enable()
Sim.Tick(5)
TestFlight.GUI.RecipeForm.CraftingForm.decreaseBtn:Click()
Sim.Tick(20)
for i = 1, 4 do _G["StaticPopup" .. i]:Hide() end
