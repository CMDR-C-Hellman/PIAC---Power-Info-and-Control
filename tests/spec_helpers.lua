-- Formatting, colour and history helpers.

local framework = require("tests.framework")
local harness = require("tests.harness")

local describe, it, assert_ = framework.describe, framework.it, framework.assert

local script = harness.load()
local fn = script.fn
local C = fn.C

describe("pct_color", function()
    it("maps percentages to the palette thresholds", function()
        assert_.equal(fn.pct_color(100), C.green)
        assert_.equal(fn.pct_color(70), C.green)
        assert_.equal(fn.pct_color(69.9), C.yellow)
        assert_.equal(fn.pct_color(40), C.yellow)
        assert_.equal(fn.pct_color(39.9), C.orange)
        assert_.equal(fn.pct_color(15), C.orange)
        assert_.equal(fn.pct_color(14.9), C.red)
        assert_.equal(fn.pct_color(0), C.red)
    end)
end)

describe("status_text", function()
    it("labels each band", function()
        assert_.equal(fn.status_text(100), "OPTIMAL")
        assert_.equal(fn.status_text(80), "OPTIMAL")
        assert_.equal(fn.status_text(79.9), "NOMINAL")
        assert_.equal(fn.status_text(50), "NOMINAL")
        assert_.equal(fn.status_text(49.9), "LOW")
        assert_.equal(fn.status_text(20), "LOW")
        assert_.equal(fn.status_text(19.9), "CRITICAL")
    end)
end)

describe("status_color", function()
    it("uses accent for the nominal band", function()
        assert_.equal(fn.status_color(80), C.green)
        assert_.equal(fn.status_color(50), C.accent)
        assert_.equal(fn.status_color(20), C.orange)
        assert_.equal(fn.status_color(0), C.red)
    end)
end)

describe("fmt", function()
    it("defaults to one decimal", function()
        assert_.equal(fn.fmt(12.345), "12.3")
    end)

    it("honours the requested precision", function()
        assert_.equal(fn.fmt(12.345, 0), "12")
        assert_.equal(fn.fmt(12.345, 2), "12.35")
        assert_.equal(fn.fmt(-1.25, 1), "-1.2")
    end)

    it("renders nil as a placeholder", function()
        assert_.equal(fn.fmt(nil), "--")
        assert_.equal(fn.fmt(nil, 3), "--")
    end)
end)

describe("fmt_power", function()
    it("switches to kilowatts at 1000 W", function()
        assert_.equal(fn.fmt_power(999), "999 W")
        assert_.equal(fn.fmt_power(1000), "1.0 kW")
        assert_.equal(fn.fmt_power(15500), "15.5 kW")
    end)

    it("rounds watts to whole numbers", function()
        assert_.equal(fn.fmt_power(12.7), "13 W")
        assert_.equal(fn.fmt_power(0), "0 W")
    end)

    it("renders nil as a placeholder", function()
        assert_.equal(fn.fmt_power(nil), "--")
    end)
end)

describe("fmt_energy", function()
    it("scales joules to kJ and MJ", function()
        assert_.equal(fn.fmt_energy(999), "999 J")
        assert_.equal(fn.fmt_energy(1000), "1.0 kJ")
        assert_.equal(fn.fmt_energy(2500), "2.5 kJ")
        assert_.equal(fn.fmt_energy(1000000), "1.0 MJ")
        assert_.equal(fn.fmt_energy(3600000), "3.6 MJ")
    end)

    it("renders nil and NaN as a placeholder", function()
        assert_.equal(fn.fmt_energy(nil), "--")
        assert_.equal(fn.fmt_energy(0 / 0), "--")
    end)
end)

describe("push_history", function()
    it("appends the value and drops the oldest sample", function()
        local buffer = { 1, 2, 3 }
        fn.push_history(buffer, 4)
        assert_.same(buffer, { 2, 3, 4 })
    end)

    it("keeps the buffer length stable across many pushes", function()
        local buffer = {}
        for i = 1, 10 do buffer[i] = 0 end
        for i = 1, 25 do fn.push_history(buffer, i) end
        assert_.equal(#buffer, 10)
        assert_.same(buffer, { 16, 17, 18, 19, 20, 21, 22, 23, 24, 25 })
    end)
end)

describe("wrap_degrees", function()
    it("normalises angles into [0, 360)", function()
        assert_.near(fn.wrap_degrees(0), 0)
        assert_.near(fn.wrap_degrees(359.5), 359.5)
        assert_.near(fn.wrap_degrees(360), 0)
        assert_.near(fn.wrap_degrees(450), 90)
        assert_.near(fn.wrap_degrees(-90), 270)
        assert_.near(fn.wrap_degrees(-450), 270)
    end)

    it("coerces strings and treats junk as zero", function()
        assert_.near(fn.wrap_degrees("135"), 135)
        assert_.near(fn.wrap_degrees("not a number"), 0)
        assert_.near(fn.wrap_degrees(nil), 0)
    end)
end)

describe("reset_handles", function()
    it("clears cached element handles", function()
        local fresh = harness.load()
        fresh.set("handles", { view = "overview", header = { title = {} }, overview = { x = 1 } })
        fresh.fn.reset_handles()
        local handles = fresh.get("handles")
        assert_.is_nil(handles.view)
        assert_.same(handles.header, {})
        assert_.same(handles.overview, {})
        assert_.same(handles.nav, {})
        assert_.same(handles.footer, {})
    end)
end)

describe("device_list_safe", function()
    it("returns the device list from the game", function()
        local fresh = harness.load({ devices = { { display_name = "Turbine" } } })
        local devices = fresh.fn.device_list_safe()
        assert_.equal(#devices, 1)
        assert_.equal(devices[1].display_name, "Turbine")
    end)

    it("returns an empty table when device_list errors", function()
        local fresh = harness.load()
        fresh.globals.device_list = function() error("no network") end
        assert_.same(fresh.fn.device_list_safe(), {})
    end)

    it("returns an empty table when device_list yields a non-table", function()
        local fresh = harness.load()
        fresh.globals.device_list = function() return 42 end
        assert_.same(fresh.fn.device_list_safe(), {})
    end)
end)

describe("history buffers", function()
    it("are pre-filled to HISTORY_LEN zeros at load", function()
        local fresh = harness.load()
        for _, name in ipairs({ "windHistory", "solarHistory", "solidHistory", "gasHistory",
                                "presregHistory", "batHistory", "cableHistory" }) do
            local buffer = fresh.get(name)
            assert_.equal(#buffer, fresh.fn.HISTORY_LEN, name .. " length")
            assert_.equal(buffer[1], 0, name .. "[1]")
            assert_.equal(buffer[#buffer], 0, name .. "[last]")
        end
    end)
end)
