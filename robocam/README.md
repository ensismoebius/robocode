# RoboCam

App Android que transmite a câmera e o microfone do celular por **SRT** para
o **MediaMTX** do computador da transmissão. Faz o papel do Larix Broadcaster
no campeonato, sem marca d'água e sem limite de tempo.

```mermaid
flowchart LR
    CEL["Celular com RoboCam"] -- "SRT pelo Wi-Fi<br>streamid=publish:cel1" --> MTX["MediaMTX<br>porta 8890"]
    MTX -- "rtsp://127.0.0.1:8554/cel1" --> OBS["OBS"]
```

## O que ele faz

- Vídeo H.264 (480p, 720p ou 1080p; 25, 30 ou 60 fps) e áudio AAC 48 kHz **mono**, 96 kbps (os microfones são mono: estéreo só gastaria dados).
- Taxa de bits adaptativa: baixa a qualidade quando o Wi-Fi piora, em vez de travar.
- Reconecta sozinho, sem limite de tentativas, enquanto o botão estiver em TRANSMITIR.
- Mostra o estado (parado, conectando, ao vivo, reconectando), o tempo no ar e a taxa de bits.
- Usa o microfone externo quando há um ligado, nesta ordem: USB-C (também
  receptor de kit sem fio), P2 com fio; senão, o do celular. Troca na hora se o
  microfone for ligado ou tirado com a transmissão no ar. Bluetooth não é usado
  (o Android só o oferece com qualidade de ligação).
- Mostra qual microfone o Android está gravando de verdade (Android 7+) e avisa
  em vermelho se um microfone externo está ligado mas não está sendo usado.
- Barra de som (versão 1.3), com o volume que vai para o ar: verde, amarelo,
  vermelho; avisos **ALTO DEMAIS**, **SEM SOM** (3 s em silêncio) e **MUDO**.
- Volume do microfone e filtro de ruído (versão 1.4), na tela principal, que
  mudam na hora, mesmo no ar, e ficam guardados:
  - volume de 25% a 400% (passos de ~3 dB), com um limitador suave acima de
    −1 dBFS: a voz forte é arredondada em vez de estourar;
  - filtro **LEVE** ou **FORTE**: passa-altas de 100 ou 150 Hz (vento,
    manuseio, zumbido) e um expansor que abaixa o fundo em 8 ou 18 dB quando
    ninguém fala. O ruído de fundo é estimado sozinho (o nível mais baixo dos
    últimos instantes). Um som contínuo por vários segundos (música) passa a
    contar como fundo: use o filtro só nos celulares de voz.
  - Tudo em `TratamentoAudio.kt`, que também mede o som para a barra. Sem
    filtro e em 100%, o som passa sem nenhuma alteração.
- Volume sem olhar para a tela (versão 1.5): com o RoboCam aberto, os botões
  de volume do celular mudam o volume do microfone (segurando, um passo a cada
  ¼ s); com outro app na frente, a notificação "ao vivo" mostra volume e filtro
  e tem os botões **VOL −** e **VOL +**. Os três caminhos usam
  `Transmissao.mudarVolume`.
- Opção de redução de ruído do Android (desligada por padrão), em CONFIG.
- Controles escondidos (versão 1.6): sobre a imagem fica só a linha do título
  (**▸ NOME ● ESTADO** e o tempo). Um toque nela mostra o quadro completo e os
  botões CONFIG., CÂMERA, MIC e TRANSMITIR; outro toque esconde. Testado no
  celular: abre e fecha, e começa sempre fechado.
- Avisos na linha do título (versão 1.7): com os controles escondidos, os
  problemas aparecem em vermelho no fim da linha: **MUDO**, **ALTO DEMAIS**,
  **SEM SOM** e **MIC EXTERNO IGNORADO**. Testado no ar: ALTO DEMAIS (volume
  400% e fala alta) apareceu e sumiu sozinho; MUDO apareceu. SEM SOM não pôde
  ser provocado (a sala estava em −29 dB mesmo com o volume em 25%) e MIC
  EXTERNO IGNORADO precisa de um microfone externo.
- Acha o central na rede (versão 1.8, `Descoberta.kt`), como o OBS Blade acha o
  OBS: ao tocar em TRANSMITIR, e de novo a cada falha de conexão, manda o
  primeiro pacote do aperto de mão SRT (nada é transmitido) ao IP de CONFIG. e,
  se ele não responder, a todos os endereços da rede do Wi-Fi de uma vez (até
  /22), em grupos de 50 por socket (com mais, o envio trava esperando o ARP).
  Quem responde é a MediaMTX do central: o endereço novo é guardado em CONFIG.
  Testado num Moto g53 com o IP errado de propósito: achou o central, guardou o
  endereço e transmitiu.
- Imagem sempre deitada (versão 1.8): com a tela dividida (RoboCam ao lado do
  OBS Blade), a RootEncoder passava a desenhar a câmera como retrato, espremida
  no quadro 16:9; agora a orientação do envio é fixa em paisagem. Testado com a
  tela do celular estreitada: o quadro que chega à MediaMTX não muda.
- Troca entre câmera traseira e frontal; botão de mudo.
- Pede confirmação antes de parar a transmissão: no botão PARAR, no CONFIG.
  e no botão voltar do celular.
