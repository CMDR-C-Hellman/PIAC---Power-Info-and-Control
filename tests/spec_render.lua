-- Rendering: view switching, dynamic label refresh and UI callbacks.

local framework = require("tests.framework")
local harness = require("tests.harness")

local describe, it, assert_ = framework.describe, framework.it, framework.assert

local base = harness.load()
local MEM = base.fn
local WIND_TURBINE_HASH = base.env.ic.hash("StructureWindTurbine")

local SOLID_PREFAB   = 5001
local GAS_PREFAB     = 5002
local PRESREG_PREFAB = 5003
local NAME_HASH      = 8080

local function booted(state)
    local script = harness.load()
    for key, value in pairs(state or {}) do script.set(key, value) end
    script.fn.dashboard_render(true)
    return script
end

describe("surface sizing", function()
    it("adopts the size reported by the game surface", function()
        local script = harness.load({ screen = { w = 640, h = 480 } })
        script.fn.dashboard_render(true)
        assert_.equal(script.env.element("bg").spec.rect.w, 640)
        assert_.equal(script.env.element("bg").spec.rect.h, 480)
    end)
end)

describe("dashboard_render", function()
    it("renders the overview chrome and commits the surface", function()
        local script = booted()
        assert_.not_nil(script.env.elements.header_bg)
        assert_.not_nil(script.env.elements.nav_overview)
        assert_.not_nil(script.env.elements.footer_bg)
        assert_.not_nil(script.env.elements.power_chart)
        assert_.equal(script.env.activated, "overview")
        assert_.equal(script.env.commits, 1)
    end)

    it("falls back to the overview surface for an unknown view", function()
        local script = harness.load()
        script.set("view", "nonexistent")
        script.fn.dashboard_render(true)
        assert_.equal(script.env.activated, "overview")
    end)

    it("rebuilds the tree when the view changed", function()
        local script = booted()
        script.set("view", "settings")
        script.fn.dashboard_render(false)
        assert_.not_nil(script.env.elements.settings_bg)
        assert_.equal(script.env.activated, "settings")
    end)

    it("updates in place without rebuilding when the view is unchanged", function()
        local script = booted()
        local rebuilds = script.env.surfaces.overview.cleared
        script.set("solarPct", 95)
        script.fn.dashboard_render(false)
        assert_.equal(script.env.surfaces.overview.cleared, rebuilds)
        assert_.equal(script.env.element("status_label").props.text, "OPTIMAL")
    end)
end)

describe("set_view", function()
    it("switches the active surface and rebuilds", function()
        local script = booted()
        script.fn.set_view("settings")
        assert_.equal(script.get("view"), "settings")
        assert_.equal(script.env.activated, "settings")
        assert_.not_nil(script.env.elements.stab_devices)
    end)

    it("defaults to the overview for nil and unknown views", function()
        local script = booted()
        script.fn.set_view(nil)
        assert_.equal(script.get("view"), "overview")
        script.fn.set_view("bogus")
        assert_.equal(script.get("view"), "overview")
    end)

    it("is wired to the nav tab buttons", function()
        local script = booted()
        script.env.fire("on_click", "nav_settings")
        assert_.equal(script.get("view"), "settings")
        script.env.fire("on_click", "nav_overview")
        assert_.equal(script.get("view"), "overview")
    end)
end)

describe("header / footer rendering", function()
    it("shows the solar-derived status", function()
        local script = booted({ solarPct = 85 })
        assert_.equal(script.env.element("status_label").props.text, "OPTIMAL")
        assert_.equal(script.env.element("status_label").style.color, script.fn.C.green)
    end)

    it("refreshes the status on a dynamic update", function()
        local script = booted({ solarPct = 85 })
        script.set("solarPct", 10)
        script.fn.update_header_dynamic()
        assert_.equal(script.env.element("status_label").props.text, "CRITICAL")
        assert_.equal(script.env.element("status_dot").style.bg, script.fn.C.red)
    end)

    it("formats the elapsed game time in the footer", function()
        local script = harness.load({ game_time = 3 * 3600 + 25 * 60 })
        script.set("elapsed", 42)
        script.set("currenttime", "08:30")
        script.fn.dashboard_render(true)
        assert_.equal(script.env.element("footer_left").props.text, "Time: 08:30")
        assert_.equal(script.env.element("footer_right").props.text, "Tick 42 | ELAPSED 3h 25m")
    end)

    it("refreshes the footer on a dynamic update", function()
        local script = booted()
        script.set("elapsed", 7)
        script.set("currenttime", "09:00")
        script.env.game_time = 60 * 60
        script.fn.update_footer_dynamic()
        assert_.equal(script.env.element("footer_left").props.text, "Time: 09:00")
        assert_.equal(script.env.element("footer_right").props.text, "Tick 7 | ELAPSED 1h 00m")
    end)

    it("highlights the active nav tab", function()
        local script = booted()
        assert_.equal(script.env.element("nav_overview").style.bg, "#6844aa")
        assert_.equal(script.env.element("nav_settings").style.bg, "#333344")
        script.set("view", "settings")
        script.fn.update_nav_dynamic()
        assert_.equal(script.env.element("nav_settings").style.bg, "#6844aa")
        assert_.equal(script.env.element("nav_overview").style.bg, "#333344")
    end)
end)

