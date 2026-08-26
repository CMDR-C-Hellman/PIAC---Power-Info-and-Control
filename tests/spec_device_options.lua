-- Settings device dropdowns: prefab filters, option lists, saved selection.

local framework = require("tests.framework")
local harness = require("tests.harness")

local describe, it, assert_ = framework.describe, framework.it, framework.assert

local base = harness.load()
local MEM = base.fn
local hash = base.env.ic.hash

local function device(prefab_name, name, name_hash)
    return {
        prefab_hash = hash(prefab_name),
        name_hash = name_hash or 0,
        display_name = name,
    }
end

describe("device filters", function()
    it("accept every supported prefab of their category", function()
        local fn = base.fn
        local cases = {
            { filter = fn.piac_filter_wind,     prefab = "StructureUprightWindTurbine" },
            { filter = fn.piac_filter_solar,    prefab = "StructureSolarPanelDualReinforced" },
            { filter = fn.piac_filter_solid,    prefab = "StructureSolidFuelGenerator" },
            { filter = fn.piac_filter_gas,      prefab = "StructureGasGenerator" },
            { filter = fn.piac_filter_presreg,  prefab = "StructurePressureRegulatorMirrored" },
            { filter = fn.piac_filter_bat,      prefab = "StationBatteryNuclear" },
            { filter = fn.piac_filter_cable,    prefab = "StructureCableAnalysizer" },
            { filter = fn.piac_filter_daylight, prefab = "StructureDaylightSensor" },
        }
        for _, case in ipairs(cases) do
            assert_.is_true(case.filter(device(case.prefab, case.prefab)), case.prefab)
        end
    end)

    it("reject devices of other categories", function()
        assert_.is_false(base.fn.piac_filter_wind(device("StructureSolarPanel", "Panel")))
        assert_.is_false(base.fn.piac_filter_solar(device("StructureWindTurbine", "Turbine")))
        assert_.is_false(base.fn.piac_filter_bat(device("StructureGasGenerator", "Gen")))
    end)

    it("reject nil devices and devices without a prefab hash", function()
        assert_.is_false(base.fn.piac_filter_wind(nil))
        assert_.is_false(base.fn.piac_filter_wind({}))
        assert_.is_false(base.fn.piac_filter_wind({ prefab_hash = "not a hash" }))
    end)
end)

