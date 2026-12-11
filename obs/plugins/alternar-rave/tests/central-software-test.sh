#!/usr/bin/env bash
set -euo pipefail

OBS_DIR=$(cd "$(dirname "$0")/../../.." && pwd)
PYTHON="$HOME/.venv/bin/python"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/home" "$tmp/config/obs-studio/basic/profiles/Robocode"

cat > "$tmp/bin/cmake" <<'EOF'
#!/usr/bin/env bash
if [ "$1" = "--install" ]; then
	mkdir -p "$XDG_DATA_HOME/obs-studio/plugins/robocode-rave"
	touch "$XDG_DATA_HOME/obs-studio/plugins/robocode-rave/robocode-rave.so"
fi
EOF
cat > "$tmp/bin/obs" <<'EOF'
#!/usr/bin/env bash
echo "OBS Studio - 33.0.3"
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
"$PYTHON" - "$colecao" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as file:
    collection = json.load(file)
sources = {source["name"]: source for source in collection["sources"]}
music = sources["Música teste Rave"]
for name in ("TESTE RAVE", "CÂMERA GERAL"):
    items = sources[name]["settings"]["items"]
    matching = [item for item in items if item["name"] == music["name"]]
    assert len(matching) == 1 and matching[0]["source_uuid"] == music["uuid"]
    assert matching[0]["visible"]
assert not music["muted"] and music["mixers"] & 1
PY
