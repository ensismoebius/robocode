#!/usr/bin/env bash
# Prepara o computador Linux que roda as BATALHAS (o programa do campeonato).
# Ele só envia a tela e o som do programa para o computador central, por SRT.
#
# Uso:
#   ./batalhas-linux.sh                          # envia para 192.168.68.10
#   ./batalhas-linux.sh --servidor 192.168.68.20 --taxa 6000
#   ./batalhas-linux.sh --latencia 200           # comentaristas no cabo (comentarista.ps1 -LatenciaMs 200)
#
# O que faz:
#   1. instala o OBS Studio, se faltar (pacman ou apt);
#   2. pergunta o IP do computador central (Enter = 192.168.68.10; ou --servidor);
#   3. cria no OBS o perfil e a coleção "Batalhas" (não mexe nos outros perfis):
#      captura da tela + som do computador, 1920x1080 a 30 fps, envio SRT para o central;
#   4. usa a placa de vídeo para codificar (VAAPI) quando ela aceita H.264; senão, x264;
#   5. abre o OBS por alguns segundos e testa a tela e o som (toca um tom curto) (conferir-fontes.py);
#   6. cria o atalho "Robocode · Transmitir batalhas" no menu de aplicativos.
set -euo pipefail

SERVIDOR="192.168.68.10"
PORTA=8890
NOME="batalha"
TAXA=8000
LATENCIA_MS=600   # a mesma dos comentaristas: a voz deles bate com a imagem da batalha
SERVIDOR_DADO=0

while [ $# -gt 0 ]; do
	case "$1" in
		--servidor) SERVIDOR="$2"; SERVIDOR_DADO=1; shift 2 ;;
		--porta) PORTA="$2"; shift 2 ;;
		--nome) NOME="$2"; shift 2 ;;
		--taxa) TAXA="$2"; shift 2 ;;
		--latencia) LATENCIA_MS="$2"; shift 2 ;;
		-h|--help) sed -n '2,17p' "$0"; exit 0 ;;
		*) echo "Opção desconhecida: $1 (use --help)"; exit 1 ;;
	esac
done

AQUI=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=comum-linux.sh
. "$AQUI/comum-linux.sh"     # passo, ok, aviso, CFG, CARIMBO, perguntar_servidor, conferir_fontes...
PERFIL="Batalhas"
COLECAO="Batalhas"
novo_uuid() { cat /proc/sys/kernel/random/uuid; }

echo "=== Robocode · preparar o computador das BATALHAS ==="
[ "$SERVIDOR_DADO" = 1 ] || perguntar_servidor
echo "Vai enviar a tela e o som para srt://$SERVIDOR:$PORTA (nome '$NOME')."

passo "OBS Studio"
if command -v obs >/dev/null 2>&1; then
	ok "já instalado ($(obs --version 2>/dev/null | head -1))"
elif command -v pacman >/dev/null 2>&1; then
	sudo pacman -S --needed --noconfirm obs-studio && ok "instalado (pacman)"
elif command -v apt-get >/dev/null 2>&1; then
	sudo add-apt-repository -y ppa:obsproject/obs-studio && sudo apt-get update && sudo apt-get install -y obs-studio && ok "instalado (apt)"
else
	echo "Instale o OBS Studio pelo gerenciador de pacotes da sua distribuição e rode de novo."; exit 1
fi

if pgrep -x obs >/dev/null; then
	echo; echo "O OBS está aberto. Feche o OBS e rode este script de novo."; exit 1
fi

passo "Codificador de vídeo"
CODIFICADOR="x264"
DISPOSITIVO=""
for d in /dev/dri/renderD*; do
	[ -e "$d" ] || continue
	if command -v vainfo >/dev/null 2>&1 && grep -qE "VAProfileH264(Main|High|ConstrainedBaseline).*VAEntrypointEncSlice" <<<"$(vainfo --display drm --device "$d" 2>/dev/null || true)"; then
		CODIFICADOR="vaapi"; DISPOSITIVO="$d"; break
	fi
done
if [ "$CODIFICADOR" = vaapi ]; then
	ok "placa de vídeo (VAAPI, $DISPOSITIVO)"
else
	aviso "VAAPI indisponível (instale 'libva-utils' para o teste). Vou usar x264, que pesa mais no processador."
fi

