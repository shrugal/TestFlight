local Promise = TestFlight.Promise

test("a promise runs on the next frame and passes on its result", function()
    local result
    local promise = Promise:Async(function() return 1, 2 end):Done(function(a, b) result = a + b end)
    assertNil(result)
    assertTrue(promise:IsPending())

    Sim.Tick(3)
    assertEquals(3, result)
    assertTrue(promise:IsSettled())
end)

test("a started promise runs right away", function()
    local promise = Promise:Async(function() return 1 end):Start()
    assertEquals(1, promise:Result())
end)

test("a suspended promise reports its progress and continues later", function()
    local progress, finished = {}, false
    local promise = Promise:Async(function()
        for i = 1, 3 do Promise:Yield(i) end
        return "done"
    end)
    promise:Progress(function(i) tinsert(progress, i) end)
    promise:Finally(function() finished = true end)

    Sim.Tick(10)
    assertTableEquals({ 1, 2, 3 }, progress)
    assertEquals("done", promise:Result())
    assertTrue(finished)
end)

test("a handled error doesn't stop the chain", function()
    local result
    Promise:Create(function(_, reject) reject("broken") end)
        :Error(function(message) return "handled " .. message end)
        :Done(function(message) result = message end)
    Sim.Tick(5)
    assertEquals("handled broken", result)
end)

test("a canceled promise doesn't call its handlers", function()
    local done, finished = false, false
    local promise = Promise:Async(function() Promise:Yield() return 1 end)
    promise:Done(function() done = true end)
    promise:Finally(function() finished = true end)
    promise:Start()
    promise:Cancel()

    Sim.Tick(5)
    assertTrue(promise:IsCanceled())
    assertFalse(done)
    assertTrue(finished)
end)

test("a promise can wait for another one", function()
    local promise = Promise:Async(function()
        local success, result = Promise:Async(function() Promise:Yield() return 5 end):Await()
        return success and result * 2
    end)
    Sim.Tick(10)
    assertEquals(10, promise:Result())
end)

test("promises can be combined", function()
    local function Later(value) return Promise:Async(function() Promise:Yield() return value end) end

    local all = Promise:All({ Later(1), 2, Later(3) })
    local any = Promise:Any({ Later(1) })
    local none = Promise:All({})
    Sim.Tick(10)

    local results = all:Result()
    assertEquals(1, results[1][1])
    assertEquals(2, results[2][1])
    assertEquals(3, results[3][1])
    assertEquals(1, any:Result())
    assertTableEquals({}, none:Result())
end)

test("only one promise runs per singleton", function()
    local owner = {}
    local function Job() Promise:Yield() Promise:Yield() return true end

    local first = Promise:Async(Job):Singleton(owner, "job")
    local second = Promise:Async(Job):Singleton(owner, "job")
    assertTrue(first:IsCanceled())
    assertEquals(second, owner.job)

    -- This keeps the running promise instead
    assertEquals(second, Promise:Singleton(owner, "job", Job))

    Sim.Tick(10)
    assertTrue(second:Result())
    assertNil(owner.job)
end)
