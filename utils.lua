if ___UTILS_IMPORTED then -- stop if importing circular dependencies
    return
end
___UTILS_IMPORTED = true
require 'legacy_interface'
require 'extra_ipcs'
require 'inventory_buddy'

import 'System.Numerics'

-- if present load the character info
pcall(require, 'private/char_info')


SCRIPT_TAG = "[EriSND]"
MINUTES = 60
HOURS = 60 * MINUTES

-----------------------
-- General Utilities --
-----------------------

function default(value, default_value)
    if value == nil then return default_value end
    return value
end

function wait(duration)
    yield('/wait ' .. string.format("%.1f", duration))
end

function is_bit_set(value, bitIndex)
    local mask = 1 << bitIndex
    local value_num = tonumber(value)
    local masked = value_num & mask
    log_(LEVEL_VERBOSE, _text, "Checking bit", bitIndex, "in value", value_num, "with mask", mask, "result:",
        masked)
    return masked ~= 0
end

function __pause_request(pause, name)
    local set = get_shared_data(name, "System.Collections.Generic.HashSet`1[System.String]")
    if set == nil then
        return
    end
    if pause then
        set:Add(SCRIPT_TAG)
    else
        set:Remove(SCRIPT_TAG)
    end
end

__PAUSE_HANDLES = {
    "YesAlready.StopRequests",
    "TextAdvance.StopRequests",
}

function pause_pyes()
    pyes_pause_count = default(pyes_pause_count, 0)
    pyes_pause_count = pyes_pause_count + 1
    for _, option in pairs(__PAUSE_HANDLES) do
        __pause_request(true, option)
    end
end

function resume_pyes()
    if pyes_pause_count == nil then
        return
    end
    pyes_pause_count = pyes_pause_count - 1
    if pyes_pause_count == 0 then
        for _, option in pairs(__PAUSE_HANDLES) do
            __pause_request(false, option)
            release_shared_data(option)
        end
    end
end

function find_after(msg, target, after)
    e, s = msg:reverse():find(after:reverse())
    if e == nil then
        return nil -- cant find something after something if the second thing doesn't exist!
    end
    return string.find(msg, target, -e)
end

function get_chat_messages(tab)
    local chat = GetNodeText("ChatLogPanel_" .. tostring(tab), 1, 2, 3)
    if chat == 2 then
        error("Error getting chat log")
    end
    return chat
end

function wait_message(after, timeout, ...)
    local ti = ResetTimeout()
    local messages = { ... }
    local found = false

    timeout = default(timeout, 10)
    wait_any_addons("ChatLogPanel_3")
    repeat
        CheckTimeout(timeout, ti, "Waiting for message '" .. after .. "' followed by", ...)
        wait(.1)
        for i = 1, #messages do
            if find_after(get_chat_messages(3), messages[i], after) then
                found = true
            end
        end
    until found
end

function open_addon(addon, base_addon, ...)
    wait_any_addons(base_addon)
    local ti = ResetTimeout()
    while not IsAddonReady(addon) do
        CheckTimeout(3, ti, "Opening addon", addon)
        SafeCallback(base_addon, ...)
        wait(0.1)
    end
end

function confirm_addon(addon, ...)
    local ti = ResetTimeout()
    while IsAddonReady(addon) do
        CheckTimeout(3, ti, "Confirming addon", addon)
        SafeCallback(addon, ...)
        wait(0.1)
    end
end

function talk(who, what_addon)
    what_addon = default(what_addon, "SelectString")
    local ti = ResetTimeout()
    repeat
        CheckTimeout(10, ti, "Talking to", who, "to open addon", what_addon)
        local entity = get_closest_entity(who)
        entity:SetAsTarget()
        entity:Interact()
        wait(.5)
    until IsAddonReady(what_addon)
end

