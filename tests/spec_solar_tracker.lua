-- Solar Tracker MK1: panel writes, parking, port facing and sun tracking.

local framework = require("tests.framework")
local harness = require("tests.harness")

local describe, it, assert_ = framework.describe, framework.it, framework.assert

local MEM = harness.load().fn

local SOLAR_PREFAB    = 3001
local DAYLIGHT_PREFAB = 3002
local SENSOR_NAME     = 4242

-- Loads the script with a solar panel (and optionally a daylight sensor)
-- selected, plus any tracker state overrides.
local function tracker(opts)
    opts = opts or {}
    local script = harness.load()
    if opts.solar ~= false then
        script.fn.write(MEM.MEM_PREFAB_SOLAR, SOLAR_PREFAB)
    end
    if opts.sensor ~= false then
        script.fn.write(MEM.MEM_PREFAB_DAYLIGHT, DAYLIGHT_PREFAB)
        script.fn.write(MEM.MEM_NAMEHASH_DAYLIGHT, SENSOR_NAME)
    end
    for key, value in pairs(opts.state or {}) do script.set(key, value) end
    return script
end

local function panel_angles(script)
    return script.env.last_write("Horizontal"), script.env.last_write("Vertical")
end

describe("mk1_find_daylight_sensor", function()
    it("returns the selected prefab and name hash", function()
        local script = tracker()
        local sensor = script.fn.mk1_find_daylight_sensor()
        assert_.not_nil(sensor)
        assert_.equal(sensor.prefab_hash, DAYLIGHT_PREFAB)
        assert_.equal(sensor.name_hash, SENSOR_NAME)
    end)

    it("returns nil when no sensor is selected", function()
        local script = tracker({ sensor = false })
        assert_.is_nil(script.fn.mk1_find_daylight_sensor())
    end)
end)

