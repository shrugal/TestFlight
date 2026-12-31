local T = TestFlight
local Buffs, Operation = T.Buffs, T.Operation
local BLACKSMITHING, ALCHEMY = Enum.Profession.Blacksmithing, Enum.Profession.Alchemy

-- Phials of Concentrated Ingenuity and Enhanced Ambidexterity, and Everburning Ignition for blacksmiths
local INGENUITY, SPEED, IGNITION = 432306, 432304, 453734

---------------------------------------
--               Buffs
---------------------------------------

test("buffs replace others in the same slot", function()
    -- Buffs belong to the selected expansion
    Sim.OpenRecipe()
    local auras = Buffs:SetAura("", INGENUITY, 2)
    assertEquals(INGENUITY .. ":2", auras)
    assertEquals(SPEED .. ":1", Buffs:SetAura(auras, SPEED))

    auras = Buffs:SetAura(auras, IGNITION, 5)
    assertEquals(2, Buffs:GetAuraLevel(INGENUITY, auras))
    assertEquals(5, Buffs:GetAuraLevel(IGNITION, auras))
    assertEquals(5, Buffs:GetAuraLevel("PROFESSION", auras))

    assertEquals(IGNITION .. ":5", Buffs:SetAura(auras, INGENUITY, 0))
    assertEquals(IGNITION .. ":5", Buffs:SubAura(auras, "PHIAL"))
    assertEquals(3, Buffs:GetAuraLevel(IGNITION, Buffs:SetAura(auras, IGNITION, 3)))
end)

test("merged buffs prefer the second ones or the highest level", function()
    local a, b = INGENUITY .. ":3", INGENUITY .. ":1"
    assertEquals(b, Buffs:MergeAuras(a, b))
    assertEquals(a, Buffs:MergeAuras(a, b, true))
    assertEquals(a, Buffs:MergeAuras(a, ""))
end)

test("buffs of other professions are left out", function()
    local auras = IGNITION .. ":1;" .. INGENUITY .. ":1"
    assertEquals(auras, Buffs:FilterAuras(auras, nil, 2872))
    assertEquals(INGENUITY .. ":1", Buffs:FilterAuras(auras, nil, 2871))
end)

test("missing buffs are found", function()
    local wanted = INGENUITY .. ":2"
    assertEquals(INGENUITY, (Buffs:GetMissingAura(wanted, "")))
    assertEquals(INGENUITY, (Buffs:GetMissingAura(wanted, INGENUITY .. ":1")))
    assertNil(Buffs:GetMissingAura(wanted, INGENUITY .. ":3"))
    assertNil(Buffs:GetMissingAura("", ""))
end)

test("the active buffs of the player are read with their quality", function()
    local recipe = Sim.GetRecipe()
    assertEquals("", Buffs:GetCurrentAuras(recipe))

    Sim.Stub(C_UnitAuras, "GetPlayerAuraBySpellID", function(id)
        if id == INGENUITY then return { points = { 106 } } elseif id == IGNITION then return { charges = 4 } end
    end)
    Sim.Tick(1)
    local auras = Buffs:GetCurrentAuras(recipe)
    assertEquals(2, Buffs:GetAuraLevel(INGENUITY, auras))
    assertEquals(4, Buffs:GetAuraLevel(IGNITION, auras))

    -- Another profession in the same frame has its own buffs
    assertEquals(INGENUITY .. ":2", Buffs:GetCurrentAuras(2871))
end)

test("a new buff is noticed", function()
    local calls = Sim.Listen(Buffs, Buffs.Event.AuraChanged)
    A_Admin.AddBuff(INGENUITY, "Phial", 1, 600, 1)
    Sim.Tick(5)
    assertTrue(calls.n > 0)
end)

test("default buffs are saved", function()
    Sim.OpenRecipe()
    local calls = Sim.Listen(Buffs, Buffs.Event.AuraUpdated)
    Buffs:SetAuraLevel(INGENUITY, 2)
    Buffs:SetAuraLevel(INGENUITY, 2)
    assertEquals(1, calls.n)
    assertEquals(INGENUITY .. ":2", Buffs:GetEnabledAuras(Sim.GetRecipe()))

    Buffs:SetAuraLevel(SPEED, 1)
    assertTableEquals({ [SPEED] = 1 }, TestFlightDB.auras)
    Buffs:SetAuraLevel("PHIAL", 0)
    assertTableEquals({}, TestFlightDB.auras)
end)

