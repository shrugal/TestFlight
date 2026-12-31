local Util = TestFlight.Util

local function IsEven(n) return n % 2 == 0 end
local function Double(n) return n * 2 end

---------------------------------------
--               Tables
---------------------------------------

test("util reads and writes nested values by path", function()
    local tbl = { a = { b = { c = 1 } } }
    assertEquals(1, Util:TblGet(tbl, "a.b.c"))
    assertNil(Util:TblGet(tbl, "a.x.c"))

    Util:TblSet(tbl, "a.b.c", 2)
    Util:TblSet(tbl, "x.y", 3)
    assertEquals(2, tbl.a.b.c)
    assertNil(tbl.x)
end)

test("util copies tables", function()
    local tbl = { a = { b = 1 } }
    assertEquals(tbl.a, Util:TblCopy(tbl).a)

    local copy = Util:TblCopy(tbl, true)
    assertNotEquals(tbl.a, copy.a)
    assertEquals(1, copy.a.b)
end)

test("util cuts out parts of a list", function()
    local list = { "a", "b", "c", "d" }
    assertTableEquals({ "b", "c", "d" }, Util:TblSlice(list, 2))
    assertTableEquals({ "b", "c" }, Util:TblSlice(list, 2, 2))
    assertTableEquals({ "c", "d" }, Util:TblSlice(list, -2))
end)

test("util maps, filters and reduces", function()
    assertTableEquals({ 2, 4, 6 }, Util:TblMap({ 1, 2, 3 }, Double))
    assertTableEquals({ 2, 4 }, Util:TblFilter({ 1, 2, 3, 4 }, IsEven))
    assertTableEquals({ b = 2 }, Util:TblFilter({ a = 1, b = 2 }, IsEven))
    assertEquals(6, Util:TblReduce({ 1, 2, 3 }, Util.FnAdd, 0))
    assertTableEquals({ a = 1, b = 1 }, Util:TblFlip({ "a", "b" }, 1))
    assertTableEquals({ 1, 2, 3, 4 }, Util:TblMerge({ 1 }, { 2, 3 }, { 4 }))
end)

test("util groups values", function()
    local groups = Util:TblGroupBy({ 1, 2, 3, 4 }, IsEven)
    assertTableEquals({ 1, 3 }, groups[false])
    assertTableEquals({ 2, 4 }, groups[true])
end)

test("util searches by property", function()
    local list = { { id = 1, info = { rank = 1 } }, { id = 2, info = { rank = 2 } }, { id = 3, info = { rank = 2 } } }
    assertEquals(list[2], Util:TblWhere(list, "info.rank", 2))
    assertEquals(list[3], Util:TblWhere(list, "info.rank", 2, "id", 3))
    assertNil(Util:TblWhere(list, "id", 4))
    assertEquals(2, Util:TblCountWhere(list, "info.rank", 2))
    assertTrue(Util:TblSomeWhere(list, "id", 3))
    assertFalse(Util:TblEveryWhere(list, "info.rank", 2))
    assertTableEquals({ 1, 2, 3 }, Util:TblPick(list, "id"))
end)

test("util compares tables", function()
    assertTrue(Util:TblEquals({ a = 1 }, { a = 1 }))
    assertFalse(Util:TblEquals({ a = 1 }, { a = 1, b = 2 }))
    assertFalse(Util:TblEquals({ a = 1, b = 2 }, { a = 1 }))
    assertTrue(Util:TblEquals(nil, nil))
    assertFalse(Util:TblEquals({}, nil) or false)
end)

test("util finds the lowest and highest entries", function()
    local tbl = { [3] = 30, [5] = 10, [7] = 20 }
    assertEquals(10, Util:TblMin(tbl))
    assertEquals(30, Util:TblMax(tbl))
    assertEquals(3, Util:TblMinKey(tbl))
    assertEquals(7, Util:TblMaxKey(tbl))
    assertNil(Util:TblMin({}))
end)

test("util walks through nested tables", function()
    local sum = 0
    for value in Util:TblEnum({ { { 1, 2 }, {} }, {}, { { 3 } } }, 3) do sum = sum + value end
    assertEquals(6, sum)
end)

test("util chains functions", function()
    assertTableEquals({ 2, 4 }, Util({ b = 2, a = 1 }):Values():Map(Double):Sort()())
    assertEquals("(a, b)", Util({ "a", "b" }):Join(", "):Wrap("(", ")")())
end)

---------------------------------------
--               Hooks
---------------------------------------

