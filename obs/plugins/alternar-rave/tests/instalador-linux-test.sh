#!/usr/bin/env bash
set -euo pipefail

OBS_DIR=$(cd "$(dirname "$0")/../../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -f "$tmp/calls" "$tmp/failure" "$tmp/obs/plugins/alternar-rave/CMakeLists.txt" "$tmp/obs/plugins/alternar-rave/build/robocode-configure.log" "$tmp/config/plugins/robocode-rave/bin/64bit/robocode-rave.so"; rmdir "$tmp/obs/plugins/alternar-rave/build" "$tmp/obs/plugins/alternar-rave" "$tmp/obs/plugins" "$tmp/obs" "$tmp/config/plugins/robocode-rave/bin/64bit" "$tmp/config/plugins/robocode-rave/bin" "$tmp/config/plugins/robocode-rave" "$tmp/config/plugins" "$tmp/config" "$tmp" 2>/dev/null || true' EXIT
DESTINO="$tmp/obs"
CFG="$tmp/config"
export SEM_SISTEMA=1
mkdir -p "$DESTINO/plugins/alternar-rave" "$CFG/plugins/robocode-rave/bin/64bit"
touch "$DESTINO/plugins/alternar-rave/CMakeLists.txt"

ok() { :; }
aviso() { :; }
erro() { echo "$*" >&2; exit 1; }
sudo() { echo "unexpected sudo" >&2; exit 1; }
cmake() {
	printf '%s\n' "$1" >> "$tmp/calls"
	if [ "$1" = "-S" ] && [ "${FALHAR:-}" = 1 ]; then
		echo "Could NOT find test dependency" >&2
		return 1
	fi
	if [ "$1" = "--install" ]; then
		touch "$CFG/plugins/robocode-rave/bin/64bit/robocode-rave.so"
	fi
}
source "$OBS_DIR/instalar/plugin-rave-linux.sh"

instalar_plugin_rave
test "$(cat "$tmp/calls")" = $'-S\n--build\n--install'

: > "$tmp/calls"
if (FALHAR=1; instalar_plugin_rave) > "$tmp/failure" 2>&1; then
	echo "missing dependencies must fail with --sem-sistema" >&2
	exit 1
fi
test "$(cat "$tmp/calls")" = "-S"
grep -q 'Faltam ferramentas ou bibliotecas' "$tmp/failure"
rm -f "$tmp/failure"