function close_yes_no(accept, expected_text, mandatory)
    mandatory = default(mandatory, false)
    accept = default(accept, false)
    if mandatory then
        wait_any_addons("SelectYesno")
    end
    if IsAddonReady("SelectYesno") then
        if expected_text ~= nil then
            local node = GetNodeText("SelectYesno", 1, 2)
            if node == nil or not node:upper():find(expected_text:upper()) then
                log_(LEVEL_DEBUG, _text, "Expected yesno text '" .. expected_text .. "' didn't match actual text:", node)
                if mandatory then
                    error("Wrong yesno", "Expected yesno text", expected_text,
                        "did not match actual text", node)
                end
                return
            end
        end
        if accept then
            SafeCallback("SelectYesno", true, 0)
        else
            SafeCallback("SelectYesno", true, 1)
        end
    end
end

function close_talk(first, ...)
    local ti = ResetTimeout()
    while (first ~= nil and not any_addons_ready(first, ...)) or (first == nil and GetCharacterCondition(32)) do
        yield("/click Talk Click")
        CheckTimeout(60, ti, "Finishing talking")
        wait(.1)
    end
end

function close_addon(addon)
    local ti = ResetTimeout()
    while IsAddonReady(addon) do
        CheckTimeout(1, ti, "Closing addon", addon)
        SafeCallback(addon, true, -1)
        wait(0)
    end
end

function any_addons_ready(...)
    target_addons = { ... }
    for _, v in pairs(target_addons) do
        if IsAddonReady(v) then
            return v
        end
    end
    return nil
end

function wait_any_addons(...)
    local ti = ResetTimeout()
    while true do
        ready = any_addons_ready(...)
        if ready ~= nil then
            return ready
        end
        CheckTimeout(30, ti, "Waiting for addons", ...)
        wait(0.1)
    end
end

function open_retainer_bell()
    OpenShop("Summoning Bell", { "RetainerList", "SelectString", "RetainerGrid", "RetainerTaskAsk", "Bank" })
    while IPC.AutoRetainer.AreAnyRetainersAvailableForCurrentChara() do
        wait(1)
    end
    while IPC.AutoRetainer.IsBusy() do
        wait(1)
    end
    wait_any_addons("RetainerList")
end

function title_case(str)
    local title = str:gsub("(%a)([%w']*)", function(first, rest) return first:upper() .. rest:lower() end)
    return title
end

function close_addons(addons)
    while is_busy() do
        wait(.1)
        for _, addon in pairs(addons) do
            close_addon(addon)
        end
    end
end

---------------------------------------------------------
-------- Character utils if char data was loaded --------
---------------------------------------------------------

function char_canonical_name(char)
    if char == nil then
        return nil
    end
    if private_char_info == nil then
        return title_case(char)
    end
    char = char:upper()
    potential_char = {}
    for known_char, known_char_info in pairs(private_char_info) do
        known_char = known_char:upper()
        if known_char == char then
            return title_case(known_char)
        end
        if known_char:match("^" .. char .. " ") then
            return title_case(known_char)
        end
        if known_char_info.ReferenceNames ~= nil then
            for _, ref_name in pairs(known_char_info.ReferenceNames) do
                if ref_name:upper() == char then
                    return title_case(known_char)
                end
            end
        end
        if known_char:match(char) then
            table.insert(potential_char, known_char)
        end
    end
    if #potential_char == 1 then
        return title_case(potential_char[1])
    elseif #potential_char > 1 then
        log_(LEVEL_DEBUG, _text, "Ambiguous character name", char, "candidates:", table.concat(potential_char, ", "))
        return title_case(char)
    else
        log_(LEVEL_DEBUG, _text, "Unknown character name", char)
        return title_case(char)
    end
end

function get_char_info(char)
    if char == nil then
        return nil
    end
    if private_char_info == nil then
        return nil
    end
    char = char_canonical_name(char)
    return private_char_info[char]
end

function char_homeworld(char)
    local char_info = get_char_info(char)
    if char_info == nil then
        return nil
    end
    return char_info.Homeworld
