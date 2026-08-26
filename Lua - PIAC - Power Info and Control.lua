-- PIAC - Power Info and Control
-- Real-time power generation dashboard with wind, solar, and generator monitoring.
--
-- FEATURES:
--   - Wind turbine power generation monitoring
--   - Solar panel charge monitoring
--   - Solid fuel generator status with on/off toggle buttons
--   - Gas fuel generator power generation monitoring
--   - Linechart history visualization for all sources
--   - Settings tab with device dropdowns
--   - Auto ON/OFF generator control based on thresholds
--   - Energy usage chart by cable analyzer data
--   - Solar Tracker Maxi MK1 rebuilt into lua with configurable settings

-- Namespaces for shared helpers: U = data/state utilities, UI = surface element helpers.
local U, UI = {}, {}

-- ==================== SURFACES & VIEW ====================

local surfaces = {
    overview = ss.ui.surface("overview"),
    settings = ss.ui.surface("settings"),
}
local s    = surfaces.overview
local view = "overview"

local W, H = 480, 272
local size = ss.ui.surface("overview"):size()
if size then
    W = size.w or W
    H = size.h or H
end

local elapsed = 0
local currenttime = 0
local LIVE_REFRESH_TICKS = 6
local handles = {
    view = nil,
    header = {},
    nav = {},
    footer = {},
    overview = {},
}

-- ==================== CONSTANTS ====================

local LT              = ic.enums.LogicType
local LST             = ic.enums.LogicSlotType
local LBM             = ic.enums.LogicBatchMethod
local hash            = ic.hash
local batch_read      = ic.batch_read
local batch_write     = ic.batch_write
local batch_read_name = ic.batch_read_name
local batch_write_name = ic.batch_write_name
local batch_read_slot = ic.batch_read_slot

-- ==================== PERSISTENT MEMORY MAP ====================



local MEM_SOLID_FORCE   = 0
local MEM_GAS_FORCE     = 1
local MEM_SETTINGS_INIT = 2
local MEM_WIND_MAX_POWER = 3
local MEM_AUTO_ON_WIND   = 4
local MEM_AUTO_ON_SOLAR  = 5
local MEM_AUTO_ON_BAT    = 6
local MEM_AUTO_OFF_REN   = 7
local MEM_AUTO_OFF_BAT   = 8
local MEM_HISTORY_MAX    = 9

local MEM_PREFAB_WIND    = 10
local MEM_PREFAB_SOLAR   = 12
local MEM_PREFAB_SOLID   = 14
local MEM_PREFAB_GAS     = 16
local MEM_PREFAB_PRESREG = 18
local MEM_NAMEHASH_PRESREG = 19
local MEM_PREFAB_BAT     = 20
local MEM_PREFAB_CABLE   = 22
local MEM_NAMEHASH_CABLE = 23

local MEM_MK1_PANEL_PORT  = 32
local MEM_MK1_SENSOR_PORT = 33
local MEM_MK1_PMODE       = 34
local MEM_MK1_LOW_OUTPUT  = 35
local MEM_MK1_LOW_SUN     = 36
local MEM_PREFAB_DAYLIGHT    = 37
local MEM_NAMEHASH_DAYLIGHT  = 38
local MEM_MK1_ENABLED         = 39
local MEM_REFRESH_TICKS       = 40

-- ==================== DEVICE PREFAB FILTER LISTS ====================

local wind_prefabs = {
    [hash("StructureWindTurbine")] = true,
    [hash("StructureUprightWindTurbine")] = true,
}
local solar_prefabs = {
    [hash("StructureSolarPanelReinforced")] = true,
    [hash("StructureSolarPanelFlatReinforced")] = true,
    [hash("StructureSolarPanelDualReinforced")] = true,
    [hash("StructureSolarPanel45Reinforced")] = true,
    [hash("StructureSolarPanel")]           = true,
    [hash("StructureSolarPanelFlat")] = true,
    [hash("StructureSolarPanelDual")] = true,
    [hash("StructureSolarPanel45")] = true,
}
local solid_prefabs = {
    [hash("StructureSolidFuelGenerator")] = true,
}
local gas_prefabs = {
    [hash("StructureGasGenerator")] = true,
}
local presreg_prefabs = {
    [hash("StructurePressureRegulator")] = true,
    [hash("StructurePressureRegulatorMirrored")] = true,
}
local battery_prefabs = {
    [hash("StationBatteryNuclear")] = true,
    [hash("StructureBattery")] = true,
    [hash("StructureBatteryLarge")] = true,
}
local cable_prefabs = {
    [hash("StructureCableAnalysizer")] = true,
}

local daylight_sensor_prefabs = {
    [hash("StructureDaylightSensor")] = true,
}

-- ==================== STATE ====================

local windPower    = 0
local windCount    = 0
local windMaxpower = 0
local windMaxPowerPerTurbine = 5000
local windHistory  = {}

local solarCharge    = 0
local solarMaxCharge = 0
local solarPct       = 0
local solarCount     = 0
local solarHistory   = {}

local solidCount      = 0
local solidOnCount    = 0
local solidPower      = 0
local solidForceState = nil
local solidHistory    = {}

local gasCount      = 0
local gasOnCount    = 0
local gasPower      = 0
local gasPct        = 0
local gasForceState = nil
local gasHistory    = {}

local presregCount  = 0
local presregSetting = 0
local presregHistory = {}

local batCharge  = 0
local batMax     = 0
local batPct     = 0
local batHistory = {}

local cablePower   = 0
local cableHistory = {}

local mk1_PanelPortPos  = 2
local mk1_SensorPortPos = 2
local mk1_pMode         = 0
local mk1_LowOutPut     = 40
local mk1_LowSunAngle   = 75
local mk1_Enabled       = true
local settings_mk1_panel_port_input  = "2"
local settings_mk1_sensor_port_input = "2"
local settings_mk1_pmode_input       = "0"
local settings_mk1_low_output_input  = "40"
local settings_mk1_low_sun_input     = "75"

local settings_dropdown_selected = {
    wind   = 0,
    solar  = 0,
    solid  = 0,
    gas    = 0,
    presreg = 0,
    bat    = 0,
    cable  = 0,
    daylight = 0,
}
local settings_dropdown_open = {
    wind   = "false",
    solar  = "false",
    solid  = "false",
    gas    = "false",
    presreg = "false",
    bat    = "false",
    cable  = "false",
    daylight = "false",
}
local settings_wind_max_power_input = "5000"
local historyChartMax = 100
local settings_history_max_input = "100"
local settings_subtab = "devices"

local auto_on_wind_pct   = 5
local auto_on_solar_pct  = 5
local auto_on_bat_pct    = 10
local auto_off_ren_pct   = 10
local auto_off_bat_pct   = 15

local settings_auto_on_wind_input   = "5"
local settings_auto_on_solar_input  = "5"
local settings_auto_on_bat_input    = "10"
local settings_auto_off_ren_input   = "10"
local settings_auto_off_bat_input   = "15"
local HISTORY_LEN = 50

for i = 1, HISTORY_LEN do
    windHistory[i]  = 0
    solarHistory[i] = 0
    solidHistory[i] = 0
    gasHistory[i]   = 0
    presregHistory[i] = 0
    batHistory[i]   = 0
    cableHistory[i] = 0
end

-- ==================== COLORS ====================
local C = {
    bg          = "#0A0E1A",
    header      = "#0C1220",
    panel       = "#0F1628",
    panel_light = "#151D30",
    divider     = "#1A2540",
    text        = "#E2E8F0",
    text_dim    = "#64748B",
    text_muted  = "#475569",
    accent      = "#38BDF8",
    green       = "#22C55E",
    yellow      = "#EAB308",
    orange      = "#F97316",
    red         = "#EF4444",
    blue        = "#3B82F6",
    gen_on      = "#22C55E",
    gen_off     = "#475569",
    btn_on      = "#166534",
    btn_off     = "#3F1515",
    btn_auto    = "#1E3A5F",
}

-- ==================== SHARED NUMERIC HELPERS ====================

function U.clamp(value, min_v, max_v)
    if value < min_v then return min_v end
    if value > max_v then return max_v end
    return value
end

-- Replaces nil and NaN with a default.
function U.num_or(value, default)
    if value == nil or value ~= value then return default end
    return value
end

-- Device count derived from a summed and averaged batch read of the same logic type.
function U.count_from_sum_avg(sum, avg)
    if sum == nil or avg == nil or avg == 0 then return 0 end
    return math.floor(math.abs(sum / avg) + 0.5)
end

function U.ratio_pct(part, whole)
    if whole == nil or whole <= 0 then return 0 end
    return (part / whole) * 100
end

-- ==================== MEMORY HELPERS ====================

local function write(address, value)
    mem_write(address, value)
end

local function read(address)
    return mem_read(address) or 0
end

function U.read_num(address, default)
    return U.num_or(tonumber(read(address)), default)
end

-- Hash memory slots store 0 to mean "nothing selected".
function U.selected_hash(mem_slot)
    local value = U.read_num(mem_slot, 0)
    if value == 0 then return nil end
    return value
end

U.selected_prefab   = U.selected_hash
U.selected_namehash = U.selected_hash

local function selected_hash_pair(prefab_mem_slot, namehash_mem_slot)
    local prefab = U.selected_prefab(prefab_mem_slot)
    local namehash = U.selected_namehash(namehash_mem_slot)
    if prefab == nil or namehash == nil then return nil, nil end
    return prefab, namehash
end

-- ==================== HELPERS ====================

