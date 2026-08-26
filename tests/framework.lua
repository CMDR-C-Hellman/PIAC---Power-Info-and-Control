-- Minimal zero-dependency test framework (describe / it / assertions).
-- Kept dependency free so the suite runs with a stock `lua` binary.

local framework = {}

local suites = {}
local current = nil

function framework.describe(name, body)
    local suite = { name = name, cases = {} }
    suites[#suites + 1] = suite
    local previous = current
    current = suite
    body()
    current = previous
end

function framework.it(name, body)
    if current == nil then error("it() called outside of describe()") end
    table.insert(current.cases, { name = name, body = body })
end

local function fail(message, level)
    error({ piac_assertion = true, message = message }, (level or 2) + 1)
end

local function render(value)
    if type(value) == "string" then return string.format("%q", value) end
    if type(value) == "table" then
        local parts = {}
        for i, item in ipairs(value) do parts[i] = render(item) end
        return "{" .. table.concat(parts, ", ") .. "}"
    end
    return tostring(value)
end

local assertions = {}

function assertions.equal(actual, expected, message)
    if actual ~= expected then
        fail((message and message .. ": " or "") ..
            "expected " .. render(expected) .. ", got " .. render(actual))
    end
end

function assertions.near(actual, expected, tolerance, message)
    tolerance = tolerance or 1e-6
    if type(actual) ~= "number" then
        fail((message and message .. ": " or "") .. "expected a number, got " .. render(actual))
    end
    if math.abs(actual - expected) > tolerance then
        fail((message and message .. ": " or "") ..
            "expected " .. expected .. " (+/-" .. tolerance .. "), got " .. actual)
    end
end

function assertions.is_true(value, message)
    if value ~= true then
        fail((message and message .. ": " or "") .. "expected true, got " .. render(value))
    end
end

function assertions.is_false(value, message)
    if value ~= false then
        fail((message and message .. ": " or "") .. "expected false, got " .. render(value))
    end
end

function assertions.is_nil(value, message)
    if value ~= nil then
        fail((message and message .. ": " or "") .. "expected nil, got " .. render(value))
    end
end

function assertions.not_nil(value, message)
    if value == nil then
        fail((message and message .. ": " or "") .. "expected a value, got nil")
    end
end

function assertions.same(actual, expected, message)
    local prefix = message and message .. ": " or ""
    if type(actual) ~= "table" or type(expected) ~= "table" then
        fail(prefix .. "expected two tables, got " .. render(actual) .. " and " .. render(expected))
    end
    local function deep_equal(a, b)
        if a == b then return true end
        if type(a) ~= "table" or type(b) ~= "table" then return false end
        for key, value in pairs(a) do
            if not deep_equal(value, b[key]) then return false end
        end
        for key in pairs(b) do
            if a[key] == nil then return false end
        end
        return true
    end
    if not deep_equal(actual, expected) then
        fail(prefix .. "expected " .. render(expected) .. ", got " .. render(actual))
    end
end

function assertions.contains(haystack, needle, message)
    if type(haystack) ~= "string" or not haystack:find(needle, 1, true) then
        fail((message and message .. ": " or "") ..
            "expected " .. render(haystack) .. " to contain " .. render(needle))
    end
end

framework.assert = assertions

-- Runs every registered suite. Returns the number of failures.
function framework.run()
    local passed, failed = 0, 0
    local failures = {}

    for _, suite in ipairs(suites) do
        print(suite.name)
        for _, case in ipairs(suite.cases) do
            local ok, err = pcall(case.body)
            if ok then
                passed = passed + 1
                print("  ok   " .. case.name)
            else
                failed = failed + 1
                local message
                if type(err) == "table" and err.piac_assertion then
                    message = err.message
                else
                    message = tostring(err)
                end
                print("  FAIL " .. case.name .. "\n         " .. message)
                failures[#failures + 1] = suite.name .. " > " .. case.name .. ": " .. message
            end
        end
    end

    print("")
    print(string.format("%d passed, %d failed", passed, failed))
    if failed > 0 then
        print("")
        print("Failures:")
        for _, failure in ipairs(failures) do print("  - " .. failure) end
    end
    return failed
end

return framework
