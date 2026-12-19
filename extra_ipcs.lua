require 'utils'
require 'hard_ipc'
require 'inventory_buddy'
import "System"


local GBR = 'GatherBuddyReborn'
local GBR_ENABLED = GBR .. '.IsAutoGatherEnabled'
local GBR_WAITING = GBR .. '.IsAutoGatherWaiting'
local GBR_SET_AUTO_GATHER = GBR .. '.SetAutoGatherEnabled'

function gbr_gather(max_time)
    require_ipc(GBR_SET_AUTO_GATHER, nil, { 'System.Boolean' })
    invoke_ipc(GBR_SET_AUTO_GATHER, true)
    wait_gbr_idle(max_time)
    invoke_ipc(GBR_SET_AUTO_GATHER, false)
end

function wait_gbr_idle(max_wait)
    require_ipc(GBR_WAITING, 'System.Boolean', {})
    require_ipc(GBR_ENABLED, 'System.Boolean', {})
    local ti = nil
    if max_wait ~= nil then
        ti = ResetTimeout()
    end
    repeat
        if ti ~= nil then
            CheckTimeout(max_wait, ti, "wait_gbr_idle timed out")
        end
        wait(1)
        local waiting = invoke_ipc(GBR_WAITING)
        local enabled = invoke_ipc(GBR_ENABLED)
    until not enabled or waiting
end

local STYLIST = 'Stylist'
local STYLIST_IS_BUSY = STYLIST .. '.IsBusy'
local STYLIST_UPDATE_CURRENT_GEARSET = STYLIST .. '.UpdateCurrentGearset'

function stylist_update_current_gearset()
    reset_gearset_cache()
    Player.Gearset:Update()
    require_ipc(STYLIST_IS_BUSY, 'System.Boolean', {})
    require_ipc(STYLIST_UPDATE_CURRENT_GEARSET, nil, { 'System.Boolean' })
    local ti = ResetTimeout()
    invoke_ipc(STYLIST_UPDATE_CURRENT_GEARSET, true)
    repeat
        CheckTimeout(30, ti, "Stylist is busy")
        wait(0.5)
    until not invoke_ipc(STYLIST_IS_BUSY)
end

function stylist_update_all()
    reset_gearset_cache()
    local start = os.clock()
    Engines.Native.Run("/stylist all")
    repeat
        wait(0)
    until stylist_is_busy() or start + 1 < os.clock()

    while stylist_is_busy() do
        wait(.5)
    end
end

function stylist_is_busy()
    require_ipc(STYLIST_IS_BUSY, 'System.Boolean', {})
    return invoke_ipc(STYLIST_IS_BUSY)
end

local AUTORETAINER = 'AutoRetainer'
local AUTORETAINER_GETCONFIG = AUTORETAINER .. '.GetConfig'
local AUTORETAINER_GETCONFIG_SHUTDOWN = AUTORETAINER_GETCONFIG .. '.ShutdownOnSubExhaustion'

function autoretainer_shutdown()
    require_ipc(AUTORETAINER_GETCONFIG_SHUTDOWN, 'System.Boolean', {})
    return invoke_ipc(AUTORETAINER_GETCONFIG_SHUTDOWN)
end

function ar_is_active(buffer_time)
    buffer_time = default(buffer_time, 3 * MINUTES)
    return IPC.AutoRetainer.GetMultiModeEnabled() and (
        IPC.AutoRetainer.IsBusy() or
        ar_multi_mode_would_start(buffer_time)
    )
end

function ar_stop_soon()
    while ar_is_active() do
        wait(10)
    end
    yield('/ays multi disable')
end

