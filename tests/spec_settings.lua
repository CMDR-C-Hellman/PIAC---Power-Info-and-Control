-- initialize_settings: first-run defaults vs. restoring saved settings.

local framework = require("tests.framework")
local harness = require("tests.harness")

local describe, it, assert_ = framework.describe, framework.it, framework.assert

-- Memory map constants (identical for every loaded copy of the script).
local MEM = harness.load().fn

describe("initialize_settings (first run)", function()
    local script = harness.load()
    script.fn.initialize_settings()
    local mem = script.env.memory
    local fn = script.fn

    it("marks settings as initialized", function()
        assert_.equal(mem[fn.MEM_SETTINGS_INIT], 1)
    end)

    it("writes the default power and threshold values", function()
        assert_.equal(mem[fn.MEM_SOLID_FORCE], 0)
        assert_.equal(mem[fn.MEM_GAS_FORCE], 0)
        assert_.equal(mem[fn.MEM_WIND_MAX_POWER], 5000)
        assert_.equal(mem[fn.MEM_AUTO_ON_WIND], 5)
        assert_.equal(mem[fn.MEM_AUTO_ON_SOLAR], 5)
        assert_.equal(mem[fn.MEM_AUTO_ON_BAT], 10)
        assert_.equal(mem[fn.MEM_AUTO_OFF_REN], 10)
        assert_.equal(mem[fn.MEM_AUTO_OFF_BAT], 15)
        assert_.equal(mem[fn.MEM_HISTORY_MAX], 100)
    end)

    it("writes the default solar tracker configuration", function()
        assert_.equal(mem[fn.MEM_MK1_PANEL_PORT], 2)
        assert_.equal(mem[fn.MEM_MK1_SENSOR_PORT], 2)
        assert_.equal(mem[fn.MEM_MK1_PMODE], 0)
        assert_.equal(mem[fn.MEM_MK1_LOW_OUTPUT], 40)
        assert_.equal(mem[fn.MEM_MK1_LOW_SUN], 75)
        assert_.equal(mem[fn.MEM_MK1_ENABLED], 1)
        assert_.equal(mem[fn.MEM_REFRESH_TICKS], 6)
    end)

    it("initializes the settings input strings", function()
        assert_.equal(script.get("windMaxPowerPerTurbine"), 5000)
        assert_.equal(script.get("settings_wind_max_power_input"), "5000")
        assert_.equal(script.get("historyChartMax"), 100)
        assert_.equal(script.get("settings_history_max_input"), "100")
    end)
end)

describe("initialize_settings (restore)", function()
    local function restored(overrides)
        local script = harness.load()
        local fn = script.fn
        local memory = {
            [fn.MEM_SETTINGS_INIT] = 1,
            [fn.MEM_WIND_MAX_POWER] = 7500,
            [fn.MEM_HISTORY_MAX] = 250,
            [fn.MEM_AUTO_ON_WIND] = 11,
            [fn.MEM_AUTO_ON_SOLAR] = 12,
            [fn.MEM_AUTO_ON_BAT] = 13,
            [fn.MEM_AUTO_OFF_REN] = 14,
            [fn.MEM_AUTO_OFF_BAT] = 16,
            [fn.MEM_MK1_PANEL_PORT] = 1,
            [fn.MEM_MK1_SENSOR_PORT] = 3,
            [fn.MEM_MK1_PMODE] = 2,
            [fn.MEM_MK1_LOW_OUTPUT] = 55,
            [fn.MEM_MK1_LOW_SUN] = 80,
            [fn.MEM_MK1_ENABLED] = 1,
            [fn.MEM_REFRESH_TICKS] = 20,
        }
        for address, value in pairs(overrides or {}) do memory[address] = value end
        for address, value in pairs(memory) do script.fn.write(address, value) end
        script.fn.initialize_settings()
        return script
    end

    it("restores saved power settings", function()
        local script = restored()
        assert_.equal(script.get("windMaxPowerPerTurbine"), 7500)
        assert_.equal(script.get("settings_wind_max_power_input"), "7500")
        assert_.equal(script.get("historyChartMax"), 250)
        assert_.equal(script.get("settings_history_max_input"), "250")
    end)

    it("restores auto thresholds and their input strings", function()
        local script = restored()
        assert_.equal(script.get("auto_on_wind_pct"), 11)
        assert_.equal(script.get("auto_on_solar_pct"), 12)
        assert_.equal(script.get("auto_on_bat_pct"), 13)
        assert_.equal(script.get("auto_off_ren_pct"), 14)
        assert_.equal(script.get("auto_off_bat_pct"), 16)
        assert_.equal(script.get("settings_auto_on_wind_input"), "11")
        assert_.equal(script.get("settings_auto_off_bat_input"), "16")
    end)

    it("restores solar tracker settings", function()
        local script = restored()
        assert_.equal(script.get("mk1_PanelPortPos"), 1)
        assert_.equal(script.get("mk1_SensorPortPos"), 3)
        assert_.equal(script.get("mk1_pMode"), 2)
        assert_.equal(script.get("mk1_LowOutPut"), 55)
        assert_.equal(script.get("mk1_LowSunAngle"), 80)
        assert_.is_true(script.get("mk1_Enabled"))
        assert_.equal(script.get("settings_mk1_pmode_input"), "2")
    end)

    it("disables the tracker when the saved flag is zero", function()
        local script = restored({ [MEM.MEM_MK1_ENABLED] = 0 })
        assert_.is_false(script.get("mk1_Enabled"))
    end)

    it("repairs a non-positive saved history max", function()
        local script = restored({ [MEM.MEM_HISTORY_MAX] = 0 })
        assert_.equal(script.get("historyChartMax"), 100)
        assert_.equal(script.fn.read(script.fn.MEM_HISTORY_MAX), 100)
    end)

    it("clamps a saved history max below the minimum", function()
        local script = restored({ [MEM.MEM_HISTORY_MAX] = 4 })
        assert_.equal(script.get("historyChartMax"), 10)
    end)

    it("clamps the refresh tick rate to 120", function()
        local script = restored({ [MEM.MEM_REFRESH_TICKS] = 500 })
        assert_.equal(script.get("LIVE_REFRESH_TICKS"), 120)
    end)

    it("keeps the default refresh rate when none was saved", function()
        local script = restored({ [MEM.MEM_REFRESH_TICKS] = 0 })
        assert_.equal(script.get("LIVE_REFRESH_TICKS"), 6)
    end)

    it("does not rewrite defaults over saved settings", function()
        local script = restored()
        local rewrites = 0
        for _, write in ipairs(script.env.mem_writes) do
            if write.address == script.fn.MEM_WIND_MAX_POWER and write.value == 5000 then
                rewrites = rewrites + 1
            end
        end
        assert_.equal(rewrites, 0)
    end)
end)
