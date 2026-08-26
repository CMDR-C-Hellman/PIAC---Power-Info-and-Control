-- Auto generator state machine, force overrides and pressure regulator control.

local framework = require("tests.framework")
local harness = require("tests.harness")

local describe, it, assert_ = framework.describe, framework.it, framework.assert

local MEM = harness.load().fn

local SOLID_PREFAB   = 2001
local GAS_PREFAB     = 2002
local PRESREG_PREFAB = 2003
local NAME_HASH      = 909

-- Loads the script with the given renewable / battery readings applied.
local function with_state(state)
    local script = harness.load()
    for key, value in pairs(state or {}) do script.set(key, value) end
    return script
end

describe("update_auto_gen_state", function()
    it("stays idle while renewables and battery are healthy", function()
        local script = with_state({ windCount = 2, windPower = 8000, windMaxpower = 10000, solarPct = 90, batPct = 90 })
        script.fn.update_auto_gen_state()
        assert_.is_false(script.get("autoGenActive"))
    end)

    it("switches on when wind is low and the battery is drained", function()
        local script = with_state({ windCount = 2, windPower = 100, windMaxpower = 10000, solarPct = 90, batPct = 5 })
        script.fn.update_auto_gen_state()
        assert_.is_true(script.get("autoGenActive"))
    end)

    it("switches on when solar is low and the battery is drained", function()
        local script = with_state({ windCount = 2, windPower = 9000, windMaxpower = 10000, solarPct = 1, batPct = 5 })
        script.fn.update_auto_gen_state()
        assert_.is_true(script.get("autoGenActive"))
    end)

    it("stays idle when renewables are low but the battery is full", function()
        local script = with_state({ windCount = 0, solarPct = 0, batPct = 95 })
        script.fn.update_auto_gen_state()
        assert_.is_false(script.get("autoGenActive"))
    end)

    it("switches off once renewables recover and the battery refills", function()
        local script = with_state({
            autoGenActive = true,
            windCount = 2, windPower = 9000, windMaxpower = 10000,
            solarPct = 0, batPct = 90,
        })
        script.fn.update_auto_gen_state()
        assert_.is_false(script.get("autoGenActive"))
    end)

    it("keeps running while the battery is still below the off threshold", function()
        local script = with_state({
            autoGenActive = true,
            windCount = 2, windPower = 9000, windMaxpower = 10000,
            solarPct = 90, batPct = 10,
        })
        script.fn.update_auto_gen_state()
        assert_.is_true(script.get("autoGenActive"))
    end)

    it("keeps running while renewables are still below the off threshold", function()
        local script = with_state({
            autoGenActive = true,
            windCount = 0, solarPct = 0, batPct = 90,
        })
        script.fn.update_auto_gen_state()
        assert_.is_true(script.get("autoGenActive"))
    end)

    it("treats a missing turbine selection as zero percent wind", function()
        local script = with_state({ windCount = 0, solarPct = 100, batPct = 5 })
        script.fn.update_auto_gen_state()
        assert_.is_true(script.get("autoGenActive"))
    end)

    it("honours custom thresholds", function()
        local script = with_state({
            auto_on_wind_pct = 50, auto_on_bat_pct = 80,
            windCount = 1, windPower = 400, windMaxpower = 1000,
            solarPct = 100, batPct = 70,
        })
        script.fn.update_auto_gen_state()
        assert_.is_true(script.get("autoGenActive"))
    end)
end)

