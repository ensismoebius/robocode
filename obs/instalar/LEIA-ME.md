# Scripts de instalação

Cada computador do campeonato tem um script que o prepara. Há dois jeitos de rodar:

- **Com internet, um comando só** (mostra um menu e baixa o que precisa):
  - Windows, no PowerShell: `irm https://raw.githubusercontent.com/ensismoebius/robocode/main/instalar.ps1 | iex`
  - Linux, no Terminal: `curl -fsSL https://raw.githubusercontent.com/ensismoebius/robocode/main/instalar.sh | bash`
  - Raspberry Pi da Rave, no próprio Pi: `curl -fsSL https://raw.githubusercontent.com/ensismoebius/robocode/main/instalar.sh | bash -s -- raspberry`

  Detalhes no [README do repositório](../../README.md).
- **Sem internet:** copie a pasta `obs` inteira (com esta pasta `instalar`
  dentro) para um pendrive e rode o script de cada computador, como abaixo.

## Lista de tudo

**Scripts de instalação** (um por tipo de computador; o menu escolhe o certo
para o sistema). Todos terminam **abrindo o OBS e conferindo as fontes**
(`conferir-fontes.ps1` no Windows, `conferir-fontes.py` no Linux): testam cada
câmera, tela, microfone e o som do computador, ficam com o que funciona e
mostram **OK** ou **XX** (em vermelho, com o que fazer) para cada um. Os do
comentarista e das batalhas também **perguntam o IP do central** (Enter =
`192.168.68.10`; a variável `ROBOCODE_SERVIDOR` responde sem perguntar).

| Computador | Rode | O que prepara |
|---|---|---|
| **Central** (Windows) | `INSTALAR-CENTRAL.bat` (chama `central.ps1`) | OBS + MediaMTX, coleção **Robocode** com todas as cenas (inclusive ENTREVISTA, F12), envio de 1280 × 720 a 2500 kbps com áudio mono, compressor e limitador na voz do apresentador, controle remoto para o OBS Blade, atalhos **MediaMTX** e **OBS ROBOCODE** |
| **Notebooks dos comentaristas** (Windows) | `INSTALAR-COMENTARISTA.bat` (chama `comentarista.ps1`) | OBS com tela + webcam + microfone, 1280 × 720 a 30 fps, áudio mono, envio para o central como `coment1` (Maria, robô P1) ou `coment2` (Lívia, robô P2), atalho **TRANSMITIR COMENTARISTA N** |
| **Batalhas** (Linux) | `./batalhas-linux.sh` | OBS com a tela e o som do programa do campeonato, 1920 × 1080 a 30 fps, 8000 kbps, áudio mono, placa de vídeo (VAAPI) quando há, envio para o central como `batalha`, atalho **Robocode · Transmitir batalhas** |
| **Central** (Linux) | `./central-linux.sh` | O mesmo do central Windows: OBS + MediaMTX (do sistema, ou baixado para `~/.local/share/robocode/mediamtx`), libera 8890/udp e 4455/tcp no ufw ou firewalld, copia a pasta para `~/obs`, coleção **Robocode**, controle remoto, atalhos **Robocode · MediaMTX** (abre sozinho ao entrar) e **Robocode · OBS central** (não deixa o computador dormir) |
| **Notebooks dos comentaristas** (Linux) | `./comentarista-linux.sh --numero 1` (ou `2`) | O mesmo do comentarista Windows. Tela pelo PipeWire no Wayland (o sistema pergunta qual tela durante a instalação e lembra) ou pela captura XSHM no X11; webcam gravada pelo caminho que não muda (`/dev/v4l/by-id/…`); atalho **Robocode · Transmitir comentarista N** |
| **Batalhas** (Windows) | `INSTALAR-BATALHAS.bat` (chama `batalhas.ps1`) | O mesmo das batalhas Linux: tela inteira e som do computador, 1920 × 1080 a 30 fps, 8000 kbps, envio como `batalha`, atalho **TRANSMITIR BATALHAS** |

**Menus de instalação** (na raiz do repositório; baixam a pasta `obs` sem os
APKs e chamam o script do papel escolhido):

| Arquivo | Sistema | Comando |
|---|---|---|
| `../../instalar.ps1` | Windows | `irm https://raw.githubusercontent.com/ensismoebius/robocode/main/instalar.ps1 \| iex` |
| `../../instalar.sh` | Linux | `curl -fsSL https://raw.githubusercontent.com/ensismoebius/robocode/main/instalar.sh \| bash` |