passo "Perfil '$PERFIL'"
DIR_PERFIL="$CFG/basic/profiles/$PERFIL"
ARQ_COLECAO="$CFG/basic/scenes/$COLECAO.json"
# A cópia fica FORA de basic/profiles: lá dentro, o OBS acharia dois perfis "Batalhas" e poderia abrir o antigo
COPIA="$CFG/backups-robocode/$CARIMBO"
if [ -d "$DIR_PERFIL" ]; then mkdir -p "$COPIA/profiles" && cp -R "$DIR_PERFIL" "$COPIA/profiles/" && ok "perfil antigo guardado em $COPIA"; fi
if [ -f "$ARQ_COLECAO" ]; then mkdir -p "$COPIA/scenes" && cp "$ARQ_COLECAO" "$COPIA/scenes/" && ok "coleção antiga guardada em $COPIA"; fi
mkdir -p "$DIR_PERFIL" "$CFG/basic/scenes"

if [ "$CODIFICADOR" = vaapi ]; then
	SAIDA="[Output]
Mode=Advanced
Reconnect=true
RetryDelay=2
MaxRetries=999

[AdvOut]
Encoder=ffmpeg_vaapi_tex
ApplyServiceSettings=false
TrackIndex=1
AudioEncoder=ffmpeg_aac
Track1Bitrate=96"
	cat > "$DIR_PERFIL/streamEncoder.json" <<-EOF
	{"rate_control":"CBR","bitrate":$TAXA,"keyint_sec":1,"bf":0,"vaapi_device":"$DISPOSITIVO"}
	EOF
else
	SAIDA="[Output]
Mode=Simple
Reconnect=true
RetryDelay=2
MaxRetries=999

[SimpleOutput]
StreamEncoder=x264
VBitrate=$TAXA
ABitrate=96
UseAdvanced=true
Preset=veryfast
x264Settings=tune=zerolatency
StreamAudioEncoder=aac"
	rm -f "$DIR_PERFIL/streamEncoder.json"
fi

cat > "$DIR_PERFIL/basic.ini" <<EOF
[General]
Name=$PERFIL

[Video]
BaseCX=1920
BaseCY=1080
OutputCX=1920
OutputCY=1080
FPSType=0
FPSCommon=30
ScaleType=bicubic

[Audio]
SampleRate=48000
ChannelSetup=Mono

$SAIDA
EOF
URL="srt://$SERVIDOR:$PORTA?streamid=publish:$NOME&latency=$((LATENCIA_MS * 1000))&pkt_size=1316"
printf '{"type":"rtmp_custom","settings":{"server":"%s","key":"","use_auth":false,"bwtest":false}}\n' "$URL" > "$DIR_PERFIL/service.json"
ok "1920x1080 a 30 fps, $TAXA kbps, envio para $URL"

