-- Persistent memory helpers and force-state persistence.

local framework = require("tests.framework")
local harness = require("tests.harness")

local describe, it, assert_ = framework.describe, framework.it, framework.assert

describe("read / write", function()
    it("round-trips a value through persistent memory", function()
        local script = harness.load()
        script.fn.write(12, 345)
        assert_.equal(script.fn.read(12), 345)
        assert_.equal(script.env.memory[12], 345)
    end)

    it("reads unset addresses as zero", function()
        local script = harness.load()
        assert_.equal(script.fn.read(99), 0)
    end)

    it("records every write for inspection", function()
        local script = harness.load()
        script.fn.write(1, 2)
        script.fn.write(1, 3)
        assert_.equal(#script.env.mem_writes, 2)
        assert_.equal(script.env.mem_writes[2].value, 3)
    end)
end)

describe("selected_prefab", function()
    it("returns the stored hash", function()
        local script = harness.load({ memory = { [10] = -1234 } })
        assert_.equal(script.fn.selected_prefab(10), -1234)
    end)

    it("treats zero and unset as no selection", function()
        local script = harness.load({ memory = { [10] = 0 } })
        assert_.is_nil(script.fn.selected_prefab(10))
        assert_.is_nil(script.fn.selected_prefab(11))
    end)

    it("coerces numeric strings", function()
        local script = harness.load({ memory = { [10] = "777" } })
        assert_.equal(script.fn.selected_prefab(10), 777)
    end)
end)

describe("selected_namehash", function()
    it("mirrors selected_prefab semantics", function()
        local script = harness.load({ memory = { [23] = 42, [24] = 0 } })
        assert_.equal(script.fn.selected_namehash(23), 42)
        assert_.is_nil(script.fn.selected_namehash(24))
    end)
end)

describe("selected_hash_pair", function()
    it("returns both hashes when both are set", function()
        local script = harness.load({ memory = { [22] = 55, [23] = 66 } })
        local prefab, namehash = script.fn.selected_hash_pair(22, 23)
        assert_.equal(prefab, 55)
        assert_.equal(namehash, 66)
    end)

    it("returns nothing when the name hash is missing", function()
        local script = harness.load({ memory = { [22] = 55 } })
        local prefab, namehash = script.fn.selected_hash_pair(22, 23)
        assert_.is_nil(prefab)
        assert_.is_nil(namehash)
    end)

    it("returns nothing when the prefab hash is missing", function()
        local script = harness.load({ memory = { [23] = 66 } })
        local prefab = script.fn.selected_hash_pair(22, 23)
        assert_.is_nil(prefab)
    end)
end)

describe("load_force_states", function()
    it("decodes 1 as forced on and 2 as forced off", function()
        local script = harness.load()
        script.fn.write(script.fn.MEM_SOLID_FORCE, 1)
        script.fn.write(script.fn.MEM_GAS_FORCE, 2)
        script.fn.load_force_states()
        assert_.is_true(script.get("solidForceState"))
        assert_.is_false(script.get("gasForceState"))
    end)

    it("decodes 0 and unknown values as auto", function()
        local script = harness.load()
        script.fn.write(script.fn.MEM_SOLID_FORCE, 0)
        script.fn.write(script.fn.MEM_GAS_FORCE, 7)
        script.fn.load_force_states()
        assert_.is_nil(script.get("solidForceState"))
        assert_.is_nil(script.get("gasForceState"))
    end)
end)

describe("save_force_states", function()
    it("encodes on/off/auto for both generator types", function()
        local script = harness.load()
        local cases = {
            { state = true,  expected = 1 },
            { state = false, expected = 2 },
            { state = nil,   expected = 0 },
        }
        for _, case in ipairs(cases) do
            script.set("solidForceState", case.state)
            script.set("gasForceState", case.state)
            script.fn.save_force_states()
            assert_.equal(script.fn.read(script.fn.MEM_SOLID_FORCE), case.expected)
            assert_.equal(script.fn.read(script.fn.MEM_GAS_FORCE), case.expected)
        end
    end)

    it("round-trips through load_force_states", function()
        local script = harness.load()
        script.set("solidForceState", false)
        script.set("gasForceState", true)
        script.fn.save_force_states()
        script.set("solidForceState", nil)
        script.set("gasForceState", nil)
        script.fn.load_force_states()
        assert_.is_false(script.get("solidForceState"))
        assert_.is_true(script.get("gasForceState"))
    end)
end)