end

function change_character(char, world)
    reset_gearset_cache()

    collectgarbage("collect")
    local ti = ResetTimeout()
    char = char_canonical_name(char)
    world = title_case(default(world, char_homeworld(char)))

    local target = string.format("%s@%s", char, world)

    log_(LEVEL_DEBUG, _text, "Changing to character", target)

    local ent = Player.Entity
    if ent ~= nil then
        if ent.Name == char and luminia_row_checked("World", ent.HomeWorld).Name == world then
            log_(LEVEL_DEBUG, _text, "Already on target character", target)
            return
        end
    end

    lifestream_command_blocking(target)
    --    wait_ready(nil, 5, true, .5)
    log_(LEVEL_DEBUG, _text, "Ready!")
end

function is_busy()
    return Player.IsBusy or GetCharacterCondition(6) or GetCharacterCondition(26) or GetCharacterCondition(27) or
        GetCharacterCondition(43) or GetCharacterCondition(50) or
        GetCharacterCondition(45) or GetCharacterCondition(51) or GetCharacterCondition(32) or
        not (GetCharacterCondition(1) or GetCharacterCondition(4)) or
        (not IPC.vnavmesh.IsReady()) or IPC.vnavmesh.PathfindInProgress() or IPC.vnavmesh.IsRunning()
end

function wait_ready(max_wait, seconds_ready, stationary, interval)
    stationary = default(stationary, true)
    seconds_ready = default(seconds_ready, 5)
    interval = default(interval, 1)
    local ready_time = os.clock()
    local ti = nil
    local p = nil
    local player = Player.Entity
    if player ~= nil then
        local position = player.Position
        if position ~= nil then
            p = position
        else
            log_(LEVEL_ERROR, _text, "Player.Entity.Position is nil - init")
        end
    else
        log_(LEVEL_ERROR, _text, "Player.Entity is nil - init")
    end
    repeat
        if ti ~= nil then
            CheckTimeout(max_wait, ti, "wait_ready timed out with ready time", os.clock() - ready_time,
                "and target", seconds_ready)
        end
        wait(interval)
        if max_wait ~= nil and (IPC.vnavmesh.BuildProgress() > 0) then
            -- mesh build time doesnt count
            log_(LEVEL_DEBUG, _text, "Mesh build in progress, resetting clock and timeout")
            ti = ResetTimeout()
            ready_time = os.clock()
        else
            local player = Player.Entity
            if player ~= nil then
                local position = player.Position
                if position ~= nil then
                    if p ~= nil then
                        ---@diagnostic disable-next-line: undefined-field  Vector3.Distance exists....
                        if is_busy() or (stationary and Vector3.Distance(p, position) > interval) then
                            log_(LEVEL_DEBUG, _text, "not ready resetting clock")
                            p = position
                            ready_time = os.clock()
                        else
                            log_(LEVEL_DEBUG, _text, "ready tick", os.clock() - ready_time, "target", seconds_ready)
                        end
                    else
                        p = position
                        ready_time = os.clock()
                        log_(LEVEL_DEBUG, _text, "Initial position was nil, setting")
                    end
                else
                    ready_time = os.clock()
                    log_(LEVEL_ERROR, _text, "Player.Entity.Position is nil")
                end
            else
                ready_time = os.clock()
                log_(LEVEL_ERROR, _text, "Player.Entity is nil")
            end
        end
    until os.clock() - ready_time >= seconds_ready
end

function luminia_row_checked(table, id)
    local sheet = Excel.GetSheet(table)
    if sheet == nil then
        error("Unknown sheet", "sheet not found for", table)
    end
    local row = sheet:GetRow(id)
    if row == nil then
        error("Unknown id", "Id not found in excel data", table, id)
    end
    return row
end

