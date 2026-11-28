local PROTECTED = {
"afra",
"zelzel",
"mrpopr",
}

local REASON = "jangan di mute woi (mad)"
local DURATION_MIN = 5
local DELAY = 3
local COOLDOWN = 3

local curseOn = false
local muteOn = false
local lastHit = {}

local pending = false
local handled = false

local function clean(s)
    s = tostring(s or "")
    s = s:gsub("`.", "")
    s = s:gsub("[@%s]", "")
    return s:lower()
end

local function is_protected(name)
    local n = clean(name)
    for _, p in ipairs(PROTECTED) do
        if clean(p) == n then
            return true
        end
    end
    return false
end

local function parse(packet)
    local text = packet:match("action|input\n|text|([^\n]*)")
    if not text then return nil end
    local cmd, rest = text:match("^(/%S+)%s*(.*)$")
    return cmd, rest
end

local function say(msg)
    SendPacket(2, "action|input\n|text|" .. msg)
end

local function build(name, ptype, button, trailing)
    local t = trailing and "|" or ""
    local p = "action|dialog_return\ndialog_name|punish_player\n"

    if button then
        p = p .. "buttonClicked|" .. button .. "\n"
    end

    p = p ..
        "punis_type|" .. ptype .. t .. "\n" ..
        "name_player|" .. name .. t .. "\n" ..
        "i_r|" .. REASON .. "\n" ..
        "i_d|0\n" ..
        "i_h|0\n" ..
        "i_m|" .. DURATION_MIN .. "\n"

    return p
end

local function punish(kind, attacker)
    pending = true
    handled = false

    say("/" .. kind .. " " .. attacker)

    local waited = 0
    while not handled and waited < 3500 do
        Sleep(100)
        waited = waited + 100
    end

    pending = false
end

local function dialog_hook(varlist)
    if not pending then return false end
    if varlist[0] ~= "OnDialogRequest" then return false end

    local dlg = varlist[1]
    if not dlg or not dlg:find("end_dialog|punish_player", 1, true) then return false end

    local name = dlg:match("embed_data|name_player|([^\n|]*)")
    local ptype = dlg:match("embed_data|punis_type|([^\n|]*)")
    if not name or not ptype then return false end

    RunThread(function()
        Sleep(250)
        SendPacket(2, build(name, ptype, nil, true))
        Sleep(500)
        SendPacket(2, build(name, ptype, "Punish!", true))
        Sleep(500)
        SendPacket(2, build(name, ptype, nil, false))
        handled = true
    end)

    return true
end

local function on_console(varlist)
    if varlist[0] ~= "OnConsoleMessage" then return false end
    if not varlist[1] then return false end

    local msg = varlist[1]:gsub("`.", "")
    local attacker, victim = msg:match("%(([^%)]+)%)%s*Used Duct Tape On Player%s*%(([^%)]+)%)")
    if not attacker or not victim then return false end

    attacker = attacker:gsub("^@", "")
    victim = victim:gsub("^@", "")

    if not is_protected(victim) then return false end

    RunThread(function()
        Sleep(DELAY)
        say("/unmute " .. victim .. " .")

        if is_protected(attacker) then return end

        local key = clean(attacker)
        local now = os.time()
        if lastHit[key] and now - lastHit[key] < COOLDOWN then return end
        lastHit[key] = now

        if curseOn then
            Sleep(DELAY)
            punish("curse", attacker)
        end

        if muteOn then
            Sleep(DELAY)
            punish("mute", attacker)
        end
    end)

    return false
end

local function command_handler(type, packet)
    if type ~= 2 then return false end

    local cmd, rest = parse(packet)

    if cmd == "/cur" then
        curseOn = not curseOn
        if curseOn then
            log("`2Auto Curse: `wON")
        else
            log("`4Auto Curse: `wOFF")
        end
        return true
    elseif cmd == "/mut" then
        muteOn = not muteOn
        if muteOn then
            log("`2Auto Mute: `wON")
        else
            log("`4Auto Mute: `wOFF")
        end
        return true
    end

    return false
end

AddCallback("guard_cmd", "OnPacket", command_handler)
AddCallback("guard_logs", "OnVarlist", on_console)
AddCallback("guard_dialog", "OnVarlist", dialog_hook)

log("`2/cur buat curse yg ngemute /mut buat mute yg ngemute, ketik 2'nya jg bisa")
