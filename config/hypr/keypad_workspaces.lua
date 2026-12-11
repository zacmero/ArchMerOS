local M = {}

-- XKB keycodes for keypad 1 through 9. Hyprland matches keysyms without locks.
local codes = {87, 88, 89, 83, 84, 85, 79, 80, 81}
local leds, last_scan = {}, nil

local function read_numlock()
    local state
    for _, path in ipairs(leds) do
        local led = io.open(path, "r")
        if led then
            local value = led:read("*n")
            led:close()
            if value == 1 then return true end
            if value == 0 then state = false end
        end
    end
    return state
end

local function numlock_on()
    local state = read_numlock()
    if state ~= nil then return state end

    -- Look up LED paths lazily and rediscover them if the keyboard is replaced.
    local now = os.time()
    if now == last_scan then return false end
    last_scan = now
    leds = {}
    local paths = io.popen("printf '%s\\n' /sys/class/leds/input*::numlock/brightness", "r")
    if not paths then return false end
    for path in paths:lines() do
        leds[#leds + 1] = path
    end
    paths:close()
    return read_numlock() == true
end

function M.bind()
    local bindings = {}
    for workspace, code in ipairs(codes) do
        local binding = hl.bind("CTRL + code:" .. code, hl.dsp.focus({ workspace = workspace }), {
            description = "Ctrl+numpad " .. workspace .. ": switch workspace",
        })
        binding:set_enabled(false)
        bindings[code] = binding
    end

    -- The key event runs before bind matching, so disabled keys reach the app.
    hl.on("input.keyboard.key", function(code, _, state)
        local binding = bindings[code]
        if not binding or state ~= 1 then return end
        local window = (code == codes[4] or code == codes[6]) and hl.get_active_window()
        local imv_navigation = window and window.class == "imv"
        binding:set_enabled(not imv_navigation and numlock_on())
    end)
end

return M
