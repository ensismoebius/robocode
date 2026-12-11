#!/usr/bin/env bash
set -euo pipefail

OBS_DIR=$(cd "$(dirname "$0")/../../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/home" "$tmp/config/obs-studio/basic/profiles/Robocode"

cat > "$tmp/bin/cmake" <<'EOF'
#!/usr/bin/env bash
if [ "$1" = "--install" ]; then
	mkdir -p "$XDG_CONFIG_HOME/obs-studio/plugins/robocode-rave/bin/64bit"
	touch "$XDG_CONFIG_HOME/obs-studio/plugins/robocode-rave/bin/64bit/robocode-rave.so"
fi
EOF
cat > "$tmp/bin/obs" <<'EOF'
#!/usr/bin/env bash
echo "OBS test"
EOF
cat > "$tmp/bin/mediamtx" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
cat > "$tmp/bin/pgrep" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
cat > "$tmp/bin/xdg-user-dir" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
cat > "$tmp/bin/nvidia-smi" <<'EOF'
#!/usr/bin/env bash
echo "unexpected hardware encoder detection" >&2
exit 1
EOF
chmod +x "$tmp/bin/"*

export HOME="$tmp/home" XDG_CONFIG_HOME="$tmp/config" XDG_DATA_HOME="$tmp/data"
export PATH="$tmp/bin:$PATH" DISPLAY="" WAYLAND_DISPLAY=""
printf '[General]\nBrowserHWAccel=true\n' > "$XDG_CONFIG_HOME/obs-studio/global.ini"
touch "$XDG_CONFIG_HOME/obs-studio/basic/profiles/Robocode/streamEncoder.json"
bash "$OBS_DIR/instalar/central-linux.sh" --sem-sistema --rave nao > "$tmp/output"

perfil="$XDG_CONFIG_HOME/obs-studio/basic/profiles/Robocode"
colecao="$XDG_CONFIG_HOME/obs-studio/basic/scenes/Robocode.json"
grep -qx 'StreamEncoder=x264' "$perfil/basic.ini"
test ! -e "$perfil/streamEncoder.json"
grep -qx 'BrowserHWAccel=false' "$XDG_CONFIG_HOME/obs-studio/global.ini"
grep -q '"hw_decode": false' "$colecao"
if grep -Eq '"hw_decode": *(true|"__HW_DECODE__")' "$colecao"; then
	echo "hardware decoding enabled in the generated collection" >&2
	exit 1
fi