local function pct_color(pct)
    if pct >= 70 then return C.green end
    if pct >= 40 then return C.yellow end
    if pct >= 15 then return C.orange end
    return C.red
end

local function status_text(pct)
    if pct >= 80 then return "OPTIMAL" end
    if pct >= 50 then return "NOMINAL" end
    if pct >= 20 then return "LOW" end
    return "CRITICAL"
end

local function status_color(pct)
    if pct >= 80 then return C.green end
    if pct >= 50 then return C.accent end
    if pct >= 20 then return C.orange end
    return C.red
end

local function fmt(v, d)
    if v == nil then return "--" end
    d = d or 1
    return string.format("%." .. d .. "f", v)
end

local function fmt_power(watts)
    if watts == nil then return "--" end
    if watts >= 1000 then return fmt(watts / 1000, 1) .. " kW" end
    return fmt(watts, 0) .. " W"
end

local function fmt_energy(joules)
    if joules == nil or joules ~= joules then return "--" end
    if joules >= 1000000 then return fmt(joules / 1000000, 1) .. " MJ" end
    if joules >= 1000 then return fmt(joules / 1000, 1) .. " kJ" end
    return fmt(joules, 0) .. " J"
end

local function push_history(buf, val)
    table.remove(buf, 1)
    buf[#buf + 1] = val
end

local function reset_handles()
    handles = {
        view = nil,
        header = {},
        nav = {},
        footer = {},
        overview = {},
    }
end

function U.game_time_parts()
    local gt = util.game_time()
    return math.floor(gt / 3600), math.floor((gt % 3600) / 60), math.floor((gt % 3600) % 60)
end

function U.wind_pct()
    if windCount <= 0 then return 0 end
    return math.min(100, U.ratio_pct(windPower, windMaxpower))
end

-- Generators are tracked as a tri-state: true = forced on, false = forced off, nil = auto.
function U.read_force_state(address)
    local value = read(address)
    if value == 1 then return true end
    if value == 2 then return false end
    return nil
end

function U.write_force_state(address, state)
    if state == true then write(address, 1)
    elseif state == false then write(address, 2)
    else write(address, 0) end
end

local function report_error(context, err)
    local message = context .. ": " .. tostring(err)
    print("[PIAC] ERROR | " .. message)
    return nil, message
end

-- ==================== INITIALIZATION ====================

local function initialize_settings()
    if read(MEM_SETTINGS_INIT) == 1 then
        windMaxPowerPerTurbine = U.read_num(MEM_WIND_MAX_POWER, 5000)
        settings_wind_max_power_input = tostring(windMaxPowerPerTurbine)
        local savedHistoryMax = U.read_num(MEM_HISTORY_MAX, 0)
        if savedHistoryMax <= 0 then
            savedHistoryMax = 100
            write(MEM_HISTORY_MAX, savedHistoryMax)
        end
        historyChartMax = math.max(10, savedHistoryMax)
        settings_history_max_input = tostring(historyChartMax)
        auto_on_wind_pct  = U.read_num(MEM_AUTO_ON_WIND,  5)
        auto_on_solar_pct = U.read_num(MEM_AUTO_ON_SOLAR, 5)
        auto_on_bat_pct   = U.read_num(MEM_AUTO_ON_BAT,   10)
        auto_off_ren_pct  = U.read_num(MEM_AUTO_OFF_REN,  10)
        auto_off_bat_pct  = U.read_num(MEM_AUTO_OFF_BAT,  15)
        settings_auto_on_wind_input  = tostring(auto_on_wind_pct)
        settings_auto_on_solar_input = tostring(auto_on_solar_pct)
        settings_auto_on_bat_input   = tostring(auto_on_bat_pct)
        settings_auto_off_ren_input  = tostring(auto_off_ren_pct)
        settings_auto_off_bat_input  = tostring(auto_off_bat_pct)
        mk1_PanelPortPos  = U.read_num(MEM_MK1_PANEL_PORT,  2)
        mk1_SensorPortPos = U.read_num(MEM_MK1_SENSOR_PORT, 2)
        mk1_pMode         = U.read_num(MEM_MK1_PMODE,       0)
        mk1_LowOutPut     = U.read_num(MEM_MK1_LOW_OUTPUT,  40)
        mk1_LowSunAngle   = U.read_num(MEM_MK1_LOW_SUN,     75)
        mk1_Enabled       = U.read_num(MEM_MK1_ENABLED,     1) ~= 0
        settings_mk1_panel_port_input  = tostring(mk1_PanelPortPos)
        settings_mk1_sensor_port_input = tostring(mk1_SensorPortPos)
        settings_mk1_pmode_input       = tostring(mk1_pMode)
        settings_mk1_low_output_input  = tostring(mk1_LowOutPut)
        settings_mk1_low_sun_input     = tostring(mk1_LowSunAngle)
        local stored_ticks = U.read_num(MEM_REFRESH_TICKS, 0)
        if stored_ticks >= 1 then
            LIVE_REFRESH_TICKS = math.min(120, stored_ticks)
        end
        return
    end
    write(MEM_SOLID_FORCE, 0)
    write(MEM_GAS_FORCE, 0)
    write(MEM_WIND_MAX_POWER, 5000)
    write(MEM_AUTO_ON_WIND,  5)
    write(MEM_AUTO_ON_SOLAR, 5)
    write(MEM_AUTO_ON_BAT,   10)
    write(MEM_AUTO_OFF_REN,  10)
    write(MEM_AUTO_OFF_BAT,  15)
    write(MEM_HISTORY_MAX,   100)
    write(MEM_SETTINGS_INIT, 1)
    write(MEM_MK1_PANEL_PORT,  2)
    write(MEM_MK1_SENSOR_PORT, 2)
    write(MEM_MK1_PMODE,       0)
    write(MEM_MK1_LOW_OUTPUT,  40)
    write(MEM_MK1_LOW_SUN,     75)
    write(MEM_MK1_ENABLED,     1)
    write(MEM_REFRESH_TICKS, LIVE_REFRESH_TICKS)
    windMaxPowerPerTurbine = 5000
    settings_wind_max_power_input = "5000"
    historyChartMax = 100
    settings_history_max_input = "100"
end

local function load_force_states()
    solidForceState = U.read_force_state(MEM_SOLID_FORCE)
    gasForceState   = U.read_force_state(MEM_GAS_FORCE)
end

local function save_force_states()
    U.write_force_state(MEM_SOLID_FORCE, solidForceState)
    U.write_force_state(MEM_GAS_FORCE,   gasForceState)
end

-- ==================== DATA COLLECTION ====================

-- Average of a named (prefab + name hash) device reading, NaN filtered out.
function U.named_avg(prefab, namehash, logic_type)
    local value = batch_read_name(prefab, namehash, logic_type, LBM.Average)
    if value ~= value then return nil end
    return value
end

local function read_wind()
    local prefab = U.selected_prefab(MEM_PREFAB_WIND)
    local sumPower, avgPower
    if prefab ~= nil then
        sumPower = batch_read(prefab, LT.PowerGeneration, LBM.Sum)
        avgPower = batch_read(prefab, LT.PowerGeneration, LBM.Average)
    end

    if sumPower ~= nil and avgPower ~= nil and avgPower > 0 then
        windPower    = sumPower
        windCount    = U.count_from_sum_avg(sumPower, avgPower)
        windMaxpower = windCount * windMaxPowerPerTurbine
    else
        windPower    = 0
        windCount    = 0
        windMaxpower = 0
    end
    push_history(windHistory, U.wind_pct())
end

local function read_solar()
    local prefab = U.selected_prefab(MEM_PREFAB_SOLAR)
    if prefab == nil then
        solarCount = 0
        solarCharge = 0
        solarMaxCharge = 0
        solarPct = 0
        push_history(solarHistory, 0)
        return
    end
    local avgRatio, sumC, sumM
    avgRatio = batch_read(prefab, LT.Ratio,   LBM.Average)
    sumC     = batch_read(prefab, LT.Charge,  LBM.Sum)
    sumM     = batch_read(prefab, LT.Maximum, LBM.Sum)

    local count   = 0
    local charge  = 0
    local maxChg  = 0

    if avgRatio ~= nil then
        charge = sumC or 0
        maxChg = sumM or 0

        if sumC ~= nil and sumC > 0 then
            count = U.count_from_sum_avg(sumC, batch_read(prefab, LT.Charge, LBM.Average))
        elseif sumM ~= nil and sumM > 0 then
            count = U.count_from_sum_avg(sumM, batch_read(prefab, LT.Maximum, LBM.Average))
        end
    end

    solarCount     = count
    solarCharge    = charge
    solarMaxCharge = maxChg
    solarPct       = U.ratio_pct(charge, maxChg)
    push_history(solarHistory, solarPct)
end

-- Shared generator batch read: returns total count, running count and summed output.
function U.read_generator_group(mem_slot)
    local prefab = U.selected_prefab(mem_slot)
    if prefab == nil then return 0, 0, 0 end

    local sumOn   = batch_read(prefab, LT.On,              LBM.Sum)
    local sumHash = batch_read(prefab, LT.PrefabHash,      LBM.Sum)
    local avgHash = batch_read(prefab, LT.PrefabHash,      LBM.Average)
    local power   = batch_read(prefab, LT.PowerGeneration, LBM.Sum)

    if sumOn == nil then return 0, 0, 0 end

    local onCount = math.floor(sumOn + 0.5)
    local total   = U.count_from_sum_avg(sumHash, avgHash)
    if total < onCount then total = onCount end
    if total < 1 and onCount > 0 then total = 1 end

    return U.num_or(total, 0), U.num_or(onCount, 0), U.num_or(power, 0)
end

local function read_solid_generators()
    solidCount, solidOnCount, solidPower = U.read_generator_group(MEM_PREFAB_SOLID)
    push_history(solidHistory, math.min(historyChartMax, solidPower / 1000))
end

local function read_gas_generators()
    gasCount, gasOnCount, gasPower = U.read_generator_group(MEM_PREFAB_GAS)

    local prefab = U.selected_prefab(MEM_PREFAB_GAS)
    gasPct = prefab ~= nil and (batch_read(prefab, LT.Pressure, LBM.Sum) or 0) or 0
    push_history(gasHistory, math.min(historyChartMax, gasPower / 1000))
end

local function read_presreg()
    local named_prefab, named_namehash = selected_hash_pair(MEM_PREFAB_PRESREG, MEM_NAMEHASH_PRESREG)
    if named_prefab == nil then
        presregCount = 0
        presregSetting = 0
        push_history(presregHistory, 0)
        return
    end

    local on      = batch_read_name(named_prefab, named_namehash, LT.On, LBM.Average)
    local setting = U.named_avg(named_prefab, named_namehash, LT.Setting)

    presregCount   = on ~= nil and 1 or 0
    presregSetting = U.num_or(setting, 0)
    push_history(presregHistory, math.min(100, presregCount))
end

local function read_battery()
    local prefab = U.selected_prefab(MEM_PREFAB_BAT)
    if prefab == nil then
        batCharge = 0
        batMax = 0
        batPct = 0
        push_history(batHistory, 0)
        return
    end
    local chargeAvg = batch_read(prefab, LT.Charge, LBM.Average)
    local maxcapAvg = batch_read(prefab, LT.Maximum, LBM.Average)
    local chargeSum = batch_read(prefab, LT.Charge, LBM.Sum)
    local maxcapSum = batch_read(prefab, LT.Maximum, LBM.Sum)

    if chargeAvg ~= nil and maxcapAvg ~= nil then
        batCharge = chargeSum or 0
        batMax = maxcapSum or 0
        batPct = U.ratio_pct(chargeAvg, maxcapAvg)
    else
        batCharge = 0
        batMax = 0
        batPct = 0
    end

    push_history(batHistory, batPct)
end

local function read_cable_analyzer()
    local named_prefab, named_namehash = selected_hash_pair(MEM_PREFAB_CABLE, MEM_NAMEHASH_CABLE)
    if named_prefab == nil then
        cablePower = 0
        push_history(cableHistory, 0)
        return
    end

    cablePower = U.num_or(U.named_avg(named_prefab, named_namehash, LT.PowerActual), 0)

    push_history(cableHistory, math.min(historyChartMax, math.max(0, cablePower / 1000)))
end

local autoGenActive = false

-- Resolves a force tri-state (or auto mode) into the On value to write.
function U.force_state_target(state)
    if state == nil then return autoGenActive and 1 or 0 end
    return state and 1 or 0
end

local function update_auto_gen_state()
    local wPct = U.wind_pct()
    if not autoGenActive then
        if (wPct < auto_on_wind_pct or solarPct < auto_on_solar_pct) and batPct < auto_on_bat_pct then
            autoGenActive = true
        end
    else
        if (wPct > auto_off_ren_pct or solarPct > auto_off_ren_pct) and batPct > auto_off_bat_pct then
            autoGenActive = false
        end
    end
end

U.last_written_on = {}

-- write_on_change_only avoids re-issuing identical writes (gas generators loop otherwise).
function U.apply_generator_override(key, mem_slot, force_state, write_on_change_only)
    local prefab = U.selected_prefab(mem_slot)
    if prefab == nil then return end
    local val = U.force_state_target(force_state)
    if write_on_change_only and U.last_written_on[key] == val then return end
    batch_write(prefab, LT.On, val)
    U.last_written_on[key] = val
end

local function apply_solid_override()
    U.apply_generator_override("solid", MEM_PREFAB_SOLID, solidForceState, false)
end

local function apply_gas_override()
    U.apply_generator_override("gas", MEM_PREFAB_GAS, gasForceState, true)
end

local function adjust_presreg_setting(delta)
    local named_prefab, named_namehash = selected_hash_pair(MEM_PREFAB_PRESREG, MEM_NAMEHASH_PRESREG)
    if named_prefab == nil then return end

    local current = U.num_or(U.named_avg(named_prefab, named_namehash, LT.Setting), 0)
    local next_setting = math.max(0, current + delta)

    batch_write_name(named_prefab, named_namehash, LT.Setting, next_setting)
    presregSetting = next_setting
end

-- ==================== SOLAR TRACKER ====================

local DEBUG_LOG_ENABLED = false

local function log_action(message)
    if not DEBUG_LOG_ENABLED then return end
    local gtH, gtM, gtS = U.game_time_parts()
    print("[PIAC] H" .. gtH .. " : M" .. gtM .. " : S" .. gtS .. " | " .. tostring(message))
end

local function wrap_degrees(value)
    local v = U.num_or(tonumber(value), 0) % 360
    if v < 0 then v = v + 360 end
    return v
end

local function device_list_safe()
    local ok, devices = pcall(device_list)
    if not ok then
        return report_error("Device discovery failed", devices)
    end
    if type(devices) ~= "table" then
        return report_error("Device discovery failed", "expected table, got " .. type(devices))
    end
    return devices
end

local function mk1_find_daylight_sensor()
    local sel_ph, sel_nh = selected_hash_pair(MEM_PREFAB_DAYLIGHT, MEM_NAMEHASH_DAYLIGHT)
    if sel_ph == nil then return nil end
    return { prefab_hash = sel_ph, name_hash = sel_nh }
end

local function mk1_write_panels(horizontal, vertical)
    local h = wrap_degrees(horizontal)
    local v = U.clamp(U.num_or(tonumber(vertical), 0), 0, 180)
    local sel = U.selected_prefab(MEM_PREFAB_SOLAR)
    if sel == nil then return false end
    batch_write(sel, LT.Horizontal, h)
    batch_write(sel, LT.Vertical,   v)
    return true
end

local function mk1_max_panel_output_pct()
    local sel = U.selected_prefab(MEM_PREFAB_SOLAR)
    if sel == nil then return 0 end
    local max_ratio = U.num_or(batch_read(sel, LT.Ratio, LBM.Average), 0)
    return math.floor(max_ratio * 100 + 0.5)
end

local function mk1_park_panels()
    mk1_write_panels(0 - (mk1_PanelPortPos * 90), 165)
end

local function mk1_face_sensor_port()
    local chSensorA = mk1_SensorPortPos * (-90)
    local cPanelA   = mk1_PanelPortPos  * 90
    mk1_write_panels(chSensorA - cPanelA, 165)
end

local function mk1_track_sun(sensor)
    local cPanelA   = mk1_PanelPortPos  * 90
    local chSensorA = mk1_SensorPortPos * (-90)
    local cvSensorA = 90
    local sensor_h  = batch_read_name(sensor.prefab_hash, sensor.name_hash, LT.Horizontal, LBM.Average) or 0
    local sensor_v  = batch_read_name(sensor.prefab_hash, sensor.name_hash, LT.Vertical,   LBM.Average) or 10

    local hSolarA = wrap_degrees(sensor_h + chSensorA + cPanelA)
    local vSolarA = sensor_v + cvSensorA

    -- North(0) or South(2) facing panel ports need +180° correction
    if mk1_PanelPortPos == 0 or mk1_PanelPortPos == 2 then
        hSolarA = wrap_degrees(hSolarA + 180)
    end

    if not mk1_write_panels(hSolarA, vSolarA) then return end

    if sensor_v <= mk1_LowSunAngle then return end

    local output_pct = mk1_max_panel_output_pct()
    if output_pct < mk1_LowOutPut then
        mk1_park_panels()
        log_action("ST-MK1 dusk - parking (" .. output_pct .. "% < " .. mk1_LowOutPut .. "%)")
    end
end

local function tick_solar_mk1()
    if not mk1_Enabled then return end
    if U.selected_prefab(MEM_PREFAB_SOLAR) == nil then return end

    local sensor = mk1_find_daylight_sensor()
    if sensor == nil then return end

    if mk1_pMode == 2 then
        mk1_face_sensor_port()
        return
    end

    if mk1_pMode == 1 then
        mk1_park_panels()
        return
    end

    mk1_track_sun(sensor)
end

-- ==================== SETTINGS DEVICE CACHE ====================

-- Builds a device predicate matching any prefab hash in the given set.
function U.prefab_filter(prefab_set)
    return function(d)
        return prefab_set[tonumber(d and d.prefab_hash) or 0] == true
    end
end

local piac_filter_wind     = U.prefab_filter(wind_prefabs)
local piac_filter_solar    = U.prefab_filter(solar_prefabs)
local piac_filter_solid    = U.prefab_filter(solid_prefabs)
local piac_filter_gas      = U.prefab_filter(gas_prefabs)
local piac_filter_presreg  = U.prefab_filter(presreg_prefabs)
local piac_filter_bat      = U.prefab_filter(battery_prefabs)
local piac_filter_cable    = U.prefab_filter(cable_prefabs)
local piac_filter_daylight = U.prefab_filter(daylight_sensor_prefabs)

local function build_piac_device_options(devs, predicate)
    local options    = { "Select" }
    local candidates = {}
    for i, dev in ipairs(devs) do
        if predicate == nil or predicate(dev) then
            local label = tostring((dev and dev.display_name) or ("Device " .. tostring(i)))
            label = label:gsub("|", "/")
            table.insert(options, label)
            table.insert(candidates, dev)
        end
    end
    if #candidates == 0 then
        table.insert(options, "No devices found")
    end
    return options, candidates
end

local function piac_selected_index_from_saved(candidates, mem_prefab, mem_namehash)
    local saved_prefab = U.read_num(mem_prefab, 0)
    local saved_namehash = mem_namehash ~= nil and U.read_num(mem_namehash, 0) or 0
    if saved_prefab == 0 then return 0 end
    for i, dev in ipairs(candidates) do
        local ph = tonumber(dev and dev.prefab_hash) or 0
        local nh = tonumber(dev and dev.name_hash) or 0
        if ph == saved_prefab and (mem_namehash == nil or nh == saved_namehash) then
            return i
        end
    end
    return 0
end

local function piac_write_selected_device(index, candidates, mem_prefab, mem_namehash)
    if index == 0 then
        write(mem_prefab, 0)
        if mem_namehash ~= nil then write(mem_namehash, 0) end
        return true
    end
    local picked = candidates[index]
    if picked == nil then
        return report_error("Device selection failed", "invalid option index " .. tostring(index))
    end

    local prefab_hash = tonumber(picked.prefab_hash)
    if prefab_hash == nil or prefab_hash == 0 then
        return report_error("Device selection failed", "selected device has no prefab hash")
    end

    local name_hash = nil
    if mem_namehash ~= nil then
        name_hash = tonumber(picked.name_hash)
        if name_hash == nil or name_hash == 0 then
            return report_error("Device selection failed", "selected device has no name hash")
        end
    end

    write(mem_prefab, prefab_hash)
    if mem_namehash ~= nil then write(mem_namehash, name_hash) end
    return true
end

local piac_dropdown_defs = {
    { id = "cfg_wind",    key = "wind",    label = "Wind Turbines",      mem_prefab = MEM_PREFAB_WIND,    filter = piac_filter_wind    },
    { id = "cfg_solar",   key = "solar",   label = "Solar Panels",       mem_prefab = MEM_PREFAB_SOLAR,   filter = piac_filter_solar   },
    { id = "cfg_solid",   key = "solid",   label = "Solid Generators",   mem_prefab = MEM_PREFAB_SOLID,   filter = piac_filter_solid   },
    { id = "cfg_gas",     key = "gas",     label = "Gas Generators",     mem_prefab = MEM_PREFAB_GAS,     filter = piac_filter_gas     },
    { id = "cfg_presreg", key = "presreg", label = "Pressure Regulators",mem_prefab = MEM_PREFAB_PRESREG, mem_namehash = MEM_NAMEHASH_PRESREG, filter = piac_filter_presreg },
    { id = "cfg_bat",     key = "bat",     label = "Batteries",          mem_prefab = MEM_PREFAB_BAT,     filter = piac_filter_bat     },
    { id = "cfg_cable",   key = "cable",   label = "Cable Analyzer",     mem_prefab = MEM_PREFAB_CABLE,   mem_namehash = MEM_NAMEHASH_CABLE,    filter = piac_filter_cable   },
    { id = "cfg_daylight",key = "daylight",label = "Daylight Sensor",    mem_prefab = MEM_PREFAB_DAYLIGHT, mem_namehash = MEM_NAMEHASH_DAYLIGHT, filter = piac_filter_daylight },
}

local function populate_piac_dropdown_cache()
    local devs, discovery_error = device_list_safe()
    cached_piac_dropdowns = {}
    if devs == nil then
        for _, def in ipairs(piac_dropdown_defs) do
            cached_piac_dropdowns[def.key] = {
                opts = { "Select", "Device scan failed" },
                candidates = {},
                selected = 0,
            }
            settings_dropdown_selected[def.key] = 0
        end
        return nil, discovery_error
    end

    for _, def in ipairs(piac_dropdown_defs) do
        local opts, cands = build_piac_device_options(devs, def.filter)
        local sel = piac_selected_index_from_saved(cands, def.mem_prefab, def.mem_namehash)
        cached_piac_dropdowns[def.key] = { opts = opts, candidates = cands, selected = sel }
        settings_dropdown_selected[def.key] = sel
    end
    return true
end

-- ==================== RENDER HELPERS ====================

local dashboard_render
local set_view

function UI.px(x, y, w, h)
    return { unit = "px", x = x, y = y, w = w, h = h }
end

function UI.add_label(parent, id, rect, text, style)
    return parent:element({
        id    = id,
        type  = "label",
        rect  = rect,
        props = { text = text },
        style = style
    })
end

function UI.add_panel(parent, id, rect, bg)
    return parent:element({ id = id, type = "panel", rect = rect, style = { bg = bg } })
end

-- Applies props/style to a handle that may not exist (view not rendered yet).
function UI.set_handle(handle, props, style)
    if handle == nil then return end
    if props ~= nil then handle:set_props(props) end
    if style ~= nil then handle:set_style(style) end
end

function UI.tab_style(is_active, inactive_bg, inactive_gradient, font_size)
    return {
        bg           = is_active and "#6844aa" or inactive_bg,
        text         = "#FFFFFF",
        font_size    = font_size,
        gradient     = is_active and "#3b1f88" or inactive_gradient,
        gradient_dir = "vertical"
    }
end

function UI.nav_tab_style(is_active)
    return UI.tab_style(is_active, "#333344", "#1c1c2e", 11)
end

function UI.subtab_style(is_active)
    return UI.tab_style(is_active, "#1c1c2e", "#111120", 10)
end

function UI.ctrl_btn_style(bg, font_size)
    return {
        bg           = bg,
        text         = "#FFFFFF",
        font_size    = font_size or 9,
        gradient     = "#0d0b1e",
        gradient_dir = "vertical"
    }
end

-- ON / OFF / AUTO button colouring for a force tri-state.
function UI.force_btn_style(state, mode)
    if mode == "on"  then return UI.ctrl_btn_style(state == true  and C.green  or C.btn_on) end
    if mode == "off" then return UI.ctrl_btn_style(state == false and C.red    or C.btn_off) end
    return UI.ctrl_btn_style(state == nil and C.accent or C.btn_auto)
end

UI.FORCE_BTN_MODES = {
    { suffix = "btn_on",   text = "ON",   mode = "on",   state = true },
    { suffix = "btn_off",  text = "OFF",  mode = "off",  state = false },
    { suffix = "btn_auto", text = "AUTO", mode = "auto", state = nil },
}

function UI.status_label_style(color)
    return { font_size = 11, color = color, align = "left" }
end

UI.GEN_LABEL_STYLE  = { font_size = 8, color = C.text, align = "left" }
UI.GEN_DIM_STYLE    = { font_size = 8, color = C.text_dim, align = "left" }
UI.SETTINGS_LABEL_STYLE = { font_size = 9, color = "#94A3B8", align = "left" }
UI.SETTINGS_TITLE_STYLE = { font_size = 10, color = C.accent, align = "left" }
UI.SETTINGS_HINT_STYLE  = { font_size = 7, color = C.text_muted, align = "left" }

function UI.gen_status_style(is_active)
    return { font_size = 8, color = is_active and C.gen_on or C.gen_off, align = "left" }
end

function UI.gen_count_text(total, running)
    if total <= 0 then return "No generators detected" end
    return "DETECTED: " .. total .. "  RUNNING: " .. running
end

function UI.power_chart_props()
    return {
        series        = { windHistory, solarHistory, solidHistory, gasHistory, cableHistory },
        series_colors = { C.blue, C.yellow, C.orange, C.green, C.red },
        series_labels = { "Wind %", "Solar %", "Gen kW", "Gas kW", "Grid kW usage" },
        min = 0,
        max = historyChartMax,
    }
end

function UI.bat_sparkline_props()
    return { series = { batHistory }, series_colors = { pct_color(batPct) }, min = 0, max = 100 }
end

function UI.bat_pct_style()
    return { font_size = 16, color = pct_color(batPct), align = "center" }
end

function UI.bat_progress_style()
    return { bg = "#1A2540", fill = pct_color(batPct) }
end

function UI.bat_energy_text()
    return fmt_energy(batCharge) .. " / " .. fmt_energy(batMax)
end

-- A generator panel shows ON when forced on, or when any unit is running while on auto.
function U.generator_display_active(force_state, on_count)
    if force_state ~= nil then return force_state end
    return U.num_or(on_count, 0) > 0
end

-- Solid generators report remaining fuel through slot 0's quantity (out of 1000).
function U.solid_fuel_levels()
    local prefab = U.selected_prefab(MEM_PREFAB_SOLID)
    local slot = 0
    if prefab ~= nil then
        slot = batch_read_slot(prefab, 0, LST.Quantity, LBM.Sum) or 0
    end
    return slot, math.min(100, U.ratio_pct(slot, 1000))
end

function UI.gas_pressure_text()
    return "Pressure: " .. fmt(gasPct, 0) .. " kPa"
end

function UI.presreg_setting_text()
    if presregCount == 0 then return "Reg Set: N/A" end
    return "Reg Set: " .. fmt(presregSetting, 1) .. " kPa"
end

UI.PRESREG_STEPS = {
    { id = "presreg_btn_p1",  text = "+1",   delta = 1 },
    { id = "presreg_btn_m1",  text = "-1",   delta = -1 },
    { id = "presreg_btn_p01", text = "+0.1", delta = 0.1 },
    { id = "presreg_btn_m01", text = "-0.1", delta = -0.1 },
}

-- Fuel / pressure bars only differ by their colours and value.
function UI.add_meter(id, rect, value, bg, fill)
    return s:element({
        id    = id,
        type  = "progress",
        rect  = rect,
        props = { value = value, max = "100" },
        style = { bg = bg, fill = fill }
    })
end

function UI.footer_right_text()
    local gtH, gtM = U.game_time_parts()
    return string.format("Tick %.0f | ELAPSED %dh %02dm", math.floor(elapsed), gtH, gtM)
end

-- Solid and gas generator panels share this header block (counts, state, output).
function UI.render_generator_header(prefix, panel_x, panel_w, panel_y, total, running, power, is_active)
    local h = handles.overview
    total, running = U.num_or(total, 0), U.num_or(running, 0)
    h[prefix .. "_count_lbl"] = UI.add_label(s, prefix .. "_count_lbl",
        UI.px(panel_x + 8, panel_y + 4, panel_w - 56, 10), UI.gen_count_text(total, running), UI.GEN_LABEL_STYLE)
    h[prefix .. "_status_dot"] = UI.add_panel(s, prefix .. "_status_dot",
        UI.px(panel_x + panel_w - 45, panel_y + 6, 5, 5), is_active and C.gen_on or C.gen_off)
    h[prefix .. "_status_txt"] = UI.add_label(s, prefix .. "_status_txt",
        UI.px(panel_x + panel_w - 37, panel_y + 4, 30, 10),
        total == 0 and "N/A" or (is_active and "ON" or "OFF"), UI.gen_status_style(is_active))

    UI.add_label(s, prefix .. "_power_lbl", UI.px(panel_x + 8, panel_y + 18, 46, 10), "Output:", UI.GEN_DIM_STYLE)
    h[prefix .. "_power_val"] = UI.add_label(s, prefix .. "_power_val",
        UI.px(panel_x + 54, panel_y + 18, panel_w - 62, 10), fmt_power(power), UI.GEN_DIM_STYLE)
end

function UI.update_generator_header(prefix, total, running, power, is_active)
    local h = handles.overview
    total, running = U.num_or(total, 0), U.num_or(running, 0)
    UI.set_handle(h[prefix .. "_count_lbl"], { text = UI.gen_count_text(total, running) })
    UI.set_handle(h[prefix .. "_status_dot"], nil, { bg = is_active and C.gen_on or C.gen_off })
    UI.set_handle(h[prefix .. "_status_txt"],
        { text = total == 0 and "N/A" or (is_active and "ON" or "OFF") }, UI.gen_status_style(is_active))
    UI.set_handle(h[prefix .. "_power_val"], { text = fmt_power(power) })
end

-- ON / OFF / AUTO control row shared by both generator panels.
function UI.render_force_buttons(prefix, x, y, btn_w, btn_h, btn_gap, get_state, set_state)
    for i, mode in ipairs(UI.FORCE_BTN_MODES) do
        handles.overview[prefix .. "_" .. mode.suffix] = s:element({
            id    = prefix .. "_" .. mode.suffix,
            type  = "button",
            rect  = UI.px(x + (btn_w + btn_gap) * (i - 1), y, btn_w, btn_h),
            props = { text = mode.text },
            style = UI.force_btn_style(get_state(), mode.mode),
            on_click = function()
                set_state(mode.state)
                save_force_states()
                dashboard_render(false)
            end
        })
    end
end

function UI.update_force_buttons(prefix, state)
    for _, mode in ipairs(UI.FORCE_BTN_MODES) do
        UI.set_handle(handles.overview[prefix .. "_" .. mode.suffix], nil, UI.force_btn_style(state, mode.mode))
    end
end

function UI.section_title_style(color)
    return { font_size = 10, color = color, align = "center" }
end

function UI.source_row_style(color)
    return { font_size = 9, color = color, align = "left" }
end

function UI.tracker_status_style()
    return { font_size = 7, color = mk1_Enabled and C.green or C.red, align = "right" }
end

function UI.tracker_status_text()
    return mk1_Enabled and "TRACK ON" or "TRACK OFF"
end

-- Wind and solar share a "section title + panel with count/generation/utilization rows" layout.
-- Returns the panel's y so callers can stack the next section below it.
function UI.render_source_panel(cfg)
    UI.add_label(s, cfg.prefix .. "_section", UI.px(cfg.x, cfg.y, cfg.col_w, cfg.title_h),
        cfg.title, UI.section_title_style(cfg.title_color))

    local panel_y = cfg.y + cfg.title_h
    local panel = UI.add_panel(s, cfg.prefix .. "_info_bg",
        UI.px(cfg.x, panel_y, cfg.col_w + 2, cfg.panel_h + 5), C.panel)
    local row_w = cfg.col_w - 14

    handles.overview[cfg.prefix .. "_count"] = UI.add_label(panel, cfg.prefix .. "_count",
        UI.px(10, 2, row_w, 10), cfg.count_text, UI.source_row_style(C.text))
    if cfg.extras ~= nil then cfg.extras(panel, row_w) end
    handles.overview[cfg.prefix .. "_generation"] = UI.add_label(panel, cfg.prefix .. "_generation",
        UI.px(10, 12, row_w, 10), cfg.generation_text, UI.source_row_style(C.text))
    handles.overview[cfg.prefix .. "_pct"] = UI.add_label(panel, cfg.prefix .. "_pct",
        UI.px(10, 22, row_w, 10), "Utilization: " .. fmt(cfg.pct, 1) .. "%", UI.source_row_style(pct_color(cfg.pct)))

    return panel_y
end

function UI.update_source_panel(prefix, count_text, generation_text, pct)
    local h = handles.overview
    UI.set_handle(h[prefix .. "_count"], { text = count_text })
    UI.set_handle(h[prefix .. "_generation"], { text = generation_text })
    UI.set_handle(h[prefix .. "_pct"], { text = "Utilization: " .. fmt(pct, 1) .. "%" }, UI.source_row_style(pct_color(pct)))
end

local function render_header()
    local header = UI.add_panel(s, "header_bg", UI.px(0, 0, W, 30), C.header)
    UI.add_label(header, "title", UI.px(14, 6, 300, 20), "PIAC - Power Info and Control",
        { font_size = 14, color = C.text, align = "left" })

    local statCol = status_color(solarPct)
    handles.header.status_dot = UI.add_panel(header, "status_dot", UI.px(W - 90, 12, 6, 6), statCol)
    handles.header.status_label = UI.add_label(header, "status_label", UI.px(W - 82, 7, 76, 18),
        status_text(solarPct), UI.status_label_style(statCol))
end

local function render_nav_tabs()
    local tabs = {
        { id = "nav_overview", text = "OVERVIEW", view = "overview" },
        { id = "nav_settings", text = "SETTINGS", view = "settings" },
    }
    local tab_w = math.floor((W - 10) / #tabs)

    for i, tab in ipairs(tabs) do
        local is_active = (view == tab.view)
        handles.nav[tab.view] = s:element({
            id = tab.id,
            type = "button",
            rect = UI.px((i - 1) * tab_w + 5, 34, tab_w - 4, 22),
            props = { text = tab.text },
            style = UI.nav_tab_style(is_active),
            on_click = function()
                set_view(tab.view)
            end
        })
    end
end

local function render_footer()
    local footer = UI.add_panel(s, "footer_bg", UI.px(0, H - 18, W, 18), C.header)
    handles.footer.left = UI.add_label(footer, "footer_left", UI.px(8, 3, 120, 14),
        "Time: " .. currenttime, { font_size = 8, color = C.text_muted, align = "left" })
    handles.footer.right = UI.add_label(footer, "footer_right", UI.px(W - 200, 3, 192, 14),
        UI.footer_right_text(), { font_size = 8, color = C.text_muted, align = "right" })
end

local function update_header_dynamic()
    local statCol = status_color(solarPct)
    UI.set_handle(handles.header.status_dot, nil, { bg = statCol })
    UI.set_handle(handles.header.status_label, { text = status_text(solarPct) }, UI.status_label_style(statCol))
end

local function update_nav_dynamic()
    for _, name in ipairs({ "overview", "settings" }) do
        UI.set_handle(handles.nav[name], nil, UI.nav_tab_style(view == name))
    end
end

local function update_footer_dynamic()
    UI.set_handle(handles.footer.left, { text = "Time: " .. currenttime })
    UI.set_handle(handles.footer.right, { text = UI.footer_right_text() })
end

-- ==================== OVERVIEW VIEW ====================

local function render_overview()
    local body_y = 60
    local col_w  = math.floor((W - 22) / 2)
    local left_x = 5
    local right_x = left_x + col_w + 6

    local section_title_h = 12
    local panel_gap = 4
    local content_bottom = H - 20
    local history_gap = 4
    local history_title_h = 12
    local content_h = content_bottom - body_y
    local history_h = math.max(64, math.floor(content_h * 0.34))
    local top_bottom = content_bottom - history_gap - history_title_h - history_h


    local wind_panel_h = 28
    local wind_panel_y = UI.render_source_panel({
        prefix          = "wind",
        title           = "WIND TURBINES",
        title_color     = C.accent,
        x               = left_x,
        y               = body_y,
        col_w           = col_w,
        title_h         = section_title_h,
        panel_h         = wind_panel_h,
        count_text      = "Turbines: " .. windCount,
        generation_text = "Generation: " .. fmt_power(windPower) .. " / " .. fmt_power(windMaxpower),
        pct             = U.wind_pct(),
    })

    local solar_panel_h = 28
    local solar_y = wind_panel_y + wind_panel_h + panel_gap
    local solar_panel_y = UI.render_source_panel({
        prefix          = "solar",
        title           = "SOLAR PANELS",
        title_color     = C.yellow,
        x               = left_x,
        y               = solar_y,
        col_w           = col_w,
        title_h         = section_title_h,
        panel_h         = solar_panel_h,
        count_text      = "Panels: " .. solarCount,
        generation_text = "Generation: " .. fmt_power(solarCharge) .. " / " .. fmt_power(solarMaxCharge),
        pct             = solarPct,
        extras = function(panel, row_w)
            handles.overview.solar_tracker_status = UI.add_label(panel, "solar_tracker_status",
                UI.px(10, 2, row_w, 10), UI.tracker_status_text(), UI.tracker_status_style())
        end,
    })

    local bat_section_y = solar_panel_y + solar_panel_h + panel_gap
    local bat_panel_y = bat_section_y + section_title_h
    local bat_panel_h = math.max(30, top_bottom - bat_panel_y)

    UI.add_label(s, "bat_section_lbl", UI.px(left_x, bat_section_y, col_w, section_title_h),
        "BATTERY", UI.section_title_style(C.accent))
    UI.add_panel(s, "bat_panel_bg", UI.px(left_x, bat_panel_y, col_w + 2, bat_panel_h), C.panel)

    local bat_bar_w = col_w - 36
    local bat_bar_x = left_x + 18
    local spark_h = math.max(6, bat_panel_h - 32)
    handles.overview.bat_pct = UI.add_label(s, "bat_pct",
        UI.px(left_x + 8, bat_panel_y + 7, col_w - 16, 14), fmt(batPct, 1) .. "%", UI.bat_pct_style())
    handles.overview.bat_energy = UI.add_label(s, "bat_energy",
        UI.px(left_x + 8, bat_panel_y + 20, col_w - 16, 8), UI.bat_energy_text(),
        { font_size = 7, color = C.text_dim, align = "center" })
    handles.overview.bat_progress = s:element({
        id = "bat_progress",
        type = "progress",
        rect = UI.px(bat_bar_x, bat_panel_y + 28, bat_bar_w, 6),
        props = { value = batPct, max = "100" },
        style = UI.bat_progress_style()
    })
    handles.overview.bat_sparkline = s:element({
        id = "bat_sparkline",
        type = "linechart",
        rect = UI.px(bat_bar_x - 25, bat_panel_y + 35, bat_bar_w + 20, spark_h),
        props = UI.bat_sparkline_props(),
        style = {
            bg = "transparent",
            show_grid = "true",
            show_legend = "false",
            fill = "true",
            thickness = "1.0",
            font_size = "4"
        }
    })


    local right_panel_pad = 7
    local right_panel_x = right_x + right_panel_pad
    local right_panel_w = col_w - (right_panel_pad * 2)
    local title_h = section_title_h
    local section_gap = panel_gap
    local right_total_h = top_bottom - body_y
    local fixed_h = (title_h * 2) + section_gap
    local panel_h_base = math.floor((right_total_h - fixed_h) / 2)
    if panel_h_base < 52 then panel_h_base = 52 end
    local extra_h = right_total_h - fixed_h - (panel_h_base * 2)

    local solid_panel_h = panel_h_base + (extra_h > 0 and extra_h or 0)
    local gas_panel_h = panel_h_base

    local meter_w = math.min(62, math.max(48, right_panel_w - 122))
    local meter_x = right_panel_x + right_panel_w - meter_w - 8

    UI.add_label(s, "solid_section", UI.px(right_panel_x, body_y, right_panel_w, title_h),
        "SOLID FUEL GENERATORS", UI.section_title_style(C.orange))

    local solid_panel_y = body_y + title_h
    UI.add_panel(s, "solid_panel_bg",
        UI.px(right_panel_x - 7, solid_panel_y, right_panel_w + 16, solid_panel_h - 27), C.panel)

    UI.render_generator_header("solid", right_panel_x, right_panel_w, solid_panel_y,
        solidCount, solidOnCount, solidPower, U.generator_display_active(solidForceState, solidOnCount))

    local solidSlot, solidgenPct = U.solid_fuel_levels()
    handles.overview.solid_debug = UI.add_label(s, "solid_debug",
        UI.px(right_panel_x + 8, solid_panel_y + 32, right_panel_w - meter_w - 20, 10),
        "Input Quantity: " .. fmt(solidSlot, 0), UI.GEN_DIM_STYLE)
    handles.overview.solid_gas_bar = UI.add_meter("solid_gas_bar",
        UI.px(meter_x - 15, solid_panel_y + 33, meter_w + 20, 8), solidgenPct, "#a51919", "#00E676")

    local btn_h = 14
    local btn_gap = 4
    local btn_pad = 14
    local btn_w = math.floor((right_panel_w - (btn_pad * 2) - (btn_gap * 2)) / 3)
    local btn_y = solid_panel_y + solid_panel_h - btn_h - 2
    UI.render_force_buttons("solid", right_panel_x + btn_pad, btn_y - 30, btn_w, btn_h, btn_gap,
        function() return solidForceState end,
        function(state) solidForceState = state end)

    local gas_section_y = solid_panel_y + solid_panel_h + section_gap - 32
    UI.add_label(s, "gas_section", UI.px(right_panel_x, gas_section_y, right_panel_w, title_h),
        "GAS FUEL GENERATORS", UI.section_title_style(C.green))

    local gas_panel_y = gas_section_y + title_h
    UI.add_panel(s, "gas_panel_bg",
        UI.px(right_panel_x - 7, gas_panel_y, right_panel_w + 16, gas_panel_h + 32), C.panel)

    UI.render_generator_header("gas", right_panel_x, right_panel_w, gas_panel_y,
        gasCount, gasOnCount, gasPower, U.generator_display_active(gasForceState, gasOnCount))

    local gbtn_y = gas_panel_y + 32
    UI.render_force_buttons("gas", right_panel_x + btn_pad, gbtn_y + 10, btn_w, btn_h, btn_gap,
        function() return gasForceState end,
        function(state) gasForceState = state end)

    local gas_pressure_y = gas_panel_y + gas_panel_h - btn_h - 2
    local gasCol = pct_color(gasPct)
    handles.overview.gas_debug = UI.add_label(s, "gas_debug",
        UI.px(right_panel_x + 8, gas_pressure_y - 7, right_panel_w - meter_w - 20, 10),
        UI.gas_pressure_text(), { font_size = 8, color = gasCol, align = "left" })
    handles.overview.gas_bar = UI.add_meter("gas_bar",
        UI.px(meter_x - 15, gas_pressure_y - 6, meter_w + 20, 8), gasPct, "#00E676", "#a51919")

    local reg_label_y = gas_pressure_y + 12
    local reg_btn_h = 12
    local reg_btn_gap = 4
    local reg_btn_w = math.floor((right_panel_w - (btn_pad * 2) - (reg_btn_gap * 3)) / 4)
    local reg_btn_y = reg_label_y + 9
    handles.overview.presreg_setting_lbl = UI.add_label(s, "presreg_setting_lbl",
        UI.px(right_panel_x + 8, reg_label_y - 3, right_panel_w - 16, 9), UI.presreg_setting_text(),
        { font_size = 7, color = C.text_dim, align = "center" })

    for i, step in ipairs(UI.PRESREG_STEPS) do
        s:element({
            id    = step.id,
            type  = "button",
            rect  = UI.px(right_panel_x + btn_pad + (reg_btn_w + reg_btn_gap) * (i - 1), reg_btn_y, reg_btn_w, reg_btn_h),
            props = { text = step.text },
            style = UI.ctrl_btn_style(C.btn_auto, 8),
            on_click = function()
                adjust_presreg_setting(step.delta)
            end
        })
    end

    UI.add_label(s, "chart_lbl", UI.px(5, top_bottom + history_gap, W - 10, history_title_h),
        "GENERATION HISTORY", UI.section_title_style(C.text))
    handles.overview.power_chart = s:element({
        id = "power_chart",
        type = "linechart",
        rect = UI.px(5, top_bottom + history_gap + history_title_h, W - 10, history_h),
        props = UI.power_chart_props(),
        style = {
            bg          = C.panel,
            show_grid   = "true",
            show_legend = "true",
            fill        = "true",
            thickness   = "1.5",
            font_size   = "7"
        }
    })
end

local function update_overview_dynamic()
    if next(handles.overview) == nil then return end

    local h = handles.overview

    UI.update_source_panel("wind", "Turbines: " .. windCount,
        "Generation: " .. fmt_power(windPower) .. " / " .. fmt_power(windMaxpower), U.wind_pct())

    UI.update_source_panel("solar", "Panels: " .. solarCount,
        "Generation: " .. fmt_power(solarCharge) .. " / " .. fmt_power(solarMaxCharge), solarPct)
    UI.set_handle(h.solar_tracker_status, { text = UI.tracker_status_text() }, UI.tracker_status_style())

    UI.set_handle(h.bat_pct, { text = fmt(batPct, 1) .. "%" }, UI.bat_pct_style())
    UI.set_handle(h.bat_energy, { text = UI.bat_energy_text() })
    UI.set_handle(h.bat_progress, { value = batPct, max = "100" }, UI.bat_progress_style())
    UI.set_handle(h.bat_sparkline, UI.bat_sparkline_props())

    local solidSlot, solidgenPct = U.solid_fuel_levels()
    UI.update_generator_header("solid", solidCount, solidOnCount, solidPower,
        U.generator_display_active(solidForceState, solidOnCount))
    UI.set_handle(h.solid_debug, { text = "Input Quantity: " .. fmt(solidSlot, 0) })
    UI.set_handle(h.solid_gas_bar, { value = solidgenPct, max = "100" })
    UI.update_force_buttons("solid", solidForceState)

    UI.update_generator_header("gas", gasCount, gasOnCount, gasPower,
        U.generator_display_active(gasForceState, gasOnCount))
    UI.set_handle(h.gas_debug, { text = UI.gas_pressure_text() },
        { font_size = 8, color = pct_color(gasPct), align = "left" })
    UI.set_handle(h.gas_bar, { value = gasPct, max = "100" })
    UI.set_handle(h.presreg_setting_lbl, { text = UI.presreg_setting_text() })
    UI.update_force_buttons("gas", gasForceState)

    UI.set_handle(h.power_chart, UI.power_chart_props())
end

-- ==================== SETTINGS VIEW ====================

UI.SETTINGS_SUBTABS = {
    { id = "stab_devices", text = "DEVICES",       key = "devices" },
    { id = "stab_power",   text = "POWER & AUTO",  key = "power" },
    { id = "stab_solar",   text = "SOLAR TRACKER", key = "solar" },
}

-- Label + numeric text input rows behave identically across the settings subtabs:
-- clamp to the row's range, store in the setting and in persistent memory. Rows with
-- a fallback substitute it for non-numeric input; the others keep their current value.
function UI.render_setting_rows(rows, cfg)
    local lbl_suffix = cfg.lbl_suffix or "_lbl"
    local lbl_dy     = cfg.lbl_dy or 2
    local lbl_h      = cfg.lbl_h or 16
    for i, row in ipairs(rows) do
        local ry = cfg.first_y + (i - 1) * (cfg.row_h + cfg.row_gap)
        UI.add_label(s, row.id .. lbl_suffix,
            UI.px(cfg.lbl_x, ry + lbl_dy, cfg.inp_x - cfg.lbl_x - 4, lbl_h), row.label, UI.SETTINGS_LABEL_STYLE)
        s:element({
            id    = row.id .. "_input",
            type  = "textinput",
            rect  = UI.px(cfg.inp_x, ry, cfg.inp_w, cfg.row_h),
            props = { value = row.inp(), placeholder = row.placeholder or tostring(row.get()) },
            on_change = function(new_value)
                local num = tonumber(new_value) or row.fallback
                if num == nil then return end
                num = U.clamp(num, row.min_v or 0, row.max_v or 100)
                row.set(num)
                write(row.mem, num)
                dashboard_render()
            end
        })
    end
end

local function render_settings()
    local content_y = 60

    UI.add_panel(s, "settings_bg", UI.px(8, content_y, W - 16, H - content_y - 22), "#0A0A15")

    local stab_w = math.floor((W - 16) / 3)
    local stab_h = 20
    local stab_y = content_y + 4
    for i, tab in ipairs(UI.SETTINGS_SUBTABS) do
        s:element({
            id    = tab.id,
            type  = "button",
            rect  = UI.px(8 + (stab_w + 2) * (i - 1), stab_y, stab_w - 2, stab_h),
            props = { text = tab.text },
            style = UI.subtab_style(settings_subtab == tab.key),
            on_click = function()
                settings_subtab = tab.key
                dashboard_render()
            end
        })
    end

    local tab_content_y = stab_y + stab_h + 4

    local lbl_x   = 18
    local inp_x   = 190
    local inp_w   = W - inp_x - 20
    local row_h   = 26

    if settings_subtab == "devices" then
        UI.add_label(s, "settings_hint", UI.px(lbl_x, tab_content_y + 2, W - 36, 12),
            "Select a device for each type. Leave on 'Select' to read all matching devices.",
            { font_size = 8, color = C.text_dim, align = "left" })

        local base_y = tab_content_y + 16
        local dd_x   = 140
        local dd_w   = W - dd_x - 20

        for i, def in ipairs(piac_dropdown_defs) do
            local y = base_y + (i - 1) * row_h
            if cached_piac_dropdowns == nil then
                populate_piac_dropdown_cache()
            end
            local cache_entry = cached_piac_dropdowns[def.key] or { opts = { "Select" }, candidates = {}, selected = 0 }
            settings_dropdown_selected[def.key] = cache_entry.selected
            UI.add_label(s, def.id .. "_label", UI.px(lbl_x, y + 3, 118, 20), def.label, UI.SETTINGS_LABEL_STYLE)
            s:element({
                id = def.id .. "_dropdown",
                type = "select",
                rect = UI.px(dd_x, y, dd_w, 22),
                props = {
                    options  = table.concat(cache_entry.opts, "|"),
                    selected = settings_dropdown_selected[def.key],
                    open     = settings_dropdown_open[def.key],
                },
                on_toggle = function()
                    if cached_piac_dropdowns == nil then
                        populate_piac_dropdown_cache()
                    end
                    settings_dropdown_open[def.key] = settings_dropdown_open[def.key] == "true" and "false" or "true"
                    dashboard_render()
                end,
                on_change = function(optionIndex)
                    local sel = tonumber(optionIndex) or 0
                    settings_dropdown_selected[def.key] = sel
                    if cached_piac_dropdowns and cached_piac_dropdowns[def.key] then
                        cached_piac_dropdowns[def.key].selected = sel
                    end
                    piac_write_selected_device(sel, cache_entry.candidates, def.mem_prefab, def.mem_namehash)
                    settings_dropdown_open[def.key] = "false"
                    dashboard_render()
                end
            })
        end

        local rows_bottom = base_y + #piac_dropdown_defs * row_h
        UI.add_label(s, "settings_note", UI.px(lbl_x, rows_bottom + 6, W - 36, 20),
            "NOTE: No selection = no read/write for that system. Named devices require prefab + name.",
            UI.SETTINGS_HINT_STYLE)

        UI.add_label(s, "refresh_ticks_label", UI.px(lbl_x, rows_bottom + 30, inp_x - lbl_x - 4, 20),
            "Refresh Ticks (1-120):", UI.SETTINGS_LABEL_STYLE)
        s:element({
            id = "refresh_ticks_input",
            type = "textinput",
            rect = UI.px(inp_x, rows_bottom + 30, 60, 20),
            props = { value = tostring(LIVE_REFRESH_TICKS), placeholder = "6" },
            on_change = function(new_value)
                local n = U.clamp(tonumber(new_value) or LIVE_REFRESH_TICKS, 1, 120)
                LIVE_REFRESH_TICKS = n
                write(MEM_REFRESH_TICKS, n)
            end
        })

    elseif settings_subtab == "power" then
        local cy = tab_content_y

        UI.add_label(s, "pwr_title", UI.px(lbl_x, cy, W - 36, 14), "Power Settings", UI.SETTINGS_TITLE_STYLE)

        local power_rows = {
            { id = "wind_max_power", label = "Max Watts per Turbine:", mem = MEM_WIND_MAX_POWER, min_v = 100, max_v = 100000, fallback = 5000, placeholder = "5000",
              get = function() return windMaxPowerPerTurbine end,
              inp = function() return settings_wind_max_power_input end,
              set = function(v) windMaxPowerPerTurbine = v; settings_wind_max_power_input = tostring(v) end },
            { id = "history_max", label = "History Chart Max kW:", mem = MEM_HISTORY_MAX, min_v = 10, max_v = 1000, fallback = 100, placeholder = "100",
              get = function() return historyChartMax end,
              inp = function() return settings_history_max_input end,
              set = function(v) historyChartMax = v; settings_history_max_input = tostring(v) end },
        }
        UI.render_setting_rows(power_rows, {
            lbl_x = lbl_x, inp_x = inp_x, inp_w = inp_w, row_h = 20, first_y = cy + 16, row_gap = 4,
            lbl_suffix = "_label", lbl_dy = 0, lbl_h = 20,
        })

        local auto_title_y = cy + 68
        UI.add_label(s, "auto_title", UI.px(lbl_x, auto_title_y, W - 36, 14),
            "Auto Generator Thresholds", UI.SETTINGS_TITLE_STYLE)
        UI.add_label(s, "auto_hint", UI.px(lbl_x, auto_title_y + 16, W - 36, 10),
            "ON when (wind<A% OR solar<B%) AND battery<C%   |   OFF when (wind>D% OR solar>D%) AND battery>E%",
            UI.SETTINGS_HINT_STYLE)

        local auto_rows = {
            { id = "auto_on_wind",  label = "A  –  Turn ON when wind < (%)",        mem = MEM_AUTO_ON_WIND,  get = function() return auto_on_wind_pct  end, inp = function() return settings_auto_on_wind_input  end, set = function(v) auto_on_wind_pct  = v; settings_auto_on_wind_input  = tostring(v) end },
            { id = "auto_on_solar", label = "B  –  Turn ON when solar < (%)",       mem = MEM_AUTO_ON_SOLAR, get = function() return auto_on_solar_pct end, inp = function() return settings_auto_on_solar_input end, set = function(v) auto_on_solar_pct = v; settings_auto_on_solar_input = tostring(v) end },
            { id = "auto_on_bat",   label = "C  –  Turn ON when battery < (%)",     mem = MEM_AUTO_ON_BAT,   get = function() return auto_on_bat_pct   end, inp = function() return settings_auto_on_bat_input   end, set = function(v) auto_on_bat_pct   = v; settings_auto_on_bat_input   = tostring(v) end },
            { id = "auto_off_ren",  label = "D  –  Turn OFF when renewables > (%)", mem = MEM_AUTO_OFF_REN,  get = function() return auto_off_ren_pct  end, inp = function() return settings_auto_off_ren_input  end, set = function(v) auto_off_ren_pct  = v; settings_auto_off_ren_input  = tostring(v) end },
            { id = "auto_off_bat",  label = "E  –  Turn OFF when battery > (%)",    mem = MEM_AUTO_OFF_BAT,  get = function() return auto_off_bat_pct  end, inp = function() return settings_auto_off_bat_input  end, set = function(v) auto_off_bat_pct  = v; settings_auto_off_bat_input  = tostring(v) end },
        }
        UI.render_setting_rows(auto_rows, {
            lbl_x = lbl_x, inp_x = inp_x, inp_w = inp_w, row_h = 20, first_y = auto_title_y + 28, row_gap = 4,
        })

    else
        local cy = tab_content_y
        local mk1_btn_y = cy
        local mk1_status_col = mk1_Enabled and C.green or C.red

        UI.add_label(s, "mk1_title", UI.px(lbl_x, cy + 18, W - 36, 14),
            "Solar Tracker MK1 Config", { font_size = 10, color = C.yellow, align = "left" })

        UI.add_panel(s, "mk1_state_dot", UI.px(lbl_x + 102, mk1_btn_y + 4, 7, 7), mk1_status_col)
        UI.add_label(s, "mk1_state_lbl", UI.px(lbl_x + 112, mk1_btn_y + 1, 70, 12),
            mk1_Enabled and "ACTIVE" or "OFF", { font_size = 8, color = mk1_status_col, align = "left" })

        local mk1_toggles = {
            { id = "mk1_enable_on",  text = "ON",  x = lbl_x,      on = true,
              bg = mk1_Enabled and C.green or C.btn_on,
              gradient = mk1_Enabled and "#0f4a26" or "#0d0b1e" },
            { id = "mk1_enable_off", text = "OFF", x = lbl_x + 46, on = false,
              bg = (not mk1_Enabled) and C.red or C.btn_off,
              gradient = (not mk1_Enabled) and "#471313" or "#0d0b1e" },
        }
        for _, toggle in ipairs(mk1_toggles) do
            s:element({
                id    = toggle.id,
                type  = "button",
                rect  = UI.px(toggle.x, mk1_btn_y, 42, 14),
                props = { text = toggle.text },
                style = {
                    bg           = toggle.bg,
                    text         = "#FFFFFF",
                    font_size    = 8,
                    gradient     = toggle.gradient,
                    gradient_dir = "vertical"
                },
                on_click = function()
                    mk1_Enabled = toggle.on
                    write(MEM_MK1_ENABLED, toggle.on and 1 or 0)
                    dashboard_render()
                end
            })
        end

        local mk1_hints = {
            { id = "mk1_hint", text = "pMode: 0=Track  1=Park  2=Face port  |  Panel port: 0=N 1=E 2=S 3=W  |  Sensor port: 0=E 1=N 2=W 3=S" },
            { id = "mk1_solar_note", text = "Uses selected Solar Panels + Daylight Sensor from Devices tab. No selection = tracker does nothing." },
            { id = "mk1_low_output_help", text = "LowOutPut: 0-100, parks at dusk. Higher = park earlier, 0 = always track." },
            { id = "mk1_low_sun_help", text = "LowSunAngle: low-sun threshold (deg); higher = lower sun." },
        }
        for i, hint in ipairs(mk1_hints) do
            UI.add_label(s, hint.id, UI.px(lbl_x, cy + 30 + (i - 1) * 10, W - 36, 10), hint.text, UI.SETTINGS_HINT_STYLE)
        end

        local mk1_rows = {
            { id = "mk1_panel_port",  label = "Panel Port Pos (0=N,1=E,2=S,3=W):",    mem = MEM_MK1_PANEL_PORT,  min_v = 0, max_v = 3,   get = function() return mk1_PanelPortPos  end, inp = function() return settings_mk1_panel_port_input  end, set = function(v) mk1_PanelPortPos  = v; settings_mk1_panel_port_input  = tostring(v) end },
            { id = "mk1_sensor_port", label = "Sensor Port Pos (0=E,1=N,2=W,3=S):",  mem = MEM_MK1_SENSOR_PORT, min_v = 0, max_v = 3,   get = function() return mk1_SensorPortPos end, inp = function() return settings_mk1_sensor_port_input end, set = function(v) mk1_SensorPortPos = v; settings_mk1_sensor_port_input = tostring(v) end },
            { id = "mk1_pmode",       label = "pMode (0=Track / 1=Park / 2=Port):",   mem = MEM_MK1_PMODE,       min_v = 0, max_v = 2,   get = function() return mk1_pMode         end, inp = function() return settings_mk1_pmode_input       end, set = function(v) mk1_pMode         = v; settings_mk1_pmode_input       = tostring(v) end },
            { id = "mk1_low_output",  label = "Low Output Threshold % (0-100):",      mem = MEM_MK1_LOW_OUTPUT,  min_v = 0, max_v = 100, get = function() return mk1_LowOutPut     end, inp = function() return settings_mk1_low_output_input  end, set = function(v) mk1_LowOutPut     = v; settings_mk1_low_output_input  = tostring(v) end },
            { id = "mk1_low_sun",     label = "Low Sun Angle threshold (0-90):",      mem = MEM_MK1_LOW_SUN,     min_v = 0, max_v = 90,  get = function() return mk1_LowSunAngle   end, inp = function() return settings_mk1_low_sun_input     end, set = function(v) mk1_LowSunAngle   = v; settings_mk1_low_sun_input     = tostring(v) end },
        }
        UI.render_setting_rows(mk1_rows, {
            lbl_x = lbl_x, inp_x = inp_x, inp_w = inp_w, row_h = 20, first_y = cy + 74, row_gap = 4,
        })
    end
end

-- ==================== MAIN RENDER ====================

dashboard_render = function(force_rebuild)
    if force_rebuild == nil then
        force_rebuild = true
    end

    local desired = view or "overview"
    if surfaces[desired] == nil then desired = "overview" end
    s = surfaces[desired]

    if force_rebuild or handles.view ~= desired then
        s:clear()
        reset_handles()

        s:element({
            id = "bg",
            type = "panel",
            rect = { unit = "px", x = 0, y = 0, w = W, h = H },
            style = { bg = C.bg }
        })

        render_header()
        render_nav_tabs()

        if desired == "overview" then
            render_overview()
        elseif desired == "settings" then
            render_settings()
        end

        render_footer()
        handles.view = desired
        ss.ui.activate(desired)
        s:commit()
        return
    end

    update_header_dynamic()
    update_nav_dynamic()
    update_footer_dynamic()
    if desired == "overview" then
        update_overview_dynamic()
    end

    ss.ui.activate(desired)
    s:commit()
end

set_view = function(name)
    local desired = name or "overview"
    if surfaces[desired] == nil then desired = "overview" end
    view = desired
    s = surfaces[desired]
    ss.ui.activate(desired)
    dashboard_render(true)
end

-- ==================== SERIALIZATION ====================

function serialize()
    local solidStr = solidForceState == true and "on" or solidForceState == false and "off" or "auto"
    local gasStr   = gasForceState   == true and "on" or gasForceState   == false and "off" or "auto"
    local state    = { view = view, solid = solidStr, gas = gasStr }
    local ok, json = pcall(util.json.encode, state)
    if not ok then
        return report_error("State serialization failed", json)
    end
    if type(json) ~= "string" then
        return report_error("State serialization failed", "expected string, got " .. type(json))
    end
    return json
end

function deserialize(blob)
    if blob == nil or blob == "" then return true end
    if type(blob) ~= "string" then
        return report_error("State deserialization failed", "expected string, got " .. type(blob))
    end

    local ok, decoded = pcall(util.json.decode, blob)
    if not ok then
        return report_error("State deserialization failed", decoded)
    end
    if type(decoded) ~= "table" then
        return report_error("State deserialization failed", "expected table, got " .. type(decoded))
    end

    if type(decoded.view) ~= "string" or surfaces[decoded.view] == nil then
        return report_error("State deserialization failed", "invalid view " .. tostring(decoded.view))
    end
    if decoded.solid ~= "on" and decoded.solid ~= "off" and decoded.solid ~= "auto" then
        return report_error("State deserialization failed", "invalid solid state " .. tostring(decoded.solid))
    end
    if decoded.gas ~= "on" and decoded.gas ~= "off" and decoded.gas ~= "auto" then
        return report_error("State deserialization failed", "invalid gas state " .. tostring(decoded.gas))
    end

    view = decoded.view
    if decoded.solid == "on" then solidForceState = true
    elseif decoded.solid == "off" then solidForceState = false
    else solidForceState = nil end
    if decoded.gas == "on" then gasForceState = true
    elseif decoded.gas == "off" then gasForceState = false
    else gasForceState = nil end
    return true
end

-- ==================== BOOT ====================

initialize_settings()
load_force_states()
populate_piac_dropdown_cache()
set_view(view)

-- ==================== MAIN LOOP ====================

local tick = 0
while true do
    tick    = tick + 1
    elapsed = elapsed + 1
    currenttime = util.clock_time()


    update_auto_gen_state()
    apply_solid_override()
    apply_gas_override()
    tick_solar_mk1()

    if tick % LIVE_REFRESH_TICKS == 0 then
        read_wind()
        read_solar()
        read_solid_generators()
        read_gas_generators()
        read_presreg()
        read_battery()
        read_cable_analyzer()
        dashboard_render(false)
    end

    ic.yield()
end
