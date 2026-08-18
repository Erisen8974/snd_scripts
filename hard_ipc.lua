require 'utils'
require 'luasharp'
import "System"

ipc_cache_actions = {}
ipc_cache_functions = {}

shared_data_cache = {}

function require_ipc(ipc_signature, result_type, arg_types)
    if ipc_cache_actions[ipc_signature] ~= nil or ipc_cache_functions[ipc_signature] ~= nil then
        log_(LEVEL_VERBOSE, _text, "IPC already loaded", ipc_signature)
        return
    end
    arg_types = default(arg_types, {})
    arg_types[#arg_types + 1] = default(result_type, 'System.Object')
    for i, v in pairs(arg_types) do
        if type(v) ~= 'string' then
            error("Bad argument", "argument types should be strings")
        end
        arg_types[i] = Type.GetType(v)
        if arg_types[i] == nil then
            error("Bad type", i, "type not found", v)
        end
    end
    local method = get_generic_method(Svc.PluginInterface:GetType(), 'GetIpcSubscriber', arg_types)
    if method.Invoke == nil then
        error("GetIpcSubscriber not found", "No IPC subscriber for", #arg_types, "arguments")
    end
    local sig = luanet.make_array(Object, { ipc_signature })
    local subscriber = method:Invoke(Svc.PluginInterface, sig)
    if subscriber == nil then
        error("IPC not found", "signature:", ipc_signature)
    end
    if result_type == nil then
        log_(LEVEL_DEBUG, _text, "loaded action IPC", ipc_signature)
        if not subscriber.HasAction then
            log_(LEVEL_ERROR, _text, "Warning: IPC not ready. Is the IPC registered?", "signature:", ipc_signature)
        end
        ipc_cache_actions[ipc_signature] = subscriber
    else
        if not subscriber.HasFunction then
            log_(LEVEL_ERROR, _text, "Warning: IPC not ready. Is the IPC registered?", "signature:", ipc_signature)
        end
        log_(LEVEL_DEBUG, _text, "loaded function IPC", ipc_signature)
        ipc_cache_functions[ipc_signature] = subscriber
    end
end

function invoke_ipc(ipc_signature, ...)
    local function_subscriber = ipc_cache_functions[ipc_signature]
    local action_subscriber = ipc_cache_actions[ipc_signature]
    if function_subscriber == nil and action_subscriber == nil then
        error("IPC not ready", "signature:", ipc_signature, "is not loaded")
    end
    if function_subscriber ~= nil then
        if not function_subscriber.HasFunction then
            error("IPC not ready", "signature:", ipc_signature, "function subscriber has no function")
        end
        local result = function_subscriber:InvokeFunc(...)
        if result == function_subscriber then
            error("Function IPC failed", "signature:", ipc_signature)
        end
        return result
    end

    -- otherwise its action IPC
    if not action_subscriber.HasAction then
        error("IPC not ready", "signature:", ipc_signature, "action subscriber has no action")
    end
    local result = action_subscriber:InvokeAction(...)
    if result == action_subscriber then
        error("IPC failed", "signature:", ipc_signature)
    end
end

function get_shared_data(tag, data_type)
    if shared_data_cache[tag] ~= nil then
        return shared_data_cache[tag]
    end
    local method = get_generic_method(Svc.PluginInterface:GetType(), 'GetData', { Type.GetType(data_type) })
    local sig = luanet.make_array(Object, { tag })
    local so = method:Invoke(Svc.PluginInterface, sig)
    if so == sig then
        return nil
    end
    shared_data_cache[tag] = so
    return so
end

function release_shared_data(tag)
    if tag == nil then
        for t, _ in pairs(shared_data_cache) do
            log_(LEVEL_VERBOSE, _text, "Releasing shared data", t)
            Svc.PluginInterface:RelinquishData(t)
        end
        shared_data_cache = {}
    else
        log_(LEVEL_VERBOSE, _text, "Releasing shared data", tag)
        Svc.PluginInterface:RelinquishData(tag)
        shared_data_cache[tag] = nil
    end
end
