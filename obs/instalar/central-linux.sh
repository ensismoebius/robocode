#!/usr/bin/env bash
# Prepara um computador CENTRAL com Linux: o que junta tudo e transmite para o YouTube.
# Faz o mesmo que central.ps1 faz no Windows.
#
# Uso (de dentro da pasta obs/instalar):
#   ./central-linux.sh
#   ./central-linux.sh --webcam /dev/video2 --mesa alsa_input.usb-Behringer...
#   ./central-linux.sh --taxa 1800            # internet ainda mais fraca
#   ./central-linux.sh --sem-sistema          # não instala pacotes nem mexe no firewall (sem sudo)
#   ./central-linux.sh --rave 192.168.0.8     # IP do Raspberry Pi da Rave sem perguntar ("nao" = sem Rave)
#
# O que faz:
#   1. instala o OBS Studio e o MediaMTX (este em ~/.local/share/robocode/mediamtx, se o sistema não tiver);
#   2. libera no firewall (ufw ou firewalld, se ativo) o SRT (8890/udp) e o controle remoto (4455/tcp);
#   3. copia a pasta "obs" (telas, fontes e transições) para ~/obs;
#   4. cria no OBS o perfil e a coleção "Robocode", com todas as cenas do campeonato;
#   5. cria os atalhos "Robocode · MediaMTX" (também abre sozinho ao entrar no sistema) e
#      "Robocode · OBS central" (impede o computador de dormir enquanto o OBS está aberto);
#   6. acha o Raspberry Pi da Rave na rede (ou pergunta o IP): enquanto transmite, ou com a cena
#      TESTE RAVE no ar, o OBS manda o som para ele (script obs/scripts/rave-raspberry.lua). O atalho
#      do OBS procura o Pi de novo a cada vez que abre e corrige o IP se a rede mudou.
# A chave do YouTube NÃO é tocada: cole no OBS (Configurações > Transmissão).
set -euo pipefail

WEBCAM=""
MESA="default"
TAXA=2500
SEM_SISTEMA=0
RAVE=""
while [ $# -gt 0 ]; do
	case "$1" in
		--webcam) WEBCAM="$2"; shift 2 ;;
		--mesa) MESA="$2"; shift 2 ;;
		--taxa) TAXA="$2"; shift 2 ;;
		--sem-sistema) SEM_SISTEMA=1; shift ;;
		--rave) RAVE="$2"; shift 2 ;;
		-h|--help) sed -n '2,22p' "$0"; exit 0 ;;
		*) echo "Opção desconhecida: $1 (use --help)"; exit 1 ;;
	esac
done

AQUI=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=comum-linux.sh
. "$AQUI/comum-linux.sh"
. "$AQUI/plugin-rave-linux.sh"
ORIGEM=$(dirname "$AQUI")          # a pasta "obs"
DESTINO="$HOME/obs"
PERFIL="Robocode"
COLECAO="Robocode"
MTX_DIR="$HOME/.local/share/robocode/mediamtx"

[ -f "$ORIGEM/overlays/tema.css" ] || erro "Rode este script de dentro da pasta obs (obs/instalar/central-linux.sh)."

printf '\033[36m=== Robocode · preparar o computador CENTRAL (Linux) ===\033[0m\n'

passo "OBS Studio"
instalar_obs
exigir_obs_fechado

passo "MediaMTX"
MTX_BIN=""; MTX_YML=""; MTX_SERVICO=0
if command -v mediamtx >/dev/null 2>&1; then
	MTX_BIN=$(command -v mediamtx)
	[ -f /etc/mediamtx/mediamtx.yml ] && MTX_YML=/etc/mediamtx/mediamtx.yml
	systemctl is-active --quiet mediamtx 2>/dev/null && MTX_SERVICO=1
	ok "já instalado no sistema ($MTX_BIN)"
elif [ -x "$MTX_DIR/mediamtx" ]; then
	MTX_BIN="$MTX_DIR/mediamtx"; MTX_YML="$MTX_DIR/mediamtx.yml"
	ok "já instalado em $MTX_DIR"
