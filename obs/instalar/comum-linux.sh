#!/usr/bin/env bash
# Funções usadas por central-linux.sh, comentarista-linux.sh e batalhas-linux.sh (não rode direto).

passo() { printf '\n\033[33m==> %s\033[0m\n' "$1"; }
ok() { printf '    \033[32mOK\033[0m  %s\n' "$1"; }
aviso() { printf '    \033[35m!!\033[0m  %s\n' "$1"; }
erro() { printf '\n\033[31mERRO: %s\033[0m\n' "$1" >&2; exit 1; }

CFG="${XDG_CONFIG_HOME:-$HOME/.config}/obs-studio"
APPS="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
CARIMBO=$(date +%Y%m%d-%H%M%S)

instalar_obs() {
	if command -v obs >/dev/null 2>&1; then
		ok "OBS já instalado ($(obs --version 2>/dev/null | head -1))"
	elif [ "${SEM_SISTEMA:-0}" = 1 ]; then
		erro "O OBS não está instalado (e --sem-sistema impede de instalar)."
	elif command -v pacman >/dev/null 2>&1; then
		sudo pacman -S --needed --noconfirm obs-studio && ok "OBS instalado (pacman)"
	elif command -v apt-get >/dev/null 2>&1; then
		sudo apt-get update && sudo apt-get install -y software-properties-common &&
			sudo add-apt-repository -y ppa:obsproject/obs-studio && sudo apt-get update &&
			sudo apt-get install -y obs-studio && ok "OBS instalado (apt)"
	elif command -v dnf >/dev/null 2>&1; then
		sudo dnf install -y obs-studio && ok "OBS instalado (dnf)"
	else
		erro "Instale o OBS Studio pelo gerenciador de pacotes da sua distribuição e rode de novo."
	fi
	command -v obs >/dev/null 2>&1 || erro "A instalação do OBS não terminou."
}

# Ajuste pelo computador: define HW_DECODE, PRELOAD e FECHAR_RARAS (true/false) para a coleção do central.
# Computador modesto (4 núcleos ou 8 GB): stingers sem pré-carregar e câmeras da plateia/cel2 fechadas fora de cena.
detectar_maquina() {
	local nucleos ram_kb ram_gb gpu=0 d
	nucleos=$(nproc 2>/dev/null || echo 0)
	ram_kb=$(awk '/^MemTotal:/ {print $2}' /proc/meminfo 2>/dev/null || echo 0)
	ram_gb=$(( ${ram_kb:-0} / 1024 / 1024 ))
	if command -v nvidia-smi >/dev/null 2>&1 && nvidia-smi -L >/dev/null 2>&1; then gpu=1; fi
	for d in /dev/dri/renderD*; do [ -e "$d" ] && gpu=1; done
	HW_DECODE=false; [ "$gpu" = 1 ] && HW_DECODE=true
	if { [ "$nucleos" -gt 0 ] && [ "$nucleos" -le 4 ]; } || { [ "$ram_kb" -gt 0 ] && [ "$ram_kb" -le 8500000 ]; }; then
		PRELOAD=false; FECHAR_RARAS=true
		ok "computador modesto ($nucleos threads, ~$ram_gb GB): modo econômico (stingers sem pré-carregar, câmeras da plateia/cel2 fechadas fora de cena)"
	else
		PRELOAD=true; FECHAR_RARAS=false
		ok "computador folgado ($nucleos threads, ~$ram_gb GB): modo completo (stingers pré-carregadas, todas as câmeras sempre abertas)"
	fi
	[ "$gpu" = 1 ] || aviso "sem placa de vídeo para decodificar: o OBS vai decodificar as câmeras por software."
}

exigir_obs_fechado() {
	if pgrep -x obs >/dev/null; then
		erro "O OBS está aberto. Feche o OBS e rode de novo (ele não pode estar aberto enquanto é configurado)."
	fi
}