describe("mk1_write_panels", function()
    it("wraps the horizontal angle and clamps the vertical angle", function()
        local script = tracker()
        assert_.is_true(script.fn.mk1_write_panels(450, 200))
        local horizontal, vertical = panel_angles(script)
        assert_.near(horizontal.value, 90)
        assert_.equal(vertical.value, 180)
        assert_.equal(horizontal.prefab, SOLAR_PREFAB)
    end)

    it("clamps negative vertical angles to zero", function()
        local script = tracker()
        script.fn.mk1_write_panels(-90, -20)
        local horizontal, vertical = panel_angles(script)
        assert_.near(horizontal.value, 270)
        assert_.equal(vertical.value, 0)
    end)

    it("returns false and writes nothing without a panel selection", function()
        local script = tracker({ solar = false })
        assert_.is_false(script.fn.mk1_write_panels(10, 20))
        assert_.equal(#script.env.writes, 0)
    end)
end)

describe("mk1_max_panel_output_pct", function()
    it("converts the averaged ratio to a rounded percentage", function()
        local script = tracker()
        script.env.set_batch(SOLAR_PREFAB, "Ratio", "Average", 0.876)
        assert_.equal(script.fn.mk1_max_panel_output_pct(), 88)
    end)

    it("returns zero without a panel selection", function()
        local script = tracker({ solar = false })
        assert_.equal(script.fn.mk1_max_panel_output_pct(), 0)
    end)

    it("returns zero for missing or NaN ratios", function()
        local script = tracker()
        assert_.equal(script.fn.mk1_max_panel_output_pct(), 0)
        script.env.set_batch(SOLAR_PREFAB, "Ratio", "Average", 0 / 0)
        assert_.equal(script.fn.mk1_max_panel_output_pct(), 0)
    end)
end)

describe("mk1_park_panels", function()
    it("parks facing away from the panel port at 165 degrees", function()
        local script = tracker({ state = { mk1_PanelPortPos = 2 } })
        script.fn.mk1_park_panels()
        local horizontal, vertical = panel_angles(script)
        assert_.near(horizontal.value, 180)
        assert_.equal(vertical.value, 165)
    end)

    it("wraps for an east facing panel port", function()
        local script = tracker({ state = { mk1_PanelPortPos = 1 } })
        script.fn.mk1_park_panels()
        local horizontal = panel_angles(script)
        assert_.near(horizontal.value, 270)
    end)
end)

describe("mk1_face_sensor_port", function()
    it("points the panels at the sensor port", function()
        local script = tracker({ state = { mk1_PanelPortPos = 1, mk1_SensorPortPos = 2 } })
        script.fn.mk1_face_sensor_port()
        local horizontal, vertical = panel_angles(script)
        assert_.near(horizontal.value, 90)
        assert_.equal(vertical.value, 165)
    end)
end)

describe("mk1_track_sun", function()
    local sensor = { prefab_hash = DAYLIGHT_PREFAB, name_hash = SENSOR_NAME }

    it("combines sensor angles with the port offsets", function()
        local script = tracker({ state = { mk1_PanelPortPos = 1, mk1_SensorPortPos = 1 } })
        script.env.set_batch(DAYLIGHT_PREFAB, SENSOR_NAME, "Horizontal", "Average", 100)
        script.env.set_batch(DAYLIGHT_PREFAB, SENSOR_NAME, "Vertical", "Average", 30)
        script.fn.mk1_track_sun(sensor)
        local horizontal, vertical = panel_angles(script)
        assert_.near(horizontal.value, 100)
        assert_.equal(vertical.value, 120)
    end)

    it("adds the 180 degree correction for north and south panel ports", function()
        for _, port in ipairs({ 0, 2 }) do
            local script = tracker({ state = { mk1_PanelPortPos = port, mk1_SensorPortPos = 0 } })
            script.env.set_batch(DAYLIGHT_PREFAB, SENSOR_NAME, "Horizontal", "Average", 0)
            script.env.set_batch(DAYLIGHT_PREFAB, SENSOR_NAME, "Vertical", "Average", 10)
            script.fn.mk1_track_sun(sensor)
            local horizontal = panel_angles(script)
            assert_.near(horizontal.value, (port * 90 + 180) % 360, 1e-6, "panel port " .. port)
        end
    end)

    it("defaults missing sensor readings to 0 horizontal and 10 vertical", function()
        local script = tracker({ state = { mk1_PanelPortPos = 1, mk1_SensorPortPos = 1 } })
        script.fn.mk1_track_sun(sensor)
        local horizontal, vertical = panel_angles(script)
        assert_.near(horizontal.value, 0)
        assert_.equal(vertical.value, 100)
    end)

    it("parks the panels at dusk when output drops below the threshold", function()
        local script = tracker({ state = { mk1_PanelPortPos = 2, mk1_LowSunAngle = 75, mk1_LowOutPut = 40 } })
        script.env.set_batch(DAYLIGHT_PREFAB, SENSOR_NAME, "Horizontal", "Average", 10)
        script.env.set_batch(DAYLIGHT_PREFAB, SENSOR_NAME, "Vertical", "Average", 80)
        script.env.set_batch(SOLAR_PREFAB, "Ratio", "Average", 0.1)
        script.fn.mk1_track_sun(sensor)
        local horizontal, vertical = panel_angles(script)
        assert_.near(horizontal.value, 180)
        assert_.equal(vertical.value, 165)
    end)

    it("keeps tracking while the sun is high even at low output", function()
        local script = tracker({ state = { mk1_PanelPortPos = 1, mk1_LowSunAngle = 75, mk1_LowOutPut = 40 } })
        script.env.set_batch(DAYLIGHT_PREFAB, SENSOR_NAME, "Horizontal", "Average", 10)
        script.env.set_batch(DAYLIGHT_PREFAB, SENSOR_NAME, "Vertical", "Average", 40)
        script.env.set_batch(SOLAR_PREFAB, "Ratio", "Average", 0.05)
        script.fn.mk1_track_sun(sensor)
        assert_.equal(#script.env.writes_for("Vertical"), 1)
        local _, vertical = panel_angles(script)
        assert_.equal(vertical.value, 130)
    end)

    it("keeps tracking at dusk when output is still above the threshold", function()
        local script = tracker({ state = { mk1_PanelPortPos = 1, mk1_LowSunAngle = 75, mk1_LowOutPut = 40 } })
        script.env.set_batch(DAYLIGHT_PREFAB, SENSOR_NAME, "Horizontal", "Average", 10)
        script.env.set_batch(DAYLIGHT_PREFAB, SENSOR_NAME, "Vertical", "Average", 80)
        script.env.set_batch(SOLAR_PREFAB, "Ratio", "Average", 0.9)
        script.fn.mk1_track_sun(sensor)
        assert_.equal(#script.env.writes_for("Vertical"), 1)
    end)
end)

describe("tick_solar_mk1", function()
    it("does nothing when the tracker is disabled", function()
        local script = tracker({ state = { mk1_Enabled = false } })
        script.fn.tick_solar_mk1()
        assert_.equal(#script.env.writes, 0)
    end)

    it("does nothing without a panel selection", function()
        local script = tracker({ solar = false })
        script.fn.tick_solar_mk1()
        assert_.equal(#script.env.writes, 0)
    end)

    it("does nothing without a daylight sensor selection", function()
        local script = tracker({ sensor = false })
        script.fn.tick_solar_mk1()
        assert_.equal(#script.env.writes, 0)
    end)

    it("faces the sensor port in pMode 2", function()
        local script = tracker({ state = { mk1_pMode = 2, mk1_PanelPortPos = 1, mk1_SensorPortPos = 2 } })
        script.fn.tick_solar_mk1()
        local horizontal, vertical = panel_angles(script)
        assert_.near(horizontal.value, 90)
        assert_.equal(vertical.value, 165)
    end)

    it("parks in pMode 1", function()
        local script = tracker({ state = { mk1_pMode = 1, mk1_PanelPortPos = 2 } })
        script.fn.tick_solar_mk1()
        local horizontal, vertical = panel_angles(script)
        assert_.near(horizontal.value, 180)
        assert_.equal(vertical.value, 165)
    end)

    it("tracks the sun in pMode 0", function()
        local script = tracker({ state = { mk1_pMode = 0, mk1_PanelPortPos = 1, mk1_SensorPortPos = 1 } })
        script.env.set_batch(DAYLIGHT_PREFAB, SENSOR_NAME, "Horizontal", "Average", 45)
        script.env.set_batch(DAYLIGHT_PREFAB, SENSOR_NAME, "Vertical", "Average", 20)
        script.fn.tick_solar_mk1()
        local horizontal, vertical = panel_angles(script)
        assert_.near(horizontal.value, 45)
        assert_.equal(vertical.value, 110)
    end)
end)