**Arquivos que os scripts usam** (não rode direto):

| Arquivo | Para quê |
|---|---|
| `modelos/central.json`, `modelos/central-linux.json` | Coleção de cenas do central (Windows e Linux); o script preenche webcam, mesa de som e pastas e ajusta pelo computador (processador, memória e placa de vídeo): **modo econômico** (≤ 4 núcleos ou ≤ 8 GB: stingers sem pré-carregar, câmeras plateia/cel2 fechadas fora de cena, preset x264 `ultrafast` no Windows) ou **modo completo** |
| `modelos/comentarista.json`, `modelos/comentarista-linux.json` | Coleção de cenas dos notebooks; o script preenche webcam e microfone |
| `modelos/batalhas.json` | Coleção do computador das batalhas no Windows (no Linux, o script monta a dele) |
| `comum-linux.sh` | Funções usadas por `central-linux.sh` e `comentarista-linux.sh` |
| `achar-rave.py` | Acha o Raspberry Pi da Rave na rede: manda "robocode-rave?" para a porta UDP 1935 (o `rave.py` responde com o nome do Pi), primeiro ao último endereço conhecido e depois à rede inteira. O `central-linux.sh` o usa para não perguntar o IP; o atalho **Robocode · OBS central** roda uma cópia (em `~/.local/share/robocode`) antes de abrir o OBS e corrige o IP no script da coleção se o Pi mudou de endereço (com o OBS fechado; se não achar o Pi, abre o OBS do mesmo jeito) |
| `achar-central.ps1`, `achar-central.py` | Acham o central na rede, como o OBS Blade: mandam o mesmo "olá" SRT do teste do central para o último endereço conhecido e, se ele não responder, para todos os da rede de uma vez (até /22), e ficam com o que responder. Os instaladores os usam para não perguntar o IP; os atalhos **TRANSMITIR** rodam uma cópia (em `%LOCALAPPDATA%\Robocode` ou `~/.local/share/robocode`) a cada vez que abrem, corrigem o endereço no perfil do OBS e só então o abrem |
| `../ferramentas/cena_teste_rave.py` | Põe a cena TESTE RAVE numa coleção do central (modelos ou coleção de verdade, com `--pasta ~/obs`); pode rodar de novo |
| `../ferramentas/gerar_modelos.py` | Refaz os modelos a partir da coleção Robocode do computador Linux. Rode de novo depois de mudar alguma cena lá: `~/.venv/bin/python obs/ferramentas/gerar_modelos.py` |
| `plugin-rave-linux.sh`, `plugin-rave-windows.ps1` | Compilam e instalam o plugin nativo do central. Os requisitos para Windows e `--sem-sistema` estão em [`../plugins/alternar-rave/README.md`](../plugins/alternar-rave/README.md); o antigo script Lua não deve ser usado |

**Apps dos celulares** (sem script: instale o arquivo direto no celular, ou com
`adb install -r`; por cima da versão antiga, a configuração não se perde):

| Arquivo | Versão | Para quê |
|---|---|---|
| `../apps/RoboCam.apk` | 1.8 | Câmera e microfone dos celulares do palco, da plateia e do apresentador (tutorial, seção 6) |
| `../apps/OBS-Blade.apk` | 4.3.0 | Controle do OBS do central pelo celular (tutorial, seção 8.7) |

## Quem faz o quê

```mermaid
flowchart LR
    PLA["Celular da plateia<br>RoboCam · plateia"] -- Wi-Fi --> MTX
    APR["Celular do apresentador<br>RoboCam · apresentador"] -- Wi-Fi --> MTX
    PAL["Celular do palco<br>RoboCam · cel2"] -- Wi-Fi --> MTX
    C1["2 notebooks dos comentaristas<br>comentarista.ps1<br>coment1 e coment2"] -- "cabo (ou Wi-Fi)" --> MTX
    LNX["Computador Linux<br>só roda as batalhas<br>batalhas-linux.sh · batalha"] -- cabo --> MTX
    subgraph CEN["Computador central (Windows) · central.ps1 · 192.168.68.10"]
        MTX["MediaMTX<br>recebe tudo"] --> OBS["OBS · coleção Robocode<br>monta o show"]
        CAM["Webcam USB<br>câmera geral"] --> OBS
        MESA["Mesa de som USB<br>banda"] --> OBS
    end
    OBS -- internet --> YT["YouTube"]
```