# Define CODIFICADOR (nvenc | vaapi | x264) e DISPOSITIVO (para VAAPI)
detectar_codificador() {
	CODIFICADOR="x264"; DISPOSITIVO=""
	if command -v nvidia-smi >/dev/null 2>&1 && nvidia-smi -L >/dev/null 2>&1; then
		CODIFICADOR="nvenc"
	else
		local d
		for d in /dev/dri/renderD*; do
			[ -e "$d" ] || continue
			if command -v vainfo >/dev/null 2>&1 && grep -qE "VAProfileH264(Main|High|ConstrainedBaseline).*VAEntrypointEncSlice" <<<"$(vainfo --display drm --device "$d" 2>/dev/null || true)"; then
				CODIFICADOR="vaapi"; DISPOSITIVO="$d"; break
			fi
		done
	fi
	case "$CODIFICADOR" in
		nvenc) ok "codificador: placa de vídeo NVIDIA (NVENC)" ;;
		vaapi) ok "codificador: placa de vídeo (VAAPI, $DISPOSITIVO)" ;;
		*) aviso "sem codificador da placa de vídeo (para testar VAAPI, instale 'libva-utils'). Vou usar x264, que pesa mais no processador." ;;
	esac
}

# Seções [Output] e de codificação do basic.ini. Uso: secao_saida PASTA_PERFIL TAXA KEYINT EXTRA_OUTPUT
# KEYINT em segundos (2 para o YouTube, 1 para o envio na rede). EXTRA_OUTPUT: linhas a mais em [Output].
secao_saida() {
	local dir="$1" taxa="$2" keyint="$3" extra="${4:-}"
	if [ "$CODIFICADOR" = vaapi ]; then
		printf '{"rate_control":"CBR","bitrate":%s,"keyint_sec":%s,"bf":0,"vaapi_device":"%s"}\n' "$taxa" "$keyint" "$DISPOSITIVO" > "$dir/streamEncoder.json"
		cat <<-EOF
		[Output]
		Mode=Advanced
		Reconnect=true
		RetryDelay=2
		MaxRetries=999
		$extra

		[AdvOut]
		Encoder=ffmpeg_vaapi_tex
		ApplyServiceSettings=false
		TrackIndex=1
		AudioEncoder=ffmpeg_aac
		Track1Bitrate=96
		RecEncoder=none
		RecFormat2=mkv
		EOF
	else
		rm -f "$dir/streamEncoder.json"
		local enc="x264" ajustes="UseAdvanced=true
Preset=veryfast
x264Settings=tune=zerolatency"
		[ "$CODIFICADOR" = nvenc ] && enc="nvenc" && ajustes="UseAdvanced=false"
		[ "$keyint" = 2 ] && [ "$enc" = x264 ] && ajustes="UseAdvanced=false
Preset=veryfast"
		cat <<-EOF
		[Output]
		Mode=Simple
		Reconnect=true
		RetryDelay=2
		MaxRetries=999
		$extra

		[SimpleOutput]
		StreamEncoder=$enc
		VBitrate=$taxa
		ABitrate=96
		$ajustes
		StreamAudioEncoder=aac
		RecQuality=Stream
		RecFormat2=mkv
		EOF
	fi
}

# Guarda o perfil e a coleção antigos fora de basic/ (lá dentro o OBS veria dois com o mesmo nome)
guardar_copia() {
	local perfil="$1" colecao="$2" copia="$CFG/backups-robocode/$CARIMBO"
	if [ -d "$CFG/basic/profiles/$perfil" ]; then
		mkdir -p "$copia/profiles" && cp -R "$CFG/basic/profiles/$perfil" "$copia/profiles/" && ok "perfil antigo guardado em $copia"
	fi
	if [ -f "$CFG/basic/scenes/$colecao.json" ]; then
		mkdir -p "$copia/scenes" && cp "$CFG/basic/scenes/$colecao.json" "$copia/scenes/" && ok "coleção antiga guardada em $copia"
	fi
	# shellcheck disable=SC2034  # usado por quem chama
	COPIA="$copia"
}