describe("build_piac_device_options", function()
    it("prefixes the list with Select and keeps matching devices", function()
        local devices = {
            device("StructureWindTurbine", "Turbine A"),
            device("StructureSolarPanel", "Panel"),
            device("StructureUprightWindTurbine", "Turbine B"),
        }
        local options, candidates = base.fn.build_piac_device_options(devices, base.fn.piac_filter_wind)
        assert_.same(options, { "Select", "Turbine A", "Turbine B" })
        assert_.equal(#candidates, 2)
        assert_.equal(candidates[2].display_name, "Turbine B")
    end)

    it("appends a placeholder when nothing matches", function()
        local options, candidates = base.fn.build_piac_device_options({}, base.fn.piac_filter_wind)
        assert_.same(options, { "Select", "No devices found" })
        assert_.equal(#candidates, 0)
    end)

    it("keeps every device when no predicate is given", function()
        local devices = { device("StructureSolarPanel", "Panel"), device("StructureBattery", "Battery") }
        local options = base.fn.build_piac_device_options(devices, nil)
        assert_.same(options, { "Select", "Panel", "Battery" })
    end)

    it("escapes pipes so they cannot break the option separator", function()
        local devices = { device("StructureWindTurbine", "Turbine|North") }
        local options = base.fn.build_piac_device_options(devices, base.fn.piac_filter_wind)
        assert_.equal(options[2], "Turbine/North")
    end)

    it("falls back to a positional label for unnamed devices", function()
        local devices = {
            device("StructureSolarPanel", "Panel"),
            { prefab_hash = hash("StructureWindTurbine") },
        }
        local options = base.fn.build_piac_device_options(devices, base.fn.piac_filter_wind)
        assert_.equal(options[2], "Device 2")
    end)
end)

describe("piac_selected_index_from_saved", function()
    it("returns 0 when nothing is saved", function()
        local script = harness.load()
        local candidates = { device("StructureWindTurbine", "Turbine") }
        assert_.equal(script.fn.piac_selected_index_from_saved(candidates, MEM.MEM_PREFAB_WIND), 0)
    end)

    it("finds the saved prefab by index", function()
        local script = harness.load()
        local candidates = {
            device("StructureWindTurbine", "Turbine A"),
            device("StructureUprightWindTurbine", "Turbine B"),
        }
        script.fn.write(MEM.MEM_PREFAB_WIND, hash("StructureUprightWindTurbine"))
        assert_.equal(script.fn.piac_selected_index_from_saved(candidates, MEM.MEM_PREFAB_WIND), 2)
    end)

    it("returns 0 when the saved device is gone", function()
        local script = harness.load()
        local candidates = { device("StructureWindTurbine", "Turbine A") }
        script.fn.write(MEM.MEM_PREFAB_WIND, hash("StructureUprightWindTurbine"))
        assert_.equal(script.fn.piac_selected_index_from_saved(candidates, MEM.MEM_PREFAB_WIND), 0)
    end)

    it("matches on the name hash for named devices", function()
        local script = harness.load()
        local candidates = {
            device("StructureCableAnalysizer", "Analyzer A", 111),
            device("StructureCableAnalysizer", "Analyzer B", 222),
        }
        script.fn.write(MEM.MEM_PREFAB_CABLE, hash("StructureCableAnalysizer"))
        script.fn.write(MEM.MEM_NAMEHASH_CABLE, 222)
        local index = script.fn.piac_selected_index_from_saved(
            candidates, MEM.MEM_PREFAB_CABLE, MEM.MEM_NAMEHASH_CABLE)
        assert_.equal(index, 2)
    end)

    it("ignores the name hash for unnamed device types", function()
        local script = harness.load()
        local candidates = { device("StructureWindTurbine", "Turbine A", 999) }
        script.fn.write(MEM.MEM_PREFAB_WIND, hash("StructureWindTurbine"))
        assert_.equal(script.fn.piac_selected_index_from_saved(candidates, MEM.MEM_PREFAB_WIND), 1)
    end)
end)

describe("piac_write_selected_device", function()
    it("clears both memory slots when index 0 is chosen", function()
        local script = harness.load()
        script.fn.write(MEM.MEM_PREFAB_CABLE, 123)
        script.fn.write(MEM.MEM_NAMEHASH_CABLE, 456)
        script.fn.piac_write_selected_device(0, {}, MEM.MEM_PREFAB_CABLE, MEM.MEM_NAMEHASH_CABLE)
        assert_.equal(script.fn.read(MEM.MEM_PREFAB_CABLE), 0)
        assert_.equal(script.fn.read(MEM.MEM_NAMEHASH_CABLE), 0)
    end)

    it("stores the prefab hash of the picked device", function()
        local script = harness.load()
        local candidates = { device("StructureWindTurbine", "Turbine A") }
        script.fn.piac_write_selected_device(1, candidates, MEM.MEM_PREFAB_WIND)
        assert_.equal(script.fn.read(MEM.MEM_PREFAB_WIND), hash("StructureWindTurbine"))
    end)

    it("stores the name hash for named devices", function()
        local script = harness.load()
        local candidates = { device("StructureCableAnalysizer", "Analyzer", 777) }
        script.fn.piac_write_selected_device(1, candidates, MEM.MEM_PREFAB_CABLE, MEM.MEM_NAMEHASH_CABLE)
        assert_.equal(script.fn.read(MEM.MEM_PREFAB_CABLE), hash("StructureCableAnalysizer"))
        assert_.equal(script.fn.read(MEM.MEM_NAMEHASH_CABLE), 777)
    end)

    it("ignores an out of range index", function()
        local script = harness.load()
        script.fn.piac_write_selected_device(5, {}, MEM.MEM_PREFAB_WIND)
        assert_.equal(#script.env.mem_writes, 0)
    end)
end)

describe("populate_piac_dropdown_cache", function()
    it("caches options and candidates per dropdown", function()
        local script = harness.load({
            devices = {
                device("StructureWindTurbine", "Turbine A"),
                device("StructureSolarPanel", "Panel A"),
                device("StructureCableAnalysizer", "Analyzer", 777),
            },
        })
        script.fn.populate_piac_dropdown_cache()
        local cache = script.globals.cached_piac_dropdowns
        assert_.not_nil(cache)
        assert_.same(cache.wind.opts, { "Select", "Turbine A" })
        assert_.same(cache.solar.opts, { "Select", "Panel A" })
        assert_.same(cache.gas.opts, { "Select", "No devices found" })
        assert_.equal(#cache.cable.candidates, 1)
    end)

    it("marks the saved device as selected", function()
        local script = harness.load({
            devices = {
                device("StructureWindTurbine", "Turbine A"),
                device("StructureUprightWindTurbine", "Turbine B"),
            },
        })
        script.fn.write(MEM.MEM_PREFAB_WIND, hash("StructureUprightWindTurbine"))
        script.fn.populate_piac_dropdown_cache()
        assert_.equal(script.globals.cached_piac_dropdowns.wind.selected, 2)
        assert_.equal(script.get("settings_dropdown_selected").wind, 2)
    end)

    it("survives a failing device_list", function()
        local script = harness.load()
        script.globals.device_list = function() error("network down") end
        script.fn.populate_piac_dropdown_cache()
        local cache = script.globals.cached_piac_dropdowns
        for _, def in ipairs(script.fn.piac_dropdown_defs) do
            assert_.same(cache[def.key].opts, { "Select", "No devices found" }, def.key)
            assert_.equal(cache[def.key].selected, 0, def.key)
        end
    end)
end)