Todos os aparelhos enviam para o **computador central**. Por isso ele precisa ter
sempre o mesmo endereço, **192.168.68.10**: reserve esse endereço para ele no
roteador (tutorial, seção 3.4) ou rode `central.ps1 -IpFixo 192.168.68.10`.

## Ordem

1. **Computador central** (Windows): duplo clique em `INSTALAR-CENTRAL.bat`.
2. **Cada notebook de comentarista** (Windows): duplo clique em
   `INSTALAR-COMENTARISTA.bat` e digite o número: **1** no da Maria (robô P1), **2** no da Lívia (robô P2).
3. **Computador Linux das batalhas**: no terminal, dentro desta pasta,
   `./batalhas-linux.sh`.
4. **Celulares**: no RoboCam, em **CONFIG.**, ponha o nome de cada um: `plateia`,
   `apresentador`, `cel2`. O IP do central (`192.168.68.10`) é só o primeiro testado:
   o RoboCam 1.8 acha o central sozinho na rede.

Os scripts podem ser rodados de novo sem problema: eles guardam uma cópia do
que havia antes na pasta `backups-robocode`, dentro da configuração do OBS
(`%APPDATA%\obs-studio` no Windows, `~/.config/obs-studio` no Linux).

## `INSTALAR-CENTRAL.bat` → `central.ps1`

- Instala o **OBS Studio** e o **MediaMTX** (em `C:\MediaMTX`). Pede a senha de
  administrador só para isso.
- Libera o MediaMTX no **Firewall** e impede o computador de dormir.
- Deixa a rede como **Privada** (se o Windows a tiver marcado como Pública, ele
  desliga ping, Área de Trabalho Remota e compartilhamento, e o central parece
  sumido) e cria a regra **Robocode - ping**, que responde ao ping em qualquer
  perfil de rede.
- Copia a pasta `obs` para `C:\Users\<você>\obs`.
- Cria no OBS o perfil e a coleção **Robocode**, com todas as cenas. Diferenças
  para a versão do Linux:
  - **CAMPEONATO** mostra a câmera `batalha`, que vem do computador Linux. O som
    das batalhas vem junto e fica no ar em todas as cenas (cena oculta ÁUDIO VOZES);
  - **CAM geral** é a webcam USB ligada no próprio central;
  - **Mesa de som** é a entrada de áudio padrão do Windows;
  - **2 comentaristas**: a cena COMENTARISTAS põe Maria (P1, ciano) e Lívia
    (P2, rosa) lado a lado, com VS no meio; COMENTARISTA 1 e 2 (F8 e F9) mostram
    cada uma em tela cheia;
  - **CAM apresentador** vem com Compressor e Limitador, para as entrevistas
    (tutorial, seção 7.2);
  - as câmeras são lidas do MediaMTX **por TCP** (`rtsp_transport=tcp`): com o
    computador ocupado, UDP perde pacotes e o som estala.
- Contra som cortado e imagem travando (tutorial, seção 3.5): OBS com prioridade
  **acima do normal**, **taxa de bits dinâmica** (baixa sozinha se a internet
  apertar) e gravação na **mesma qualidade da transmissão** (sem codificar duas vezes).
- Cria os atalhos **MediaMTX** (também abre sozinho quando o Windows liga) e
  **OBS ROBOCODE**.
- **Não mexe na chave do YouTube**: cole no OBS, em Configurações → Transmissão.
- Pergunta o IP do **Raspberry Pi da Rave** (Enter = 192.168.0.8; `n` = sem Rave;
  ou `-Rave IP`), testa a porta 1935 dele e põe na coleção o script
  `obs\scripts\rave-raspberry.lua`: enquanto o OBS transmite, ele manda o som
  para o Pi por RTMP (`rtmp://IP:1935/live`, chave `rave`), com os mesmos
  codificadores, e tenta de novo a cada 5 s se o Pi não responder
  ([`raspberry/README.md`](../../raspberry/README.md)). O `central-linux.sh` faz o
  mesmo (`--rave IP`). A cena **TESTE RAVE** (tutorial, seção 8.4) toca uma
  música de teste e, sem transmitir, manda o som para o Pi: serve para testar à
  mão a qualquer hora. A mesma música também toca na cena **CÂMERA GERAL**.
  **Ela irá para a transmissão pública se estiver ativa durante a transmissão**;
  silencie ou remova a fonte `Música teste Rave` da cena caso não a queira no ar.