function ar_add_unconditional_sell(plan_name, itemid)
    local i = get_plugin_instance(AUTORETAINER)
    local im_settings = _field(i, "API", "Config", "AdditionalIMSettings")

    for settings in luanet.each(im_settings) do
        if settings.Name == plan_name then
            if settings.IMProtectList:Contains(itemid) then
                log_(LEVEL_ERROR, _text, "Item is in protected list", plan_name, itemid)
                return false
            end
            if settings.IMAutoVendorHard:Contains(itemid) then
                log_(LEVEL_INFO, _text, "Item is already in unconditional sell list", plan_name, itemid)
                return true
            end
            settings.IMAutoVendorHard:Add(itemid)
            log_(LEVEL_INFO, _text, "Added item to AutoRetainer unconditional sell list", plan_name, itemid)
            return true
        end
    end
    log_(LEVEL_ERROR, _text, "Failed to add item to AutoRetainer unconditional sell list, plan not found", plan_name,
        itemid)
    return false
end

function ar_multi_mode_would_start(venture_buffer)
    venture_buffer = default(venture_buffer, 60)
    local chars = IPC.AutoRetainer.GetRegisteredCharacters()
    local now = os.time()
    for cid in luanet.each(chars) do
        local char = IPC.AutoRetainer.GetOfflineCharacterData(cid)
        local next_ready = IPC.AutoRetainer.GetClosestRetainerVentureSecondsRemaining(cid)
        log_(LEVEL_VERBOSE, _text, char.Name, char.Enabled, char.AnyAwaitingProcessing, next_ready)
        if char.Enabled then
            if char.AnyAwaitingProcessing or next_ready < venture_buffer then
                return true
            end
            for sub in luanet.each(char.OfflineSubmarineData) do
                local return_time = sub.ReturnTime
                log_(LEVEL_VERBOSE, _text, "Submarine", return_time - now)
                if return_time - now < venture_buffer then
                    return true
                end
            end
        end
    end
    return false
end

local QUESTY = 'Questionable'


function _zone_has_unlocked_aetheryte()
    local zone = Svc.ClientState.TerritoryType
    local row = luminia_row_checked("TerritoryType", zone).Aetheryte.RowId
    if row == 0 then
        return false
    end
    return Instances.Telepo:IsAetheryteUnlocked(row)
end

function _questy_get_quest_controller()
    local i = get_plugin_instance(QUESTY)
    local t = i:GetType().Assembly
    local _serviceProvider = _field(i, "_serviceProvider")
    local di_t = t:GetType("Questionable.DalamudInitializer")
    local di = _serviceProvider:GetService(di_t)
    return _field(di, "_questController")
end

function _questy_get_duties()
    local i = get_plugin_instance(QUESTY)
    local t = i:GetType().Assembly
    local _serviceProvider = _field(i, "_serviceProvider")
    local duty_config_t = t:GetType("Questionable.Windows.ConfigComponents.DutyConfigComponent")
    local duty_config = _serviceProvider:GetService(duty_config_t)
    return _field(duty_config, "Configuration", "Duties")
end

function questy_stop_soon()
    local quest_controller = _questy_get_quest_controller()
    local duties = _questy_get_duties()
    duties.RunInstancedContentWithAutoDuty = false
    --quest_controller.StopAfterCurrentQuest = true
    quest_controller.StopBeforeTeleport = true
end

function questy_reenable()
    local duties = _questy_get_duties()
    duties.RunInstancedContentWithAutoDuty = true
end

function questy_stop_blocking(interval)
    local interval = default(interval, 10)
    questy_stop_soon()
    repeat wait(interval) until not IPC.Questionable.IsRunning()
    log_(LEVEL_DEBUG, _text, "Questy stopped, running multi mode")
    questy_reenable()
end

function questy_is_running()

end

local LIFESTREAM = 'Lifestream'

function lifestream_command_blocking(command, player_ready, max_wait)
    log_(LEVEL_DEBUG, _text, "Executing Lifestream command", command)
    IPC.Lifestream.ExecuteCommand(command)

    lifestream_block(player_ready, max_wait)
end

