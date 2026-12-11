# Robocode Rave: imagens que dançam com o som

Um Raspberry Pi ligado a um monitor ou projetor mostra imagens psicodélicas e
multicoloridas, no clima de uma rave de música eletrônica, que reagem ao som do
ambiente. A batida faz as imagens pulsarem, o grave as faz crescer, os agudos
acendem detalhes, e a cena muda a cada 32 batidas ou quando a música "explode"
depois de uma pausa (o *drop*).

O Raspberry deste projeto é um **Pi 3 Model B** (Debian 13, área de trabalho
Wayland/labwc), no endereço **192.168.0.8**. Os dados de acesso ficam em `.env`,
que não vai para o Git.

## Falta um microfone

**O Raspberry não tem microfone ligado agora.** No USB só aparecem o teclado e o
mouse, e o Pi 3 não tem entrada de microfone própria (o conector de 3,5 mm é
só saída). Enquanto não houver microfone, o programa roda em **modo
demonstração**, com uma batida interna de 126 BPM. Quando um microfone USB for
ligado, ele passa a usá-lo sozinho em poucos segundos, sem reiniciar.

Serve qualquer microfone USB ou placa de som USB com entrada de microfone. Para
uma festa, um microfone de lapela USB ou de mesa simples já capta bem o grave e a
batida. Deixe-o longe da caixa de som mais próxima, para não saturar.

## O estado da arte