- Compila e instala o plugin nativo que alterna `RAVE` e `CÂMERA GERAL` a cada
  8–25 segundos na coleção Robocode; é preciso criar a cena de transmissão
  `RAVE` e, no Windows, preparar primeiro o compilador e os SDKs indicados no
  [README do plugin](../plugins/alternar-rave/README.md).
- Configura codificação x264 e desliga a decodificação por hardware e a
  aceleração do navegador do OBS. O OBS ainda precisa de recursos gráficos
  para compor as cenas.
- Libera câmera e microfone na privacidade do Windows, abre o OBS por alguns
  segundos e **confere** a câmera geral (testa cada webcam até uma mandar
  imagem), a mesa de som (só a escolhida: trocar sozinho por outro microfone
  seria pior) e a tela da abertura.
- Liga o **controle remoto do OBS** (WebSocket, porta 4455, com senha; mantém a
  senha se já existir) e libera a porta no Firewall. A mensagem final mostra
  endereço, porta e senha para o app **OBS Blade** (`apps/OBS-Blade.apk`;
  tutorial, seção 8.7).

Envia para o YouTube em **1280 × 720 a 2500 kbps, áudio mono a 96 kbps** (as cenas continuam montadas em
1920 × 1080, sem cortes). Opções: `-Webcam "nome"`, `-MesaDeSom "nome"`,
`-TaxaKbps 1800` (internet mais fraca), `-IpFixo 192.168.68.10`.

## `INSTALAR-COMENTARISTA.bat` → `comentarista.ps1`

- Instala o **OBS Studio**, tira a economia de energia do Wi-Fi e impede o
  notebook de dormir na tomada.
- Cria no OBS o perfil e a coleção **Comentarista**: tela inteira, webcam no canto
  superior esquerdo (480 × 360), microfone padrão do Windows (o headset),
  1280 × 720 a 30 fps, 3000 kbps, áudio mono, envio SRT (para o central, que ele
  acha na rede ou, se não achar, pergunta) como `coment1` ou `coment2`
  com latência de **600 ms** (folga para o Wi-Fi), e OBS com prioridade acima do normal.
- Usa o codificador da placa de vídeo (NVIDIA, AMD ou Intel). Se ele não servir,
  o próprio OBS volta para o x264.
- Libera câmera e microfone na **privacidade do Windows** (sem isso o OBS vê a
  câmera, mas não recebe imagem) e cria uma regra no **Firewall** para o OBS não
  receber conexões da rede (ele só envia; assim o Windows não pergunta nada).
- **Confere as fontes no OBS:** testa cada webcam até uma mandar imagem (e grava
  o identificador exato que o OBS usa, não o nome do Windows); testa a tela em
  cada método de captura (automático, "Windows 10" e DXGI) e, se todos ficarem
  pretos, põe o OBS na placa de vídeo integrada e testa de novo; mede se o
  microfone manda som (o padrão do Windows primeiro, depois os outros).
- Testa se a MediaMTX do central responde no IP informado: manda só o primeiro pacote do aperto de mão SRT para a porta 8890, a mesma que os aparelhos usam (ping e RTSP não servem, porque o Firewall do central pode bloqueá-los).
- Cria o atalho **TRANSMITIR COMENTARISTA N**: acha o central na rede, abre o OBS e já começa a transmitir.

Opções: `-Numero 2`, `-Servidor 192.168.68.10` (responde a pergunta do IP), `-Webcam "nome"` (preferida), `-Microfone "nome"`, `-TaxaKbps 3000`,
`-LatenciaMs 200` (notebook no cabo; use o mesmo valor no `batalhas-linux.sh`).

## `batalhas-linux.sh`

- Instala o OBS se faltar (pacman ou apt).
- Cria o perfil e a coleção **Batalhas** (não mexe nos outros perfis): captura da
  tela + som do computador (mono), 1920 × 1080 a 30 fps, 8000 kbps, envio SRT para o
  central com o nome `batalha`, latência de 600 ms (a mesma dos comentaristas,
  para a voz deles bater com a imagem). Usa a placa de vídeo (VAAPI) quando dá.