function lifestream_block(player_ready, max_wait)
    running_lifestream = true
    player_ready = default(player_ready, true)
    repeat wait(.1) until IPC.Lifestream.IsBusy()
    log_(LEVEL_DEBUG, _text, "Lifestream command is running")
    repeat wait(1) until not IPC.Lifestream.IsBusy()
    log_(LEVEL_DEBUG, _text, "Lifestream command finished")

    if player_ready then
        wait_ready(max_wait, 1, true, .5)
        log_(LEVEL_DEBUG, _text, "Lifestream command player ready")
    end
end

local AUTODUTY = 'AutoDuty'

function ad_helper_running()
    local ad = get_plugin_instance(AUTODUTY)
    local ass = ad:GetType().Assembly
    local helper = ass:GetType("AutoDuty.Helpers.ActiveHelper")
    local m = get_method(helper, "AnyHelperRunning", { static = true })
    local arg_array = luanet.make_array(Object, {})
    local res = m:Invoke(helper, arg_array)
    return res
end

function wait_ad(command)
    local s = os.clock()
    if command then
        log_(LEVEL_DEBUG, _text, 'Executing AutoDuty command', command)
        yield("/ad " .. command)
    end
    repeat wait(.1) until ad_helper_running() or os.clock() - s > 1
    log_(LEVEL_DEBUG, _text, 'AD Started (or time)')
    repeat wait(1) until not ad_helper_running()
    log_(LEVEL_DEBUG, _text, 'AD Done')
end

local GLAMOURLOG = 'GlamourLog'
local GLAMOURLOG_IS_BUSY = GLAMOURLOG .. '.IsBusy'
local GLAMOURLOG_ENTRUST_ALL = GLAMOURLOG .. '.EntrustAll'

function glamourlog_is_busy()
    require_ipc(GLAMOURLOG_IS_BUSY, 'System.Boolean', {})
    return invoke_ipc(GLAMOURLOG_IS_BUSY)
end

function glamourlog_block(command, max_start_delay, command_frequency)
    local s = os.clock()
    local last_command = 0
    max_start_delay = default(max_start_delay, 1)
    command_frequency = default(command_frequency, 1)
    repeat
        if command and os.clock() - last_command > command_frequency then
            log_(LEVEL_DEBUG, _text, 'Executing GlamourLog command', command)
            yield("/gl " .. command)
            last_command = os.clock()
        end
        wait(.1)
    until glamourlog_is_busy() or os.clock() - s > max_start_delay
    log_(LEVEL_DEBUG, _text, 'GlamourLog Started (or time)')
    repeat wait(.1) until not glamourlog_is_busy()
    log_(LEVEL_DEBUG, _text, 'GlamourLog Done')
end

function glamourlog_entrust_all(block)
    block = default(block, false)
    require_ipc(GLAMOURLOG_ENTRUST_ALL, 'System.Boolean', {})
    local res = invoke_ipc(GLAMOURLOG_ENTRUST_ALL)
    if not res then
        log_(LEVEL_ERROR, _text, "GlamourLog EntrustAll failed")
        return false
    end
    if block then
        glamourlog_block()
    end
    return true
end

local GNC = "GatherChill"
local GNC_ITEMS = GNC .. ".GatherItems"
local GNC_ITEM = GNC .. ".GatherItem"
local GNC_BUSY = GNC .. ".IsBusy"
local GNC_STOP = GNC .. ".Stop"
local GNC_CAN_GATHER = GNC .. ".CanGather"

local function get_map_allowance_time()
    local UIState = cs_instance("FFXIVClientStructs.FFXIV.Client.Game.UI.UIState")

    return UIState:GetNextMapAllowanceTimestamp()
end

local function has_map_allowances()
    local next_map = get_map_allowance_time()
    if next_map < 0 then
        local UIState = cs_instance("FFXIVClientStructs.FFXIV.Client.Game.UI.UIState")
        UIState:RequestResetTimestamps()
        next_map = get_map_allowance_time()
    end
    return next_map < os.time(os.date("!*t"))
end

local function is_map_name(name)
    return string.find(name, "Timeworn") and string.find(name, "Map")
end

