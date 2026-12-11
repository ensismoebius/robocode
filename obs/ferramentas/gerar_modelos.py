"""Gera os modelos do OBS usados pelos scripts de instalação (obs/instalar/modelos).

Rode no computador Linux depois de mudar as cenas na coleção Robocode:
    ~/.venv/bin/python obs/ferramentas/gerar_modelos.py
"""
import copy, json, sys, uuid
from pathlib import Path

DEST = Path.home() / "Documentos/academico/Etec/projetos/robocode/obs/instalar/modelos"
BASE = json.load(open(Path.home() / ".config/obs-studio/basic/scenes/Sem_nome.json", encoding="utf-8"))
VER = 553648131  # prev_ver that OBS 33 writes (taken from a collection it saved)
CANVAS = "6c69626f-6273-4c00-9d88-c5136d61696e"

def fonte(id_, nome, settings, muted=False, mixers=255):
    return {"prev_ver": VER, "name": nome, "uuid": str(uuid.uuid4()), "id": id_, "versioned_id": id_,
            "settings": settings, "mixers": mixers, "sync": 0, "flags": 0, "volume": 1.0, "balance": 0.5,
            "enabled": True, "muted": muted, "push-to-mute": False, "push-to-mute-delay": 0,
            "push-to-talk": False, "push-to-talk-delay": 0, "hotkeys": {}, "deinterlace_mode": 0,
            "deinterlace_field_order": 0, "monitoring_type": 0, "monitoring_enabled": False, "private_settings": {}}

def item(f, i, pos=(0, 0), caixa=(1280, 720), visivel=True):
    return {"name": f["name"], "source_uuid": f["uuid"], "visible": visivel, "locked": False, "rot": 0.0,
            "scale_ref": {"x": 1280.0, "y": 720.0}, "align": 5, "bounds_type": 2, "bounds_align": 0,
            "bounds_crop": False, "crop_left": 0, "crop_top": 0, "crop_right": 0, "crop_bottom": 0, "id": i,
            "group_item_backup": False, "pos": {"x": float(pos[0]), "y": float(pos[1])},
            "scale": {"x": 1.0, "y": 1.0}, "bounds": {"x": float(caixa[0]), "y": float(caixa[1])},
            "scale_filter": "disable", "blend_method": "default", "blend_type": "normal",
            "show_transition": {"duration": 300}, "hide_transition": {"duration": 300}, "private_settings": {}}

def comentarista():
    # monitor and capture method: chosen by the script after testing them in OBS (conferir-fontes.ps1)
    tela = fonte("monitor_capture", "Tela", {"capture_cursor": True, "method": "__TELA_METODO__",
                                             "monitor_id": "__TELA_ID__"})
    # "__WEBCAM__": the exact device id OBS listed and the script tested (conferir-fontes.ps1)
    cam = fonte("dshow_input", "Câmera", {"video_device_id": "__WEBCAM__", "active": True, "res_type": 0}, muted=True)
    mic = fonte("wasapi_input_capture", "Microfone", {"device_id": "__MIC__"})
    itens = [item(tela, 1), item(cam, 2, caixa=(480, 360)), item(mic, 3)]
    cena = fonte("scene", "Comentarista", {"id_counter": 3, "custom_size": False, "items": itens})
    cena["canvas_uuid"] = CANVAS
    return {"name": "Comentarista", "sources": [cena, tela, cam, mic], "groups": [],
            "scene_order": [{"name": "Comentarista"}], "current_scene": "Comentarista",
            "current_program_scene": "Comentarista", "current_transition": "Esmaecer", "transition_duration": 300,
            "transitions": [], "quick_transitions": BASE["quick_transitions"], "saved_projectors": [],
            "preview_locked": False, "scaling_enabled": False, "scaling_level": 0, "scaling_off_x": 0.0,
            "scaling_off_y": 0.0, "modules": {}, "resolution": {"x": 1280, "y": 720}, "version": BASE["version"]}

