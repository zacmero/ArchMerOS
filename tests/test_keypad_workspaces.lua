local keypad = dofile("config/hypr/keypad_workspaces.lua")
local binds, events = {}, {}
local active, led_path, indicator = nil, "keyboard-1", 0
local now = 1
local open, popen, time = io.open, io.popen, os.time

io.popen = function()
    return {lines = function()
        return led_path:gmatch("[^\n]+")
    end, close = function() end}
end
io.open = function(path)
    if path == led_path then
        return {read = function() return indicator end, close = function() end}
    end
end
os.time = function() return now end
hl = {
    dsp = {focus = function(args) return args.workspace end},
    bind = function(key, workspace)
        local bind = {workspace = workspace, set_enabled = function(self, value) self.enabled = value end}
        binds[key] = bind
        return bind
    end,
    on = function(event, callback) events[event] = callback end,
    get_active_window = function() return active end,
}

keypad.bind()
local key = assert(events["input.keyboard.key"])
local codes = {87, 88, 89, 83, 84, 85, 79, 80, 81}
for workspace, code in ipairs(codes) do
    local bind = assert(binds["CTRL + code:" .. code])
    assert(bind.workspace == workspace)
    assert(not bind.enabled)
    indicator = 0
    key(code, 0, 1)
    assert(not bind.enabled)
    indicator = 1
    key(code, 0, 1)
    assert(bind.enabled)
end

active = {class = "imv"}
for _, code in ipairs({83, 85}) do
    key(code, 0, 1)
    assert(not binds["CTRL + code:" .. code].enabled)
end
key(84, 0, 1)
assert(binds["CTRL + code:84"].enabled)
active = nil
key(83, 0, 1)
assert(binds["CTRL + code:83"].enabled)

led_path, indicator, now = "keyboard-2", 0, 2
key(87, 0, 1)
assert(not binds["CTRL + code:87"].enabled)
indicator = 1
key(87, 0, 1)
assert(binds["CTRL + code:87"].enabled)

led_path, now = "", 3
key(87, 0, 1)
assert(not binds["CTRL + code:87"].enabled)

io.open, io.popen, os.time = open, popen, time
print("Keypad workspace bindings: all checks passed")