else
	case "$(uname -m)" in
		x86_64) ARQ="linux_amd64" ;; aarch64) ARQ="linux_arm64" ;; armv7l) ARQ="linux_armv7" ;;
		*) erro "Processador $(uname -m) sem MediaMTX pronto. Instale à mão: github.com/bluenviron/mediamtx" ;;
	esac
	echo "    Procurando a versão mais nova do MediaMTX no GitHub..."
	URL_MTX=$(curl -fsSL -H "User-Agent: robocode-instalador" https://api.github.com/repos/bluenviron/mediamtx/releases/latest |
		grep -o "\"browser_download_url\": *\"[^\"]*_${ARQ}\.tar\.gz\"" | head -1 | sed 's/.*"\(https[^"]*\)"/\1/')
	[ -n "$URL_MTX" ] || erro "Não encontrei o MediaMTX para $ARQ na página de versões do GitHub."
	echo "    Baixando $(basename "$URL_MTX")..."
	mkdir -p "$MTX_DIR"
	curl -fL --progress-bar "$URL_MTX" | tar -xz -C "$MTX_DIR"
	[ -x "$MTX_DIR/mediamtx" ] || erro "O MediaMTX não foi extraído em $MTX_DIR."
	MTX_BIN="$MTX_DIR/mediamtx"; MTX_YML="$MTX_DIR/mediamtx.yml"
	ok "instalado em $MTX_DIR"
fi

passo "Firewall"
if [ "$SEM_SISTEMA" = 1 ]; then
	aviso "pulado (--sem-sistema). Libere à mão 8890/udp (câmeras) e 4455/tcp (OBS Blade), se houver firewall."
elif command -v ufw >/dev/null 2>&1 && grep -q "Status: active" <<<"$(sudo ufw status 2>/dev/null)"; then
	sudo ufw allow 8890/udp comment "Robocode - cameras (SRT)"
	sudo ufw allow 4455/tcp comment "Robocode - OBS controle remoto"
	ok "ufw: liberados 8890/udp (câmeras) e 4455/tcp (controle remoto)"
elif command -v firewall-cmd >/dev/null 2>&1 && sudo firewall-cmd --state >/dev/null 2>&1; then
	sudo firewall-cmd --permanent --add-port=8890/udp --add-port=4455/tcp && sudo firewall-cmd --reload
	ok "firewalld: liberados 8890/udp (câmeras) e 4455/tcp (controle remoto)"
else
	ok "nenhum firewall ativo: nada a liberar"
fi

passo "Copiando a pasta 'obs' (telas, fontes, transições)"
if [ "$(readlink -f "$ORIGEM")" != "$(readlink -f "$DESTINO" 2>/dev/null || echo -)" ]; then
	mkdir -p "$DESTINO"
	cp -R "$ORIGEM/." "$DESTINO/"
	ok "copiada para $DESTINO"
else
	ok "já está em $DESTINO"
fi

passo "Compilando e instalando o plugin da Rave"
instalar_plugin_rave

passo "Webcam (câmera geral) e mesa de som"
[ -n "$WEBCAM" ] || WEBCAM=$(achar_webcam)
if [ -n "$WEBCAM" ]; then ok "webcam provável: $WEBCAM (será testada no OBS)"; else aviso "nenhuma webcam à vista; o OBS vai procurar mesmo assim."; fi
if [ "$MESA" = default ]; then ok "mesa de som: a entrada de áudio padrão do sistema (deixe a mesa USB como padrão)"; else ok "mesa de som: $MESA"; fi