function atk_data_checked(addon, index)
    local w = Addons.GetAddon(addon)
    if not (w.Exists and w.Ready) then
        error("No addon", "addon", addon, "not ready")
    end
    local r = w:GetAtkValue(index)
    if r == nil then
        error("Bad atk index", "addon", addon, "does not have index", index)
    end
    return r.ValueString
end

ListSelectionType = {
    ContextMenu = { name_offset = 6, click_offset = 0 },
    RetainerList = { name_offset = 3, click_offset = 2 },
    SelectString = { name_offset = 3 },
    SelectIconString = { name_offset = 3 },
}

-- 0 indexed
function list_index(base, index)
    if index == 0 then
        return base
    end
    return base * 10000 + 1000 + index
end

function GetListElement(menu, index)
    local a = Addons.GetAddon(menu)
    if not a.Ready then
        error("Bad addon", menu)
    end
    local n = nil
    if menu == "ContextMenu" then
        n = a:GetNode(1, 2, list_index(3, index), 2, 3)
    elseif menu == "RetainerList" then
        n = a:GetNode(1, 27, list_index(4, index), 2, 3)
    elseif menu == "SelectString" or menu == "SelectIconString" then
        n = a:GetNode(1, 3, list_index(5, index), 2)
    else
        error("Unknown addon", menu)
    end
    if tostring(n.NodeType):find("Text:") == nil then
        log_(LEVEL_DEBUG, _text, "Not a text node", "NodeType:", n.NodeType, "NodeId:", n.Id, menu, index)
        log_call_trace(LEVEL_DEBUG)
        return nil
    end
    return n.Text
end

function ListContents(menu)
    menu = default(menu, "ContextMenu")
    wait_any_addons(menu)
    local list_items = {}
    for i = 0, 21 do
        entry = GetListElement(menu, i)
        if entry == nil then break end
        if entry ~= "" then
            table.insert(list_items, entry)
        end
    end
    return list_items
end

function SelectInList(name, menu, partial_ok)
    partial_ok = default(partial_ok, false)
    local string = name
    local click
    menu = default(menu, "ContextMenu")
    local offsets = ListSelectionType[menu]
    ::Retry::
    wait_any_addons(menu)
    if string then
        for i = 0, 21 do
            local entry = GetListElement(menu, i)
            if entry == nil then break end
            log_(LEVEL_DEBUG, _text, "List item", entry)
            local match = entry:upper() == string:upper()
            if not match and partial_ok then
                match = entry:upper():find(string:upper())
            end
            if match then
                click = i
                break
            end
        end
        if click then
            if offsets.click_offset ~= nil then
                SafeCallback(menu, true, offsets.click_offset, click)
            else
                SafeCallback(menu, true, click)
            end
            if string == "Second Tier" then
                string = name
                click = nil
                menu = "AddonContextSub"
                yield("/wait 0.1")
                goto Retry
            end
        elseif string ~= "Second Tier" then
            string = "Second Tier"
            goto Retry
        end
    end
    if click then return true else return false end
end

function list_contains(table, element)
    if table == nil then
        -- A non-existent table does not contain anything
        -- This abstraction allows not initializing if there is no items in some uses
        return false
    end
    for _, value in pairs(table) do
        if value == element then
            return true
        end
    end
    return false
end

function table_keys(t)
    local keys = {}
    for k, _ in pairs(t) do
        table.insert(keys, k)
    end
    return keys
end

function list_concat(...)
    local result = {}
    local count = 0
    local lists = table.pack(...)
    for i = 1, lists.n do
        local list = lists[i]
        for j = 1, #list do
            result[count + j] = list[j]
        end
        count = count + #list
    end
    return result
end