# Muda (ou cria) uma chave de um .ini, mantendo o resto. Uso: definir_ini ARQUIVO SECAO CHAVE VALOR
definir_ini() {
	local arq="$1" secao="$2" chave="$3" valor="$4" tmp
	mkdir -p "$(dirname "$arq")"; touch "$arq"
	tmp=$(mktemp)
	awk -v s="[$secao]" -v k="$chave" -v v="$valor" '
		function sai() { if (dentro && !feito) { print k "=" v; feito = 1 } }
		/^\[/ { sai(); dentro = ($0 == s); if (dentro) achou = 1; print; next }
		dentro && index($0, k "=") == 1 { print k "=" v; feito = 1; next }
		{ print }
		END { sai(); if (!achou) { if (NR > 0) print ""; print s; print k "=" v } }
	' "$arq" > "$tmp" && cat "$tmp" > "$arq"; rm -f "$tmp"
}

# Texto pronto para entrar entre aspas num JSON
json_texto() { local s="$1"; s="${s//\\/\\\\}"; s="${s//\"/\\\"}"; printf '%s' "$s"; }

# Webcam: prefere uma USB externa; devolve /dev/videoN (vazio se não houver)
achar_webcam() {
	local l alvo
	for l in /dev/v4l/by-id/*-video-index0; do
		[ -e "$l" ] || continue
		alvo=$(readlink -f "$l")
		case "$l" in *Integrated*|*integrated*|*Integrada*) continue ;; esac
		printf '%s' "$alvo"; return
	done
	for l in /dev/v4l/by-id/*-video-index0 /dev/video0; do
		[ -e "$l" ] && { readlink -f "$l"; return; }
	done
	printf ''
}

# Preenche um modelo de coleção. Uso: preencher_modelo MODELO DESTINO CHAVE1 VALOR1 [CHAVE2 VALOR2 ...]
preencher_modelo() {
	local modelo="$1" destino="$2" texto; shift 2
	[ -f "$modelo" ] || erro "Não achei $modelo. Rode o script de dentro da pasta obs/instalar."
	texto=$(<"$modelo")
	local valor
	# o valor vai entre aspas: no bash 5.2, um "&" sem aspas na troca viraria o texto procurado
	while [ $# -ge 2 ]; do valor=$(json_texto "$2"); texto="${texto//"$1"/"$valor"}"; shift 2; done
	mkdir -p "$(dirname "$destino")"
	printf '%s\n' "$texto" > "$destino"
}

# Endereço da placa que chega ao roteador
meu_ip() {
	local ip
	ip=$(ip -4 route get 1.1.1.1 2>/dev/null | sed -n 's/.* src \([0-9.]*\).*/\1/p' | head -1)
	[ -n "$ip" ] || ip=$(hostname -I 2>/dev/null | awk '{print $1}')
	printf '%s' "${ip:-(sem rede)}"
}

# Atalho no menu de aplicativos (e na Área de Trabalho, se houver).
# Uso: atalho ARQUIVO NOME COMENTARIO EXEC [TERMINAL] [PASTA_DE_TRABALHO]
atalho() {
	local arq="$1" nome="$2" coment="$3" exec_="$4" term="${5:-false}" pasta="${6:-}" desk
	mkdir -p "$APPS"
	cat > "$APPS/$arq" <<-EOF
	[Desktop Entry]
	Type=Application
	Name=$nome
	Comment=$coment
	Exec=$exec_
	Icon=com.obsproject.Studio
	Terminal=$term
	Categories=AudioVideo;
	EOF
	[ -n "$pasta" ] && printf 'Path=%s\n' "$pasta" >> "$APPS/$arq"
	desk=$(xdg-user-dir DESKTOP 2>/dev/null || true)
	if [ -n "$desk" ] && [ -d "$desk" ] && [ "$desk" != "$HOME" ]; then
		cp "$APPS/$arq" "$desk/$arq" && chmod +x "$desk/$arq"
		command -v gio >/dev/null 2>&1 && gio set "$desk/$arq" metadata::trusted true 2>/dev/null || true
	fi
}

# O Python dos scripts: o do ~/.venv quando ele existe; senão, o do sistema (só a biblioteca padrão)
python_casa() {
	if [ -x "$HOME/.venv/bin/python" ]; then echo "$HOME/.venv/bin/python"; else command -v python3 || true; fi
}

# Acha o computador central na rede, como o OBS Blade (achar-central.py); se ele não responder agora,
# pergunta o IP (Enter = o que está em SERVIDOR). Guarda em SERVIDOR.
# Variável ROBOCODE_SERVIDOR: responde sem procurar nem perguntar.
perguntar_servidor() {
	local r ip py achado
	py=$(python_casa)
	if [ -z "${ROBOCODE_SERVIDOR:-}" ] && [ -n "$py" ]; then
		echo "Procurando o computador central na rede..."
		if achado=$("$py" -I "$AQUI/achar-central.py" "$SERVIDOR"); then
			ok "central achado na rede: $achado"
			SERVIDOR="$achado"; return
		fi
		aviso "não achei o central na rede agora (desligado, ou com a MediaMTX fechada). Tudo bem: o atalho procura de novo a cada vez que abre."
	fi
	while true; do
		ip="$SERVIDOR"
		if [ -n "${ROBOCODE_SERVIDOR:-}" ]; then
			ip="$ROBOCODE_SERVIDOR"
		else
			read -r -p "IP do computador central (Enter = $SERVIDOR): " r || true
			r="${r//[[:space:]]/}"
			[ -n "$r" ] && ip="$r"
		fi
		if [[ "$ip" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]] &&
			[ "${BASH_REMATCH[1]}" -le 255 ] && [ "${BASH_REMATCH[2]}" -le 255 ] &&
			[ "${BASH_REMATCH[3]}" -le 255 ] && [ "${BASH_REMATCH[4]}" -le 255 ]; then
			SERVIDOR="$ip"; return
		fi
		[ -n "${ROBOCODE_SERVIDOR:-}" ] && erro "ROBOCODE_SERVIDOR='$ip' não é um IP."
		aviso "'$ip' não é um IP (exemplo: 192.168.68.10)."
	done
}

# Atalho que transmite: procura o central na rede (achar-central.py, copiado para ~/.local/share/robocode),
# põe o IP dele no envio do perfil e só então abre o OBS já transmitindo. O terminal mostra a busca e fecha
# quando o OBS abre. Uso: atalho_transmitir ARQUIVO.desktop NOME COMENTARIO SERVICE_JSON COMANDO_DO_OBS
atalho_transmitir() {
	local pasta="${XDG_DATA_HOME:-$HOME/.local/share}/robocode" py
	py=$(python_casa)
	[ -n "$py" ] || erro "sem python3: o atalho precisa dele para achar o central na rede."
	mkdir -p "$pasta"
	cp "$AQUI/achar-central.py" "$pasta/achar-central.py"
	atalho "$1" "$2" "$3" "\"$py\" -I \"$pasta/achar-central.py\" --abrir \"$4\" -- $5" true
}

# Manda o primeiro pacote do aperto de mão SRT (só um "olá": nada é transmitido) para a porta 8890,
# a mesma que os celulares e notebooks usam. Se a MediaMTX responder, o endereço está certo e a rede
# chega lá. (Ping e RTSP não servem: o firewall do central pode bloqueá-los.)
testar_central() {
	local py
	if [ -x "$HOME/.venv/bin/python" ]; then py="$HOME/.venv/bin/python"; else py=$(command -v python3 || true); fi
	if [ -n "$py" ] && "$py" -I "$AQUI/conferir-fontes.py" --srt "$1"; then
		ok "o central ($1) respondeu: a MediaMTX está aberta e a rede chega lá (SRT, porta 8890)"
	else
		aviso "o central ($1) não respondeu agora. Normal se ele estiver desligado ou com a MediaMTX fechada; no dia, confira que este computador e o central estão na mesma rede."
	fi
}

# Abre o OBS por alguns segundos e testa as fontes (conferir-fontes.py). Grava na coleção as que
# funcionam. Uso: conferir_fontes PERFIL COLECAO SENHA 'LISTA_JSON_DAS_FONTES'
# Devolve 0 (tudo certo), 1 (alguma obrigatória falhou) ou 2 (não deu para conferir).
conferir_fontes() {
	local py pedido r=0
	# A regra desta casa: Python sempre do ~/.venv quando ele existe; senão, o do sistema (só a
	# biblioteca padrão é usada, nada é instalado)
	if [ -x "$HOME/.venv/bin/python" ]; then py="$HOME/.venv/bin/python"; else py=$(command -v python3 || true); fi
	if [ -z "$py" ]; then aviso "sem python3: não deu para conferir as fontes. Abra o OBS e confira à mão."; return 2; fi
	if [ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
		aviso "sem tela gráfica (rodando por SSH?): não deu para conferir as fontes. Rode no próprio computador."
		return 2
	fi
	pedido=$(mktemp)
	printf '{"perfil":"%s","colecao":"%s","cfg":"%s","senha":"%s","fontes":%s}\n' \
		"$(json_texto "$1")" "$(json_texto "$2")" "$(json_texto "$CFG")" "$(json_texto "$3")" "$4" > "$pedido"
	"$py" -I "$AQUI/conferir-fontes.py" "$pedido" || r=$?
	rm -f "$pedido"
	return "$r"
}
