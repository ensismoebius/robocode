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
#   2. pergunta o IP do computador central (Enter = 192.168.68.10; ou --servidor);
#   3. cria no OBS o perfil e a coleção "Comentarista": tela inteira, webcam no canto superior
#      esquerdo (480x360), microfone, 1280x720 a 30 fps, 3000 kbps, envio SRT para coment1 ou coment2;
#   4. abre o OBS por cerca de um minuto e testa a webcam, a tela e o microfone (conferir-fontes.py),
#      ficando com os que funcionam (no Wayland, é aqui que o sistema pergunta qual tela compartilhar);
#   5. cria o atalho "Robocode · Transmitir comentarista N", que abre o OBS e já transmite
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
SERVIDOR_DADO=0
while [ $# -gt 0 ]; do
	case "$1" in
		--numero) NUMERO="$2"; shift 2 ;;
		--servidor) SERVIDOR="$2"; SERVIDOR_DADO=1; shift 2 ;;
		--porta) PORTA="$2"; shift 2 ;;
		--latencia) LATENCIA_MS="$2"; shift 2 ;;
		--taxa) TAXA="$2"; shift 2 ;;
		--webcam) WEBCAM="$2"; shift 2 ;;
		--microfone) MICROFONE="$2"; shift 2 ;;
		--sem-sistema) SEM_SISTEMA=1; shift ;;
		-h|--help) sed -n '2,19p' "$0"; exit 0 ;;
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
[ "$SERVIDOR_DADO" = 1 ] || perguntar_servidor
NOME="coment$NUMERO"
echo "Este notebook vai transmitir como '$NOME' (lado P$NUMERO) para $SERVIDOR."

passo "OBS Studio"
instalar_obs
exigir_obs_fechado

passo "Webcam"
# Só uma pista; a escolha final é feita testando no próprio OBS
[ -n "$WEBCAM" ] || WEBCAM=$(achar_webcam)
if [ -n "$WEBCAM" ]; then ok "webcam provável: $WEBCAM (será testada no OBS)"; else aviso "nenhuma webcam à vista; o OBS vai procurar mesmo assim."; fi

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

passo "Conferindo a webcam, a tela e o microfone no OBS"
echo "    O OBS vai abrir sozinho por cerca de um minuto. Não mexa nele; fale normalmente perto do"
echo "    microfone (o headset ligado) e deixe a câmera destampada."
TUDO_OK=1
conferir_fontes "$PERFIL" "$COLECAO" "" "$(printf '[{"nome":"Câmera","tipo":"camera","preferir":"%s"},{"nome":"Tela","tipo":"tela"},{"nome":"Microfone","tipo":"microfone","valor":"%s"}]' \
	"$(json_texto "$WEBCAM")" "$(json_texto "$MICROFONE")")" || TUDO_OK=0

passo "Caminho até o central"
testar_central "$SERVIDOR"

passo "Atalho"
atalho_transmitir "robocode-comentarista-$NUMERO.desktop" "Robocode · Transmitir comentarista $NUMERO" \
	"Procura o computador central na rede, abre o OBS e já transmite como $NOME" "$DIR_PERFIL/service.json" \
	"systemd-inhibit --what=idle:sleep \"--why=Transmissão do Robocode\" obs --profile \"$PERFIL\" --collection \"$COLECAO\" --startstreaming --disable-updater"
ok "'Robocode · Transmitir comentarista $NUMERO' (acha o central na rede, abre o OBS e já transmite)"

if grep -qE "dev wl" <<<"$(ip route get "$SERVIDOR" 2>/dev/null || true)"; then
	aviso "este notebook chega ao central pelo Wi-Fi. Se puder, use cabo de rede (tutorial, seção 2.1)."
fi

echo
if [ "$TUDO_OK" = 1 ]; then printf '\033[36m=== Pronto! Webcam, tela e microfone conferidos. ===\033[0m\n'
else
	printf '\033[31m=== Instalado, mas algo acima ficou em vermelho (XX) ou não foi conferido. ===\033[0m\n'
	echo "Resolva o que a linha diz e rode o instalador de novo: ele testa tudo outra vez."
fi
echo "No dia: notebook na tomada, no cabo (ou Wi-Fi 'Dedanha'), headset ligado, e abra"
echo "'Robocode · Transmitir comentarista $NUMERO'. Não feche o OBS até o fim (pode minimizar)."
echo "Se trocar de webcam ou de headset, rode o instalador de novo."
