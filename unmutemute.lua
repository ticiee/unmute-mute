local PROTECTED = {
"afra",
"zelzel",
"mrpopr",
}

local ALLOWED = {
"trixie",
}

local REASON = "Dont duct tape them"
local DURATION_MIN = 5
local DELAY = 300
local COOLDOWN = 3
local DROP_DELAY = 50
local DROP_COOLDOWN = 3

local TAKE_AMOUNT = 200
local DROP_AFTER_TAKE = true
local KNOWN_POS = {
    [836] = 182,
}

local WithdrawBot = {
    running = false,
    itemID = 836,
    amount = 200,
    delay = 500,
}

local curseOn = false
local muteOn = false
local lastHit = {}

local pending = false
local handled = false

local dropping = false
local dropBusy = false
local dropAmount = nil
local lastDrop = 0
local taking = false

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

local function is_allowed(name)
    local n = clean(name)
    for _, a in ipairs(ALLOWED) do
        if clean(a) == n then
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

local function drop_dialog_hook(varlist)
    if not dropping then return false end
    if varlist[0] ~= "OnDialogRequest" then return false end

    local dlg = varlist[1]
    if not dlg or not dlg:find("end_dialog|drop_item", 1, true) then return false end

    local itemID = dlg:match("itemID|(%d+)")
    local count = dropAmount or dlg:match("count||(%d+)")
    if not itemID or not count then return false end

    SendPacket(2, "action|dialog_return\ndialog_name|drop_item\nitemID|" .. itemID .. "|\ncount|" .. count)
    return true
end

local function hide_extra_dialog(varlist)
    if not taking and not WithdrawBot.running then return false end
    if varlist[0] ~= "OnDialogRequest" then return false end

    local dlg = varlist[1]
    if not dlg then return false end

    if dlg:find("extra_inventory_player", 1, true) or
       dlg:find("add_on_inv_extra", 1, true) or
       dlg:find("Extra Inventory", 1, true) then
        return true
    end

    return false
end

local function drop_all()
    if dropBusy then return end
    dropBusy = true
    dropping = true
    dropAmount = nil

    log("`9Dropping all items..")

    for _, v in ipairs(GetInventory()) do
        if v.id ~= 18 and v.id ~= 32 then
            SendPacket(2, "action|drop\n|itemID|" .. v.id)
            Sleep(DROP_DELAY)
        end
    end

    Sleep(500)
    dropping = false
    dropBusy = false

    log("`9Dropped all items")
end

local function drop_one(id, amount)
    if dropBusy then return end
    dropBusy = true
    dropping = true
    dropAmount = amount

    SendPacket(2, "action|drop\n|itemID|" .. id)

    Sleep(800)
    dropping = false
    dropAmount = nil
    dropBusy = false

    log("`9Dropped item " .. id)
end

local function send_take(id, amount, pos)
    local p =
        "action|dialog_return\n" ..
        "dialog_name|extra_inventory_player\n" ..
        "buttonClicked|Add It!\n" ..
        "item_id|" .. id .. "\n"

    if pos then
        p = p .. "pos|" .. pos .. "\n"
    end

    p = p .. "amount_remove|" .. amount

    SendPacket(2, p)
end

local function take_item(id, amount, pos)
    if dropBusy then return end
    dropBusy = true
    taking = true

    local before = GetItemCount(id)

    if pos then
        send_take(id, amount, pos)
        Sleep(400)
    else
        send_take(id, amount, nil)
        Sleep(400)

        if GetItemCount(id) <= before and KNOWN_POS[id] then
            send_take(id, amount, KNOWN_POS[id])
            Sleep(400)
        end
    end

    local have = GetItemCount(id)
    Sleep(300)
    taking = false
    dropBusy = false

    if have <= before then
        log("`4Could not take item " .. id .. " from the extra inventory.")
        return
    end

    log("`9Took item " .. id)

    if DROP_AFTER_TAKE then
        drop_one(id, have)
    end
end

local function handle_pm(sender, text)
    text = text:lower():gsub("^%s+", "")
    if not (text:find("^!drop") or text:find("^!take")) then return end

    if not is_allowed(sender) then
        log("`6Ignored command from " .. sender)
        return
    end

    local now = os.time()
    if now - lastDrop < DROP_COOLDOWN then return end
    lastDrop = now

    if text:find("^!dropall") then
        RunThread(drop_all)
        return
    end

    local tpos, tid, tamount = text:match("^!take%s+(%d+)%s+(%d+)%s*(%d*)")
    if tpos and tid then
        local amount = tonumber(tamount) or TAKE_AMOUNT
        RunThread(function() take_item(tonumber(tid), amount, tonumber(tpos)) end)
        return
    end

    if text:find("^!take") then
        log("`4Usage: !take <pos> <itemid> [amount]")
        return
    end

    local id, amount = text:match("^!drop%s+(%d+)%s*(%d*)")
    if id then
        RunThread(function() drop_one(id, tonumber(amount)) end)
    end
end

local function withdraw_thread()
    while WithdrawBot.running do
        take_item(WithdrawBot.itemID, WithdrawBot.amount, nil)
        Sleep(WithdrawBot.delay)
    end
end

local function on_console(varlist)
    if varlist[0] ~= "OnConsoleMessage" then return false end
    if not varlist[1] then return false end

    local msg = varlist[1]:gsub("`.", "")

    local sender, text = msg:match(">>%s*from%s*%((.-)%)%s*in%s*%[.-%]%s*>%s*(.*)$")
    if sender and text then
        sender = sender:gsub("^@", "")
        handle_pm(sender, text)
        return false
    end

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
    elseif cmd == "/dropall" then
        RunThread(drop_all)
        return true
    elseif cmd == "/takeon" then
        if not WithdrawBot.running then
            WithdrawBot.running = true
            RunThread(withdraw_thread)
            log("`2Auto Withdraw ON")
        else
            log("`6Already running.")
        end
        return true
    elseif cmd == "/takeoff" then
        WithdrawBot.running = false
        log("`4Auto Withdraw OFF")
        return true
    end

    return false
end

AddCallback("guard_cmd", "OnPacket", command_handler)
AddCallback("guard_logs", "OnVarlist", on_console)
AddCallback("guard_dialog", "OnVarlist", dialog_hook)
AddCallback("guard_drop_dialog", "OnVarlist", drop_dialog_hook)
AddCallback("guard_hide_extra", "OnVarlist", hide_extra_dialog)

log("`2/cur buat curse yg ngemute /mut buat mute yg ngemute, ketik 2'nya jg bisa")