passo "Coleção '$COLECAO' (tela + som do computador)"
U_CENA=$(novo_uuid); U_TELA=$(novo_uuid); U_SOM=$(novo_uuid)
cat > "$ARQ_COLECAO" <<EOF
{
    "name": "$COLECAO",
    "current_scene": "BATALHAS",
    "current_program_scene": "BATALHAS",
    "scene_order": [{"name": "BATALHAS"}],
    "groups": [],
    "transitions": [],
    "current_transition": "Esmaecer",
    "transition_duration": 300,
    "quick_transitions": [],
    "saved_projectors": [],
    "preview_locked": false,
    "scaling_enabled": false,
    "scaling_level": 0,
    "scaling_off_x": 0.0,
    "scaling_off_y": 0.0,
    "modules": {},
    "resolution": {"x": 1920, "y": 1080},
    "version": 2,
    "DesktopAudioDevice1": {
        "prev_ver": 553648131, "name": "Som do computador", "uuid": "$U_SOM",
        "id": "pulse_output_capture", "versioned_id": "pulse_output_capture",
        "settings": {"device_id": "default"},
        "mixers": 255, "sync": 0, "flags": 0, "volume": 1.0, "balance": 0.5, "enabled": true, "muted": false,
        "push-to-mute": false, "push-to-mute-delay": 0, "push-to-talk": false, "push-to-talk-delay": 0,
        "hotkeys": {}, "deinterlace_mode": 0, "deinterlace_field_order": 0, "monitoring_type": 0,
        "monitoring_enabled": false, "private_settings": {}
    },
    "sources": [
        {
            "prev_ver": 553648131, "name": "BATALHAS", "uuid": "$U_CENA", "id": "scene", "versioned_id": "scene",
            "canvas_uuid": "6c69626f-6273-4c00-9d88-c5136d61696e",
            "settings": {"id_counter": 1, "custom_size": false, "items": [
                {"name": "Tela das batalhas", "source_uuid": "$U_TELA", "visible": true, "locked": false, "rot": 0.0,
                 "scale_ref": {"x": 1920.0, "y": 1080.0}, "align": 5, "bounds_type": 2, "bounds_align": 0,
                 "bounds_crop": false, "crop_left": 0, "crop_top": 0, "crop_right": 0, "crop_bottom": 0, "id": 1,
                 "group_item_backup": false, "pos": {"x": 0.0, "y": 0.0}, "scale": {"x": 1.0, "y": 1.0},
                 "bounds": {"x": 1920.0, "y": 1080.0}, "scale_filter": "disable", "blend_method": "default",
                 "blend_type": "normal", "show_transition": {"duration": 300}, "hide_transition": {"duration": 300},
                 "private_settings": {}}
            ]},
            "mixers": 0, "sync": 0, "flags": 0, "volume": 1.0, "balance": 0.5, "enabled": true, "muted": false,
            "push-to-mute": false, "push-to-mute-delay": 0, "push-to-talk": false, "push-to-talk-delay": 0,
            "hotkeys": {}, "deinterlace_mode": 0, "deinterlace_field_order": 0, "monitoring_type": 0,
            "monitoring_enabled": false, "private_settings": {}
        },
        {
            "prev_ver": 553648131, "name": "Tela das batalhas", "uuid": "$U_TELA",
            "id": "pipewire-screen-capture-source", "versioned_id": "pipewire-screen-capture-source",
            "settings": {"ShowCursor": false},
            "mixers": 0, "sync": 0, "flags": 0, "volume": 1.0, "balance": 0.5, "enabled": true, "muted": false,
            "push-to-mute": false, "push-to-mute-delay": 0, "push-to-talk": false, "push-to-talk-delay": 0,
            "hotkeys": {}, "deinterlace_mode": 0, "deinterlace_field_order": 0, "monitoring_type": 0,
            "monitoring_enabled": false, "private_settings": {}
        }
    ]
}
EOF
ok "tela inteira e som do computador"

# OBS recém-instalado: pula o assistente da primeira vez
if [ ! -f "$CFG/user.ini" ] && [ ! -f "$CFG/global.ini" ]; then
	printf '[General]\nFirstRun=true\n' > "$CFG/user.ini"
fi

passo "Conferindo a tela e o som do computador no OBS"
echo "    O OBS vai abrir sozinho por alguns segundos e um tom curto vai tocar nas caixas de som."
TUDO_OK=1
conferir_fontes "$PERFIL" "$COLECAO" "" \
	'[{"nome":"Tela das batalhas","tipo":"tela"},{"nome":"Som do computador","tipo":"som-pc"}]' || TUDO_OK=0

passo "Caminho até o central"
testar_central "$SERVIDOR"

passo "Atalho no menu de aplicativos"
mkdir -p "$HOME/.local/share/applications"
cat > "$HOME/.local/share/applications/robocode-batalhas.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Robocode · Transmitir batalhas
Comment=Abre o OBS no perfil Batalhas e já envia a tela para o computador central
Exec=obs --profile "$PERFIL" --collection "$COLECAO" --startstreaming --disable-updater
Icon=com.obsproject.Studio
Terminal=false
Categories=AudioVideo;
EOF
ok "'Robocode · Transmitir batalhas' (abre o OBS e já transmite)"

if grep -qE "dev wl" <<<"$(ip route get "$SERVIDOR" 2>/dev/null || true)"; then
	aviso "Este computador chega ao central pelo Wi-Fi. Para a tela das batalhas, use cabo de rede: são $TAXA kbps sem parar."
fi
if pgrep -x mediamtx >/dev/null; then
	aviso "O MediaMTX está aberto aqui. Agora ele roda no computador central: pode fechar este."
fi

echo
if [ "$TUDO_OK" = 1 ]; then printf '\033[36m=== Pronto! Tela e som conferidos. ===\033[0m\n'
else
	printf '\033[31m=== Instalado, mas algo acima ficou em vermelho (XX) ou não foi conferido. ===\033[0m\n'
	echo "Resolva o que a linha diz e rode o instalador de novo: ele testa tudo outra vez."
fi
echo "Abra 'Robocode · Transmitir batalhas' no menu."
echo "No computador central, a câmera '$NOME' aparece na cena CAMPEONATO."