- Acha o central na rede (ou pergunta o IP) e confere a tela e o som do computador no OBS (toca
  um tom curto). No Wayland, o sistema pergunta qual tela compartilhar durante
  essa conferência: escolha a do programa do campeonato. No X11 usa a captura
  XSHM, que não pergunta.
- Cria no menu o atalho **Robocode · Transmitir batalhas**: acha o central na rede, abre o OBS e já transmite.

Opções: `--servidor IP` (responde a pergunta do IP), `--taxa 8000`, `--nome batalha`, `--latencia 200` (só com os
notebooks dos comentaristas no cabo).

## O que foi testado e o que não foi

Os registros e as fotos do teste no Windows estão em
[`testes/windows`](../testes/windows) e explicados no tutorial, apêndice
"O teste dos scripts no Windows".

| Parte | Situação |
|---|---|
| `batalhas-linux.sh` | **Testado** neste computador Linux, numa pasta de configuração separada: o OBS abriu, codificou pela placa de vídeo e enviou tela (1920 × 1080, 30 fps) e som **mono a 96 kbps** (conferido no que chegou) para um MediaMTX de teste. Também rodado duas vezes seguidas: a cópia de segurança vai para `backups-robocode` e o OBS abre o perfil novo. |
| Sintaxe dos dois `.ps1` | **Verificada** com o analisador do PowerShell, incluindo compatibilidade com o PowerShell 5.1 do Windows. |
| Modelos de coleção do OBS | **Verificados**: depois de preenchidos como o script faz, são JSON válido e sem marcadores sobrando. |
| `central.ps1` no Windows | **Testado** num Windows 11 Pro de verdade (máquina virtual do WinBoat, PowerShell 5.1), copiando a pasta `obs` como de um pendrive. Instalou OBS 33.0.3 (winget) e MediaMTX 1.22.1, criou as regras do Firewall, o plano de energia e os atalhos (inclusive o de abrir sozinho), e montou perfil e coleção: 1920 × 1080 → 1280 × 720, 2500 kbps, mono 96 kbps, 13 cenas, compressor e limitador no apresentador, controle remoto ligado. O OBS abriu com tudo isso; as cenas foram fotografadas e aparecem certas, com a fonte pixelada e as telas em `C:\Users\…\obs`. Rodado de novo: guarda cópia do que havia e mantém a chave e a senha. |
| `comentarista.ps1` no Windows | **Testado** na mesma máquina como comentarista 1. O atalho **TRANSMITIR COMENTARISTA 1** abriu o OBS já transmitindo (3000 kbps, 0 quadros perdidos) e o MediaMTX do central recebeu `coment1`; o OBS do central leu `coment1` com vídeo H.264 e som AAC. |
| Problemas achados no teste e já corrigidos | O endereço do central saía em branco quando a rede não era `192.168.*`. O Windows perguntava "Deseja permitir que redes… acessem este aplicativo?" ao abrir o OBS do central; quem clicasse em Cancelar bloqueava o controle remoto. Agora o script libera o programa OBS no Firewall e apaga bloqueios antigos (testado: a pergunta não aparece mais). |
| Ajustes contra som cortado (depois do teste no Windows) | **Câmeras por TCP testadas** num OBS 33.0.3 separado neste Linux: o OBS leu `ffmpeg_options: rtsp_transport=tcp` e o MediaMTX registrou `is reading … with TCP`. **Prioridade:** com o `global.ini` criado antes da primeira abertura, o OBS abriu normalmente e manteve `ProcessPriority=AboveNormal`. `DynamicBitrate` e `RecQuality=Stream` são as mesmas chaves que o OBS 33 grava no perfil. Sintaxe e analisador de novo sem problemas. **Não rodado de novo no Windows:** a prioridade só tem efeito lá; confira em Configurações → Avançado na primeira instalação. |
| Menus de um comando (`instalar.sh`, `instalar.ps1`) | **Testados baixando do GitHub.** Linux: `curl … \| bash` num terminal, escolhendo pelo teclado; baixou os 32 arquivos (3,3 MB, sem APKs) e rodou o `comentarista-linux.sh`. Windows (WinBoat): `irm … \| iex` baixou os mesmos 32 arquivos em 9 s, com os acentos certos; o menu respondeu às setas e ao Enter e rodou o `batalhas.ps1`, que instalou o OBS e criou o perfil Batalhas (o OBS abriu com a tela e o som do computador). Depois o WinBoat foi limpo de novo. |
| `central-linux.sh`, `comentarista-linux.sh` | **Testados** neste Linux numa pasta pessoal falsa e sem sudo (`--sem-sistema`). O OBS abriu a coleção Robocode gerada, com as 11 cenas desenhando. O comentarista transmitiu `coment2` por SRT para um MediaMTX de teste, aberto pelo próprio comando do atalho. **Não testados:** o firewall (ufw/firewalld) e a instalação de pacotes. |
| O que o teste **não** cobre | A janela do Windows pedindo permissão de administrador (no WinBoat ela está desligada), webcam, microfone e mesa de som de verdade (foram usados aparelhos de teste), notebooks com duas placas de vídeo de verdade (a troca para a placa integrada está no script, mas não foi vista funcionando) e a rede da escola. |
| Conferência das fontes no Windows | **Testada** no WinBoat (OBS 33.0.3), com uma câmera e um microfone de teste repassados pelo RDP (um vídeo gerado e um tom, sem usar os aparelhos de ninguém). Comentarista: achou a câmera (que o Gerenciador de Dispositivos nem listava: o jeito antigo, pelo nome, falharia), a tela e o microfone (−35 dB). Nessa máquina o método automático da captura de tela dava **imagem preta**: o script passou sozinho para o método "Windows 10", e a foto da cena saiu com a tela inteira e a câmera no canto. Batalhas: tela e som do computador (tom a −18 dB). Central: câmera geral, mesa de som e página da abertura. Sem a câmera ou sem som, a linha sai **XX** com a explicação. A pergunta do Firewall não apareceu (conferido por fotos da tela durante o teste). O OBS fecha normalmente no fim. |
| Conferência das fontes no Linux | **Testada** neste Linux numa pasta pessoal separada, numa tela X11 virtual: batalhas (captura XSHM e tom a −18 dB), comentarista e central com a webcam escondida (a linha sai **XX** com a explicação) e um microfone de teste (−35 dB). A página da abertura ficou preta na tela virtual (sem placa de vídeo) e o script desligou a aceleração do navegador sozinho, e aí ela apareceu. O OBS fecha normalmente (sem pedir "modo de segurança" depois). **Não testados:** a janela do Wayland para escolher a tela e uma webcam de verdade no Linux. |
| Teste do central pelo SRT | **Testado** contra o central de verdade (192.168.68.58), daqui e do PowerShell 5.1 do WinBoat: a MediaMTX respondeu ao primeiro pacote do aperto de mão (nada foi transmitido); um endereço sem MediaMTX não respondeu. O teste antigo, pela porta 8554, dava "não respondeu" nesse central, que bloqueia RTSP e ping no Firewall. |
| Rede Privada e ping no central | **Testados** no WinBoat: com a rede forçada para Pública, o script a passou para Privada e criou a regra do ping (entrada, ICMP tipo 8, todos os perfis); rodando de novo, a regra não duplica. A máquina de teste foi devolvida como estava. |
| Busca do central na rede | **Testada** contra a MediaMTX deste computador Linux (192.168.68.51, rede /22). Linux: achou pelo endereço conhecido na hora e, varrendo os 1021 endereços da rede, em 0,02 s; sem central, desiste em 3,3 s e o instalador pergunta o IP; o comando do atalho gravou o endereço novo no perfil e abriu o programa. Windows (WinBoat, PowerShell 5.1): achou em 14 ms pelo endereço conhecido e em 0,4 s varrendo a /22; o atalho com o endereço antigo errado achou o central, gravou o novo e abriu o programa. RoboCam 1.8 num Moto g53: com o IP errado de propósito, achou o central sozinho ao tocar em TRANSMITIR, guardou o endereço e transmitiu. **Não testado:** com o central de verdade no dia. |
| Pergunta do IP | **Testada**: recusa `abc` e `10.0.0.300`, Enter fica com `192.168.68.10`, aceita um IP digitado; `ROBOCODE_SERVIDOR` inválido para o script com uma mensagem clara. |

Para refazer os modelos depois de mudar as cenas no Linux:
`~/.venv/bin/python obs/ferramentas/gerar_modelos.py`.