describe("overview rendering", function()
    it("reports the wind, solar and battery readings", function()
        local script = booted({
            windCount = 3, windPower = 6000, windMaxpower = 15000,
            solarCount = 2, solarCharge = 500, solarMaxCharge = 2000, solarPct = 25,
            batCharge = 2000000, batMax = 4000000, batPct = 50,
        })
        assert_.equal(script.env.element("wind_count").props.text, "Turbines: 3")
        assert_.equal(script.env.element("wind_generation").props.text, "Generation: 6.0 kW / 15.0 kW")
        assert_.equal(script.env.element("wind_pct").props.text, "Utilization: 40.0%")
        assert_.equal(script.env.element("solar_count").props.text, "Panels: 2")
        assert_.equal(script.env.element("solar_pct").props.text, "Utilization: 25.0%")
        assert_.equal(script.env.element("bat_pct").props.text, "50.0%")
        assert_.equal(script.env.element("bat_energy").props.text, "2.0 MJ / 4.0 MJ")
    end)

    it("shows the tracker state next to the solar panel", function()
        assert_.equal(booted({ mk1_Enabled = true }).env.element("solar_tracker_status").props.text, "TRACK ON")
        assert_.equal(booted({ mk1_Enabled = false }).env.element("solar_tracker_status").props.text, "TRACK OFF")
    end)

    it("reports missing generators", function()
        local script = booted()
        assert_.equal(script.env.element("solid_count_lbl").props.text, "No generators detected")
        assert_.equal(script.env.element("solid_status_txt").props.text, "N/A")
        assert_.equal(script.env.element("gas_count_lbl").props.text, "No generators detected")
        assert_.equal(script.env.element("gas_status_txt").props.text, "N/A")
        assert_.equal(script.env.element("presreg_setting_lbl").props.text, "Reg Set: N/A")
    end)

    it("reports detected and running generators", function()
        local script = booted({
            solidCount = 4, solidOnCount = 2, solidPower = 12000,
            gasCount = 2, gasOnCount = 0, gasPower = 0, gasPct = 4500,
            presregCount = 1, presregSetting = 101.5,
        })
        assert_.equal(script.env.element("solid_count_lbl").props.text, "DETECTED: 4  RUNNING: 2")
        assert_.equal(script.env.element("solid_status_txt").props.text, "ON")
        assert_.equal(script.env.element("solid_power_val").props.text, "12.0 kW")
        assert_.equal(script.env.element("gas_count_lbl").props.text, "DETECTED: 2  RUNNING: 0")
        assert_.equal(script.env.element("gas_status_txt").props.text, "OFF")
        assert_.equal(script.env.element("gas_debug").props.text, "Pressure: 4500 kPa")
        assert_.equal(script.env.element("presreg_setting_lbl").props.text, "Reg Set: 101.5 kPa")
    end)

    it("shows a forced-off generator as off when none are running", function()
        local script = booted({ solidCount = 2, solidOnCount = 0, solidForceState = false })
        assert_.equal(script.env.element("solid_status_txt").props.text, "OFF")
        assert_.equal(script.env.element("solid_status_dot").style.bg, script.fn.C.gen_off)
    end)

    -- Documents current behaviour: `forceState ~= nil and forceState or (onCount > 0)`
    -- collapses to the `onCount` branch when the state is `false`, so a
    -- forced-off generator still reads ON until the game reports it stopped.
    it("still shows ON for a forced-off generator that is still running", function()
        local script = booted({ solidCount = 2, solidOnCount = 2, solidForceState = false })
        assert_.equal(script.env.element("solid_status_txt").props.text, "ON")
        local gas = booted({ gasCount = 2, gasOnCount = 2, gasForceState = false })
        assert_.equal(gas.env.element("gas_status_txt").props.text, "ON")
    end)

    it("reads the solid generator input quantity from the fuel slot", function()
        local script = harness.load()
        script.fn.write(MEM.MEM_PREFAB_SOLID, SOLID_PREFAB)
        script.env.set_batch(SOLID_PREFAB, 0, "Quantity", "Sum", 500)
        script.fn.dashboard_render(true)
        assert_.equal(script.env.element("solid_debug").props.text, "Input Quantity: 500")
        assert_.near(script.env.element("solid_gas_bar").props.value, 50)
    end)

    it("charts every history series against the configured maximum", function()
        local script = booted({ historyChartMax = 250 })
        local chart = script.env.element("power_chart")
        assert_.equal(#chart.props.series, 5)
        assert_.equal(chart.props.max, 250)
    end)

    it("refreshes overview labels on a dynamic update", function()
        local script = booted()
        script.set("windCount", 2)
        script.set("windPower", 4000)
        script.set("windMaxpower", 8000)
        script.set("gasPower", 5000)
        script.fn.update_overview_dynamic()
        assert_.equal(script.env.element("wind_count").props.text, "Turbines: 2")
        assert_.equal(script.env.element("wind_pct").props.text, "Utilization: 50.0%")
        assert_.equal(script.env.element("gas_power_val").props.text, "5.0 kW")
    end)

    it("skips the dynamic update when nothing has been rendered", function()
        local script = harness.load()
        script.fn.update_overview_dynamic()
        assert_.equal(script.env.commits, 0)
    end)
end)

describe("overview controls", function()
    it("forces the solid generators on, off and back to auto", function()
        local script = booted()
        script.fn.write(MEM.MEM_PREFAB_SOLID, SOLID_PREFAB)

        script.env.fire("on_click", "solid_btn_on")
        assert_.is_true(script.get("solidForceState"))
        assert_.equal(script.fn.read(MEM.MEM_SOLID_FORCE), 1)

        script.env.fire("on_click", "solid_btn_off")
        assert_.is_false(script.get("solidForceState"))
        assert_.equal(script.fn.read(MEM.MEM_SOLID_FORCE), 2)

        script.env.fire("on_click", "solid_btn_auto")
        assert_.is_nil(script.get("solidForceState"))
        assert_.equal(script.fn.read(MEM.MEM_SOLID_FORCE), 0)
    end)

    it("forces the gas generators on, off and back to auto", function()
        local script = booted()
        script.fn.write(MEM.MEM_PREFAB_GAS, GAS_PREFAB)

        script.env.fire("on_click", "gas_btn_on")
        assert_.is_true(script.get("gasForceState"))
        assert_.equal(script.fn.read(MEM.MEM_GAS_FORCE), 1)

        script.env.fire("on_click", "gas_btn_off")
        assert_.is_false(script.get("gasForceState"))
        assert_.equal(script.fn.read(MEM.MEM_GAS_FORCE), 2)

        script.env.fire("on_click", "gas_btn_auto")
        assert_.is_nil(script.get("gasForceState"))
        assert_.equal(script.fn.read(MEM.MEM_GAS_FORCE), 0)
    end)

    it("nudges the pressure regulator setting", function()
        local script = booted()
        script.fn.write(MEM.MEM_PREFAB_PRESREG, PRESREG_PREFAB)
        script.fn.write(MEM.MEM_NAMEHASH_PRESREG, NAME_HASH)
        script.env.set_batch(PRESREG_PREFAB, NAME_HASH, "Setting", "Average", 100)

        script.env.fire("on_click", "presreg_btn_p1")
        assert_.near(script.env.last_write("Setting").value, 101)
        script.env.fire("on_click", "presreg_btn_m1")
        assert_.near(script.env.last_write("Setting").value, 99)
        script.env.fire("on_click", "presreg_btn_p01")
        assert_.near(script.env.last_write("Setting").value, 100.1)
        script.env.fire("on_click", "presreg_btn_m01")
        assert_.near(script.env.last_write("Setting").value, 99.9)
    end)
end)

describe("settings devices tab", function()
    local function settings(state)
        local script = harness.load({
            devices = {
                { prefab_hash = WIND_TURBINE_HASH, name_hash = 0, display_name = "Turbine A" },
            },
        })
        for key, value in pairs(state or {}) do script.set(key, value) end
        script.fn.populate_piac_dropdown_cache()
        script.fn.set_view("settings")
        return script
    end

    it("renders a labelled dropdown per device type", function()
        local script = settings()
        for _, def in ipairs(script.fn.piac_dropdown_defs) do
            assert_.equal(script.env.element(def.id .. "_label").props.text, def.label)
            assert_.not_nil(script.env.elements[def.id .. "_dropdown"], def.id)
        end
    end)

    it("toggles a dropdown open and closed", function()
        local script = settings()
        script.env.fire("on_toggle", "cfg_wind_dropdown")
        assert_.equal(script.get("settings_dropdown_open").wind, "true")
        script.env.fire("on_toggle", "cfg_wind_dropdown")
        assert_.equal(script.get("settings_dropdown_open").wind, "false")
    end)

    it("builds the dropdown cache lazily when rendering without one", function()
        local script = harness.load({
            devices = { { prefab_hash = WIND_TURBINE_HASH, name_hash = 0, display_name = "Turbine A" } },
        })
        script.fn.set_view("settings")
        assert_.contains(script.env.element("cfg_wind_dropdown").props.options, "Turbine A")
    end)

    it("stores the chosen device and closes the dropdown", function()
        local script = settings()
        script.fn.write(MEM.MEM_PREFAB_WIND, 0)
        script.env.fire("on_change", "cfg_wind_dropdown", 1)
        assert_.equal(script.fn.read(MEM.MEM_PREFAB_WIND), WIND_TURBINE_HASH)
        assert_.equal(script.get("settings_dropdown_selected").wind, 1)
        assert_.equal(script.get("settings_dropdown_open").wind, "false")
    end)

    it("clears the selection when Select is chosen", function()
        local script = settings()
        script.fn.write(MEM.MEM_PREFAB_WIND, WIND_TURBINE_HASH)
        script.env.fire("on_change", "cfg_wind_dropdown", 0)
        assert_.equal(script.fn.read(MEM.MEM_PREFAB_WIND), 0)
    end)

    it("clamps and persists the refresh tick rate", function()
        local script = settings()
        script.env.fire("on_change", "refresh_ticks_input", "30")
        assert_.equal(script.get("LIVE_REFRESH_TICKS"), 30)
        assert_.equal(script.fn.read(MEM.MEM_REFRESH_TICKS), 30)

        script.env.fire("on_change", "refresh_ticks_input", "999")
        assert_.equal(script.get("LIVE_REFRESH_TICKS"), 120)

        script.env.fire("on_change", "refresh_ticks_input", "0")
        assert_.equal(script.get("LIVE_REFRESH_TICKS"), 1)

        script.env.fire("on_change", "refresh_ticks_input", "abc")
        assert_.equal(script.get("LIVE_REFRESH_TICKS"), 1)
    end)
end)

describe("settings power tab", function()
    local function power_tab()
        local script = harness.load()
        script.set("settings_subtab", "power")
        script.fn.set_view("settings")
        return script
    end

    it("renders the power and threshold inputs", function()
        local script = power_tab()
        assert_.not_nil(script.env.elements.wind_max_power_input)
        assert_.not_nil(script.env.elements.history_max_input)
        for _, id in ipairs({ "auto_on_wind", "auto_on_solar", "auto_on_bat", "auto_off_ren", "auto_off_bat" }) do
            assert_.not_nil(script.env.elements[id .. "_input"], id)
        end
    end)

    it("clamps the max watts per turbine to 100..100000", function()
        local script = power_tab()
        script.env.fire("on_change", "wind_max_power_input", "7500")
        assert_.equal(script.get("windMaxPowerPerTurbine"), 7500)
        assert_.equal(script.fn.read(MEM.MEM_WIND_MAX_POWER), 7500)

        script.env.fire("on_change", "wind_max_power_input", "1")
        assert_.equal(script.get("windMaxPowerPerTurbine"), 100)

        script.env.fire("on_change", "wind_max_power_input", "1000000")
        assert_.equal(script.get("windMaxPowerPerTurbine"), 100000)

        script.env.fire("on_change", "wind_max_power_input", "junk")
        assert_.equal(script.get("windMaxPowerPerTurbine"), 5000)
        assert_.equal(script.get("settings_wind_max_power_input"), "5000")
    end)

    it("clamps the history chart maximum to 10..1000", function()
        local script = power_tab()
        script.env.fire("on_change", "history_max_input", "250")
        assert_.equal(script.get("historyChartMax"), 250)
        assert_.equal(script.fn.read(MEM.MEM_HISTORY_MAX), 250)

        script.env.fire("on_change", "history_max_input", "1")
        assert_.equal(script.get("historyChartMax"), 10)

        script.env.fire("on_change", "history_max_input", "5000")
        assert_.equal(script.get("historyChartMax"), 1000)
    end)

    it("clamps auto thresholds to 0..100 and persists them", function()
        local script = power_tab()
        script.env.fire("on_change", "auto_on_wind_input", "42")
        assert_.equal(script.get("auto_on_wind_pct"), 42)
        assert_.equal(script.get("settings_auto_on_wind_input"), "42")
        assert_.equal(script.fn.read(MEM.MEM_AUTO_ON_WIND), 42)

        script.env.fire("on_change", "auto_off_bat_input", "-5")
        assert_.equal(script.get("auto_off_bat_pct"), 0)

        script.env.fire("on_change", "auto_on_bat_input", "150")
        assert_.equal(script.get("auto_on_bat_pct"), 100)
    end)

    it("ignores non-numeric threshold input", function()
        local script = power_tab()
        script.env.fire("on_change", "auto_on_solar_input", "abc")
        assert_.equal(script.get("auto_on_solar_pct"), 5)
    end)

    it("switches to the solar tab when its button is clicked", function()
        local script = power_tab()
        script.env.fire("on_click", "stab_solar")
        assert_.equal(script.get("settings_subtab"), "solar")
        assert_.not_nil(script.env.elements.mk1_title)
    end)

    it("is reachable from the devices tab power button", function()
        local script = harness.load()
        script.fn.set_view("settings")
        script.env.fire("on_click", "stab_power")
        assert_.equal(script.get("settings_subtab"), "power")
        assert_.not_nil(script.env.elements.wind_max_power_input)
    end)
end)

describe("settings solar tracker tab", function()
    local function solar_tab()
        local script = harness.load()
        script.set("settings_subtab", "solar")
        script.fn.set_view("settings")
        return script
    end

    it("shows the tracker state and toggles it", function()
        local script = solar_tab()
        assert_.equal(script.env.element("mk1_state_lbl").props.text, "ACTIVE")

        script.env.fire("on_click", "mk1_enable_off")
        assert_.is_false(script.get("mk1_Enabled"))
        assert_.equal(script.fn.read(MEM.MEM_MK1_ENABLED), 0)
        assert_.equal(script.env.element("mk1_state_lbl").props.text, "OFF")

        script.env.fire("on_click", "mk1_enable_on")
        assert_.is_true(script.get("mk1_Enabled"))
        assert_.equal(script.fn.read(MEM.MEM_MK1_ENABLED), 1)
    end)

    it("clamps the port positions to 0..3", function()
        local script = solar_tab()
        script.env.fire("on_change", "mk1_panel_port_input", "9")
        assert_.equal(script.get("mk1_PanelPortPos"), 3)
        script.env.fire("on_change", "mk1_panel_port_input", "-1")
        assert_.equal(script.get("mk1_PanelPortPos"), 0)
        script.env.fire("on_change", "mk1_sensor_port_input", "1")
        assert_.equal(script.get("mk1_SensorPortPos"), 1)
        assert_.equal(script.fn.read(MEM.MEM_MK1_SENSOR_PORT), 1)
    end)

    it("clamps pMode to 0..2 and the thresholds to their ranges", function()
        local script = solar_tab()
        script.env.fire("on_change", "mk1_pmode_input", "5")
        assert_.equal(script.get("mk1_pMode"), 2)
        script.env.fire("on_change", "mk1_low_output_input", "150")
        assert_.equal(script.get("mk1_LowOutPut"), 100)
        script.env.fire("on_change", "mk1_low_sun_input", "120")
        assert_.equal(script.get("mk1_LowSunAngle"), 90)
        assert_.equal(script.get("settings_mk1_low_sun_input"), "90")
    end)

    it("ignores non-numeric tracker input", function()
        local script = solar_tab()
        script.env.fire("on_change", "mk1_pmode_input", "")
        assert_.equal(script.get("mk1_pMode"), 0)
    end)

    it("switches back to the devices tab", function()
        local script = solar_tab()
        script.env.fire("on_click", "stab_devices")
        assert_.equal(script.get("settings_subtab"), "devices")
        assert_.not_nil(script.env.elements.cfg_wind_dropdown)
    end)
end)
