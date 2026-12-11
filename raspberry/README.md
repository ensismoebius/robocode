# Robocode Rave: imagens que dançam com o som

Um Raspberry Pi ligado a um monitor ou projetor mostra imagens psicodélicas e
multicoloridas, no clima de uma rave de música eletrônica, que reagem ao som:
o som da transmissão, mandado pelo OBS do computador central, ou o som do
ambiente, por um microfone. A batida faz as imagens pulsarem, o grave as faz crescer, os agudos
acendem detalhes, e a cena muda a cada 32 batidas ou quando a música "explode"
depois de uma pausa (o *drop*).

O Raspberry deste projeto é um **Pi 3 Model B** (Debian 13, área de trabalho
Wayland/labwc), no endereço **192.168.0.8**. Os dados de acesso ficam em `.env`,
que não vai para o Git.

## De onde vem o som

O programa escolhe sozinho, nesta ordem, e troca sem reiniciar quando uma fonte
aparece ou some:

1. **Rede**: o som que o OBS do computador central manda enquanto transmite
   (seção [Som pelo OBS do central](#som-pelo-obs-do-central)).
2. **Microfone USB**, se houver um ligado.
3. **Espera**: sem som de verdade, as imagens ficam lentas e escuras (menos da
   metade do brilho), sem pulsar e sem flashes, e mudam de cena a cada 90 s.
   Assim ninguém pensa que há música tocando. Quando o som chega, elas voltam
   ao brilho e à batida em cerca de 1,5 s.

**O Raspberry não tem microfone ligado agora.** No USB só aparecem o teclado e o
mouse, e o Pi 3 não tem entrada de microfone própria (o conector de 3,5 mm é
só saída). Sem o central transmitindo e sem microfone, ele fica em espera.
Para mostrar as imagens dançando sem som nenhum, use `--demo` (batida interna
de 126 BPM).

Serve qualquer microfone USB ou placa de som USB com entrada de microfone. Para
uma festa, um microfone de lapela USB ou de mesa simples já capta bem o grave e a
batida. Deixe-o longe da caixa de som mais próxima, para não saturar.

## Som pelo OBS do central

O Pi (rede 192.168.0.x) não consegue chamar o central (192.168.68.x), mas o
central alcança o Pi. Por isso é o **OBS do central que empurra** o som:

```mermaid
flowchart LR
    OBS["OBS do central<br>transmitindo"] -->|"RTMP, mesmo codificador"| YT["YouTube"]
    OBS -->|"script rave-raspberry.lua<br>rtmp://Pi:1935/live, chave rave"| PI["Raspberry Pi<br>ffmpeg só com o áudio"]
    PI --> R["rave.py<br>prioridade: rede > microfone > espera"]
```

- No Pi, o `rave.py` deixa um `ffmpeg` esperando na porta **1935** (RTMP). Ele
  descarta o vídeo sem decodificar e entrega o áudio (48 kHz, mono) à análise.
  Quando o envio acaba, ele volta a esperar.
- No central, o script **`obs/scripts/rave-raspberry.lua`** (nativo do OBS, sem
  plugin) abre, enquanto o OBS transmite, uma segunda saída RTMP para o Pi, com
  os **mesmos codificadores** da transmissão: nenhum processamento a mais no
  central. Se o Pi estiver desligado ou reiniciando, tenta de novo a cada 5 s:
  pode ligar o Pi a qualquer hora. A transmissão do YouTube nunca é afetada.
- O instalador do central (`obs/instalar/central.ps1`, ou `central-linux.sh`)
  pergunta o IP do Pi (Enter = 192.168.0.8; `n` = sem Rave), testa se ele
  responde e deixa o script pronto na coleção. Para trocar o IP depois: OBS >
  **Ferramentas > Scripts** > `rave-raspberry.lua`.
- Atraso: o som chega ao Pi cerca de **0,3 s** depois do OBS. Ao começar a
  transmissão, as imagens passam a seguir a música em 2 a 8 s (o envio começa
  no próximo quadro-chave do vídeo).

Por que não o plugin *Multiple RTMP Outputs* (obs-multi-rtmp)? Ele funciona
(testado: versão 0.7.4.5 no OBS 33), mas, se o Pi estiver desligado quando a
transmissão começa, ele desiste e alguém precisa clicar em "Iniciar" à mão; e
precisaria baixar e instalar uma DLL de terceiros
([versões](https://github.com/sorayuki/obs-multi-rtmp/releases/),
[fórum](https://obsproject.com/forum/threads/multiple-rtmp-outputs-plugin.122535/page-29)).

**Testar à mão, pelo OBS do central:** sem transmitir, ponha no programa a cena
**TESTE RAVE**. Ela toca `obs/sons/teste-rave.ogg` (batida sintética de
128 BPM, com uma pausa e um drop), e o script manda o som para o Pi com
codificadores próprios e leves (640x360, 800 kbps), só enquanto a cena estiver
no ar. Em 1 ou 2 segundos o Pi sai da espera e pulsa; ao mudar para uma cena
que não esteja configurada para envio, volta à espera. Transmitindo, vale sempre
o som da transmissão. A cena vem nos modelos
do instalador; para pôr numa coleção que já existe, com o OBS fechado:
`python3 obs/ferramentas/cena_teste_rave.py ~/.config/obs-studio/basic/scenes/Robocode.json --pasta ~/obs`.

Sem transmissão, o envio também funciona nas cenas `RAVE` e `CÂMERA GERAL`.
Em **Ferramentas > Scripts > rave-raspberry.lua**, é possível alterar os nomes
dessas duas cenas ou desativar esse envio. Configure os mesmos nomes no plugin
de alternância. A cena `TESTE RAVE` continua funcionando independentemente.

Para testar sem o OBS, de qualquer computador da rede do central:

```bash
ffmpeg -re -i musica.wav -c:a aac -b:a 96k -ac 1 -ar 48000 -f flv rtmp://192.168.0.8:1935/live/rave
```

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
    M["OBS do central (rede)<br>ou microfone USB<br>(ou batida interna)"] --> A["ffmpeg ou arecord · 48 kHz"]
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

Ou, com internet, um comando só, no próprio Pi (baixa só esta pasta e roda o
`instalar.sh`; também é a opção **RASPBERRY PI da Rave** do menu):

```bash
curl -fsSL https://raw.githubusercontent.com/ensismoebius/robocode/main/instalar.sh | bash -s -- raspberry
```

Ele instala o que faltar (`python3-numpy`, `python3-pygame`, `python3-opengl`,
`alsa-utils`, `ffmpeg`), copia o `rave.py` para `~/rave` e liga a abertura automática,
**sempre em tela cheia**:

- o serviço `rave` abre as imagens quando o Pi liga, esperando a área de
  trabalho ficar pronta, e as reabre se o programa travar ou se a área de
  trabalho reiniciar;
- o atalho `~/.config/autostart/rave.desktop` chama o serviço toda vez que a
  área de trabalho inicia (por exemplo, depois de sair e entrar de novo na
  sessão). Se já estiver aberto, não abre outro.

**Achar o Pi na rede.** O `rave.py` responde "robocode-rave <nome>" a um
"robocode-rave?" na porta UDP 1935. O instalador do central Linux usa isso para
achar o Pi sem perguntar o IP, e o atalho **Robocode · OBS central** procura de
novo a cada vez que abre o OBS e corrige o IP no script se a rede mudou
(`obs/instalar/achar-rave.py`). No dia do evento, basta o Pi e o central
estarem na mesma rede.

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
| Ver o que está acontecendo | `systemctl --user status rave -n 20` (a cada minuto: quadros por segundo, BPM, cena e de onde vem o som: `rede`, `microfone` ou `espera`) |
| Próxima cena | **Espaço** ou **→** no teclado do Pi |
| Ligar/desligar os flashes | **F** no teclado do Pi |

Opções do `rave.py`: `--janela`, `--demo` (batida interna, em vez da espera), `--sem-rede` (não espera o som do
OBS), `--arquivo musica.wav` (usa um arquivo em vez do microfone), `--cena lasers`, `--sem-flash`, `--escala 0.25`
(resolução interna menor) e `--foto pasta` (salva imagens de teste e sai).

## O que foi testado

| Parte | Resultado |
|---|---|
| Análise do som | Música de teste com bumbo a 128 BPM e uma pausa de 8 s: BPM medido **127,8**, intervalo entre batidas **0,469 s** (o certo), um único drop no momento em que o som volta (24,6 s). |
| No Raspberry, com som | A mesma música, tocada como arquivo: 128 BPM, troca de cena após 32 batidas (15 s) e no drop (24,8 s), a 45–50 quadros por segundo. |
| Desempenho no Pi 3 | Em tela cheia, 1920x1080, imagem interna de 640x360: 45 a 54 quadros por segundo, conforme a cena. |
| Abrir sozinho, em tela cheia | O Pi foi reiniciado duas vezes e as imagens voltaram sozinhas: uma única cópia, cobrindo a tela inteira (1920x1080, sem a barra da área de trabalho; conferido com fotos da tela). O atalho da área de trabalho, com a visualização parada, a abriu; com ela aberta, não abriu outra. |
| Som pela rede | Daqui (mesma rede do central), um envio RTMP de teste: o som entra em 0,6 s e fica 0,3 s atrás do envio; 128 BPM; volta à espera 1 s depois que o envio para. |
| Achar o Pi | `achar-rave.py`: com o IP certo, 0,1 s; com um IP errado, achou o Pi varrendo a rede em 1,1 s. O modo do atalho corrigiu o IP numa cópia da coleção e abriu o comando; com o OBS aberto, não mexeu na coleção. |
| Cena TESTE RAVE | OBS 33.0.3 com a coleção do modelo do central: com a cena no programa (sem transmitir), o Pi passou a `rede` em menos de 1 s, 128 BPM; trocando para INTERVALO, voltou à espera em ~2 s; de volta à TESTE RAVE, `rede` de novo em ~1 s. |
| Modo espera | Fotos da tela no Pi: em espera, imagem escura e lenta, sem flashes; com o envio de teste, clara e pulsando; de volta à espera quando o envio para. |
| Script do OBS | OBS 33.0.3 com o `rave-raspberry.lua`, transmitindo para um servidor de teste: o Pi passou a `rede` com 128 BPM. Com o Pi desligado no início, o script tentou a cada 5 s e conectou quando ele voltou; com o Pi reiniciado no meio, o OBS reconectou sozinho; parar e voltar a transmitir funcionou; a transmissão principal nunca caiu. Parar a transmissão enquanto o Pi não responde leva 0,8 s (sem travar o OBS). |
| **Não testado** | Um microfone de verdade (o Pi não tem nenhum ligado). Quando ligar um, confira que aparece `microfone` em vez de `espera`. O script no OBS do Windows do central (testado no OBS do Linux; a programação em Lua é a mesma). |

## Arquivos

| Arquivo | Para quê |
|---|---|
| `rave.py` | O programa: análise do som, cenas e tela |
| `rave.service` | Serviço do usuário que abre o programa em tela cheia quando o Pi liga e o reabre se ele travar |
| `rave-autostart.desktop` | Chama o serviço toda vez que a área de trabalho inicia (vai para `~/.config/autostart/rave.desktop`) |
| `instalar.sh` | Instala as dependências e o serviço (rode no Pi) |
| `../obs/scripts/rave-raspberry.lua` | Script do OBS do central que manda o som para o Pi enquanto transmite |
| `.env` | Usuário, senha e endereço do Pi (local, fora do Git) |
