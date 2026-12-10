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
- Opção de redução de ruído do Android (desligada por padrão).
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