- Tela sempre ligada; orientação horizontal fixa (parte de cima do celular para a esquerda).
- Continua transmitindo em segundo plano (versão 1.2): com outro app na frente
  ou com a tela apagada. Um serviço em primeiro plano (`Transmissao.kt`, tipos
  câmera e microfone) guarda a câmera, o microfone e a conexão e mostra uma
  notificação "NOME ao vivo"; a tela (`MainActivity.kt`) só mostra a prévia e
  os botões. Enquanto está no ar, segura o processador acordado e o Wi-Fi fora
  da economia de energia. Parado, o app solta a câmera ao sair da tela.

O que ele **não** tem do Larix: RTMP, gravação local, sobreposições, vários
destinos ao mesmo tempo, versão para iPhone.

## Testado

Testado em um Android 14 (LineageOS) contra o MediaMTX v1.22.1, na mesma rede Wi-Fi:

- o MediaMTX recebeu `cel1` com H.264 1280x720 a 30 fps e AAC 48 kHz estéreo (versão 1.0; a 1.1 envia mono);
- o áudio chegou com som (não silêncio);
- a imagem recebida estava na mesma orientação da tela do celular e sem marca d'água;
- com o MediaMTX desligado no meio da transmissão, o app mostrou RECONECTANDO
  e voltou ao ar sozinho cerca de 2 s depois que o servidor voltou.

Versão 1.2, num moto g53 5G com Android 14, enviando 854x480 a 30 fps para um
MediaMTX de teste (8 s medidos em cada situação):

| Situação | Quadros recebidos | Som (volume médio) |
|---|---|---|
| RoboCam na tela | 230 | -35 dB |
| OBS Blade na frente | 231 | -35 dB |
| Tela apagada | 223 | -33 dB |

Ao voltar para o app, ele mostrava AO VIVO com o tempo certo; PARAR encerrou a
transmissão e a notificação. Parado e fora da tela, a câmera ficou livre.

Versão 1.3, no mesmo celular, com o microfone do próprio celular:

- o MediaMTX recebeu AAC 48 kHz **mono**;
- a barra de som mostrou −28, −25 e −35 dB enquanto o PC media, no mesmo
  intervalo, picos de −42 a −17 dB (média −27 dB): ela acompanha o som enviado;
- o app mostrou `MIC DO CELULAR`, lido do Android;
- com MUDO, o PC recebeu silêncio total (−91 dB) e o app mostrou **MUDO**;
- com a redução de ruído ligada, o Android ativou o efeito, mas o ruído do
  ambiente (−35 dB) não mudou de forma medível em casa.

Versão 1.4, o volume e o filtro: testes automáticos em
`app/src/test/.../TratamentoAudioTest.kt` (rodam no computador:
`./gradlew testDebugUnitTest`), com sinais de teste enviados em blocos como o
microfone entrega:

| Teste | Resultado exigido |
|---|---|
| Sem filtro e em 100% | nenhum byte muda |
| Volume 200% | sobe 6,0 dB (±0,1) |
| Volume 400% num tom de −6 dBFS | o pico fica entre −1 e 0 dBFS, sem virar o sinal |
| Filtro com zumbido de 50 Hz e voz de 1 kHz | o zumbido cai mais de 11 dB em relação à voz |
| Fundo de −50 dBFS sem ninguém falando | cai mais de 6 dB (LEVE) e de 14 dB (FORTE) |
| "Sílabas" de −20 dBFS sobre o fundo | o meio de cada sílaba fica a 1 dB do original; os primeiros 20 ms perdem menos de 2 dB |
| Barra de som | mostra o nível já com o volume |

Versão 1.5, no celular de teste (TrebleDroid, Android 14), transmitindo para
uma MediaMTX de teste e medindo no computador o som recebido:

- os botões de volume do celular mudaram o VOL na tela (100 → 140 → 200 →
  140%) sem mexer no volume de mídia do aparelho;
- com a tela inicial na frente, **VOL +** e **VOL −** na notificação mudaram o
  volume e o texto da notificação, sem reiniciar o cronômetro;
- fala gravada em laço, alternando 100% e 200% pela notificação: os trechos de
  100% chegaram a cerca de −14,5 dB e os de 200% a −9 dB (+5,5 dB; o
  limitador apara um pouco os picos). A mudança chegou ao ar ~1 s após o toque;
- o filtro trocou no ar (confirmado no texto da notificação), mas o efeito
  dele não pôde ser medido: havia pessoas falando na sala (que o filtro
  corretamente trata como voz) e o controle automático de ganho do Android
  mudava o nível sozinho. Um tom contínuo também não serve: o próprio Android
  o corta como ruído. O efeito do filtro fica provado pelos testes acima.

**Não testado:** microfone externo de verdade (a troca automática de microfone
e o nome mostrado dependem dele), outros modelos de celular e
transmissões de várias horas. Faça isso no ensaio geral.

## Instalar

O APK pronto fica em `../obs/apps/RoboCam.apk`. Copie para o celular, toque
nele e permita a instalação. Ou, com o celular ligado por USB e a depuração USB ativada:

```bash
adb install -r ../obs/apps/RoboCam.apk
```

## Compilar

Precisa do Android SDK (plataforma 37) e de Java 17 ou mais novo.

```bash
echo "sdk.dir=$HOME/Android/Sdk" > local.properties
./gradlew assembleDebug
# APK em app/build/outputs/apk/debug/app-debug.apk
```

## Licença

O app usa a biblioteca [RootEncoder](https://github.com/pedroSG94/RootEncoder)
2.8.2, licença Apache 2.0. O servidor, [MediaMTX](https://github.com/bluenviron/mediamtx),
tem licença MIT.
