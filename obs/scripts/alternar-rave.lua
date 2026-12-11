--[[
Robocode: alterna automaticamente entre a cena da Rave e a CÂMERA GERAL em intervalos aleatórios.

Só alterna enquanto a cena no programa for uma das duas escolhidas (por padrão, "RAVE" e
"CÂMERA GERAL"). Se o operador mudar para outra cena (ex.: "BATALHA", "INTERVALO"), a troca
automática pausa na hora e só volta quando retornar para uma das duas cenas.

Configure em Ferramentas > Scripts > alternar-rave.lua.
]]

obs = obslua

local ativo = true
local cena_rave = "RAVE"
local cena_camera = "CÂMERA GERAL"
local min_seg = 8
local max_seg = 25

local timer_ativo = false

local function encontrar_cena(nome)
    local cenas = obs.obs_frontend_get_scenes()
    if cenas == nil then return nil end
    local alvo = nil
    for _, s in ipairs(cenas) do
        if obs.obs_source_get_name(s) == nome then
            alvo = s
            obs.obs_source_get_ref(alvo)
            break
        end
    end
    obs.source_list_release(cenas)
    return alvo
end

local function cena_atual_nome()
    local s = obs.obs_frontend_get_current_scene()
    if s == nil then return "" end
    local nome = obs.obs_source_get_name(s)
    obs.obs_source_release(s)
    return nome
end

local function parar_timer()
    if timer_ativo then
        obs.timer_remove(ao_disparar)
        timer_ativo = false
    end
end

local function agendar_proximo()
    parar_timer()
    if not ativo then return end

    local atual = cena_atual_nome()
    if atual ~= cena_rave and atual ~= cena_camera then
        return
    end

    local lo = math.max(1, math.min(min_seg, max_seg))
    local hi = math.max(lo, max_seg)
    local delay_ms = math.random(lo * 1000, hi * 1000)
    obs.timer_add(ao_disparar, delay_ms)
    timer_ativo = true
end

function ao_disparar()
    parar_timer()
    if not ativo then return end

    local atual = cena_atual_nome()
    local destino_nome = nil
    if atual == cena_rave then
        destino_nome = cena_camera
    elseif atual == cena_camera then
        destino_nome = cena_rave
    else
        return
    end

    local destino = encontrar_cena(destino_nome)
    if destino ~= nil then
        obs.obs_frontend_set_current_scene(destino)
        obs.obs_source_release(destino)
    else
        obs.script_log(obs.LOG_WARNING, "alternar-rave: cena não encontrada: " .. tostring(destino_nome))
    end

    agendar_proximo()
end

local function ao_evento_frontend(evento)
    if evento == obs.OBS_FRONTEND_EVENT_SCENE_CHANGED
        or evento == obs.OBS_FRONTEND_EVENT_FINISHED_LOADING then
        agendar_proximo()
    end
end

function script_description()
    return "Alterna automaticamente entre a cena da Rave e a CÂMERA GERAL em intervalos aleatórios "
        .. "(pausa sozinho se você mudar para outra cena)."
end

function script_defaults(settings)
    obs.obs_data_set_default_bool(settings, "ativo", true)
    obs.obs_data_set_default_string(settings, "cena_rave", "RAVE")
    obs.obs_data_set_default_string(settings, "cena_camera", "CÂMERA GERAL")
    obs.obs_data_set_default_int(settings, "min_seg", 8)
    obs.obs_data_set_default_int(settings, "max_seg", 25)
end

function script_properties()
    local props = obs.obs_properties_create()
    obs.obs_properties_add_bool(props, "ativo", "Ativar alternância automática")

    local p_rave = obs.obs_properties_add_list(
        props, "cena_rave", "Cena da Rave",
        obs.OBS_COMBO_TYPE_EDITABLE, obs.OBS_COMBO_FORMAT_STRING
    )
    local p_cam = obs.obs_properties_add_list(
        props, "cena_camera", "Cena da Câmera Geral",
        obs.OBS_COMBO_TYPE_EDITABLE, obs.OBS_COMBO_FORMAT_STRING
    )

    local cenas = obs.obs_frontend_get_scenes()
    if cenas ~= nil then
        for _, s in ipairs(cenas) do
            local nome = obs.obs_source_get_name(s)
            obs.obs_property_list_add_string(p_rave, nome, nome)
            obs.obs_property_list_add_string(p_cam, nome, nome)
        end
        obs.source_list_release(cenas)
    end

    obs.obs_properties_add_int(props, "min_seg", "Intervalo mínimo (segundos)", 1, 600, 1)
    obs.obs_properties_add_int(props, "max_seg", "Intervalo máximo (segundos)", 1, 600, 1)
    return props
end

function script_update(settings)
    ativo = obs.obs_data_get_bool(settings, "ativo")
    cena_rave = obs.obs_data_get_string(settings, "cena_rave")
    cena_camera = obs.obs_data_get_string(settings, "cena_camera")
    min_seg = obs.obs_data_get_int(settings, "min_seg")
    max_seg = obs.obs_data_get_int(settings, "max_seg")
    agendar_proximo()
end

function script_load(settings)
    math.randomseed(os.time())
    obs.obs_frontend_add_event_callback(ao_evento_frontend)
    script_update(settings)
end

function script_unload()
    parar_timer()
end