describe("apply_solid_override", function()
    it("does nothing when no generator is selected", function()
        local script = harness.load()
        script.set("autoGenActive", true)
        script.fn.apply_solid_override()
        assert_.equal(#script.env.writes, 0)
    end)

    it("forces the generators on", function()
        local script = harness.load()
        script.fn.write(MEM.MEM_PREFAB_SOLID, SOLID_PREFAB)
        script.set("solidForceState", true)
        script.fn.apply_solid_override()
        local write = script.env.last_write("On")
        assert_.equal(write.prefab, SOLID_PREFAB)
        assert_.equal(write.value, 1)
    end)

    it("forces the generators off even while auto mode wants them on", function()
        local script = harness.load()
        script.fn.write(MEM.MEM_PREFAB_SOLID, SOLID_PREFAB)
        script.set("solidForceState", false)
        script.set("autoGenActive", true)
        script.fn.apply_solid_override()
        assert_.equal(script.env.last_write("On").value, 0)
    end)

    it("follows the auto state when not forced", function()
        local script = harness.load()
        script.fn.write(MEM.MEM_PREFAB_SOLID, SOLID_PREFAB)
        script.set("autoGenActive", true)
        script.fn.apply_solid_override()
        assert_.equal(script.env.last_write("On").value, 1)

        script.set("autoGenActive", false)
        script.fn.apply_solid_override()
        assert_.equal(script.env.last_write("On").value, 0)
    end)

    it("writes on every call", function()
        local script = harness.load()
        script.fn.write(MEM.MEM_PREFAB_SOLID, SOLID_PREFAB)
        script.fn.apply_solid_override()
        script.fn.apply_solid_override()
        assert_.equal(#script.env.writes_for("On"), 2)
    end)
end)

describe("apply_gas_override", function()
    it("does nothing when no generator is selected", function()
        local script = harness.load()
        script.fn.apply_gas_override()
        assert_.equal(#script.env.writes, 0)
    end)

    it("only writes when the desired state changes", function()
        local script = harness.load()
        script.fn.write(MEM.MEM_PREFAB_GAS, GAS_PREFAB)
        script.set("autoGenActive", true)
        script.fn.apply_gas_override()
        script.fn.apply_gas_override()
        script.fn.apply_gas_override()
        assert_.equal(#script.env.writes_for("On"), 1)
        assert_.equal(script.env.last_write("On").value, 1)

        script.set("autoGenActive", false)
        script.fn.apply_gas_override()
        assert_.equal(#script.env.writes_for("On"), 2)
        assert_.equal(script.env.last_write("On").value, 0)
    end)

    it("honours the manual force states", function()
        local script = harness.load()
        script.fn.write(MEM.MEM_PREFAB_GAS, GAS_PREFAB)
        script.set("gasForceState", true)
        script.fn.apply_gas_override()
        assert_.equal(script.env.last_write("On").value, 1)

        script.set("gasForceState", false)
        script.fn.apply_gas_override()
        assert_.equal(script.env.last_write("On").value, 0)
    end)
end)

describe("adjust_presreg_setting", function()
    local function selected()
        local script = harness.load()
        script.fn.write(MEM.MEM_PREFAB_PRESREG, PRESREG_PREFAB)
        script.fn.write(MEM.MEM_NAMEHASH_PRESREG, NAME_HASH)
        return script
    end

    it("does nothing when no regulator is selected", function()
        local script = harness.load()
        script.fn.adjust_presreg_setting(10)
        assert_.equal(#script.env.writes, 0)
    end)

    it("adds the delta to the current setting", function()
        local script = selected()
        script.env.set_batch(PRESREG_PREFAB, NAME_HASH, "Setting", "Average", 100)
        script.fn.adjust_presreg_setting(25)
        local write = script.env.last_write("Setting")
        assert_.equal(write.value, 125)
        assert_.equal(write.namehash, NAME_HASH)
        assert_.equal(script.get("presregSetting"), 125)
    end)

    it("clamps the setting at zero", function()
        local script = selected()
        script.env.set_batch(PRESREG_PREFAB, NAME_HASH, "Setting", "Average", 10)
        script.fn.adjust_presreg_setting(-50)
        assert_.equal(script.env.last_write("Setting").value, 0)
        assert_.equal(script.get("presregSetting"), 0)
    end)

    it("treats missing and NaN readings as zero", function()
        local script = selected()
        script.fn.adjust_presreg_setting(5)
        assert_.equal(script.env.last_write("Setting").value, 5)

        script.env.set_batch(PRESREG_PREFAB, NAME_HASH, "Setting", "Average", 0 / 0)
        script.fn.adjust_presreg_setting(7)
        assert_.equal(script.env.last_write("Setting").value, 7)
    end)
end)
