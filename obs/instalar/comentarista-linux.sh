#!/usr/bin/env bash
# Prepara um notebook de COMENTARISTA com Linux: envia a tela, a webcam e o microfone para o
# computador central. Faz o mesmo que comentarista.ps1 faz no Windows.
#
# Uso (de dentro da pasta obs/instalar):
#   ./comentarista-linux.sh --numero 1            # 1 = comenta o robô P1; 2 = comenta o robô P2
#   ./comentarista-linux.sh --numero 2 --latencia 200      # notebook no cabo
#   ./comentarista-linux.sh --numero 1 --webcam /dev/video2 --microfone alsa_input.usb-...
#
# O que faz:
#   1. instala o OBS Studio, se faltar;
#   2. cria no OBS o perfil e a coleção "Comentarista": tela inteira, webcam no canto superior
#      esquerdo (480x360), microfone, 1280x720 a 30 fps, 3000 kbps, envio SRT para coment1 ou coment2;
#   3. cria o atalho "Robocode · Transmitir comentarista N", que abre o OBS e já transmite
#      (e impede o notebook de dormir enquanto ele está aberto).
set -euo pipefail

NUMERO=0
SERVIDOR="192.168.68.10"
PORTA=8890
LATENCIA_MS=600   # Wi-Fi: folga para reenviar pacotes perdidos. Por cabo: 200 (e o mesmo nas batalhas)
TAXA=3000
WEBCAM=""
MICROFONE="default"
SEM_SISTEMA=0
while [ $# -gt 0 ]; do
	case "$1" in
		--numero) NUMERO="$2"; shift 2 ;;
		--servidor) SERVIDOR="$2"; shift 2 ;;
		--porta) PORTA="$2"; shift 2 ;;
		--latencia) LATENCIA_MS="$2"; shift 2 ;;
		--taxa) TAXA="$2"; shift 2 ;;
		--webcam) WEBCAM="$2"; shift 2 ;;
		--microfone) MICROFONE="$2"; shift 2 ;;
		--sem-sistema) SEM_SISTEMA=1; shift ;;
		-h|--help) sed -n '2,16p' "$0"; exit 0 ;;
		*) echo "Opção desconhecida: $1 (use --help)"; exit 1 ;;
	esac
done

AQUI=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=comum-linux.sh
. "$AQUI/comum-linux.sh"
PERFIL="Comentarista"
COLECAO="Comentarista"

printf '\033[36m=== Robocode · preparar notebook de COMENTARISTA (Linux) ===\033[0m\n'
while [ "$NUMERO" != 1 ] && [ "$NUMERO" != 2 ]; do
	read -r -p "Qual é o número deste comentarista (1 = robô P1, 2 = robô P2)? " NUMERO
done
NOME="coment$NUMERO"
echo "Este notebook vai transmitir como '$NOME' (lado P$NUMERO) para $SERVIDOR."

passo "OBS Studio"
instalar_obs
exigir_obs_fechado

passo "Webcam e microfone"
[ -n "$WEBCAM" ] || WEBCAM=$(achar_webcam)
if [ -n "$WEBCAM" ]; then ok "webcam: $WEBCAM"; else aviso "nenhuma webcam encontrada. Depois, no OBS: duplo clique em 'Câmera' e escolha a webcam."; fi
if [ "$MICROFONE" = default ]; then
	ok "microfone: o padrão do sistema. Deixe o headset como entrada padrão nas configurações de som."
else ok "microfone: $MICROFONE"; fi

passo "OBS: perfil e coleção '$PERFIL'"
detectar_codificador
DIR_PERFIL="$CFG/basic/profiles/$PERFIL"
guardar_copia "$PERFIL" "$COLECAO"
mkdir -p "$DIR_PERFIL"
{
	cat <<-EOF
	[General]
	Name=$PERFIL

	[Video]
	BaseCX=1280
	BaseCY=720
	OutputCX=1280
	OutputCY=720
	FPSType=0
	FPSCommon=30
	ScaleType=bicubic

	[Audio]
	SampleRate=48000
	ChannelSetup=Mono

	EOF
	secao_saida "$DIR_PERFIL" "$TAXA" 1
} > "$DIR_PERFIL/basic.ini"
URL="srt://$SERVIDOR:$PORTA?streamid=publish:$NOME&latency=$((LATENCIA_MS * 1000))&pkt_size=1316"
printf '{"type":"rtmp_custom","settings":{"server":"%s","key":"","use_auth":false,"bwtest":false}}\n' "$(json_texto "$URL")" > "$DIR_PERFIL/service.json"
ok "1280x720 a 30 fps, $TAXA kbps, envio para $URL"

preencher_modelo "$AQUI/modelos/comentarista-linux.json" "$CFG/basic/scenes/$COLECAO.json" \
	__WEBCAM__ "$WEBCAM" __MIC__ "$MICROFONE"
ok "coleção: tela inteira, webcam no canto superior esquerdo (480x360), microfone"

definir_ini "$CFG/user.ini" General FirstRun true
definir_ini "$CFG/user.ini" Basic Profile "$PERFIL"
definir_ini "$CFG/user.ini" Basic ProfileDir "$PERFIL"
definir_ini "$CFG/user.ini" Basic SceneCollection "$COLECAO"
definir_ini "$CFG/user.ini" Basic SceneCollectionFile "$COLECAO.json"

passo "Atalho"
atalho "robocode-comentarista-$NUMERO.desktop" "Robocode · Transmitir comentarista $NUMERO" \
	"Abre o OBS e já transmite como $NOME" \
	"systemd-inhibit --what=idle:sleep \"--why=Transmissão do Robocode\" obs --profile \"$PERFIL\" --collection \"$COLECAO\" --startstreaming --disable-updater"
ok "'Robocode · Transmitir comentarista $NUMERO' (abre o OBS e já transmite)"

if grep -qE "dev wl" <<<"$(ip route get "$SERVIDOR" 2>/dev/null || true)"; then
	aviso "este notebook chega ao central pelo Wi-Fi. Se puder, use cabo de rede (tutorial, seção 2.1)."
fi

echo
printf '\033[36m=== Pronto! ===\033[0m\n'
echo "No dia: notebook na tomada, no cabo (ou Wi-Fi 'Dedanha'), headset ligado, e abra"
echo "'Robocode · Transmitir comentarista $NUMERO'. Na primeira vez, o sistema pergunta qual tela"
echo "compartilhar. Não feche o OBS até o fim (pode minimizar)."
echo
echo "Confira agora, abrindo o OBS pelo atalho:"
echo "  - a tela aparece inteira e o rosto no canto de cima à esquerda;"
echo "  - a barra do 'Microfone' se mexe quando você fala;"
echo "  - no rodapé aparece o tempo de transmissão com um quadradinho verde."
echo "Se a câmera ficar preta: duplo clique em 'Câmera' e escolha a webcam."