# Raspberry Pi da Rave (pasta raspberry/ do repositório). Ele fica em outra rede e não alcança o
# central: é o OBS que empurra o som (obs/scripts/rave-raspberry.lua, RTMP para <Pi>:1935, chave "rave").
perguntar_rave() {
	local r v ip="${RAVE:-${ROBOCODE_RAVE:-192.168.0.8}}" perguntar=1 py achado
	[ -n "${RAVE}${ROBOCODE_RAVE:-}" ] && perguntar=0
	py=$(python_casa)
	if [ "$perguntar" = 1 ] && [ -n "$py" ]; then
		echo "Procurando o Raspberry Pi da Rave na rede..."
		if achado=$("$py" -I "$AQUI/achar-rave.py" "$ip"); then
			ok "Raspberry Pi da Rave achado na rede: $achado"
			IP_RAVE="$achado"; return
		fi
		aviso "não achei o Raspberry Pi da Rave agora (desligado, ou com a Rave fechada). Tudo bem: o atalho do OBS procura de novo a cada vez que abre."
	fi
	while true; do
		v="$ip"
		if [ "$perguntar" = 1 ]; then
			read -r -p "IP do Raspberry Pi da Rave (Enter = $ip; n = sem Rave): " r || true
			r="${r//[[:space:]]/}"
			[ -n "$r" ] && v="$r"
		fi
		case "$v" in n|nao|não|sem|nenhum) IP_RAVE=""; return ;; esac
		if [[ "$v" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]] &&
			[ "${BASH_REMATCH[1]}" -le 255 ] && [ "${BASH_REMATCH[2]}" -le 255 ] &&
			[ "${BASH_REMATCH[3]}" -le 255 ] && [ "${BASH_REMATCH[4]}" -le 255 ]; then
			IP_RAVE="$v"; return
		fi
		[ "$perguntar" = 0 ] && erro "'$v' não é um IP para o Raspberry Pi da Rave."
		aviso "'$v' não é um IP (exemplo: 192.168.0.8)."
	done
}
passo "Raspberry Pi da Rave (imagens que dançam com o som)"
perguntar_rave
if [ -z "$IP_RAVE" ]; then ok "sem Rave: o OBS não manda o som para nenhum Raspberry Pi"
else
	ok "enquanto o OBS transmite (ou com a cena TESTE RAVE no ar), o som vai para $IP_RAVE; se o Pi estiver desligado, o OBS tenta de novo a cada 5 s"
fi

passo "OBS: perfil e coleção '$PERFIL'"
CODIFICADOR="x264"
DISPOSITIVO=""
ok "codificador: software (x264)"
DIR_PERFIL="$CFG/basic/profiles/$PERFIL"
guardar_copia "$PERFIL" "$COLECAO"
mkdir -p "$DIR_PERFIL"
{
	cat <<-EOF
	[General]
	Name=$PERFIL

	[Video]
	BaseCX=1920
	BaseCY=1080
	OutputCX=1280
	OutputCY=720
	FPSType=0
	FPSCommon=30
	ScaleType=bicubic

	[Audio]
	SampleRate=48000
	ChannelSetup=Mono

	EOF
	secao_saida "$DIR_PERFIL" "$TAXA" 2 "DynamicBitrate=true"
} > "$DIR_PERFIL/basic.ini"
ok "1920x1080 montado, 1280x720 a 30 fps e $TAXA kbps para o YouTube, som mono a 96 kbps"

# YouTube: só cria se ainda não houver (para não apagar uma chave já colada)
if [ ! -f "$DIR_PERFIL/service.json" ] && [ -f "$COPIA/profiles/$PERFIL/service.json" ]; then
	cp "$COPIA/profiles/$PERFIL/service.json" "$DIR_PERFIL/service.json"
fi
if [ -f "$DIR_PERFIL/service.json" ]; then
	ok "transmissão: mantida a configuração que já existia (com a sua chave)"
else
	printf '%s\n' '{"type":"rtmp_common","settings":{"service":"YouTube - RTMPS","server":"rtmps://a.rtmps.youtube.com:443/live2","key":"","bwtest":false}}' > "$DIR_PERFIL/service.json"
	ok "transmissão: YouTube (falta colar a chave no OBS)"
fi

URL_OBS="file://${DESTINO// /%20}"
detectar_maquina
HW_DECODE=false
preencher_modelo "$AQUI/modelos/central-linux.json" "$CFG/basic/scenes/$COLECAO.json" \
	__OBS_URL__ "$URL_OBS" __OBS_DIR__ "$DESTINO" __WEBCAM__ "$WEBCAM" __MESA__ "$MESA" \
	'"__HW_DECODE__"' "$HW_DECODE" '"__PRELOAD__"' "$PRELOAD" '"__FECHAR_RARAS__"' "$FECHAR_RARAS"
SCRIPTS_LISTA=""
if [ -n "$IP_RAVE" ]; then
	SCRIPTS_LISTA="{\"path\": \"$(json_texto "$DESTINO/scripts/rave-raspberry.lua")\", \"settings\": {\"ip\": \"$IP_RAVE\", \"ligado\": true}}"
