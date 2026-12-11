local scene, streaming = "OUTRA", false
local starts, stops = 0, 0
local timer, event
local output

obslua = {
    LOG_INFO = 1, OBS_TEXT_DEFAULT = 0,
    OBS_FRONTEND_EVENT_STREAMING_STARTED = 1,
    OBS_FRONTEND_EVENT_STREAMING_STOPPED = 2,
    OBS_FRONTEND_EVENT_SCENE_CHANGED = 3,
    script_log = function() end,
    obs_frontend_get_current_scene = function() return scene end,
    obs_source_get_name = function(source) return source end,
    obs_source_release = function() end,
    obs_frontend_streaming_active = function() return streaming end,
    obs_data_create = function() return {} end,
    obs_data_release = function() end,
    obs_data_set_string = function(s, k, v) s[k] = v end,
    obs_data_set_int = function(s, k, v) s[k] = v end,
    obs_data_set_default_bool = function(s, k, v) if s[k] == nil then s[k] = v end end,
    obs_data_set_default_string = function(s, k, v) if s[k] == nil then s[k] = v end end,
    obs_data_get_string = function(s, k) return s[k] or "" end,
    obs_data_get_bool = function(s, k) return s[k] or false end,
    obs_video_encoder_create = function() return {} end,
    obs_audio_encoder_create = function() return {} end,
    obs_encoder_set_scaled_size = function() end,
    obs_encoder_set_video = function() end,
    obs_encoder_set_audio = function() end,
    obs_encoder_release = function() end,
    obs_get_video = function() return {} end,
    obs_get_audio = function() return {} end,
    obs_frontend_get_streaming_output = function() return {} end,
    obs_output_get_video_encoder = function() return {} end,
    obs_output_get_audio_encoder = function() return {} end,
    obs_service_create = function() return {} end,
    obs_service_release = function() end,
    obs_output_create = function()
        output = {signals = {}}
        return output
    end,
    obs_output_set_video_encoder = function() end,
    obs_output_set_audio_encoder = function() end,
    obs_output_set_service = function() end,
    obs_output_set_reconnect_settings = function() end,
    obs_output_get_signal_handler = function(o) return o.signals end,
    signal_handler_connect = function(s, name, cb) s[name] = cb end,
    signal_handler_disconnect = function(s, name) s[name] = nil end,
    obs_output_start = function(o)
        starts = starts + 1
        o.signals.start()
        return true
    end,
    obs_output_stop = function(o)
        stops = stops + 1
        o.signals.stop({code = 0})
    end,
    obs_output_release = function() end,
    obs_output_active = function() return false end,
    calldata_int = function(d, key) return d[key] end,
    obs_frontend_add_event_callback = function(cb) event = cb end,
    timer_add = function(cb) timer = cb end,
    timer_remove = function() end,
}

dofile(arg[1])
local settings = {}
script_defaults(settings)
script_load(settings)
timer()
assert(starts == 0)

scene = "RAVE"
event(obslua.OBS_FRONTEND_EVENT_SCENE_CHANGED)
assert(starts == 1 and stops == 0)
scene = "CÂMERA GERAL"
event(obslua.OBS_FRONTEND_EVENT_SCENE_CHANGED)
assert(starts == 1 and stops == 0)
scene = "OUTRA"
event(obslua.OBS_FRONTEND_EVENT_SCENE_CHANGED)
assert(stops == 1)
timer()
assert(starts == 1)

settings.cena_rave = "PALCO"
settings.cena_camera = "GERAL"
script_update(settings)
scene = "RAVE"
event(obslua.OBS_FRONTEND_EVENT_SCENE_CHANGED)
assert(starts == 1)
scene = "PALCO"
event(obslua.OBS_FRONTEND_EVENT_SCENE_CHANGED)
assert(starts == 2)
scene = "GERAL"
event(obslua.OBS_FRONTEND_EVENT_SCENE_CHANGED)
assert(starts == 2 and stops == 1)
settings.enviar_cenas = false
script_update(settings)
timer()
assert(stops == 2)
timer()
scene = "TESTE RAVE"
event(obslua.OBS_FRONTEND_EVENT_SCENE_CHANGED)
assert(starts == 3)
scene = "OUTRA"
streaming = true
event(obslua.OBS_FRONTEND_EVENT_STREAMING_STARTED)
assert(stops == 3)
timer()
assert(starts == 4)
scene = "GERAL"
event(obslua.OBS_FRONTEND_EVENT_SCENE_CHANGED)
assert(starts == 4 and stops == 3)
streaming = false
event(obslua.OBS_FRONTEND_EVENT_STREAMING_STOPPED)
assert(stops == 4)
timer()
assert(starts == 4)
print("Rave scene transmission tests passed")
