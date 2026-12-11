--[[
Robocode: manda o som do programa para o Raspberry Pi da Rave (raspberry/rave.py).

Enquanto o OBS transmite, este script abre uma segunda saída RTMP para
rtmp://<IP do Pi>:1935/live (chave "rave"). Ela usa os MESMOS codificadores da transmissão
(nenhum processamento a mais no central). O Pi descarta o vídeo e analisa só o áudio.

O Pi não consegue chamar o central (redes diferentes), então é o central que empurra. Se o Pi
estiver desligado ou reiniciando, o script tenta de novo a cada 5 s: pode ligar o Pi a qualquer
hora. A transmissão do YouTube nunca é afetada.

Sem transmitir, o script também envia o áudio enquanto TESTE RAVE ou uma das duas cenas
configuráveis estiver no programa. Usa codificadores próprios e leves (640x360).

Configure em Ferramentas > Scripts > rave-raspberry.lua (o instalador do central já deixa pronto).
]]

obs = obslua

local PORTA, CHAVE, INTERVALO_MS = 1935, "rave", 5000
local CENA_TESTE = "TESTE RAVE"

local ip = ""
local ligado = true
local enviar_cenas = true
local cena_rave, cena_camera = "RAVE", "CÂMERA GERAL"
local saida, servico, sinais = nil, nil, nil
local estado = "parado"     -- parado | tentando (conectando) | enviando
local descartar = false     -- IP mudou ou foi desligado: refazer a saída
local modo = nil            -- "transmissao" (codificadores do YouTube) | "teste" (sem transmissão)
local cena_de_envio = ""
local venc_teste, aenc_teste = nil, nil
local ultimo_aviso = ""

local function log(t)
    if t ~= ultimo_aviso then
        obs.script_log(obs.LOG_INFO, t)
        ultimo_aviso = t
    end
end

local function cena_no_programa()
    local cena = obs.obs_frontend_get_current_scene()
    if cena == nil then return "" end
    local nome = obs.obs_source_get_name(cena)
    obs.obs_source_release(cena)
    return nome
end

local function ao_comecar(_)
    estado = "enviando"
    log("Rave: mandando o som para " .. ip .. (modo == "teste" and " (teste: cena " .. cena_de_envio .. ")" or ""))
end
local function ao_parar(cd)
    local codigo = obs.calldata_int(cd, "code")
    estado = "parado"
    if codigo ~= 0 then log("Rave: o Raspberry Pi " .. ip .. " não respondeu (código " .. codigo .. "); tento de novo a cada 5 s") end
end

local function desligar_sinais()
    if sinais ~= nil then
        obs.signal_handler_disconnect(sinais, "start", ao_comecar)
        obs.signal_handler_disconnect(sinais, "stop", ao_parar)
        sinais = nil
    end
end

-- Só com a saída parada: soltar uma saída que ainda está conectando (Pi desligado) faria o OBS
-- esperar o fim da tentativa, até ~20 s com a janela travada.
local function soltar()
    desligar_sinais()
    if saida ~= nil then obs.obs_output_release(saida); saida = nil end
    if servico ~= nil then obs.obs_service_release(servico); servico = nil end
    estado = "parado"
end

-- Transmitindo: sempre a saída da transmissão. Sem transmitir: cena de teste ou cenas selecionadas.
local function modo_desejado()
    if obs.obs_frontend_streaming_active() then return "transmissao" end
    local cena = cena_no_programa()
    if cena == CENA_TESTE or (enviar_cenas and cena ~= "" and
        (cena == cena_rave or cena == cena_camera)) then return "teste" end
    return nil
end

-- Codificadores do teste: leves (o Pi descarta o vídeo), quadro-chave a cada 1 s para começar logo
local function codificadores_teste()
    if venc_teste == nil then
        local v = obs.obs_data_create()
        obs.obs_data_set_string(v, "rate_control", "CBR")
        obs.obs_data_set_int(v, "bitrate", 800)
        obs.obs_data_set_string(v, "preset", "ultrafast")
        obs.obs_data_set_int(v, "keyint_sec", 1)
        venc_teste = obs.obs_video_encoder_create("obs_x264", "rave-teste-video", v, nil)
        obs.obs_data_release(v)
        obs.obs_encoder_set_scaled_size(venc_teste, 640, 360)
        obs.obs_encoder_set_video(venc_teste, obs.obs_get_video())
    end
    if aenc_teste == nil then
        local a = obs.obs_data_create()
        obs.obs_data_set_int(a, "bitrate", 96)
        aenc_teste = obs.obs_audio_encoder_create("ffmpeg_aac", "rave-teste-audio", a, 0, nil)
        obs.obs_data_release(a)
        obs.obs_encoder_set_audio(aenc_teste, obs.obs_get_audio())
    end
    return venc_teste, aenc_teste
end