fi
ARQ_COL="$CFG/basic/scenes/$COLECAO.json"
MODULOS="\"modules\": {\"scripts-tool\": [$SCRIPTS_LISTA], \"robocode-alternar-rave\": {\"ativo\": true, \"cena_rave\": \"RAVE\", \"cena_camera\": \"CÂMERA GERAL\", \"min_seg\": 8, \"max_seg\": 25}}"
TEXTO_COL=$(<"$ARQ_COL")
printf '%s\n' "${TEXTO_COL/'"modules": {}'/"$MODULOS"}" > "$ARQ_COL"
ok "coleção '$COLECAO' com todas as cenas (telas em $URL_OBS)"
aviso "crie ou configure a cena RAVE na coleção; ela não vem no modelo do central."

definir_ini "$CFG/user.ini" General FirstRun true
definir_ini "$CFG/user.ini" Basic Profile "$PERFIL"
definir_ini "$CFG/user.ini" Basic ProfileDir "$PERFIL"
definir_ini "$CFG/user.ini" Basic SceneCollection "$COLECAO"
definir_ini "$CFG/user.ini" Basic SceneCollectionFile "$COLECAO.json"
definir_ini "$CFG/global.ini" General BrowserHWAccel false

# Controle remoto pelo celular (OBS Blade): mantém a senha que já existir; senão, cria uma
ARQ_WS="$CFG/plugin_config/obs-websocket/config.json"
SENHA=""
[ -f "$ARQ_WS" ] && SENHA=$(grep -o '"server_password": *"[^"]*"' "$ARQ_WS" | sed 's/.*"\([^"]*\)"$/\1/' || true)
if [ -z "$SENHA" ]; then
	SENHA=$(LC_ALL=C tr -dc 'abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789' </dev/urandom | head -c 12 || true)
fi
mkdir -p "$(dirname "$ARQ_WS")"
printf '{"alerts_enabled":false,"auth_required":true,"first_load":false,"server_enabled":true,"server_password":"%s","server_port":4455}\n' "$SENHA" > "$ARQ_WS"
ok "controle remoto do OBS ligado (porta 4455, com senha)"