test("util hooks and restores functions", function()
    local tbl = { Get = function() return 1 end }
    local original = tbl.Get

    Util:TblHook(tbl, "Get", function() return Util:TblGetHooked(tbl, "Get")() + 1 end)
    assertEquals(2, tbl.Get())
    assertTrue(Util:TblIsHooked(tbl, "Get"))

    -- A second hook is ignored
    Util:TblHook(tbl, "Get", function() return 10 end)
    assertEquals(2, tbl.Get())

    Util:TblUnhook(tbl, "Get")
    assertEquals(original, tbl.Get)
    assertEquals(original, Util:TblGetHooked(tbl, "Get"))
end)

test("combined mixins run all event handlers, but only the last version of other functions", function()
    local calls = {}
    local mixin = Util:TblCombineMixins(
        { OnLoad = function() tinsert(calls, 1) end, Get = function() return 1 end },
        { OnLoad = function() tinsert(calls, 2) end, Get = function() return 2 end }
    )
    mixin.OnLoad()
    assertTableEquals({ 1, 2 }, calls)
    assertEquals(2, mixin.Get())
end)

---------------------------------------
--         Strings and numbers
---------------------------------------

test("util checks the start and end of strings", function()
    assertTrue(Util:StrStartsWith("TestFlight", "Test"))
    assertFalse(Util:StrStartsWith("TestFlight", "Flight"))
    assertTrue(Util:StrEndsWith("TestFlight", "Flight"))
    assertTrue(Util:StrEndsWith("TestFlight", "t"))
    assertFalse(Util:StrEndsWith("TestFlight", "Test"))
end)

test("util shortens long strings", function()
    assertEquals("Everforged", Util:StrAbbr("Everforged", 10))
    assertEquals("Everfor...", Util:StrAbbr("Everforged Helm", 10))
    -- The dots don't add up when a string is shortened twice
    assertEquals("Ever...", Util:StrAbbr("Everfor...", 7))
    assertEquals("Everforg...", Util:StrAbbr("Everforg...", 11))
end)

test("util recognizes empty strings", function()
    assertTrue(Util:StrIsEmpty(nil))
    assertTrue(Util:StrIsEmpty("  "))
    assertFalse(Util:StrIsEmpty(" a "))
end)

test("util rounds numbers and prices", function()
    assertEquals(1.24, Util:NumRound(1.235, 2))
    assertEquals(120, Util:NumRound(123, -1))
    -- Gold and silver amounts drop the smaller coins
    assertEquals(120000, Util:NumRoundCurrency(123456))
    assertEquals(1200, Util:NumRoundCurrency(1234))
    assertEquals(12, Util:NumRoundCurrency(12))
    assertEquals(-120000, Util:NumRoundCurrency(-123456))
end)

test("util recognizes invalid numbers", function()
    assertTrue(Util:NumIsNaN(0 / 0))
    assertFalse(Util:NumIsNaN(math.huge))
    assertFalse(Util:NumIsNaN(1))
    assertFalse(Util:NumIsNaN(nil))
end)

test("util shows negative prices in red", function()
    local text = Util:NumCurrencyString(-10000)
    assertStartsWith(text, "|c" .. RED_FONT_COLOR:GenerateHexColor() .. "-")
    assertNil(Util:NumCurrencyString(10000):find("|c"))
    assertStartsWith(Util:NumCurrencyString(-10000, false), "-")
end)

test("util combines bit masks", function()
    assertEquals(5, Util:NumMask(0, 2))
    assertTrue(Util:NumMaskSome(5, 1, 2))
    assertFalse(Util:NumMaskSome(5, 1, 3))
end)

---------------------------------------
--             Functions
---------------------------------------

test("a throttled function runs once per interval", function()
    local calls = {}
    local fn = Util:FnThrottle(function(n) tinsert(calls, n) end, 0.2)
    fn(1)
    fn(2)
    assertCount(0, calls)
    Sim.Tick(5)
    assertTableEquals({ 1 }, calls)
end)

test("a debounced function runs after the last call", function()
    local calls = {}
    local fn = Util:FnDebounce(function(n) tinsert(calls, n) end, 0.2)
    fn(1)
    Sim.Tick(3)
    fn(1)
    Sim.Tick(3)
    assertCount(0, calls)
    Sim.Tick(3)
    assertCount(1, calls)
end)

test("a function wrapped with FnOnce runs only once", function()
    local n = 0
    local fn = Util:FnOnce(function() n = n + 1 end)
    fn()
    fn()
    assertEquals(1, n)
end)