function SafeCallback(addon, update, ...)
    pause_pyes()
    local callback_table = table.pack(...)
    if type(addon) ~= "string" then
        error("addon name must be a string")
    end
    if type(update) == "boolean" then
        update = tostring(update)
    else
        error("update must be a bool")
    end

    local call_command = "/callback " .. addon .. " " .. update
    for i = 1, callback_table.n do
        local value = callback_table[i]
        if type(value) == "number" then
            call_command = call_command .. " " .. tostring(value)
        elseif type(value) == "string" then
            call_command = call_command .. " \"" .. value .. "\""
        else
            error("Callbacks have to use numbers or strings!")
        end
    end
    log_(LEVEL_DEBUG, _text, "Calling addon with command", call_command)
    if IsAddonReady(addon) then
        yield(call_command)
    end
    resume_pyes()
end

function bool_to_string(state, true_string, false_string)
    true_string = default(true_string, "true")
    false_string = default(false_string, "false")
    if type(state) == "boolean" then
        if state then
            return true_string
        else
            return false_string
        end
    else
        error("state must be a bool")
    end
end

function string_to_bool(str, truey_values, falsey_values)
    str = str:lower()
    truey_values = default(truey_values, { "true", "on", "yes" })
    falsey_values = default(falsey_values, { "false", "off", "no" })

    for _, v in pairs(truey_values) do
        if str == v:lower() then
            return true
        end
    end

    for _, v in pairs(falsey_values) do
        if str == v:lower() then
            return false
        end
    end
    error("InvalidBooleanString", str)
end

--------------------
-- Error Handling --
--------------------

function have_plugin(plugin_name)
    for p in luanet.each(Svc.PluginInterface.InstalledPlugins) do
        if p.IsLoaded and p.InternalName == plugin_name then
            return true
        end
    end
    return false
end

function require_plugins(plugins)
    if #plugins == 0 then
        return
    end
    for p in luanet.each(Svc.PluginInterface.InstalledPlugins) do
        for i, v in pairs(plugins) do
            if p.IsLoaded and p.InternalName == v then
                table.remove(plugins, i)
                if #plugins == 0 then
                    return
                end
                break
            end
        end
    end
    if #plugins > 0 then
        error("Missing required plugins", "Missing plugins:", table.concat(plugins, ", "))
    end
end

function error(message, ...)
    if default(running_questy, false) then
        yield("/qst stop")
    end
    if default(running_lifestream, false) then
        IPC.Lifestream.Abort()
    end
    if default(running_visland, false) then
        IPC.visland.StopRoute()
    end
    if default(running_vnavmesh, false) or default(running_visland, false) or default(running_lifestream, false) or default(running_questy, false) then
        IPC.vnavmesh.Stop()
    end
    if pyes_pause_count ~= nil and pyes_pause_count > 0 then
        for _, option in pairs(__PAUSE_HANDLES) do
            __pause_request(false, option)
        end
    end
    release_shared_data()
    log("Fatal error:", message, ...)
    log_call_trace(LEVEL_INFO, 1)
    luanet.error(_text(message))
end

NO_CALL_INFO = false

function log_call_trace(log_level, skip_count)
    if NO_CALL_INFO then
        log_(LEVEL_INFO, _text, "Trace disabled")
        return
    end
    log_level = default(log_level, LEVEL_VERBOSE)
    skip_count = default(skip_count, 0)
    local level = 2 + skip_count -- 0 is getinfo, 1 is this function, 2 is the caller
    while true do
        local info = debug.getinfo(level)
        if info == nil then
            break
        end
        log_(log_level, _text, debug_info_tostring(info, true))
        level = level + 1
    end
end

function debug_info_tostring(debug_info, always_string)
    log_(LEVEL_VERBOSE, _table, debug_info, "Raw debug info")
    string = default(string, true)
    local caller = debug_info.name
    if caller == nil and not always_string then
        return nil
    end
    local file = debug_info.short_src:gsub('.*\\', '') .. ":" .. debug_info.currentline
    return _text(default(caller, "<anonymous>"), "in", file)
end

function caller_test()
    test2()
end

function test2()
    error("Test error", "This is a test error")
end

--------------------
--- Chat Logging ---
--------------------