def coleção_simples(nome, fontes, itens, largura, altura, extras=None):
    """A one-scene collection (used by the commentator and battle PCs)."""
    for i in itens:
        i["scale_ref"] = {"x": float(largura), "y": float(altura)}
    cena = fonte("scene", nome, {"id_counter": len(itens), "custom_size": False, "items": itens})
    cena["canvas_uuid"] = CANVAS
    d = {"name": nome, "sources": [cena] + fontes, "groups": [],
         "scene_order": [{"name": nome}], "current_scene": nome,
         "current_program_scene": nome, "current_transition": "Esmaecer", "transition_duration": 300,
         "transitions": [], "quick_transitions": BASE["quick_transitions"], "saved_projectors": [],
         "preview_locked": False, "scaling_enabled": False, "scaling_level": 0, "scaling_off_x": 0.0,
         "scaling_off_y": 0.0, "modules": {}, "resolution": {"x": largura, "y": altura}, "version": BASE["version"]}
    d.update(extras or {})
    return d

def comentarista_linux():
    # Same layout as the Windows one: whole screen (PipeWire asks which screen the first time),
    # webcam in the top-left corner, microphone. "__WEBCAM__" = /dev/videoN, "__MIC__" = PulseAudio source
    tela = fonte("pipewire-screen-capture-source", "Tela", {"ShowCursor": True})
    cam = fonte("v4l2_input", "Câmera", {"device_id": "__WEBCAM__"}, muted=True)
    mic = fonte("pulse_input_capture", "Microfone", {"device_id": "__MIC__"})
    itens = [item(tela, 1), item(cam, 2, caixa=(480, 360)), item(mic, 3)]
    return coleção_simples("Comentarista", [tela, cam, mic], itens, 1280, 720)

def batalhas_windows():
    # Battle PC on Windows: the whole screen plus the computer sound, 1920x1080
    tela = fonte("monitor_capture", "Tela das batalhas", {"capture_cursor": False, "method": "__TELA_METODO__",
                                                           "monitor_id": "__TELA_ID__"})
    som = fonte("wasapi_output_capture", "Som do computador", {"device_id": "default"})
    itens = [item(tela, 1, caixa=(1920, 1080)), item(som, 2, caixa=(1920, 1080))]
    return coleção_simples("Batalhas", [tela, som], itens, 1920, 1080)

def central_linux(d):
    """The Windows central collection with the two local devices swapped for their Linux kinds."""
    d = copy.deepcopy(d)
    n = {s["name"]: s for s in d["sources"]}
    n["CAM geral"].update(id="v4l2_input", versioned_id="v4l2_input", settings={"device_id": "__WEBCAM__"})
    d["AuxAudioDevice1"].update(id="pulse_input_capture", versioned_id="pulse_input_capture",
                                settings={"device_id": "__MESA__"})
    texto = json.dumps(d, ensure_ascii=False)
    assert "dshow" not in texto and "wasapi" not in texto, "sobrou coisa do Windows"
    return d

def trocar_textos(o, de, para):
    if isinstance(o, dict): return {k: trocar_textos(v, de, para) for k, v in o.items()}
    if isinstance(o, list): return [trocar_textos(v, de, para) for v in o]
    return o.replace(de, para) if isinstance(o, str) else o

FILTROS_VOZ = [
    ("Compressor (entrevista)", "compressor_filter",
     {"ratio": 4.0, "threshold": -20.0, "attack_time": 6, "release_time": 100, "output_gain": 3.0, "sidechain_source": "none"}),
    ("Limitador", "limiter_filter", {"threshold": -3.0, "release_time": 60}),
]