- **MilkDrop e projectM.** O MilkDrop (Winamp, 2001) criou o visual que até hoje
  define os visualizadores de música: *shaders* desenhados a cada quadro sobre o
  quadro anterior, levemente ampliado e girado, o que deixa rastros
  hipnóticos. O projectM é a versão livre dele. No Pi 3 ele não serve: a placa
  de vídeo do Pi 3 (VideoCore IV) só faz OpenGL ES 2.0 / OpenGL 2.1
  ([Raspberry Pi](https://www.raspberrypi.com/news/vc4-and-v3d-opengl-drivers-for-raspberry-pi-an-update/),
  [Mesa](https://docs.mesa3d.org/drivers/vc4.html)), e o projectM 4, até onde
  apurei, pede OpenGL ES 3. Este projeto usa a mesma ideia de **rastro por
  realimentação**, escrita para OpenGL 2.1.
- **Ferramentas de VJ** (Resolume, TouchDesigner, Synesthesia) fazem isso
  profissionalmente, mas são pagas e pedem computadores fortes.
- **Detecção de batida.** O método mais usado em tempo real é o **fluxo
  espectral**: mede o quanto o espectro do som aumentou de um instante para o
  outro, e os picos dessa curva são as batidas. Depois vem a estimativa do
  andamento (BPM) e uma "grade" de batidas alinhada a ele
  ([OBTAIN](https://arxiv.org/pdf/1704.02216),
  [BeatViewer](https://github.com/ychalier/beatviewer/wiki/Beat-Tracking),
  [Web Onset](https://github.com/Keavon/Web-Onset)). Detectores por energia são
  mais baratos, mas erram em sons suaves. Aqui uso fluxo espectral com mais
  peso nos graves (o bumbo) e autocorrelação para o BPM.
- **Segurança (epilepsia fotossensível).** Flashes acima de **3 por segundo** em
  grande parte da tela, e flashes de **vermelho saturado**, podem provocar
  crises ([W3C WCAG 2.3.1](https://www.w3.org/WAI/WCAG22/Understanding/three-flashes-or-below-threshold.html),
  [ITU-R BT.1702](https://www.itu.int/dms_pubrec/itu-r/rec/bt/R-REC-BT.1702-0-200502-I!!PDF-E.pdf),
  [Xbox Accessibility Guideline 118](https://learn.microsoft.com/en-us/gaming/accessibility/xbox-accessibility-guidelines/118)).
  O programa nunca passa de 2,5 flashes por segundo (na prática, no máximo um a
  cada 0,8 s nas batidas fortes), e os flashes são de um branco frio, nunca
  vermelho. O pulso de cada batida (cerca de 2 por segundo numa música de
  128 BPM) muda o brilho, mas fica abaixo do limite. Mesmo assim, avise o
  público com uma placa, e use `--sem-flash` (ou a tecla **F**) se alguém pedir.

## Como funciona

```mermaid
flowchart LR
    M["Microfone USB<br>(ou batida interna)"] --> A["arecord · 48 kHz"]
    A --> F["FFT a cada 21 ms"]
    F --> B["Graves · médios · agudos<br>com ganho automático"]
    F --> O["Fluxo espectral<br>→ batidas"]
    O --> T["Autocorrelação<br>→ BPM e fase da batida"]
    F --> D["Energia de 6 s<br>→ drop"]
    B & O & T & D --> S["Shader da cena<br>640x360, com rastro"]
    S --> P["Ampliado para 1920x1080<br>aberração cromática · vinheta · flash"]
    P --> TV["Monitor / projetor"]
```

As cinco cenas, que se alternam:

| Cena | O que mostra | O que o som faz |
|---|---|---|
| `tunel` | Túnel caleidoscópico de 8 gomos | a batida empurra os anéis; o grave acende |
| `plasma` | Plasma líquido de cores | o grave deforma e aproxima |
| `lasers` | Feixes de laser saindo de duas fontes, como num palco | mais feixes com os médios; pulsam na batida |
| `grade` | Sol listrado e chão de grade neon (synthwave) | a grade corre no BPM; o sol pulsa no grave |
| `espiral` | Espiral hipnótica | gira na batida; anéis com os agudos |

As cores andam pelo círculo das cores a cada batida. O desenho é feito numa
imagem de 640x360 e ampliado para a tela: assim o Pi 3 chega a 45–55 quadros
por segundo. Se ficar abaixo de 22 por 3 segundos, a imagem interna diminui
sozinha.

## Instalar e usar

O programa já está instalado e ligado no Raspberry 192.168.0.8. Para instalar
em outro Pi (Raspberry Pi OS com área de trabalho), copie esta pasta para ele e
rode lá dentro:

```bash
./instalar.sh
```

Ele instala o que faltar (`python3-numpy`, `python3-pygame`, `python3-opengl`,
`alsa-utils`), copia o `rave.py` para `~/rave` e liga a abertura automática,
**sempre em tela cheia**:

- o serviço `rave` abre as imagens quando o Pi liga, esperando a área de
  trabalho ficar pronta, e as reabre se o programa travar ou se a área de
  trabalho reiniciar;
- o atalho `~/.config/autostart/rave.desktop` chama o serviço toda vez que a
  área de trabalho inicia (por exemplo, depois de sair e entrar de novo na
  sessão). Se já estiver aberto, não abre outro.

Daqui, pela rede:

```bash
scp rave.py rave.service rave-autostart.desktop instalar.sh ensismoebius@192.168.0.8:rave/
ssh ensismoebius@192.168.0.8 'cd ~/rave && ./instalar.sh'
```

| Para | Faça |
|---|---|
| Parar | `systemctl --user stop rave` (ou **Esc** no teclado do Pi) |
| Ligar de novo | `systemctl --user start rave` |
| Não abrir sozinho | `systemctl --user disable rave && rm ~/.config/autostart/rave.desktop` |
| Ver o que está acontecendo | `journalctl --user -u rave -f` (a cada minuto: quadros por segundo, BPM, cena e se está ouvindo o microfone) |
| Próxima cena | **Espaço** ou **→** no teclado do Pi |
| Ligar/desligar os flashes | **F** no teclado do Pi |

Opções do `rave.py`: `--janela`, `--demo`, `--arquivo musica.wav` (usa um
arquivo em vez do microfone), `--cena lasers`, `--sem-flash`, `--escala 0.25`
(resolução interna menor) e `--foto pasta` (salva imagens de teste e sai).

## O que foi testado

| Parte | Resultado |
|---|---|
| Análise do som | Música de teste com bumbo a 128 BPM e uma pausa de 8 s: BPM medido **127,8**, intervalo entre batidas **0,469 s** (o certo), um único drop no momento em que o som volta (24,6 s). |
| No Raspberry, com som | A mesma música, tocada como arquivo: 128 BPM, troca de cena após 32 batidas (15 s) e no drop (24,8 s), a 45–50 quadros por segundo. |
| Desempenho no Pi 3 | Em tela cheia, 1920x1080, imagem interna de 640x360: 45 a 54 quadros por segundo, conforme a cena. |
| Abrir sozinho, em tela cheia | O Pi foi reiniciado duas vezes e as imagens voltaram sozinhas: uma única cópia, cobrindo a tela inteira (1920x1080, sem a barra da área de trabalho; conferido com fotos da tela). O atalho da área de trabalho, com a visualização parada, a abriu; com ela aberta, não abriu outra. |
| **Não testado** | Um microfone de verdade (o Pi não tem nenhum ligado). Quando ligar um, confira no `journalctl` que aparece `som` em vez de `demo`. |

## Arquivos

| Arquivo | Para quê |
|---|---|
| `rave.py` | O programa: análise do som, cenas e tela |
| `rave.service` | Serviço do usuário que abre o programa em tela cheia quando o Pi liga e o reabre se ele travar |
| `rave-autostart.desktop` | Chama o serviço toda vez que a área de trabalho inicia (vai para `~/.config/autostart/rave.desktop`) |
| `instalar.sh` | Instala as dependências e o serviço (rode no Pi) |
| `.env` | Usuário, senha e endereço do Pi (local, fora do Git) |