test("a buff changes the stats of a craft", function()
    Sim.Stub(Sim, "bonusStats", { Sim.CreateBonusStat("IG", 10) })
    local operation = Operation:Create(Sim.GetRecipe())
    operation:GetOperationInfo()

    local buffed = operation:WithAuras(INGENUITY .. ":2")
    local stat = buffed:GetOperationInfo().bonusStats[1]
    assertEquals(206, stat.bonusStatValue)
    assertAlmostEquals(10 + 106 * 0.0333, stat.ratingPct, 0.0001)
    assertEquals("Gives you a 13.5% chance.", stat.ratingDescription)

    -- The original is unchanged, and removing the buff restores it
    assertEquals(100, operation:GetOperationInfo().bonusStats[1].bonusStatValue)
    assertAlmostEquals(10, buffed:WithAuras(""):GetOperationInfo().bonusStats[1].ratingPct, 0.0001)
end)

test("professions buffs grow with specializations and charges", function()
    Sim.Stub(C_ProfSpecs, "GetConfigIDForSkillLine", function() return 1 end)
    Sim.Stub(C_ProfSpecs, "GetStateForPerk", function(perkID)
        return (perkID == 99254 or perkID == 99249) and Enum.ProfessionsSpecPerkState.Earned or Enum.ProfessionsSpecPerkState.Unearned
    end)
    assertTableEquals({ IG = 30, RC = 45 }, Buffs:GetAuraStats(IGNITION, 3))
end)

---------------------------------------
--               Tools
---------------------------------------

-- Artisan tools from The War Within
local HAMMER = 222490

test("the equipped tool depends on the profession", function()
    A_Admin.EquipItem(Buffs:GetToolSlotID(BLACKSMITHING), HAMMER)
    Sim.Tick(1)
    local tool = Buffs:GetCurrentTool(BLACKSMITHING)
    assertNotNil(tool)
    Sim.Stub(C_TradeSkillUI, "GetProfessionSlots", function(profession) return { profession == BLACKSMITHING and 20 or 23 } end)
    assertNil(Buffs:GetCurrentTool(ALCHEMY))
    assertEquals(tool, Buffs:GetCurrentTool(BLACKSMITHING))
    A_Admin.UnequipItem(20)
end)

---@param stats table<string, string[]> Tooltip lines by tool GUID
local function StubTools(stats)
    Sim.Stub(C_TooltipInfo, "GetItemByGUID", function(guid)
        local lines = {}
        for i, text in ipairs(stats[guid] or {}) do lines[i] = { type = Enum.TooltipDataLineType.None, leftText = text } end
        return { lines = lines }
    end)
    local GetItemInfo = C_Item.GetItemInfo
    Sim.Stub(C_Item, "GetItemInfo", function(item) return GetItemInfo(stats[item] and HAMMER or item) end)
end

test("tool stats are read from the tooltip", function()
    StubTools({ tool = { "Artisan Hammer", "+12 " .. SKILL, "+50 " .. ITEM_MOD_RESOURCEFULNESS_SHORT, "+30 " .. ITEM_MOD_MULTICRAFT_SHORT, "+20 " .. ITEM_MOD_RESOURCEFULNESS_SHORT } })
    local skill, stats = Buffs:GetToolBonus("tool")
    assertEquals(12, skill)
    assertTableEquals({ RC = 70, MC = 30 }, stats)
end)

test("the best tool is the most profitable one with the same skill", function()
    RECrystallize_Prices[Sim.RESULT] = 1000000
    Sim.Stub(Sim, "bonusStats", { Sim.CreateBonusStat("RC", 10) })
    StubTools({ weak = { "+50 " .. ITEM_MOD_RESOURCEFULNESS_SHORT }, strong = { "+90 " .. ITEM_MOD_RESOURCEFULNESS_SHORT }, unskilled = { "+1 " .. SKILL, "+500 " .. ITEM_MOD_RESOURCEFULNESS_SHORT } })
    Sim.Stub(Operation.Mixin, "GetAvailableTools", function() return { "weak", "strong", "unskilled" } end)

    local operation = Operation:Create(Sim.GetRecipe(), nil, nil, nil, nil, "weak")
    local best = T.Optimization:GetBestToolAllocation(operation)
    assertEquals("strong", best.toolGUID)
    assertTrue(best:GetProfit() > operation:GetProfit())
end)