local function iniciar(desejado)
    local venc, aenc
    if desejado == "teste" then
        venc, aenc = codificadores_teste()
    else
        local principal = obs.obs_frontend_get_streaming_output()
        if principal == nil then return end
        venc = obs.obs_output_get_video_encoder(principal)
        aenc = obs.obs_output_get_audio_encoder(principal, 0)
        obs.obs_output_release(principal)
    end
    if venc == nil or aenc == nil then return end
    modo = desejado
    cena_de_envio = desejado == "teste" and cena_no_programa() or ""

    local cfg = obs.obs_data_create()
    obs.obs_data_set_string(cfg, "server", "rtmp://" .. ip .. ":" .. PORTA .. "/live")
    obs.obs_data_set_string(cfg, "key", CHAVE)
    servico = obs.obs_service_create("rtmp_custom", "rave-raspberry-servico", cfg, nil)
    obs.obs_data_release(cfg)

    saida = obs.obs_output_create("rtmp_output", "rave-raspberry", nil, nil)
    obs.obs_output_set_video_encoder(saida, venc)
    obs.obs_output_set_audio_encoder(saida, aenc, 0)
    obs.obs_output_set_service(saida, servico)
    obs.obs_output_set_reconnect_settings(saida, 20, 3)   -- quedas curtas: o próprio OBS reconecta
    sinais = obs.obs_output_get_signal_handler(saida)
    obs.signal_handler_connect(sinais, "start", ao_comecar)
    obs.signal_handler_connect(sinais, "stop", ao_parar)
    descartar = false
    estado = "tentando"
    if not obs.obs_output_start(saida) then estado = "parado" end
end

-- A cada 5 s (e quando a transmissão ou a cena muda): arruma a saída para o Pi sem nunca travar o OBS.
local function vigiar()
    local desejado = modo_desejado()
    if saida ~= nil then
        if estado == "parado" then
            soltar()
        elseif estado == "enviando" and (descartar or desejado ~= modo) then
            obs.obs_output_stop(saida)      -- assíncrono; o sinal "stop" marca "parado" e a próxima volta solta
            if desejado ~= modo and desejado == nil then log("Rave: parei de mandar o som (sem transmissão nem cena selecionada)") end
        end                                 -- "tentando": espera a tentativa acabar
    end
    if saida == nil and desejado ~= nil and ligado and ip ~= "" then iniciar(desejado) end
end

local function evento(e)
    if e == obs.OBS_FRONTEND_EVENT_STREAMING_STARTED or e == obs.OBS_FRONTEND_EVENT_STREAMING_STOPPED
        or e == obs.OBS_FRONTEND_EVENT_SCENE_CHANGED then
        vigiar()
    end
end

function script_description()
    return "<b>Robocode Rave</b><br>Enquanto transmite, manda o som do programa para o Raspberry Pi " ..
        "(rtmp://IP:1935/live, chave rave). Usa os codificadores da transmissão; tenta de novo a cada 5 s " ..
        "se o Pi estiver desligado. Não afeta o YouTube.<br>Sem transmitir, envia o som nas cenas " ..
        "configuradas e em " .. CENA_TESTE .. "."
end

function script_properties()
    local p = obs.obs_properties_create()
    obs.obs_properties_add_bool(p, "ligado", "Mandar o som para o Raspberry Pi")
    obs.obs_properties_add_text(p, "ip", "IP do Raspberry Pi", obs.OBS_TEXT_DEFAULT)
    obs.obs_properties_add_bool(p, "enviar_cenas", "Enviar sem transmissão nas cenas selecionadas")
    obs.obs_properties_add_text(p, "cena_rave", "Cena da Rave", obs.OBS_TEXT_DEFAULT)
    obs.obs_properties_add_text(p, "cena_camera", "Cena da câmera geral", obs.OBS_TEXT_DEFAULT)
    return p
end

function script_defaults(s)
    obs.obs_data_set_default_bool(s, "ligado", true)
    obs.obs_data_set_default_string(s, "ip", "192.168.0.8")
    obs.obs_data_set_default_bool(s, "enviar_cenas", true)
    obs.obs_data_set_default_string(s, "cena_rave", "RAVE")
    obs.obs_data_set_default_string(s, "cena_camera", "CÂMERA GERAL")
end

function script_update(s)
    local novo_ip = string.gsub(obs.obs_data_get_string(s, "ip"), "%s", "")
    local novo_ligado = obs.obs_data_get_bool(s, "ligado")
    enviar_cenas = obs.obs_data_get_bool(s, "enviar_cenas")
    cena_rave = obs.obs_data_get_string(s, "cena_rave")
    cena_camera = obs.obs_data_get_string(s, "cena_camera")
    if novo_ip ~= ip or novo_ligado ~= ligado then
        ip, ligado = novo_ip, novo_ligado
        descartar = true    -- o vigia refaz a saída com o endereço novo
    end
end

function script_load(s)
    script_update(s)
    obs.obs_frontend_add_event_callback(evento)
    obs.timer_add(vigiar, INTERVALO_MS)
end

function script_unload()
    obs.timer_remove(vigiar)
    desligar_sinais()       -- depois daqui o Lua do script deixa de existir
    if saida ~= nil and estado ~= "tentando" then
        if obs.obs_output_active(saida) then obs.obs_output_stop(saida) end
        soltar()
    end
    if venc_teste ~= nil then obs.obs_encoder_release(venc_teste); venc_teste = nil end
    if aenc_teste ~= nil then obs.obs_encoder_release(aenc_teste); aenc_teste = nil end
end