local function gnc_can_gather_item(item_id)
    require_ipc(GNC_CAN_GATHER, 'System.Boolean', { 'System.UInt32' })
    if not invoke_ipc(GNC_CAN_GATHER, item_id) then
        log_(LEVEL_DEBUG, _text, "GNC cannot gather item", item_id)
        return false
    end
    local item = luminia_row_checked("Item", item_id)
    if (item.IsUnique and Inventory.GetItemCount(item_id) > 0) then
        log_(LEVEL_DEBUG, _text, "Cannot gather item", item_id,
            "because it is unique and already in inventory")
        return false
    end
    if is_map_name(item.Name) and not has_map_allowances() then
        log_(LEVEL_DEBUG, _text, "Cannot gather item", item_id,
            "because it is a map and map allowances are not available")
        return false
    end
    return true
end

function gnc_gather_map()
    if not has_map_allowances() then
        log_(LEVEL_DEBUG, _text, "No map allowances available")
        return
    end
    local party_maps = {
        46185, --DT+
        43557, --DT

        39591, --EW+
        36612, --EW

        26745, --ShB

        17836, --SB

        12243  --HW
    }

    gnc_gather(party_maps)
end

function gnc_gather(items)
    for _, value in ipairs(items) do
        local item_id = value
        local count = 1
        if type(value) == "table" then
            item_id = value[1]
            count = value[2]
        end
        if gnc_can_gather_item(item_id) then
            gnc_gather_one(item_id, count)
        else
            log_(LEVEL_DEBUG, _text, "Skipping item", item_id, "because it cannot be gathered")
        end
    end
    --[[
    local vt_ty = Type.GetType("System.ValueTuple")
    local vt_arr_ty = Type.GetType("System.ValueTuple`2[System.UInt32,System.Int32][]")
    local make_vt = get_generic_method(vt_ty, "Create", { 'System.UInt32', 'System.Int32' })
    local c_items = {}
    for _, item in ipairs(items) do
        local tuple = make_vt:Invoke(vt_ty, luanet.make_array(Object, { item[1], item[2] }))
        log_(LEVEL_DEBUG, _text, "adding item to gather list", tuple, "itemid:", item[1],
            "count:", item[2], "type:", tuple:GetType())
        table.insert(c_items, tuple)
    end
    require_ipc(GNC_ITEMS, 'System.Int32', { 'System.ValueTuple`2[System.UInt32,System.Int32][]' })
    log_(LEVEL_DEBUG, _text, "creating array for", #c_items, "items")
    log_(LEVEL_DEBUG, _table, c_items)
    local vt_arr = Activator.CreateInstance(vt_arr_ty)
    for i, item in ipairs(c_items) do
        vt_arr:SetValue(item, i - 1)
    end
    log_(LEVEL_DEBUG, _array, vt_arr)
    local res = invoke_ipc(GNC_ITEMS, vt_arr)
    log_(LEVEL_DEBUG, _text, "GNC GatherItems returned", res)
    wait_gnc_idle(max_time)
    ]]
end

function gnc_gather_one(item_id, count, max_time)
    count = default(count, 1)
    require_ipc(GNC_ITEM, 'System.Boolean', { 'System.UInt32', 'System.Int32' })
    local res = invoke_ipc(GNC_ITEM, item_id, count)
    log_(LEVEL_DEBUG, _text, "GNC GatherItem returned", res)
    wait_gnc_idle(max_time)
end

function wait_gnc_idle(max_wait)
    require_ipc(GNC_BUSY, 'System.Boolean', {})
    local ti = nil
    if max_wait ~= nil then
        ti = ResetTimeout()
    end
    repeat
        if ti ~= nil then
            CheckTimeout(max_wait, ti, "wait_gnc_idle timed out")
        end
        wait(1)
        local busy = invoke_ipc(GNC_BUSY)
    until not busy
end

function gnc_stop()
    require_ipc(GNC_STOP, nil, {})
    invoke_ipc(GNC_STOP)
end
