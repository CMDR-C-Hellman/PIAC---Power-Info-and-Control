-- Loads the PIAC script under test.
--
-- PIAC is a single-file in-game script: every function is a `local` and the
-- file ends with `initialize_settings() ... while true do ... end`. To unit
-- test it we load the source up to (but excluding) the BOOT section and append
-- a `return { ... }` chunk. Because the appended code is compiled as part of
-- the same chunk it can see all of the file's top-level locals, so the script
-- itself needs no test hooks.

local mocks = require("tests.mocks")

local harness = {}

local SOURCE_NAME = "Lua - PIAC - Power Info and Control.lua"
local BOOT_MARKER = "-- ==================== BOOT"

-- Names of the script's top-level locals exposed to tests.
local EXPORTED = {
    -- memory helpers
    "read", "write", "selected_prefab", "selected_namehash", "selected_hash_pair",
    -- formatting / helpers
    "pct_color", "status_text", "status_color", "fmt", "fmt_power", "fmt_energy",
    "push_history", "reset_handles", "wrap_degrees", "device_list_safe",
    -- settings & force state
    "initialize_settings", "load_force_states", "save_force_states",
    -- data collection
    "read_wind", "read_solar", "read_solid_generators", "read_gas_generators",
    "read_presreg", "read_battery", "read_cable_analyzer",
    -- generator control
    "update_auto_gen_state", "apply_solid_override", "apply_gas_override",
    "adjust_presreg_setting",
    -- solar tracker MK1
    "mk1_find_daylight_sensor", "mk1_write_panels", "mk1_max_panel_output_pct",
    "mk1_park_panels", "mk1_face_sensor_port", "mk1_track_sun", "tick_solar_mk1",
    -- settings device cache
    "build_piac_device_options", "piac_selected_index_from_saved",
    "piac_write_selected_device", "populate_piac_dropdown_cache",
    "piac_dropdown_defs",
    -- device filters
    "piac_filter_wind", "piac_filter_solar", "piac_filter_solid", "piac_filter_gas",
    "piac_filter_presreg", "piac_filter_bat", "piac_filter_cable", "piac_filter_daylight",
    -- rendering
    "render_header", "render_nav_tabs", "render_footer", "render_overview",
    "render_settings", "update_header_dynamic", "update_nav_dynamic",
    "update_footer_dynamic", "update_overview_dynamic", "dashboard_render", "set_view",
    -- memory map constants
    "MEM_SOLID_FORCE", "MEM_GAS_FORCE", "MEM_SETTINGS_INIT", "MEM_WIND_MAX_POWER",
    "MEM_AUTO_ON_WIND", "MEM_AUTO_ON_SOLAR", "MEM_AUTO_ON_BAT", "MEM_AUTO_OFF_REN",
    "MEM_AUTO_OFF_BAT", "MEM_HISTORY_MAX", "MEM_PREFAB_WIND", "MEM_PREFAB_SOLAR",
    "MEM_PREFAB_SOLID", "MEM_PREFAB_GAS", "MEM_PREFAB_PRESREG", "MEM_NAMEHASH_PRESREG",
    "MEM_PREFAB_BAT", "MEM_PREFAB_CABLE", "MEM_NAMEHASH_CABLE", "MEM_MK1_PANEL_PORT",
    "MEM_MK1_SENSOR_PORT", "MEM_MK1_PMODE", "MEM_MK1_LOW_OUTPUT", "MEM_MK1_LOW_SUN",
    "MEM_PREFAB_DAYLIGHT", "MEM_NAMEHASH_DAYLIGHT", "MEM_MK1_ENABLED", "MEM_REFRESH_TICKS",
    -- prefab filter lists & palette
    "wind_prefabs", "solar_prefabs", "solid_prefabs", "gas_prefabs", "presreg_prefabs",
    "battery_prefabs", "cable_prefabs", "daylight_sensor_prefabs", "C", "HISTORY_LEN",
}

