#!/usr/bin/env bash
set -euo pipefail

OBS_DIR=$(cd "$(dirname "$0")/../../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
DESTINO="$tmp/obs"
CFG="$tmp/config"
export HOME="$tmp/home" XDG_DATA_HOME="$tmp/custom-data" SEM_SISTEMA=1
antigo="$CFG/plugins/robocode-rave/bin/64bit/robocode-rave.so"
novo="$XDG_DATA_HOME/obs-studio/plugins/robocode-rave/robocode-rave.so"
mkdir -p "$DESTINO/plugins/alternar-rave" "$(dirname "$antigo")"
touch "$DESTINO/plugins/alternar-rave/CMakeLists.txt" "$antigo"

ok() { :; }
aviso() { :; }
erro() { echo "$*" >&2; exit 1; }
sudo() { echo "unexpected sudo" >&2; exit 1; }
obs() { echo "OBS Studio - ${VERSAO:-33.0.3}"; }
cmake() {
	printf '%s\n' "$1" >> "$tmp/calls"
	if [ "${FALHAR:-}" = "$1" ]; then
		[ "$1" != "-S" ] || echo "Could NOT find test dependency" >&2
		return 1
	fi
	if [ "$1" = "--install" ]; then
		[ "$5" = "--prefix" ] && [ "$6" = "$(dirname "$novo")" ] || return 1
		mkdir -p "$(dirname "$novo")"
		touch "$novo"
	fi
}
source "$OBS_DIR/instalar/plugin-rave-linux.sh"

for versao in 32.1.0 desconhecida; do
	if (VERSAO="$versao"; instalar_plugin_rave) > "$tmp/failure" 2>&1; then
		echo "unsupported or unknown OBS version must fail" >&2
		exit 1
	fi
	test -f "$antigo"
	test ! -f "$tmp/calls"
done

for fase in -S --build --install; do
	: > "$tmp/calls"
	if (FALHAR="$fase"; instalar_plugin_rave) > "$tmp/failure" 2>&1; then
		echo "$fase failure must stop installation" >&2
		exit 1
	fi
	test -f "$antigo"
	test ! -f "$novo"
done

: > "$tmp/calls"
instalar_plugin_rave
test "$(cat "$tmp/calls")" = $'-S\n--build\n--install'
test -f "$novo"
test ! -e "$antigo"

unset XDG_DATA_HOME
novo="$HOME/.local/share/obs-studio/plugins/robocode-rave/robocode-rave.so"
instalar_plugin_rave
test -f "$novo"