LEVEL_VERBOSE = 9
LEVEL_DEBUG = 7
LEVEL_INFO = 5
LEVEL_ERROR = 3
LEVEL_CRITICAL = 1

debug_level = default(debug_level, LEVEL_ERROR)

function log_(level, formatter, ...)
    local msg = formatter(...)
    local msg_tagged = SCRIPT_TAG .. " " .. msg:gsub('\n', '\n' .. SCRIPT_TAG .. " ")
    if LEVEL_INFO >= level then
        Dalamud.Log(msg_tagged)
    elseif LEVEL_DEBUG >= level then
        Dalamud.LogDebug(msg_tagged)
    elseif LEVEL_VERBOSE >= level then
        Dalamud.LogVerbose(msg_tagged)
    end
    if debug_level >= level then
        Svc.Chat:Print(msg)
    end
end

function _text(first, ...)
    local rest = table.pack(...)
    local message = tostring(first)
    for i = 1, rest.n do
        message = message .. ' ' .. tostring(rest[i])
    end
    return message
end

function log(...)
    log_(LEVEL_CRITICAL, _text, ...)
end

function _count(list, c, type)
    local msg = default(type, 'collection') .. ':'
    for i = 0, c - 1 do
        msg = msg .. '\n' .. tostring(i) .. ': ' .. tostring(list[i])
    end
    return msg
end

function _iterable(it)
    local msg = '---' .. tostring(it) .. '---'
    for i in luanet.each(it) do
        msg = msg .. '\n' .. tostring(i)
    end
    return msg .. '\n--- end ---'
end

function _list(list, header)
    local c = list.Count
    if c == nil then
        return "Not a list (No Count property): " .. tostring(list)
    else
        return _count(list, c, default(header, 'list'))
    end
end

function _array(array, header)
    local c = array.Length
    if c == nil then
        return "Not an array (No Length property): " .. tostring(array)
    else
        return _count(array, c, default(header, 'array'))
    end
end

function _table(list, header)
    local msg = default(header, 'table:')
    for i, v in pairs(list) do
        msg = msg .. '\n' .. tostring(i) .. ': ' .. tostring(v)
    end
    return msg
end

-----------------------
-- Timeout Functions --
-----------------------


function ResetTimeout()
    return os.clock()
end

local __LAST_CHECK_TIMEOUT_STATUS_REPORT = 0
function CheckTimeout(max_duration, wait_info, ...)
    if wait_info == nil then
        error("wait_info is nil", "Must be initialized with ResetTimeout()", ...)
    end
    if max_duration == nil then
        error("max_duration is nil", "Must be provided", ...)
    end
    if os.clock() > wait_info + max_duration then
        error("Max duration reached", ...)
    end
    if os.clock() - __LAST_CHECK_TIMEOUT_STATUS_REPORT > 30 then
        log_(LEVEL_DEBUG, _text, "CheckTimeout currently blocked for", string.format("%.1f", os.clock() - wait_info),
            "of up to", max_duration,
            "for:", ...)
        __LAST_CHECK_TIMEOUT_STATUS_REPORT = os.clock()
    end
end

function AlertTimeout(max_duration, wait_info, ...)
    if wait_info == nil then
        error("wait_info is nil", "Must be initialized with ResetTimeout()", ...)
    end
    if max_duration == nil then
        error("max_duration is nil", "Must be provided", ...)
    end
    if os.clock() > wait_info + max_duration then
        log("Max duration reached", ...)
        log_call_trace()
        return true
    end
    return false
end

-- delay for longer tasks to avoid complete game freezes
local _LAST_FRAME_TIME = os.clock()
local _MIN_FPS = 10.0
function long_task_delay(min_fps)
    min_fps = default(min_fps, _MIN_FPS)
    if os.clock() - _LAST_FRAME_TIME > 1.0 / min_fps then
        wait(0)
        _LAST_FRAME_TIME = os.clock()
    end
end