def central():
    """Robocode collection of this Linux PC, adapted to the Windows central computer."""
    d = json.load(open(Path.home() / ".config/obs-studio/basic/scenes/Robocode.json", encoding="utf-8"))
    d = trocar_textos(d, "file:///home/ensismoebius/obs", "__OBS_URL__")
    d = trocar_textos(d, "/home/ensismoebius/obs", "__OBS_DIR__")
    n = {s["name"]: s for s in d["sources"]}

    # Battle screen: now it arrives from the Linux PC over SRT, with the game sound inside
    tela = n["Tela do campeonato"]
    modelo = n["CAM coment1"]
    for k in ("id", "versioned_id", "mixers", "volume", "muted", "monitoring_type"):
        tela[k] = modelo[k]
    tela["name"] = "CAM batalha"
    tela["settings"] = dict(modelo["settings"], input="rtsp://127.0.0.1:8554/batalha")
    tela["filters"] = []
    for s in d["sources"]:
        for it in s["settings"].get("items", []):
            if it["name"] == "Tela do campeonato": it["name"] = "CAM batalha"
    audio = n["ÁUDIO VOZES"]["settings"]
    novo = copy.deepcopy(next(i for i in audio["items"] if i["name"] == "CAM coment1"))
    audio["id_counter"] += 1
    novo.update(name="CAM batalha", source_uuid=tela["uuid"], id=audio["id_counter"])
    audio["items"].append(novo)

    # Cameras read from MediaMTX over TCP: on the same PC it costs nothing, and over UDP a busy PC drops
    # packets (smeared picture, clicks in the sound)
    for s in d["sources"]:
        if s["id"] == "ffmpeg_source" and str(s["settings"].get("input", "")).startswith("rtsp://"):
            s["settings"]["ffmpeg_options"] = "rtsp_transport=tcp"
            # Reconnect: phones every 5 s (offline phones were retried every second). The computers
            # (OBS sending SRT) every 1 s: with 5 s, their image and sound came in slow motion.
            # The install scripts fill the placeholders below from the machine's CPU/RAM/GPU
            # (modo econômico vs completo).
            s["settings"]["reconnect_delay_sec"] = 1 if s["name"] in ("CAM batalha", "CAM coment1", "CAM coment2") else 5
            s["settings"]["hw_decode"] = "__HW_DECODE__"
            s["settings"]["close_when_inactive"] = "__FECHAR_RARAS__" if s["name"] in ("CAM plateia", "CAM cel2") else False

    # Stingers: preload keeps every decoded 1080p60 RGBA frame in RAM (hundreds of MB each)
    for t in d.get("transitions", []):
        if t["id"] == "obs_stinger_transition": t["settings"]["preload"] = "__PRELOAD__"

    # General camera: USB webcam plugged into the central PC
    cam = n["CAM geral"]
    cam.update(id="dshow_input", versioned_id="dshow_input", muted=True,
               settings={"video_device_id": "__WEBCAM__", "active": True, "res_type": 0})

    # Game sound now comes inside CAM batalha; the sound desk (band) is a Windows input
    d.pop("DesktopAudioDevice1", None)
    mesa = d["AuxAudioDevice1"]
    mesa.update(id="wasapi_input_capture", versioned_id="wasapi_input_capture", settings={"device_id": "__MESA__"})

    # Presenter's voice (interviews): compressor evens out the presenter close to the mic and the team member
    # further away; limiter stops shouts from distorting. Measured in OBS with a 1 kHz tone:
    # -30 dBFS -> -27, -12 -> -14.4, -0.2 -> -11.4
    filtros = n["CAM apresentador"].setdefault("filters", [])
    for nome, tipo, cfg in FILTROS_VOZ:
        if not any(f["name"] == nome for f in filtros):
            filtros.append({"name": nome, "id": tipo, "versioned_id": tipo, "enabled": True, "settings": cfg})

    # ENTREVISTA (presenter's phone full screen): right after VOZ DA PLATEIA in the list, key F12
    assert "ENTREVISTA" in n, "crie a cena ENTREVISTA no OBS deste computador antes"
    n["ENTREVISTA"].setdefault("hotkeys", {})["OBSBasic.SelectScene"] = [{"key": "OBS_KEY_F12"}]
    ordem = [c for c in d["scene_order"] if c["name"] != "ENTREVISTA"]
    pos = next(i for i, c in enumerate(ordem) if c["name"] == "VOZ DA PLATEIA") + 1
    d["scene_order"] = ordem[:pos] + [{"name": "ENTREVISTA"}] + ordem[pos:]

    d.update(current_scene="ABERTURA", current_program_scene="ABERTURA", current_transition="PIXEL",
             saved_projectors=[], modules={})
    texto = json.dumps(d, ensure_ascii=False)
    assert "/home/" not in texto and "pipewire" not in texto and "pulse_" not in texto and "v4l2" not in texto, "sobrou coisa do Linux"
    return d

if __name__ == "__main__":
    c = central()
    for nome, d in [("central.json", c), ("central-linux.json", central_linux(c)),
                    ("comentarista.json", comentarista()), ("comentarista-linux.json", comentarista_linux()),
                    ("batalhas.json", batalhas_windows())]:
        (DEST / nome).write_text(json.dumps(d, ensure_ascii=False, indent=4), encoding="utf-8")
        print("ok", DEST / nome)