passo "Conferindo a câmera geral, a mesa de som e as telas no OBS"
echo "    O OBS vai abrir sozinho por alguns segundos. Deixe a mesa de som ligada, com algum microfone"
echo "    aberto, e a câmera geral destampada."
TUDO_OK=1
LOG_ANTERIOR=$(ls -t "$CFG"/logs/*.txt 2>/dev/null | head -1 || true)
conferir_fontes "$PERFIL" "$COLECAO" "$SENHA" "$(printf '[{"nome":"CAM geral","tipo":"camera","preferir":"%s"},{"nome":"Mesa de som","tipo":"microfone","valor":"%s","so_este":true,"opcional":true},{"nome":"Abertura","tipo":"pagina"}]' \
	"$(json_texto "$WEBCAM")" "$(json_texto "$MESA")")" || TUDO_OK=0
LOG_OBS=$(ls -t "$CFG"/logs/*.txt 2>/dev/null | head -1 || true)
if [ -z "$LOG_OBS" ] || [ "$LOG_OBS" = "$LOG_ANTERIOR" ]; then
	printf '    \033[31mXX\033[0m  Rave: não foi possível confirmar o carregamento do plugin no OBS.\n'
	TUDO_OK=0
elif grep -Fq '[robocode-rave] Plugin carregado.' "$LOG_OBS"; then
	ok "Rave: o OBS carregou o plugin nativo"
else
	printf '    \033[31mXX\033[0m  Rave: o OBS não carregou o plugin nativo (veja %s).\n' "$LOG_OBS"
	TUDO_OK=0
fi
if [ -n "$IP_RAVE" ]; then
	# o conferir_fontes abriu o OBS: o registro dele diz se o script da Rave carregou
	if [ -n "$LOG_OBS" ] && [ "$LOG_OBS" != "$LOG_ANTERIOR" ] && grep -q "Loaded lua script: rave-raspberry.lua" "$LOG_OBS"; then
		ok "Rave: o OBS carregou o script rave-raspberry.lua"
	elif [ -n "$LOG_OBS" ] && [ "$LOG_OBS" != "$LOG_ANTERIOR" ]; then
		printf '    \033[31mXX\033[0m  Rave: o OBS não carregou o script rave-raspberry.lua (veja Ferramentas > Scripts e o registro %s)\n' "$LOG_OBS"
		TUDO_OK=0
	fi
fi

passo "Atalhos"
ARGS_MTX=""; [ -n "$MTX_YML" ] && ARGS_MTX=" \"$MTX_YML\""
if [ "$MTX_SERVICO" = 1 ]; then
	ok "MediaMTX já roda como serviço do sistema: nada a abrir"
else
	# roda numa pasta própria: o MediaMTX grava ali o certificado que ele mesmo gera (auto.crt/auto.key)
	mkdir -p "$MTX_DIR"
	atalho robocode-mediamtx.desktop "Robocode · MediaMTX" "Recebe as câmeras dos celulares, notebooks e do computador das batalhas" "\"$MTX_BIN\"$ARGS_MTX" true "$MTX_DIR"
	mkdir -p "${XDG_CONFIG_HOME:-$HOME/.config}/autostart"
	cp "$APPS/robocode-mediamtx.desktop" "${XDG_CONFIG_HOME:-$HOME/.config}/autostart/"
	ok "'Robocode · MediaMTX' (abre num terminal; também abre sozinho ao entrar no sistema)"
fi
CMD_OBS="systemd-inhibit --what=idle:sleep \"--why=Transmissão do Robocode\" obs --profile \"$PERFIL\" --collection \"$COLECAO\" --disable-updater"
PY=$(python_casa)
if [ -n "$IP_RAVE" ] && [ -n "$PY" ]; then
	# antes de abrir o OBS, procura o Pi da Rave e corrige o IP dele na coleção se a rede mudou (até ~3 s)
	PASTA_RC="${XDG_DATA_HOME:-$HOME/.local/share}/robocode"
	mkdir -p "$PASTA_RC"
	cp "$AQUI/achar-central.py" "$AQUI/achar-rave.py" "$PASTA_RC/"
	CMD_OBS="\"$PY\" -I \"$PASTA_RC/achar-rave.py\" --abrir \"$CFG/basic/scenes/$COLECAO.json\" -- $CMD_OBS"
fi
atalho robocode-obs-central.desktop "Robocode · OBS central" "Abre o OBS no perfil Robocode e impede o computador de dormir" "$CMD_OBS"
ok "'Robocode · OBS central'$([ -n "$IP_RAVE" ] && echo " (procura o Raspberry Pi da Rave antes de abrir)")"

IP=$(meu_ip)
echo
if [ "$TUDO_OK" = 1 ]; then printf '\033[36m=== Pronto! Câmera geral e telas conferidas. ===\033[0m\n'
else
	printf '\033[31m=== Instalado, mas algo acima ficou em vermelho (XX) ou não foi conferido. ===\033[0m\n'
	echo "Resolva o que a linha diz e rode o instalador de novo: ele testa tudo outra vez."
fi
echo "Endereço deste computador: $IP"
[ "$IP" = 192.168.68.10 ] || printf '    \033[33m!!  No evento o central precisa ter 192.168.68.10: reserve no roteador (tutorial, seção 2.4).\033[0m\n'
echo "Celulares, notebooks e o computador das batalhas precisam enviar para esse endereço."
[ -n "$IP_RAVE" ] && echo "Rave: enquanto o OBS transmite, o som vai também para o Raspberry Pi $IP_RAVE (OBS > Ferramentas > Scripts)."
echo
echo "Falta fazer, uma vez:"
echo "  1. Abra 'Robocode · MediaMTX' no menu (ou saia e entre de novo no sistema: ele abre sozinho)."
echo "  2. Abra 'Robocode · OBS central' > Configurações > Transmissão > cole a chave do YouTube."
echo "  3. Confira as cenas: as câmeras aparecem quando cada aparelho começar a transmitir."
echo
printf '\033[36mControle pelo celular (app OBS Blade, no Wi-Fi do roteador: Dedanha ou ROBOCODE-MOVEL):\033[0m\n'
echo "  endereço: $IP   porta: 4455   senha: $SENHA"
echo "  (a senha também aparece no OBS: Ferramentas > Configurações do servidor WebSocket > Mostrar informações de conexão)"
