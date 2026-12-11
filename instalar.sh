#!/usr/bin/env bash
# Instalador da transmissão do Campeonato de Robocode (Linux), com menu.
#
# Um comando só, sem baixar nada antes:
#   curl -fsSL https://raw.githubusercontent.com/ensismoebius/robocode/main/instalar.sh | bash
#
# Direto numa opção (sem menu):
#   curl -fsSL https://raw.githubusercontent.com/ensismoebius/robocode/main/instalar.sh | bash -s -- central
#   ... | bash -s -- comentarista 1      (ou 2)
#   ... | bash -s -- batalhas
#   ... | bash -s -- raspberry           (no próprio Raspberry Pi: as imagens da Rave)
#   ... | bash -s -- baixar              (só baixa a pasta obs)
# Opções depois do nome vão para o script do papel, ex.: ... | bash -s -- comentarista 1 --latencia 200
#
# Variáveis: ROBOCODE_REPO (dono/repositório), ROBOCODE_REF (ramo), ROBOCODE_DESTINO (pasta),
# ROBOCODE_LOCAL (copia de uma pasta local que tenha obs/, em vez de baixar).

principal() {
	set -uo pipefail
	local REPO="${ROBOCODE_REPO:-ensismoebius/robocode}"
	local REF="${ROBOCODE_REF:-main}"
	local DESTINO="${ROBOCODE_DESTINO:-$HOME/.cache/robocode-instalador}"
	local OBS="$DESTINO/obs"

	# cores do campeonato
	local AM=$'\e[38;2;255;212;0m' CI=$'\e[38;2;46;196;255m' RS=$'\e[38;2;255;61;110m' VD=$'\e[38;2;90;240;143m'
	local SEL=$'\e[48;2;255;212;0m\e[38;2;11;14;20m' FR=$'\e[2m' N=$'\e[1m' Z=$'\e[0m'

	limpar_tela() { printf '\e[H\e[2J\e[3J'; }

	cabecalho() {
		limpar_tela
		printf '%s' "$AM$N"
		printf '  ╔══════════════════════════════════════════════════════╗\n'
		printf '  ║   ROBOCODE · TRANSMISSÃO DO CAMPEONATO               ║\n'
		printf '  ║   %sETEC Jaraguá · instalador para Linux%s%s               ║\n' "$CI" "$AM" "$N"
		printf '  ╚══════════════════════════════════════════════════════╝%s\n\n' "$Z"
	}

	# Menu com setas. Uso: escolher "Título" "opção 1" "opção 2" ...; devolve o índice em ESCOLHA
	escolher() {
		local titulo="$1"; shift
		local -a itens=("$@")
		local sel=0 tecla resto i
		printf '\e[?25l'   # esconde o cursor
		while true; do
			cabecalho
			printf '  %s%s%s\n\n' "$N" "$titulo" "$Z"
			for i in "${!itens[@]}"; do
				if [ "$i" -eq "$sel" ]; then
					printf '  %s ▶ %s%*s %s\n' "$SEL" "${itens[$i]}" $((52 - ${#itens[$i]})) '' "$Z"
				else
					printf '     %s%d.%s %s\n' "$AM" "$((i + 1))" "$Z" "${itens[$i]}"
				fi
			done
			printf '\n  %s↑ ↓ escolhe · Enter confirma · número vai direto · Q sai%s\n' "$FR" "$Z"
			IFS= read -rsn1 tecla || { ESCOLHA=-1; break; }
			case "$tecla" in
				$'\e')
					IFS= read -rsn2 -t 0.05 resto || resto=""
					case "$resto" in
						'[A') sel=$(((sel - 1 + ${#itens[@]}) % ${#itens[@]})) ;;
						'[B') sel=$(((sel + 1) % ${#itens[@]})) ;;
					esac ;;
				'') ESCOLHA=$sel; break ;;
				[1-9]) if [ "$tecla" -le "${#itens[@]}" ]; then ESCOLHA=$((tecla - 1)); break; fi ;;
				q|Q) ESCOLHA=-1; break ;;
				k) sel=$(((sel - 1 + ${#itens[@]}) % ${#itens[@]})) ;;
				j) sel=$(((sel + 1) % ${#itens[@]})) ;;
			esac
		done
		printf '\e[?25h'
	}

	# Baixa só a pasta obs (sem os APKs dos celulares e sem os registros de teste): uns 3 MB
	baixar() {
		local tmp lista p n=0 total
		tmp=$(mktemp -d)
		if [ -n "${ROBOCODE_LOCAL:-}" ]; then
			printf '  Copiando de %s...\n' "$ROBOCODE_LOCAL"
			mkdir -p "$tmp/obs"
			if ! (cd "$ROBOCODE_LOCAL/obs" && tar --exclude=./apps --exclude=./testes -cf - .) | tar -xf - -C "$tmp/obs"; then
				rm -rf "$tmp"; return 1
			fi
		else
			printf '  Baixando a lista de arquivos de github.com/%s (%s)...\n' "$REPO" "$REF"
			# a resposta pode vir numa linha só ou formatada: junta tudo e pega os "path" dos arquivos (blob)
			lista=$(curl -fsSL -H "User-Agent: robocode-instalador" "https://api.github.com/repos/$REPO/git/trees/$REF?recursive=1" 2>/dev/null |
				tr -d '\n' | grep -oE '"path": *"[^"]*", *"mode": *"[^"]*", *"type": *"blob"' |
				sed -E 's/^"path": *"([^"]*)".*/\1/' | grep '^obs/' | grep -vE '^obs/(apps|testes)/' || true)
			if [ -n "$lista" ]; then
				total=$(wc -l <<<"$lista")
				while IFS= read -r p; do
					n=$((n + 1))
					printf '\r  %s[%3d/%3d]%s %-60.60s' "$AM" "$n" "$total" "$Z" "$p"
					curl -fsSL --create-dirs -o "$tmp/$p" "https://raw.githubusercontent.com/$REPO/$REF/${p// /%20}" ||
						{ printf '\n  %sFalhou: %s%s\n' "$RS" "$p" "$Z"; rm -rf "$tmp"; return 1; }
				done <<<"$lista"
				printf '\n'
			else
				# Sem a lista (limite da API do GitHub, por exemplo): baixa o pacote inteiro, que é bem maior
				printf '  Sem a lista de arquivos. Baixando o pacote completo (mais demorado)...\n'
				curl -fSL --progress-bar "https://codeload.github.com/$REPO/tar.gz/$REF" |
					tar -xz -C "$tmp" --strip-components=1 --wildcards '*/obs/*' --exclude='*/obs/apps/*' --exclude='*/obs/testes/*' ||
					{ rm -rf "$tmp"; return 1; }
				rm -rf "$tmp/obs/apps" "$tmp/obs/testes"
			fi
		fi
		[ -f "$tmp/obs/overlays/tema.css" ] || { printf '  %sO pacote veio incompleto.%s\n' "$RS" "$Z"; rm -rf "$tmp"; return 1; }
		mkdir -p "$DESTINO" && rm -rf "$OBS" && mv "$tmp/obs" "$OBS" && rm -rf "$tmp"
		printf '  %sOK%s  arquivos em %s\n' "$VD" "$Z" "$OBS"
	}

	# Raspberry Pi da Rave: só os arquivos da pasta raspberry (uns 60 kB)
	baixar_rave() {
		local tmp p
		tmp=$(mktemp -d)
		mkdir -p "$tmp/raspberry"
		for p in rave.py rave.service rave-autostart.desktop instalar.sh README.md; do
			if [ -n "${ROBOCODE_LOCAL:-}" ]; then
				cp "$ROBOCODE_LOCAL/raspberry/$p" "$tmp/raspberry/$p" || { rm -rf "$tmp"; return 1; }
			else
				printf '  baixando raspberry/%s\n' "$p"
				curl -fsSL -o "$tmp/raspberry/$p" "https://raw.githubusercontent.com/$REPO/$REF/raspberry/$p" ||
					{ printf '  %sFalhou: raspberry/%s%s\n' "$RS" "$p" "$Z"; rm -rf "$tmp"; return 1; }
			fi
		done
		mkdir -p "$DESTINO" && rm -rf "$DESTINO/raspberry" && mv "$tmp/raspberry" "$DESTINO/raspberry" && rm -rf "$tmp"
		printf '  %sOK%s  arquivos em %s/raspberry\n' "$VD" "$Z" "$DESTINO"
	}

	garantir_arquivos() {
		[ "${BAIXADO:-0}" = 1 ] && return 0
		printf '\n'
		if baixar; then BAIXADO=1; return 0; fi
		printf '\n  %sNão consegui baixar os arquivos. Confira a internet e tente de novo.%s\n' "$RS" "$Z"
		return 1
	}

	desinstalar() {
		printf '\n  Isso vai remover os arquivos em %s, atalhos, serviços e o perfil/coleção "Robocode" do OBS.\n' "$DESTINO"
		printf '  Tem certeza que deseja desinstalar? [s/N] '
		local resp
		read -r resp || resp=""
		case "$resp" in
			s|S|sim|SIM|y|Y|yes|YES) ;;
			*) printf '  Desinstalação cancelada.\n'; return 0 ;;
		esac

		if command -v systemctl >/dev/null 2>&1; then
			systemctl --user disable --now rave.service >/dev/null 2>&1 || true
			rm -f "$HOME/.config/systemd/user/rave.service"
			systemctl --user daemon-reload >/dev/null 2>&1 || true
		fi

		local cfg_home="${XDG_CONFIG_HOME:-$HOME/.config}"
		local data_home="${XDG_DATA_HOME:-$HOME/.local/share}"
		rm -f "$cfg_home/autostart/rave.desktop" "$cfg_home/autostart/robocode-mediamtx.desktop"
		rm -f "$data_home/applications"/robocode*.desktop
		rm -f "$HOME/Desktop"/robocode*.desktop "$HOME/Área de trabalho"/robocode*.desktop 2>/dev/null || true

		local obs_cfg="$cfg_home/obs-studio/basic"
		rm -rf "$obs_cfg/profiles/Robocode"
		rm -f "$obs_cfg/scenes/Robocode.json" "$obs_cfg/scenes/Robocode.json.bak"

		rm -rf "$DESTINO" "$HOME/rave"
		BAIXADO=0
		printf '  %sOK%s  Robocode desinstalado.\n' "$VD" "$Z"
	}

	executar() {
		local papel="$1"; shift
		if [ "$papel" = desinstalar ]; then
			desinstalar
			return
		fi
		if [ "$papel" = raspberry ]; then
			printf '\n'
			baixar_rave || { printf '\n  %sNão consegui baixar os arquivos. Confira a internet e tente de novo.%s\n' "$RS" "$Z"; return 1; }
			printf '\n'
			bash "$DESTINO/raspberry/instalar.sh" "$@"
			return
		fi
		garantir_arquivos || return 1
		printf '\n'
		case "$papel" in
			central) bash "$OBS/instalar/central-linux.sh" "$@" ;;
			comentarista) bash "$OBS/instalar/comentarista-linux.sh" --numero "$@" ;;
			batalhas) bash "$OBS/instalar/batalhas-linux.sh" "$@" ;;
			baixar) printf '  A pasta obs está em %s (o tutorial é %s/TUTORIAL.md).\n' "$OBS" "$OBS" ;;
		esac
	}

	pausar() { printf '\n  %sAperte Enter para voltar ao menu...%s' "$FR" "$Z"; read -r _ || true; }

	if ! command -v curl >/dev/null 2>&1 && [ -z "${ROBOCODE_LOCAL:-}" ]; then
		printf 'Este instalador precisa do curl. Instale (ex.: sudo apt install curl) e rode de novo.\n'; return 1
	fi
	if [ "$(id -u)" = 0 ]; then
		printf 'Rode como o usuário que vai operar a transmissão, não como root (o script pede a senha quando precisa).\n'; return 1
	fi

	# Direto numa opção, sem menu
	if [ $# -gt 0 ]; then
		local papel="$1"; shift
		case "$papel" in
			central|batalhas|baixar|raspberry|desinstalar) executar "$papel" "$@"; return ;;
			comentarista)
				[ "${1:-}" = 1 ] || [ "${1:-}" = 2 ] || { printf 'Use: comentarista 1 ou comentarista 2\n'; return 1; }
				executar comentarista "$@"; return ;;
			*) printf 'Opção desconhecida: %s (use central, comentarista 1, comentarista 2, batalhas, raspberry, baixar ou desinstalar)\n' "$papel"; return 1 ;;
		esac
	fi

	trap 'printf "\e[?25h\n"' EXIT
	while true; do
		escolher "O que este computador vai fazer na transmissão?" \
			"Computador CENTRAL · recebe tudo e vai para o YouTube" \
			"Notebook da COMENTARISTA 1 · Maria · robô P1" \
			"Notebook da COMENTARISTA 2 · Lívia · robô P2" \
			"Computador das BATALHAS · envia a tela do campeonato" \
			"RASPBERRY PI da Rave · imagens que dançam com o som" \
			"Só baixar a pasta obs (telas, tutorial)" \
			"Desinstalar (remover arquivos, atalhos e config do OBS)" \
			"Sair"
		case "$ESCOLHA" in
			0) executar central ;;
			1) executar comentarista 1 ;;
			2) executar comentarista 2 ;;
			3) executar batalhas ;;
			4) executar raspberry ;;
			5) executar baixar ;;
			6) executar desinstalar ;;
			*) limpar_tela; printf '  Até a próxima!\n'; return 0 ;;
		esac
		pausar
	done
}

# Com "curl ... | bash", a entrada padrão é o próprio script: o teclado vem de /dev/tty.
# A função inteira já foi lida quando esta linha roda, então trocar a entrada aqui é seguro.
if (exec </dev/tty) 2>/dev/null; then
	principal "$@" </dev/tty
else
	principal "$@"
fi
