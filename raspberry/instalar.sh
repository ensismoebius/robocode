#!/usr/bin/env bash
# Instala o Robocode Rave no Raspberry Pi (rode NO Raspberry, dentro desta pasta):
#   ./instalar.sh
# Copia rave.py para ~/rave e liga o serviço que abre as imagens em tela cheia sozinho quando o Pi
# liga e sempre que a área de trabalho inicia.
set -euo pipefail
AQUI=$(cd "$(dirname "$0")" && pwd)

falta=()
python3 -c "import numpy" 2>/dev/null || falta+=(python3-numpy)
python3 -c "import pygame" 2>/dev/null || falta+=(python3-pygame)
python3 -c "import OpenGL" 2>/dev/null || falta+=(python3-opengl)
command -v arecord >/dev/null || falta+=(alsa-utils)
command -v ffmpeg >/dev/null || falta+=(ffmpeg)      # recebe o som do OBS do central pela rede
if [ ${#falta[@]} -gt 0 ]; then
	echo "Instalando o que falta: ${falta[*]}"
	sudo apt-get install -y "${falta[@]}"
fi

mkdir -p "$HOME/rave" "$HOME/.config/systemd/user"
[ "$AQUI" = "$HOME/rave" ] || cp "$AQUI/rave.py" "$HOME/rave/rave.py"
cp "$AQUI/rave.service" "$HOME/.config/systemd/user/rave.service"
# Também ao iniciar a área de trabalho (por exemplo, depois de sair e entrar de novo na sessão)
mkdir -p "$HOME/.config/autostart"
cp "$AQUI/rave-autostart.desktop" "$HOME/.config/autostart/rave.desktop"
systemctl --user daemon-reload
systemctl --user enable rave.service >/dev/null
systemctl --user restart rave.service
sleep 4
systemctl --user --no-pager --lines=0 status rave.service | head -3
echo "Som: o do OBS do central, quando ele manda (transmitindo, ou com a cena TESTE RAVE no ar);"
if ls /dev/snd/pcmC*D*c >/dev/null 2>&1; then
	echo "     senão, o do microfone que está ligado."
else
	echo "     senão, as imagens ficam em espera (escuras e lentas). Um microfone USB também serve."
fi
echo "Endereço deste Pi: $(hostname -I 2>/dev/null | awk '{print $1}') (o instalador e o atalho do OBS central o acham sozinhos na rede)"
echo "Parar: systemctl --user stop rave   |   Não abrir sozinho: systemctl --user disable rave && rm ~/.config/autostart/rave.desktop"
