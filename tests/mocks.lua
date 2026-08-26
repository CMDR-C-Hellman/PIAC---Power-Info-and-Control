-- Mocks for the Stationeers scripting API used by PIAC.
--
-- The PIAC script expects the following globals to be provided by the game:
--   ss          UI surfaces (ss.ui.surface / ss.ui.activate)
--   ic          IC10-style device access (batch_read/batch_write/hash/enums/yield)
--   util        game_time / clock_time / json
--   mem_read / mem_write   persistent memory
--   device_list           list of connected devices
--
-- The mocks below record every call so tests can assert on device writes,
-- memory writes and rendered UI elements.

local mocks = {}

local function fnv_hash(str)
    -- Deterministic stand-in for ic.hash. Only needs to be stable and
    -- collision free for the prefab names used by PIAC.
    local h = 2166136261
    for i = 1, #str do
        h = (h ~ str:byte(i)) & 0xFFFFFFFF
        h = (h * 16777619) & 0xFFFFFFFF
    end
    -- Stationeers hashes are signed 32 bit integers.
    if h >= 0x80000000 then h = h - 0x100000000 end
    return h
end

local function new_element(env, id)
    local element = { id = id, props = {}, style = {}, children = {} }

    function element:element(spec)
        local child = new_element(env, spec.id)
        child.spec = spec
        child.props = spec.props or {}
        child.style = spec.style or {}
        table.insert(self.children, child)
        env.elements[spec.id or (#self.children .. "")] = child
        -- PIAC attaches callbacks on the element spec itself; accept them in
        -- `props` too so the mock stays tolerant of both styles.
        for _, name in ipairs({ "on_click", "on_change", "on_toggle" }) do
            local handler = spec[name] or (spec.props and spec.props[name])
            if handler then env.handlers[name][spec.id] = handler end
        end
        return child
    end

    function element:set_props(props)
        for k, v in pairs(props) do self.props[k] = v end
    end

    function element:set_style(style)
        for k, v in pairs(style) do self.style[k] = v end
    end

    function element:set_text(text)
        self.props.text = text
    end

    function element:remove()
        self.removed = true
    end

    return element
end

local function new_surface(env, name)
    local surface = new_element(env, "surface:" .. name)
    surface.name = name
    surface.commits = 0

    function surface:size()
        return { w = env.screen.w, h = env.screen.h }
    end

    function surface:clear()
        self.children = {}
        env.elements = {}
        env.handlers = { on_click = {}, on_change = {}, on_toggle = {} }
        self.cleared = (self.cleared or 0) + 1
    end

    function surface:commit()
        self.commits = self.commits + 1
        env.commits = env.commits + 1
    end

    return surface
end

-- Creates a fresh mock environment. `opts` may contain:
--   screen        { w = , h = } surface size (default 480x272)
--   memory        pre-populated persistent memory table (address -> value)
--   devices       list of { prefab_hash, name_hash, display_name }
--   batch_values  see `set_batch` below
function mocks.new_env(opts)
    opts = opts or {}

    local env = {
        screen = opts.screen or { w = 480, h = 272 },
        memory = opts.memory or {},
        devices = opts.devices or {},
        -- Device reads: keyed by "prefab|logic_type|batch_method" and
        -- "prefab|namehash|logic_type|batch_method".
        batch_values = opts.batch_values or {},
        writes = {},
        mem_writes = {},
        elements = {},
        handlers = { on_click = {}, on_change = {}, on_toggle = {} },
        surfaces = {},
        prints = {},
        commits = 0,
        activated = nil,
        game_time = opts.game_time or 0,
        clock_time = opts.clock_time or "12:00",
        yields = 0,
    }

    local LogicType = setmetatable({}, {
        __index = function(t, key)
            -- Logic types are opaque to PIAC; use the name itself so keys in
            -- `batch_values` stay readable.
            t[key] = key
            return key
        end,
    })
    local LogicBatchMethod = setmetatable({}, {
        __index = function(t, key)
            t[key] = key
            return key
        end,
    })
    local LogicSlotType = setmetatable({}, {
        __index = function(t, key)
            t[key] = key
            return key
        end,
    })

    local function read_key(...)
        local parts = {}
        for _, part in ipairs({ ... }) do parts[#parts + 1] = tostring(part) end
        return table.concat(parts, "|")
    end
    env.read_key = read_key

    env.ss = {
        ui = {
            surface = function(name)
                env.surfaces[name] = env.surfaces[name] or new_surface(env, name)
                return env.surfaces[name]
            end,
            activate = function(name) env.activated = name end,
        },
    }

    env.ic = {
        hash = fnv_hash,
        enums = {
            LogicType = LogicType,
            LogicBatchMethod = LogicBatchMethod,
            LogicSlotType = LogicSlotType,
        },
        batch_read = function(prefab, logic_type, method)
            return env.batch_values[read_key(prefab, logic_type, method)]
        end,
        batch_read_name = function(prefab, namehash, logic_type, method)
            return env.batch_values[read_key(prefab, namehash, logic_type, method)]
        end,
        batch_read_slot = function(prefab, slot, slot_type, method)
            return env.batch_values[read_key(prefab, slot, slot_type, method)]
        end,
        batch_write = function(prefab, logic_type, value)
            table.insert(env.writes, { prefab = prefab, logic_type = logic_type, value = value })
        end,
        batch_write_name = function(prefab, namehash, logic_type, value)
            table.insert(env.writes, {
                prefab = prefab, namehash = namehash, logic_type = logic_type, value = value,
            })
        end,
        yield = function() env.yields = env.yields + 1 end,
    }

    env.util = {
        game_time = function() return env.game_time end,
        clock_time = function() return env.clock_time end,
        json = {
            encode = function(value)
                -- Minimal encoder: PIAC only serializes a flat string table.
                local parts = {}
                local keys = {}
                for key in pairs(value) do keys[#keys + 1] = key end
                table.sort(keys)
                for _, key in ipairs(keys) do
                    parts[#parts + 1] = string.format("%q:%q", key, tostring(value[key]))
                end
                return "{" .. table.concat(parts, ",") .. "}"
            end,
            decode = function(blob)
                local decoded = {}
                for key, value in blob:gmatch('"([^"]+)":"([^"]*)"') do
                    decoded[key] = value
                end
                if next(decoded) == nil then error("invalid json: " .. tostring(blob)) end
                return decoded
            end,
        },
    }

    env.mem_read = function(address) return env.memory[address] end
    env.mem_write = function(address, value)
        env.memory[address] = value
        table.insert(env.mem_writes, { address = address, value = value })
    end
    env.device_list = function() return env.devices end
    env.print = function(...)
        local parts = {}
        for _, part in ipairs({ ... }) do parts[#parts + 1] = tostring(part) end
        table.insert(env.prints, table.concat(parts, "\t"))
    end

    -- Registers a device read result.
    --   set_batch(prefab, logic_type, method, value)
    --   set_batch(prefab, namehash, logic_type, method, value)
    function env.set_batch(...)
        local args = { ... }
        local value = table.remove(args)
        env.batch_values[read_key(table.unpack(args))] = value
    end

    -- Writes recorded for a given logic type.
    function env.writes_for(logic_type)
        local found = {}
        for _, write in ipairs(env.writes) do
            if write.logic_type == logic_type then found[#found + 1] = write end
        end
        return found
    end

    function env.last_write(logic_type)
        local found = env.writes_for(logic_type)
        return found[#found]
    end

    -- Invokes a UI callback registered by the element with the given id.
    function env.fire(event, id, ...)
        local handlers = env.handlers[event]
        if handlers == nil then error("unknown event '" .. tostring(event) .. "'") end
        local handler = handlers[id]
        if handler == nil then
            error("no " .. event .. " handler registered for element '" .. tostring(id) .. "'")
        end
        return handler(...)
    end

    function env.element(id)
        local element = env.elements[id]
        if element == nil then error("no rendered element with id '" .. tostring(id) .. "'") end
        return element
    end

    return env
end

return mocks