-- Top-level locals that tests read or overwrite. Exposed through accessor
-- functions because Lua locals cannot be aliased by reference.
local STATE = {
    "view", "s", "surfaces", "handles", "elapsed", "currenttime", "LIVE_REFRESH_TICKS",
    "windPower", "windCount", "windMaxpower", "windMaxPowerPerTurbine", "windHistory",
    "solarCharge", "solarMaxCharge", "solarPct", "solarCount", "solarHistory",
    "solidCount", "solidOnCount", "solidPower", "solidForceState", "solidHistory",
    "gasCount", "gasOnCount", "gasPower", "gasPct", "gasForceState", "gasHistory",
    "presregCount", "presregSetting", "presregHistory",
    "batCharge", "batMax", "batPct", "batHistory",
    "cablePower", "cableHistory",
    "mk1_PanelPortPos", "mk1_SensorPortPos", "mk1_pMode", "mk1_LowOutPut",
    "mk1_LowSunAngle", "mk1_Enabled",
    "autoGenActive", "last_gas_on", "historyChartMax", "settings_subtab",
    "auto_on_wind_pct", "auto_on_solar_pct", "auto_on_bat_pct",
    "auto_off_ren_pct", "auto_off_bat_pct",
    "settings_dropdown_selected", "settings_dropdown_open",
    "settings_wind_max_power_input", "settings_history_max_input",
    "settings_auto_on_wind_input", "settings_auto_on_solar_input",
    "settings_auto_on_bat_input", "settings_auto_off_ren_input",
    "settings_auto_off_bat_input", "settings_mk1_panel_port_input",
    "settings_mk1_sensor_port_input", "settings_mk1_pmode_input",
    "settings_mk1_low_output_input", "settings_mk1_low_sun_input",
}

local function script_path()
    local dir = os.getenv("PIAC_ROOT")
    if dir and dir ~= "" then return dir .. "/" .. SOURCE_NAME end
    return SOURCE_NAME
end

local function read_source()
    local path = script_path()
    local file, err = io.open(path, "rb")
    if not file then
        error("cannot open PIAC source at '" .. path .. "': " .. tostring(err))
    end
    local source = file:read("*a")
    file:close()
    return source
end

local function build_chunk(source)
    local boot_at = source:find(BOOT_MARKER, 1, true)
    if boot_at == nil then
        error("BOOT marker not found in PIAC source; harness needs updating")
    end
    local body = source:sub(1, boot_at - 1)

    -- Pad so the appended chunk sits past the last line of the real file:
    -- coverage tools key hit counts on (file, line), so overlapping the
    -- untested BOOT/main-loop lines would credit them with bogus hits.
    local _, source_lines = source:gsub("\n", "")
    local _, body_lines = body:gsub("\n", "")
    local padding = string.rep("\n", math.max(0, source_lines - body_lines) + 1)

    local exports = {}
    for _, name in ipairs(EXPORTED) do
        exports[#exports + 1] = string.format("  [%q] = %s,", name, name)
    end

    local getters, setters = {}, {}
    for _, name in ipairs(STATE) do
        getters[#getters + 1] = string.format("  [%q] = function() return %s end,", name, name)
        setters[#setters + 1] = string.format("  [%q] = function(v) %s = v end,", name, name)
    end

    return table.concat({
        body .. padding,
        "local __exports = {",
        table.concat(exports, "\n"),
        "}",
        "local __getters = {",
        table.concat(getters, "\n"),
        "}",
        "local __setters = {",
        table.concat(setters, "\n"),
        "}",
        "__exports.serialize = serialize",
        "__exports.deserialize = deserialize",
        "return { exports = __exports, getters = __getters, setters = __setters }",
    }, "\n")
end

-- Loads a fresh copy of PIAC against a fresh mock environment.
-- Returns a script handle with:
--   script.env             the mock environment (see tests/mocks.lua)
--   script.fn.<name>       an exported function or constant
--   script.get(name)       reads a top-level local
--   script.set(name, v)    writes a top-level local
function harness.load(opts)
    opts = opts or {}
    local env = opts.env or mocks.new_env(opts)

    local globals = {}
    globals.ss = env.ss
    globals.ic = env.ic
    globals.util = env.util
    globals.mem_read = env.mem_read
    globals.mem_write = env.mem_write
    globals.device_list = env.device_list
    globals.print = env.print
    setmetatable(globals, { __index = _G })
    env.globals = globals

    local chunk = build_chunk(read_source())
    local loaded, err = load(chunk, "@" .. script_path(), "t", globals)
    if not loaded then error("failed to compile PIAC source: " .. tostring(err)) end

    local result = loaded()

    local script = { env = env, fn = result.exports, globals = globals }

    function script.get(name)
        local getter = result.getters[name]
        if getter == nil then error("unknown PIAC state '" .. tostring(name) .. "'") end
        return getter()
    end

    function script.set(name, value)
        local setter = result.setters[name]
        if setter == nil then error("unknown PIAC state '" .. tostring(name) .. "'") end
        setter(value)
    end

    -- Runs the boot sequence the script performs after loading.
    function script.boot()
        script.fn.initialize_settings()
        script.fn.load_force_states()
        script.fn.populate_piac_dropdown_cache()
        script.fn.set_view(script.get("view"))
        return script
    end

    return script
end

harness.mocks = mocks

return harness
