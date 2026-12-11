# Transmissão do Campeonato de Robocode: passo a passo

Este roteiro monta, do zero, a transmissão do campeonato para o YouTube: o
roteador, o computador central, o computador das batalhas, os notebooks dos
comentaristas, os celulares, o áudio e o OBS, com as transições e telas no
visual do Robocode Championship Manager.

Quase toda a configuração é feita por **scripts** que ficam na pasta
`obs/instalar`. Este roteiro diz quando rodar cada um, o que conferir depois e
o que fazer à mão quando um script não der conta.

**Com internet, um comando só instala qualquer computador.** Ele abre um menu
para escolher o papel daquele computador (central, comentarista 1 ou 2,
batalhas) e funciona no Windows e no Linux:

| Sistema | Onde | Comando |
|---|---|---|
| Windows | PowerShell | `irm https://raw.githubusercontent.com/ensismoebius/robocode/main/instalar.ps1 \| iex` |
| Linux | Terminal | `curl -fsSL https://raw.githubusercontent.com/ensismoebius/robocode/main/instalar.sh \| bash` |

Sem internet, use o pendrive, como nas seções 3.2, 4.2 e 5.2. Os dois jeitos
rodam os mesmos scripts.

---

## Sumário

0. [Como tudo se liga](#0-como-tudo-se-liga)
1. [Uma semana antes](#1-uma-semana-antes)
2. [O roteador](#2-o-roteador)
3. [O computador central (Windows)](#3-o-computador-central-windows)
4. [O computador das batalhas (Linux)](#4-o-computador-das-batalhas-linux)
5. [Os notebooks dos comentaristas](#5-os-notebooks-dos-comentaristas)
6. [Os celulares (RoboCam)](#6-os-celulares-robocam)
7. [O áudio e o atraso](#7-o-áudio-e-o-atraso)
8. [O OBS do computador central, por dentro](#8-o-obs-do-computador-central-por-dentro)
9. [Ensaio geral](#9-ensaio-geral)
10. [No dia](#10-no-dia)
11. [Apêndice: parâmetros das telas](#11-apêndice-parâmetros-das-telas)

---

## 0. Como tudo se liga

Cada computador tem **uma só tarefa**. Antes, um computador só rodava as
batalhas, recebia todas as câmeras e transmitia para o YouTube, e o som e a
imagem saíam picotados. Agora o trabalho é dividido:

| Quem | Faz o quê | Envia como | Script |
|---|---|---|---|
| **Computador central** (Windows) | Recebe tudo, monta o show no OBS e transmite para o YouTube. A webcam da câmera geral e a mesa de som ficam ligadas nele. | — | `INSTALAR-CENTRAL.bat` |
| **Computador das batalhas** (Linux) | Só roda o programa do campeonato, no projetor. Envia a tela e o som do programa. | `batalha` | `batalhas-linux.sh` |
| **2 notebooks dos comentaristas** (Windows) | Enviam a tela, o rosto e a voz de cada comentarista. O 1 comenta o robô P1; o 2, o robô P2. | `coment1` e `coment2` | `INSTALAR-COMENTARISTA.bat` |
| **Celular do apresentador** | Envia a voz (e a imagem) de quem apresenta. | `apresentador` | app RoboCam |
| **Celular da plateia** | O repórter anda pela plateia entrevistando. | `plateia` | app RoboCam |
| **Celular do palco** | Filma a banda. | `cel2` | app RoboCam |

```mermaid
flowchart TD
    NET["Internet da escola"] -- "cabo → porta WAN" --> R
    R["Roteador TP-Link AX1500<br>192.168.68.1"]

    LNX["Computador das batalhas (Linux)<br>programa do campeonato<br>envia: batalha"] -- "cabo → porta LAN" --> R
    LNX -- HDMI --> TELAO["Telão / projetor"]
    NB["2 notebooks dos comentaristas<br>tela + rosto + voz<br>coment1 e coment2"] -- "cabo → porta LAN<br>(ou Wi-Fi 5 GHz Dedanha)" --> R
    AP["Celular do apresentador<br>apresentador · entrevistas<br>e controle (OBS Blade)"] -- "Wi-Fi 2,4 GHz<br>ROBOCODE-MOVEL" --> R
    PAL["Celular do palco<br>cel2"] -- "Wi-Fi 5 GHz<br>Dedanha" --> R
    PLA["Celular da plateia<br>plateia"] -- "Wi-Fi 2,4 GHz<br>ROBOCODE-MOVEL" --> R
    R -- "cabo → porta LAN" --> CEN

    subgraph CEN["Computador central (Windows) · 192.168.68.10"]
        MTX["MediaMTX<br>recebe todas as transmissões"] --> OBS["OBS · coleção Robocode<br>monta o show"]
        WEB["Webcam USB<br>câmera geral"] --> OBS
        MESA["Mesa de som USB<br>banda"] --> OBS
    end

    OBS -- "internet (pelo roteador)" --> YT["YouTube"]
```

**O caminho do vídeo.** Cada aparelho envia sua imagem pela rede para o
**MediaMTX**, um programa que roda no computador central e serve de "central
de recebimento". O OBS do central lê cada transmissão dessa central. Só a
**câmera geral** (uma webcam USB) entra direto no central, sem passar pela rede.

**O caminho do áudio.**
- **Comentaristas:** headset no notebook. A voz vai junto com a imagem.
- **Apresentador:** microfone de lapela no celular dele. A voz vai junto com a imagem.
- **Som das batalhas** (tiros, músicas, efeitos): vai junto com a tela do
  computador das batalhas.
- **Plateia:** microfone sem fio no celular do repórter.
- **Banda:** cabo até a mesa de som, que entra no central por USB.

**Endereços usados neste roteiro**

| O quê | Endereço ou nome |
|---|---|
| Roteador | `192.168.68.1` |
| Computador central | **`192.168.68.10`** (reservado; os aparelhos acham o central sozinhos, seção 2.4) |
| Computador das batalhas | qualquer um (ele só envia, ninguém se conecta nele) |
| Nomes das transmissões | `batalha`, `coment1`, `coment2`, `apresentador`, `plateia`, `cel2` |

O comentarista 1 comenta o robô **P1** (cor ciano); o 2, o robô **P2** (cor rosa).

---

## 1. Uma semana antes

### 1.1 YouTube

1. Entre no YouTube com a conta do canal da escola e abra o **YouTube Studio**.
2. Clique em **Criar → Transmitir ao vivo**.
3. Na primeira vez, o YouTube pede a verificação por telefone e pode levar
   **até 24 horas** para liberar as transmissões. Por isso, faça com antecedência.
4. Já liberado, crie a transmissão (título, descrição, miniatura) e anote a
   **chave de transmissão**. Ela é secreta: não mostre na tela nem no telão.
5. Nas configurações da transmissão, em **Latência**, escolha **Normal** ou
   **Baixa**. **Não use Ultrabaixa:** ela deixa pouca reserva no aparelho de
   quem assiste, e a imagem trava a cada oscilação da internet da escola.

### 1.2 Autorizações

- **Imagem dos alunos.** Recolha as autorizações de uso de imagem assinadas
  pelos responsáveis dos menores que vão aparecer: times, plateia e bandas.
  Quem não tiver autorização não deve ser filmado pelo celular da plateia.
- **Músicas.** Músicas com direitos autorais (temas dos times, covers das
  bandas, música do intervalo) podem fazer o YouTube silenciar ou derrubar a
  transmissão. Prefira músicas livres no intervalo e combine com as bandas.

### 1.3 Lista de equipamentos

| Item | Quantidade | Observação |
|---|---|---|
| **Computador central** com Windows 10 ou 11 | 1 | Veja os requisitos na seção 3.1 |
| **Computador das batalhas** com Linux | 1 | O que já roda o programa do campeonato |
| Notebooks dos comentaristas, com Windows | 2 | Com webcam |
| Celulares Android 5.0 ou mais novo | 3 | Palco (`cel2`), plateia e apresentador |
| Cabo de rede Cat5e ou Cat6, comprido | 5 | Internet da escola → roteador; roteador → central; roteador → computador das batalhas; roteador → cada notebook dos comentaristas (recomendado, seção 2.1) |
| Adaptador de rede **USB 3.0 Gigabit** com chip **Realtek RTL8153** (ex.: TP-Link UE300) | se precisar | Para computador sem porta de rede. **Não use adaptador USB 1.1/2.0 de 100 Mbit/s** (ex.: CH9200): é lento demais |
| Cabo HDMI | 1 | Computador das batalhas → projetor |
| Webcam USB | 1 | A câmera geral, ligada no central. Cabo de extensão USB se o central ficar longe de onde ela filma |
| **Headset USB** (fone com microfone na haste) | 2 | Um por comentarista. O microfone do notebook capta o som da arena. **Nada de fone Bluetooth** (seção 5.1) |
| Microfone **de mão** com plugue do celular (USB-C, ou P2 de **3 anéis**), ou kit **sem fio** com receptor USB-C | 1 | Para o celular do apresentador, que entrevista os times (seção 6.6) |
| Kit de microfone de lapela **sem fio com 2 transmissores** e receptor USB-C ou Lightning | 1 | Para o celular da plateia |
| Mesa de som pequena **com saída USB** (ex.: Behringer Xenyx Q802USB, Yamaha AG06) | 1 | Só se houver banda |
| Tripé ou garra para celular | 1 | Para o celular do palco |
| Estabilizador (gimbal) ou cabo de apoio | 1 | Para o celular da plateia |
| Carregadores, power banks e extensões elétricas | vários | Tudo transmite o tempo todo |
| Pendrive | 1 | Para levar a pasta `obs` aos computadores |
| Fita adesiva | 1 | Prender cabos no chão |
| Walkie-talkies | 2 | Opcional: falar com o repórter da plateia |

---

## 2. O roteador

O roteador é a rede só da transmissão. Configure-o primeiro: todo o resto depende dele.

### 2.1 Ligação

1. Cabo da **internet da escola** → porta **WAN** do roteador (a de cor diferente).
2. Cabos do **computador central** e do **computador das batalhas** → portas **LAN**.
3. **Recomendado:** os **2 notebooks dos comentaristas** por cabo, nas duas
   portas **LAN** que sobram (o roteador tem 4). Notebook sem porta de rede:
   use o adaptador USB 3.0 da seção 1.3. Com os notebooks no cabo, o Wi-Fi fica
   só para os celulares, e a voz dos comentaristas não corta quando o Wi-Fi
   oscila. Nesse caso, use latência 200 nos notebooks e no computador das
   batalhas (seção 7.3).
4. Ligue o roteador na tomada e espere 2 minutos.

**Se a escola não tiver um ponto de rede com internet**, veja a [seção 2.7](#27-sem-cabo-de-internet-na-escola).

### 2.2 Primeiro acesso

1. Num computador ligado ao roteador pelo cabo, abra o navegador em
   **http://tplinkwifi.net** (ou **http://192.168.0.1**).
2. Se for a primeira vez, crie a senha de administrador. Se o roteador já foi
   usado e ninguém sabe a senha, aperte o botão **Reset** com um clipe por
   uns 10 segundos, até as luzes piscarem, e espere ele reiniciar.
3. Se aparecer o assistente de configuração rápida:
   - tipo de conexão: **IP dinâmico**;
   - pode pular a parte do Wi-Fi, que será configurada abaixo.

Os nomes dos menus variam um pouco entre as versões do AX1500 (Archer AX10,
AX12 e outros). Procure as opções pelo nome. Quase todas ficam em **Avançado**.

### 2.3 Mude o endereço do roteador

**Por quê:** o roteador vem com endereços `192.168.0.x`, os mesmos de muitas
redes domésticas e escolares. Se um computador estiver ligado a duas redes com
a mesma faixa, ele se confunde.

1. **Avançado → Rede → LAN**.
2. Endereço IP: **`192.168.68.1`**. Deixe a máscara como estiver.
3. Salve. O roteador reinicia.
4. A partir daqui, acesse o roteador em **http://192.168.68.1**.

Se a rede da escola já usar `192.168.68.x`, escolha outra faixa (por exemplo
`192.168.77.1`) e troque `68` por `77` em todo o resto deste roteiro.

### 2.4 Reserve o endereço do computador central

**Por quê:** os celulares, os notebooks e o computador das batalhas enviam
tudo para o computador central. O endereço dele não pode mudar.

1. Descubra o **endereço MAC** da placa de rede do central: abra o Prompt de
   Comando e rode `getmac /v`. Use a linha "Ethernet".
2. No roteador: **Avançado → Rede → Servidor DHCP → Reserva de endereço → Adicionar**.
3. MAC do central, IP **`192.168.68.10`**. Salve.
4. Desconecte e reconecte o cabo do central e confira com `ipconfig`.

Se o roteador não tiver reserva de endereço, o script do central fixa o IP
(seção 3.2, opção `-IpFixo`).

**Os aparelhos acham o central sozinhos**, como o OBS Blade acha o OBS: os atalhos
**TRANSMITIR** dos notebooks e do computador das batalhas (Windows e Linux) e o RoboCam
(versão 1.8) procuram na rede o computador cuja MediaMTX responde, testando primeiro o
último endereço que usaram. Ao abrir o atalho, uma janela mostra "Procurando o computador
central na rede..." por um instante e o OBS abre já transmitindo para o central achado. Se o
central ainda estiver desligado, a janela espera e o OBS abre sozinho assim que ele
aparecer; o RoboCam fica em **CONECTANDO…** e se conecta sozinho. Mesmo assim, reserve o
endereço: com ele fixo, a busca é instantânea e o OBS Blade acha o central sempre no mesmo lugar.

### 2.5 Wi-Fi

**Avançado → Sem fio → Configurações sem fio:**

1. **Desligue o Smart Connect.** Cada banda passa a ter um nome próprio.
2. **5 GHz** (celular do palco, e os notebooks dos comentaristas se não estiverem no cabo):
   - Nome (SSID): **`Dedanha`**
   - Senha: forte, só para a equipe.
   - Canal: **36, 40, 44 ou 48**, fixo. Não use "Automático" nem canais acima de 48:
     alguns desses canais podem desligar sozinhos durante o uso.
   - Largura de canal: **40 MHz**.
3. **2,4 GHz** (os celulares que andam: plateia e apresentador. Alcança mais longe que 5 GHz):
   - Nome (SSID): **`ROBOCODE-MOVEL`**
   - Senha: forte.
   - Canal: **1, 6 ou 11**, fixo. Largura de canal: **20 MHz**.
4. **Na escola, antes do evento,** escolha os canais mais vazios. Instale num
   celular um app de análise de Wi-Fi (por exemplo **WiFiman** ou **Wi-Fi Analyzer**),
   veja quais canais as redes da escola ocupam e escolha os mais livres.

### 2.6 Outros ajustes

- **Rede de convidados:** desligada.
- **Isolamento de AP / isolamento de clientes:** desligado, se existir.
  Os aparelhos precisam enxergar o computador central.
- **WPS:** desligado.
- **Firmware:** em **Avançado → Sistema → Atualização de firmware**, atualize **antes** do dia.
- **Não divulgue estas redes.** Se a plateia entrar nelas, as câmeras perdem
  espaço. Para o público, use a rede da escola.

### 2.7 Sem cabo de internet na escola

Se não houver ponto de rede com internet, o roteador fica só como rede das
câmeras, e a internet do **computador central** vem por outro caminho: o Wi-Fi
da escola ou um celular ligado por USB, com ancoragem.

O problema: o central tenta usar o roteador (sem internet) para chegar ao
YouTube. Diga a ele para usar o cabo **só** para a rede local:

1. Painel de Controle → Central de Rede → Alterar configurações do adaptador.
2. Clique com o botão direito em **Ethernet** → Propriedades → **Protocolo IP Versão 4** → Propriedades → **Avançado**.
3. Desmarque **Métrica automática** e digite **9999**.

Confira no Prompt de Comando: `ping youtube.com` deve responder, e
`ping 192.168.68.1` também. Garanta **pelo menos 10 Mbit/s de upload** no
caminho da internet: teste em um site de medição de velocidade.

---

## 3. O computador central (Windows)

### 3.1 Requisitos

O central decodifica seis transmissões ao mesmo tempo (dois comentaristas,
três celulares e a tela das batalhas) e codifica a saída para o YouTube.

- **Placa de vídeo dedicada** (NVIDIA ou AMD) ou um processador recente com
  vídeo integrado forte. É ela que decodifica e codifica o vídeo.
- **16 GB de RAM.**
- **Porta de rede Gigabit**, ligada ao roteador **por cabo**.
- **Windows 10 ou 11**, com uma conta de administrador à mão (a senha é pedida
  uma vez, para instalar).
- Uma tela para você operar o OBS. O projetor fica no computador das batalhas.

### 3.2 Rode o script

**Com internet:** abra o PowerShell, rode
`irm https://raw.githubusercontent.com/ensismoebius/robocode/main/instalar.ps1 | iex`
e escolha **Computador CENTRAL** no menu. Depois, siga do passo 3.
Se o central for Linux, use o comando do Linux (seção 0): ele roda o
`central-linux.sh`, que faz o mesmo.

**Pelo pendrive:**

1. Copie a pasta `obs` inteira do pendrive para o computador (a Área de
   Trabalho serve). Não separe as subpastas.
2. Abra `obs\instalar` e dê **duplo clique** em **`INSTALAR-CENTRAL.bat`**.
3. Quando o Windows pedir permissão de administrador, clique em **Sim**.
4. Espere a mensagem **=== Pronto! ===** e leia o que ela diz.

O script faz, nesta ordem:

```mermaid
flowchart LR
    A["Instala o OBS Studio<br>e o MediaMTX"] --> B["Libera o MediaMTX<br>no Firewall"]
    B --> C["Impede o computador<br>de dormir"]
    C --> D["Copia a pasta obs para<br>C:\Users\você\obs"]
    D --> E["Cria no OBS o perfil<br>e a coleção Robocode"]
    E --> T["Abre o OBS e testa a câmera geral,<br>a mesa de som e as telas"]
    T --> F["Atalhos MediaMTX<br>e OBS ROBOCODE"]
    E -.-> R["Pergunta o IP do<br>Raspberry Pi da Rave"]
```

- O **MediaMTX** fica em `C:\MediaMTX` e passa a **abrir sozinho** quando o
  Windows liga (minimizado na barra de tarefas).
- O OBS monta as cenas em 1920x1080 e envia para o YouTube em **1280x720 a
  30 fps, 2500 kbps**, usando a placa de vídeo para codificar (seção 3.4).
- Para o som não cortar e a imagem não travar, o OBS fica com prioridade
  **acima do normal**, **baixa a taxa de bits sozinho** quando a internet
  aperta e lê as câmeras do MediaMTX **por TCP** (seção 3.5).
- A rede fica como **Privada** e o central **responde ao ping**. Quando o
  Windows acha que a rede é nova, ele a marca como Pública e desliga ping,
  Área de Trabalho Remota e compartilhamento: de fora, o central parece sumido,
  mesmo transmitindo. A regra do ping vale em qualquer rede.
- **O script confere se tudo funciona** (seção 5.2, "Como o script confere as
  fontes"): abre o OBS por alguns segundos e testa a **câmera geral** (chega
  imagem?), a **mesa de som** (chega som? deixe-a ligada, com um microfone
  aberto) e a tela da **abertura**. O que funcionou aparece com **OK**; o que
  não funcionou, em vermelho com **XX** e o que fazer.
- A webcam USB e a mesa de som são procuradas sozinhas. Para escolher outras:
  abra o PowerShell na pasta `obs\instalar` e rode, por exemplo,
  `.\central.ps1 -Webcam "USB2.0 PC CAMERA" -MesaDeSom "USB Audio CODEC"`.
- Sem reserva de endereço no roteador (seção 2.4): `.\central.ps1 -IpFixo 192.168.68.10`.
- **Raspberry Pi da Rave** (imagens que dançam com a música, pasta
  [`raspberry/`](../raspberry/README.md)): o script pergunta o IP do Pi
  (**Enter** = 192.168.0.8; **n** = sem Rave) e testa se ele responde. No
  central Linux (`central-linux.sh`), ele **acha o Pi sozinho** na rede, e o
  atalho **Robocode · OBS central** procura de novo a cada vez que abre e corrige
  o IP se a rede mudou: não é preciso fazer nada no dia. Enquanto o
  OBS transmite, o script `obs\scripts\rave-raspberry.lua` manda o som do
  programa também para o Pi, com os mesmos codificadores da transmissão (nada a
  mais no central, e o YouTube não é afetado). Se o Pi estiver desligado, o OBS
  tenta de novo a cada 5 s. Para trocar o IP depois: OBS → **Ferramentas →
  Scripts** → `rave-raspberry.lua`. Sem perguntar: `.\central.ps1 -Rave 192.168.0.8`.
  **Para testar a qualquer hora**, sem transmitir: ponha a cena **TESTE RAVE**
  no programa (seção 8.4, cena 8). O Pi deve passar a pulsar em 1 ou 2 segundos.

Pode rodar o script de novo quando quiser: ele guarda uma cópia do que havia
antes (na pasta `%APPDATA%\obs-studio\backups-robocode`) e **não apaga a chave do YouTube**.

### 3.3 Depois do script

1. **Chave do YouTube:** abra o atalho **OBS ROBOCODE** → **Configurações →
   Transmissão**. O serviço já está em **YouTube - RTMPS**. Se aparecer
   **Conectar conta**, clique em **Usar chave de transmissão**. Cole a chave
   anotada na seção 1.1 e clique em OK.
2. **MediaMTX:** confira que a janela dele está aberta (atalho **MediaMTX** na
   Área de Trabalho). Deixe aberta o evento todo. Cada aparelho que se conecta
   aparece numa linha como `[SRT] [conn ...] is publishing to path 'coment1'`.
3. **Endereço:** a mensagem final mostra o endereço do central. Tem de ser
   **`192.168.68.10`**. Se não for, volte à seção 2.4.
4. **Rede privada:** em Configurações → Rede e Internet → Ethernet, deixe a
   rede do roteador como **Rede privada**.
5. **Windows Update:** em Configurações → Windows Update, **pause as
   atualizações** por uma semana. Uma atualização no meio do evento derruba tudo.

### 3.4 Uma transmissão leve (internet da escola)

O que pesa na internet é a **taxa de bits**, não o tamanho da imagem. Por isso
o OBS do central tem duas resoluções diferentes:

| Configuração | Valor | Para quê |
|---|---|---|
| **Resolução base** (área de edição) | **1920x1080** | Onde as cenas foram montadas. **Não diminua**: as cenas ficam cortadas (a coluna da direita dos comentaristas e as câmeras pequenas da banda somem) e a internet não fica mais leve |
| **Resolução de saída** | **1280x720** | O que vai para o YouTube. 720p é suficiente para quem assiste |
| **Taxa de bits do vídeo** | **2500 kbps** | O peso real da transmissão |
| **Canais de áudio** | **Mono** | Nenhum microfone do evento é estéreo: dois canais só gastariam dados |
| **Taxa de bits do áudio** | **96 kbps** | Um canal só; sobra qualidade para voz e música |

O YouTube recomenda cerca de 4000 kbps para 720p a 30 fps; 2500 fica um pouco
abaixo e ainda dá imagem limpa para telas e textos.

**Escolha a taxa pela internet da escola:**
1. No computador central, ligado como vai ficar no dia, meça a velocidade de
   **upload** num site de medição (faça três vezes, em horários diferentes).
2. Use **no máximo metade** do menor upload medido. Exemplos: upload de 6 Mbit/s →
   2500 kbps; upload de 4 Mbit/s → 1800 kbps.
3. Mude em **Configurações → Saída → Taxa de bits do vídeo** (ou rode o script com
   `-TaxaKbps 1800`).
4. Na transmissão de teste, olhe em **Painéis → Estatísticas** a linha
   "Quadros perdidos (rede)". Se subir, baixe a taxa.

As câmeras e a tela das batalhas **não usam a internet**: elas vão só pela rede
do roteador até o central. Não precisa diminuir nada nelas.

Confira o OBS por dentro na [seção 8](#8-o-obs-do-computador-central-por-dentro).
As câmeras aparecem à medida que cada aparelho começa a transmitir; enquanto
não chegam, cada cena mostra uma tela de reserva ("AGUARDANDO SINAL", "SEM SINAL").

### 3.5 Som sem cortes e imagem sem travar

Som picotado e imagem travando vêm de um destes três lugares:

| Onde | Como aparece | O que resolve |
|---|---|---|
| **Wi-Fi do roteador** | Só **uma** câmera picota a imagem ou o som | Notebooks no cabo (seção 2.1), canais livres (seção 2.5), latência SRT (seção 7.3) |
| **Computador central** | **Tudo** trava junto, inclusive o som no YouTube | Esta seção |
| **Internet da escola** | Quem assiste no YouTube vê a imagem parar e carregar | Taxa de bits (seção 3.4) |

No ensaio, o OBS mostra qual é (seção 9, "Onde está o problema").

**O script do central já deixa assim:**

| Ajuste | Por quê |
|---|---|
| Prioridade do processo **Acima do normal** | O Windows não tira processador do OBS no meio da transmissão. **Alta** pode piorar o som |
| **Alterar taxa de bits dinamicamente** | Quando a internet aperta, o OBS baixa a qualidade por uns instantes em vez de perder quadros |
| Câmeras lidas do MediaMTX **por TCP** | Pelo padrão (UDP), um computador ocupado perde pacotes: imagem borrada e estalos no som. No mesmo computador, TCP não custa nada |
| Câmeras decodificadas e saída codificada **pela placa de vídeo** | O processador fica livre para o resto |
| Telas do campeonato só desenham quando aparecem | As 27 páginas não pesam todas ao mesmo tempo |
| Gravação com qualidade **A mesma da transmissão** | Grava o mesmo vídeo já codificado, sem codificar duas vezes |

**Falta fazer à mão, uma vez, no Windows do central:**

1. **Mesa de som em 48 kHz.** Painel de Controle → **Som** → aba
   **Gravação** → a mesa de som → **Propriedades → Avançado → Formato
   padrão:** **2 canais, 16 bits, 48000 Hz**. Faça o mesmo, na aba
   **Reprodução**, com o fone de monitoramento. O OBS trabalha em 48 kHz; uma
   taxa diferente causa estalos e cortes.
2. **Aprimoramentos de áudio desligados**, nas mesmas Propriedades (aba
   **Aprimoramentos**, ou **Avançado → Ativar aprimoramentos de áudio**).
3. **Só o OBS e o MediaMTX abertos.** Para conferir a transmissão no YouTube,
   use outro aparelho, nunca o central.
4. **Modo estúdio só quando precisar.** Com ele ligado, o OBS desenha duas
   cenas ao mesmo tempo.

> **Com um computador sobrando:** use-o para **assistir à transmissão no
> YouTube** com fone, de preferência pela internet de um celular, e avise o
> operador quando o som cortar. Instale nele também o `INSTALAR-CENTRAL.bat`:
> se o central travar, ele assume (cole a chave do YouTube e troque o cabo).

---

## 4. O computador das batalhas (Linux)

Este computador **só roda o programa do campeonato**, no projetor, e envia a
tela e o som do programa para o central. Ele não recebe câmeras nem transmite
para o YouTube: por isso sobra processamento para as batalhas rodarem lisas.

### 4.1 Rede e projetor

1. **Cabo de rede** até o roteador. Não use Wi-Fi: a tela das batalhas são
   8 Mbit/s sem parar, e o Wi-Fi já está ocupado com os notebooks e celulares.
2. Confira a velocidade: `ip -br link` mostra a placa (`enp…` ou `enx…`) e
   `cat /sys/class/net/enx*/speed` deve mostrar `1000`. Se a placa não
   aparecer, rode `uname -r` e veja se há uma pasta com esse nome em
   `/usr/lib/modules/`. Se não houver, o kernel foi atualizado sem reiniciar:
   **reinicie o computador**.
3. Ligue o projetor por HDMI e configure as telas como **estendidas** nas
   configurações de tela do seu ambiente.
4. O programa do campeonato abre em tela cheia **na tela em que a janela
   aparecer**: deixe o projetor como tela principal antes de abrir o programa.
   O programa não tem botão de fechar: saia com `Ctrl + Q`.
5. Instale **Java 21**, o **Robocode** e o **Robocode Championship Manager**
   seguindo o README do campeonato. Se for usar o site de inscrição, libere a
   porta `8080/TCP` no firewall deste computador (com ufw: `sudo ufw allow 8080/tcp`).

### 4.2 Rode o script

**Com internet:** no terminal,
`curl -fsSL https://raw.githubusercontent.com/ensismoebius/robocode/main/instalar.sh | bash`
e escolha **Computador das BATALHAS** no menu. Se o programa do campeonato
rodar num Windows, use o comando do Windows: ele roda o `batalhas.ps1`, que
envia a tela e o som do mesmo jeito (atalho **TRANSMITIR BATALHAS**).

**Pelo pendrive:** no terminal, dentro da pasta `obs/instalar`:

```bash
./batalhas-linux.sh
```

O script:
- instala o OBS Studio, se faltar;
- procura o **computador central** na rede; se ele estiver desligado, pergunta o
  IP: aperte Enter para `192.168.68.10`;
- cria no OBS o perfil e a coleção **Batalhas** (não mexe nos outros perfis):
  a tela inteira e o som do computador (mono), **1920x1080 a 30 fps, 8000 kbps**,
  enviados para o central com o nome `batalha`;
- codifica com a placa de vídeo (VAAPI) quando ela aceita; se não, usa o
  processador (x264). Para o teste da placa ele usa o `vainfo` (pacote
  `libva-utils`);
- **abre o OBS por alguns segundos e confere** a tela (chega imagem?) e o som
  do computador (toca um tom curto e vê se ele chega ao OBS). No Linux com
  Wayland, é nessa hora que o sistema pergunta **qual tela compartilhar**:
  escolha a do projetor (a do programa do campeonato) e marque para lembrar;
- cria no menu de aplicativos o atalho **Robocode · Transmitir batalhas**.

O envio usa latência SRT de **600 ms**, a mesma dos notebooks dos
comentaristas, para a voz deles bater com a imagem da batalha (seção 7.3).

Opções: `--servidor IP` (responde a pergunta do IP), `--taxa 6000`
(se a rede reclamar) e `--latencia 200` (só se os notebooks dos comentaristas
estiverem no cabo).

### 4.3 Primeira vez

1. Abra o programa do campeonato no projetor.
2. Abra **Robocode · Transmitir batalhas** no menu. O OBS abre e já começa a enviar.
3. A tela já foi escolhida na instalação. Se o sistema perguntar de novo
   **qual tela compartilhar**, escolha a do projetor e confirme.
4. No central, a cena **CAMPEONATO** passa a mostrar a tela das batalhas, e a
   janela do MediaMTX mostra `is publishing to path 'batalha'`.

**Tudo o que aparecer na tela compartilhada e todo som do computador vão para
o YouTube.** Ligue o **Não perturbe** do sistema e feche o que não for usado.

---

## 5. Os notebooks dos comentaristas

Cada notebook envia **uma imagem de 1280 × 720**: a tela do notebook inteira
(o que o comentarista mostra: código do robô, estatísticas, anotações), com o
rosto dele num quadro no **canto superior esquerdo**, e a voz do headset.

```mermaid
flowchart LR
    subgraph NB["Notebook do comentarista (OBS)"]
        T["Tela inteira"]
        C["Webcam<br>canto superior esquerdo"]
        H["Headset"]
    end
    NB -- "uma transmissão pelo cabo ou Wi-Fi<br>coment1 ou coment2" --> MTX["MediaMTX<br>(computador central)"]
    MTX --> OBS["OBS do central<br>cenas COMENTARISTAS<br>e COMENTARISTA 1 e 2"]
```

**Por que o rosto no canto superior esquerdo:** na cena de cada comentarista,
o central põe o nome embaixo e o "● AO VIVO" no alto à direita. O canto de cima
à esquerda é o único que fica livre.

**Quem é quem:**

| Notebook | Comentarista | Comenta | Cor na tela | Nome da transmissão |
|---|---|---|---|---|
| Notebook 1 | **Maria** | Robô **P1** | Ciano | `coment1` |
| Notebook 2 | **Lívia** | Robô **P2** | Rosa | `coment2` |

Os nomes aparecem na tela VS, nas tarjas e nas telas de reserva. Para trocar,
veja as seções 8.4 (cenas 3 e 3b).

Cole uma etiqueta com o número em cada notebook. **Quando fazer:** alguns dias
antes, com o roteador ligado. Uns 15 minutos por notebook.

### 5.1 Prepare o notebook

1. **Na tomada.** Transmitir gasta muita bateria.
2. **Ligue o cabo de rede** que vem do roteador (seção 2.1). Conecte também
   na rede **`Dedanha`** (5 GHz), que fica de reserva: com o cabo ligado, o
   Windows usa o cabo. Depois, nas configurações de Wi-Fi, **esqueça as outras
   redes** salvas: assim ele não troca de rede sozinho.
3. **Ligue o headset USB** e deixe-o como microfone padrão: Configurações →
   Sistema → Som → **Entrada** → escolha o headset. **Não use fone
   Bluetooth:** quando o microfone liga, o Windows passa o fone para um modo
   telefônico, com som abafado e cortes.
4. **Evite downloads no meio do evento:**
   - Configurações → Windows Update → **Pausar atualizações** por uma semana;
   - feche OneDrive, Google Drive e Dropbox;
   - Configurações → Rede e Internet → Wi-Fi → `Dedanha` → ligue **Conexão limitada**.

### 5.2 Rode o script

**Com internet:** abra o PowerShell, rode
`irm https://raw.githubusercontent.com/ensismoebius/robocode/main/instalar.ps1 | iex`
e escolha **COMENTARISTA 1** (no notebook da Maria) ou **COMENTARISTA 2** (no
da Lívia). Notebook com Linux: use o comando do Linux (seção 0), que roda o
`comentarista-linux.sh`.

**Pelo pendrive:**

1. Copie a pasta `obs\instalar` do pendrive para o notebook (a pasta inteira,
   com a subpasta `modelos`).
2. Dê **duplo clique** em **`INSTALAR-COMENTARISTA.bat`**.
3. Digite o **número** do comentarista (**1** no notebook da Maria, **2** no da Lívia) e aperte Enter.
4. O script procura o **computador central** na rede. Se ele estiver desligado, o
   script pergunta o IP: aperte Enter para `192.168.68.10` (ou digite outro). Tanto
   faz: o atalho procura o central de novo a cada vez que abre.
5. Quando o Windows pedir permissão de administrador, clique em **Sim**.
6. Com o **headset ligado** e a **câmera destampada**, espere: o OBS abre
   sozinho por cerca de um minuto para conferir tudo. Não mexa nele e fale
   normalmente perto do microfone.
7. Espere a mensagem **=== Pronto! ... conferidos ===**. Se aparecer alguma
   linha **XX** em vermelho, faça o que ela diz e rode o instalador de novo.

O script:
- instala o OBS Studio;
- tira a economia de energia que desliga o Wi-Fi por instantes (a imagem
  trava) e impede o notebook de dormir na tomada;
- cria no OBS o perfil e a coleção **Comentarista**: tela inteira, webcam no
  canto superior esquerdo (480 × 360), o microfone padrão do Windows (o
  headset), **1280x720 a 30 fps, 3000 kbps**, áudio **mono**, envio para o central
  com latência SRT de **600 ms**, folga para o Wi-Fi reenviar o que se perde
  (com o notebook no cabo, rode `.\comentarista.ps1 -Numero N -LatenciaMs 200`;
  seção 7.3);
- deixa o OBS com prioridade **acima do normal**;
- usa o codificador da placa de vídeo (NVIDIA, AMD ou Intel). Se ele não
  servir, o OBS volta sozinho para o x264;
- **não pega o som do notebook** (notificações, vídeos): só o headset;
- libera a câmera e o microfone na **privacidade do Windows** ("permitir que
  aplicativos da área de trabalho acessem a câmera/o microfone"): sem isso o OBS
  enxerga a câmera, mas não recebe imagem;
- **abre o OBS e confere a webcam, a tela e o microfone** (veja abaixo);
- testa se o central responde no IP informado (se o central estiver desligado,
  só avisa);
- cria na Área de Trabalho o atalho **TRANSMITIR COMENTARISTA N**, que abre o
  OBS **e já começa a transmitir**.

**Como o script confere as fontes.** O nome da webcam que o Windows mostra nem
sempre é o que o OBS enxerga, e em notebooks com duas placas de vídeo a captura
da tela costuma sair preta. Por isso o script não só escreve a configuração:
ele abre o OBS, pergunta a ele quais câmeras, telas e microfones existem e
testa cada um, ficando com o primeiro que funciona.

```mermaid
flowchart TD
    A["Abre o OBS por alguns segundos"] --> C["Câmera: testa cada webcam<br>até uma mandar imagem"]
    C --> T["Tela: testa cada método de captura<br>até a imagem não ficar preta"]
    T -->|"todos pretos"| G["Põe o OBS na placa de vídeo<br>integrada e testa de novo"]
    T --> M["Microfone: mede se chega som<br>(o padrão do Windows primeiro)"]
    G --> M
    M --> S["Fecha o OBS e grava na coleção<br>o que funcionou"]
    S --> R["Mostra OK ou XX para cada fonte"]
```

Uma foto de uma fonte conta como imagem quando pelo menos 2% dela está acesa
(o cursor do mouse sozinho não basta). O microfone conta quando manda algum
som, mesmo o chiado da sala: um microfone desligado manda silêncio absoluto.
Durante o teste o obs-websocket fica ligado só por alguns segundos, com uma
senha aleatória, e o script cria uma regra no Firewall para o OBS não receber
conexões da rede (ele só envia), o que também evita a pergunta do Windows.

Se a conta do notebook não for de administrador, tudo bem: a senha de
administrador é pedida só para instalar, e o OBS é configurado na conta de
quem vai usar.

### 5.3 Teste

Com o MediaMTX aberto no central:

1. Duplo clique em **TRANSMITIR COMENTARISTA N**.
2. Confira **no notebook**:
   - a tela aparece inteira, com o rosto no canto de cima à esquerda;
   - a barra do **Microfone** no mixer se mexe quando o comentarista fala,
     chegando ao **amarelo** sem encostar no **vermelho** (ajuste o volume do
     microfone nas configurações de som do Windows);
   - no rodapé, o tempo de transmissão e um quadradinho verde.
3. Confira **no central**: a janela do MediaMTX mostra
   `is publishing to path 'coment1'`, e a cena **COMENTARISTA 1** mostra a tela
   do notebook com o rosto no canto.
4. Peça ao comentarista que se sente como vai ficar no dia e ajuste a webcam
   para o rosto ficar no centro do quadro.

**Se não funcionar:**

| O que aparece | O que fazer |
|---|---|
| A câmera fica preta | Rode o instalador de novo (ele testa e escolhe a webcam que manda imagem) e leia a linha da **Câmera**. Câmera com tampa ou botão de privacidade? Teams, Zoom ou o app Câmera abertos? |
| A tela fica preta | Rode o instalador de novo: ele testa os métodos de captura e, se preciso, põe o OBS na placa de vídeo integrada. |
| Erro de conexão logo ao abrir | Confira se o notebook está na rede `Dedanha` e se o MediaMTX está aberto no central. |
| O envio falha com erro de codificador | **Configurações → Saída → Codificador de vídeo → Software (x264)**. |
| A imagem chega, a voz não | O headset não é o microfone padrão do Windows (seção 5.1, passo 3). Feche e abra o OBS depois de mudar. |
| Conecta, mas a imagem ou a voz trava | Rede fraca: ligue o notebook no cabo (seção 2.1), ou aproxime o roteador da mesa e tire obstáculos do caminho. Se continuar, rode o script com `-TaxaKbps 2000`. |
| O texto da tela não dá para ler na transmissão | Aumente o zoom ou a fonte no notebook. |

> **O rosto pode ser maior.** Na cena COMENTARISTAS a imagem do notebook
> aparece reduzida, e o rosto também. Se ficar pequeno demais, no OBS do
> notebook: botão direito em **Câmera** → **Transformar → Editar
> transformação…** → caixa de **640 × 480**. Não passe disso: o quadro começa
> a cobrir o que o comentarista mostra na tela.

### 5.4 Configuração à mão (se o script não rodar)

No OBS do notebook, com o perfil novo:

| Onde | Campo | Valor |
|---|---|---|
| Configurações → Vídeo | Resolução base e de saída | **1280x720**, 30 fps |
| Configurações → Áudio | Canais | **Mono** |
| | Áudio do desktop | **Desativado** |
| | Áudio do microfone ou auxiliar | **o headset** |
| Configurações → Saída (modo Simples) | Taxa de bits do vídeo | 3000 Kbps |
| | Codificador | o da placa de vídeo, ou x264 |
| Configurações → Transmissão | Serviço | **Personalizado…** |
| | Servidor | `srt://192.168.68.10:8890?streamid=publish:coment1&latency=600000&pkt_size=1316` (troque `coment1` pelo número do notebook; no cabo, `latency=200000`) |
| | Chave de transmissão | vazia |
| Configurações → Avançado | Reconectar automaticamente | marcado, atraso 2 s |
| | Prioridade do processo | **Acima do normal** |

Fontes da cena: **Captura de monitor** (botão direito → **Transformar → Ajustar
à tela**) e, **acima dela**, **Dispositivo de captura de vídeo** (a webcam) em
posição **0, 0**, tipo de limites **Ajustar**, caixa **480 × 360**.

### 5.5 No dia do evento

Em cada notebook, nesta ordem:

1. Notebook **na tomada** e no **cabo de rede** (ou no Wi-Fi **`Dedanha`**).
2. Headset USB ligado.
3. **Ligue o Não perturbe** do Windows e **feche** WhatsApp, e-mail, redes
   sociais e tudo o que não for usado. **Tudo o que aparecer na tela vai para o YouTube.**
4. Duplo clique em **TRANSMITIR COMENTARISTA N**. Pode minimizar o OBS, mas
   **não feche** até o fim.
5. Se o Wi-Fi cair, o OBS reconecta sozinho. Não precisa fazer nada.

---

## 6. Os celulares (RoboCam)

O **RoboCam** é o app de câmera do campeonato: open source, sem marca d'água e
sem limite de tempo. O código e as instruções de compilação ficam na pasta `robocam`.

> **Não use o Larix Broadcaster.** A versão gratuita põe a marca d'água
> "TEST STREAM POWERED BY LARIX BROADCASTER" na imagem e para depois de 60 minutos.

**Só funciona em Android 5.0 ou mais novo.** Não existe versão para iPhone.

### 6.1 Prepare cada celular

1. **Modo avião ligado, depois Wi-Fi ligado.** Assim não entra ligação no meio da transmissão.
2. Conecte na rede certa (tabela da seção 6.3) e esqueça as outras redes salvas.
3. Desligue a troca automática para dados móveis:
   **Wi-Fi adaptável**, **Wi-Fi+** ou **Mudar para dados móveis**, conforme a marca.
4. **Não perturbe** ligado; **economia de bateria** desligada.
5. Configurações → Apps → **RoboCam** → **Bateria** → **Sem restrições**. Assim
   o Android não fecha o RoboCam quando ele fica em segundo plano.
6. Na tomada ou com power bank. Limpe a lente.

### 6.2 Instale o RoboCam

1. Copie `obs/apps/RoboCam.apk` para o celular (cabo USB, Google Drive ou WhatsApp).
2. Toque no arquivo. O Android pede para permitir a instalação de apps "desta
   fonte": permita e instale.
3. Abra o RoboCam e permita **câmera** e **microfone**.
4. **Os controles ficam escondidos** (versão 1.6). A tela mostra só a imagem e
   uma linha no canto de cima: **▸ NOME ● ESTADO** e o tempo no ar. **Toque
   nessa linha** para mostrar o quadro completo e os botões **CONFIG.**,
   **CÂMERA**, **MIC** e **TRANSMITIR**; toque nela de novo para escondê-los.
   Assim a imagem fica livre e ninguém aperta um botão sem querer. Os botões de
   volume do celular funcionam mesmo com os controles escondidos.
   **Problemas aparecem em vermelho no fim dessa linha** (versão 1.7), mesmo com
   tudo escondido: **MUDO**, **ALTO DEMAIS**, **SEM SOM** e **MIC EXTERNO
   IGNORADO** (o microfone ligado ao celular não está sendo usado). Ao ver um
   deles, toque no título para ver os detalhes ("O que o RoboCam mostra", em 6.4).

### 6.3 Configure

Toque no título (**▸**) e em **CONFIG.**, preencha e toque em **SALVAR**. Em todos: **IP do
computador da transmissão** = **`192.168.68.10`** (o central; da versão 1.8 em diante é só o
primeiro testado: se o central estiver em outro endereço, o RoboCam o acha sozinho), **porta** `8890`,
**30 fps**, **taxa de bits adaptativa** marcada. Use a versão **1.2** (veja em
Configurações → Apps → RoboCam): ela envia o som em **mono** e continua
transmitindo em segundo plano. Nos celulares com uma versão mais antiga,
reinstale o `RoboCam.apk` (instala por cima, sem perder a configuração).

| Celular | Rede Wi-Fi | Nome desta câmera | Latência SRT | Resolução | Taxa de bits | Onde aparece |
|---|---|---|---|---|---|---|
| Palco | `Dedanha` | `cel2` | `200` | 1280x720 | `3000` | BANDA (grande) |
| Plateia | `ROBOCODE-MOVEL` | `plateia` | `500` (ele anda e o sinal varia) | 1280x720 | `2500` | VOZ DA PLATEIA e BANDA |
| Apresentador | `ROBOCODE-MOVEL` | `apresentador` | `500` (ele anda para entrevistar) | 1280x720 | `2000` | voz em todas as cenas; imagem em tela cheia na ENTREVISTA e pequena na BANDA |

O app mostra embaixo o endereço completo que vai usar. **Cole uma etiqueta**
com o nome em cada celular.

### 6.4 Transmitir

1. Segure o celular **deitado, com a parte de cima virada para a esquerda**.
   O app só funciona nessa posição, para a imagem nunca chegar de cabeça para baixo.
2. Toque no título (**▸**) e em **TRANSMITIR**. Depois, se quiser, toque no
   título de novo para esconder os botões. No alto aparece **● AO VIVO** e o tempo no ar. No
   central, a janela do MediaMTX mostra `is publishing to path '…'`.
3. Se o Wi-Fi ou o central cair, o app mostra **● RECONECTANDO…** e volta
   sozinho quando a rede voltar. Não precisa tocar em nada.
4. Para parar, toque no título e em **PARAR**. O app sempre pergunta antes: confirme em
   **PARAR**, ou toque em **CONTINUAR AO VIVO** (ou fora da janela) para
   seguir transmitindo. O mesmo vale para **CONFIG.** e para o botão
   **voltar** do celular enquanto a câmera está no ar.
5. **Segundo plano:** com a câmera no ar, você pode ir para a tela inicial,
   abrir outro app (o OBS Blade, por exemplo) ou apagar a tela: a imagem e o
   som continuam indo para o central. Na barra de notificações aparece
   **"NOME ao vivo"** com o tempo no ar; toque nela para voltar ao RoboCam.
   Só o botão **voltar** (depois de confirmar) e o **PARAR** encerram a transmissão.
   Na primeira vez, o app pede para mostrar notificações: permita.

### 6.5 O celular da plateia

**Microfone:**
1. Ligue o **receptor do kit sem fio** no celular.
2. Prenda um transmissor no repórter. O outro fica na mão dele, para estender a quem fala.
3. Transmita e confira se aparece **MIC USB · nome do receptor** em verde. Se
   aparecer **MIC DO CELULAR**, o receptor não foi reconhecido. Fale no
   transmissor e veja a barra de som se mexer (seção 6.6 explica as cores).
   Ainda não foi testado com um kit sem fio de verdade: teste o seu no ensaio.

O microfone do próprio celular capta mais a torcida que o entrevistado.

**Teste de alcance:** antes do evento, ande todo o trajeto do repórter
transmitindo e veja no OBS do central onde a imagem trava. Com público, o sinal
piora. Evite os cantos que já falharam vazios.

**Combine o sinal de "no ar":** o RoboCam mostra que está transmitindo, mas não
sabe se a cena dele está no ar no OBS. Combine um sinal com alguém perto do
repórter, ou use os walkie-talkies.

### 6.6 O celular do apresentador

O apresentador fica com este celular: ele transmite a voz e a imagem de quem
apresenta, serve para **entrevistar os times** e, com o OBS Blade, controla a
transmissão (seção 8.7). A voz dele fica **no ar em todas as cenas**, como a dos
comentaristas (seção 7.2). A imagem aparece em tela cheia na cena
**ENTREVISTA** (F12, seção 8.4) e pequena na cena BANDA.

**Qual microfone usar.** O RoboCam escolhe sozinho, nesta ordem: microfone
**USB-C** (inclusive o receptor de um kit sem fio), microfone **P2 com fio**
e, sem nenhum ligado, o **microfone do próprio celular**. Pode ligar ou tirar o
microfone com a transmissão no ar: o RoboCam troca na hora.

| Microfone | Na entrevista | Cuidados |
|---|---|---|
| **De mão com fio** (USB-C ou P2) | O melhor: aponte para quem fala, a uns 10 cm da boca | Plugue P2 tem de ter **3 anéis** (P2 de celular). Plugue de 2 anéis (de câmera) não é reconhecido |
| **Kit sem fio** com receptor USB-C, 2 transmissores | Um no apresentador, o outro na mão do entrevistado | Carregue os transmissores. Confira se aparece **MIC USB** |
| **Lapela com fio** | Tire do colarinho e segure perto de quem fala | Sem isso, só a voz do apresentador sai clara |
| **Microfone do próprio celular** | Funciona, mas pega o barulho da arena | Fale perto do celular, com a parte de baixo virada para a boca de quem fala |
| **Fone Bluetooth** | **Não use** | O Android só usa o microfone Bluetooth com qualidade de ligação telefônica; o RoboCam o ignora |

**O que o RoboCam mostra** (canto de cima, com a câmera no ar e os controles
abertos com um toque no título):

- **Qual microfone está gravando de verdade:** `MIC USB · nome`, `MIC COM FIO (P2)`
  ou `MIC DO CELULAR`. Em **vermelho** `… LIGADO, MAS O ANDROID USA MIC DO CELULAR`:
  o microfone externo está ligado, mas o Android não o usa. Tire e ligue de novo.
- **A barra de som**, que mostra o volume que vai para o ar:
  - **verde** (até −12 dB): voz no ponto;
  - **amarela** (−12 a −3 dB): voz alta, ainda boa;
  - **vermelha** ou **ALTO DEMAIS**: a voz distorce. Afaste o microfone da boca;
  - **SEM SOM** por mais de 3 segundos: o microfone parou (transmissor
    desligado, plugue frouxo) ou ninguém está falando;
  - **MUDO**: o botão MIC está desligado e nada vai para o ar.
  A barra só funciona com a câmera no ar.
- **Volume e filtro de ruído** (versão 1.4), logo abaixo da barra. Mudam na
  hora, com a transmissão no ar, e o RoboCam lembra deles:
  - **−** e **+**: o volume do microfone, de 25% a 400%, em passos de cerca
    de 3 dB (200% = o dobro). Acima de 100%, a voz forte é arredondada em vez
    de estourar. A barra mostra o som já com o volume aplicado;
  - **SEM FILTRO** → **FILTRO LEVE** → **FILTRO FORTE** (cada toque passa
    para o próximo). O filtro corta os graves que não são voz (vento, pancadas
    no celular, zumbido da rede elétrica: abaixo de 100 Hz no leve, 150 Hz no
    forte) e, quando ninguém fala, abaixa o barulho do fundo (8 dB no leve,
    18 dB no forte). A voz passa inteira, desde o começo de cada palavra.
  - **O filtro é só para voz.** Ele entende como "fundo" um som que continua
    igual por vários segundos. Por isso, no celular do palco (`cel2`, banda),
    deixe **SEM FILTRO**: a música seria abaixada.
- **Mudar o volume sem olhar para a tela** (versão 1.5), durante uma
  entrevista ou com outro app na frente:
  - com o RoboCam aberto, **os botões de volume do próprio celular** sobem e
    descem o volume do **microfone** (o RoboCam não toca som, então nada se
    perde). Segurando o botão, anda um passo a cada ¼ de segundo;
  - com outro app na frente (o OBS Blade, por exemplo), puxe a barra de
    notificações. A notificação **"… ao vivo"** mostra o volume e o filtro
    (`VOL 140% · FILTRO LEVE`) e tem os botões **VOL −** e **VOL +**. Se os
    botões não aparecerem, toque na setinha da notificação para abri-la.
  - Em qualquer dos três jeitos, a mudança chega ao ar em cerca de 1 segundo.

**Antes do evento:**
1. Ligue o microfone que vai usar e transmita.
2. Fale normalmente, a 10 cm do microfone: a barra deve ficar no **verde**,
   chegando ao amarelo nos picos. Faça o mesmo com outra pessoa falando, como
   numa entrevista.
3. No OBS do central, o medidor de `CAM apresentador` no mixer se mexe junto.
   Ouça com fones de ouvido no central: a voz deve sair clara e sem picotar.
4. Ande até a mesa mais distante dos times, transmitindo e falando. Se a voz
   picotar ou o RoboCam mostrar **RECONECTANDO**, o Wi-Fi não chega lá:
   aproxime as mesas do roteador ou mude o roteador de lugar.
5. Abra o OBS Blade por cima do RoboCam e confira que a voz continua no ar.
6. **Volume:** se a barra ficar quase sempre abaixo do verde (voz baixa, o
   entrevistado longe), suba com **+** (ou com o botão de volume do celular);
   se acender **ALTO DEMAIS**, desça com **−**.
7. **Filtro:** com o barulho do evento, ouça no central com **SEM FILTRO**,
   **FILTRO LEVE** e **FILTRO FORTE** e fique com o que deixa a voz mais clara.
   Comece pelo **LEVE**. Se a banda tocar perto das mesas, compare também com
   a **Redução de ruído do Android** (em CONFIG.); ela pode deixar a voz
   abafada e, em casa, não fez diferença medível.

No OBS do central, `CAM apresentador` já vem com **Compressor** e **Limitador**
(seção 7.2): a voz de quem está longe do microfone sobe um pouco e a de quem
está perto não estoura.

**Na entrevista:** segure o celular deitado, com a câmera traseira apontada
para o time, e o microfone perto de quem fala. A imagem vai em tela cheia, por
isso o celular do apresentador usa **1280x720 a 2000 kbps** (tabela da seção
6.3). Somado ao celular da plateia, são cerca de 4,5 Mbit/s na rede de 2,4 GHz;
se a imagem travar nas mesas mais longe, baixe para 1500.

---

## 7. O áudio e o atraso

### 7.1 A mesa de som (banda)

| Entrada da mesa | O que entra |
|---|---|
| Canal 1 (ou entrada de linha) | Saída auxiliar da mesa do som do palco (banda) |

A saída USB da mesa vai para o **computador central**. O apresentador, os
comentaristas e o som das batalhas não passam pela mesa: chegam pela rede.
Sem banda, a mesa não é necessária.

**Na mesa:** ajuste o ganho falando alto ou com a banda tocando. O indicador
deve ficar no amarelo, sem acender o vermelho.

### 7.2 Os sons no OBS do central

| Som | De onde vem |
|---|---|
| **Batalhas** (tiros, músicas, efeitos) | Dentro da fonte `CAM batalha`, junto com a tela |
| **Comentaristas** | Dentro das fontes `CAM coment1` (Maria) e `CAM coment2` (Lívia), junto com a imagem |
| **Apresentador** | Dentro da fonte `CAM apresentador` |
| **Plateia** | Dentro da fonte `CAM plateia` |
| **Banda** | **Mesa de som** (entrada de áudio do Windows) |
| **Música da abertura e do intervalo** | Fontes de Mídia com o arquivo de música (escolha o arquivo e marque **Loop**) |

**Sempre no ar: a cena ÁUDIO VOZES.** O OBS só toca o som de uma fonte quando
ela está na cena que está no ar. Para a voz dos comentaristas e do
apresentador, e o som das batalhas, serem ouvidos em **todas** as cenas, eles
ficam numa cena chamada **ÁUDIO VOZES**, que entra em todas as outras fora da
área visível (posição 4000, 0). Ela não aparece, mas continua ativa.

```mermaid
flowchart LR
    V["Cena ÁUDIO VOZES<br>CAM coment1 e coment2<br>CAM apresentador<br>CAM batalha"] --> A["ABERTURA"] & B["CAMPEONATO"] & C["COMENTARISTAS"] & D["COMENTARISTA 1 e 2"] & E["CÂMERA GERAL"] & F["VOZ DA PLATEIA"] & I["ENTREVISTA"] & G["BANDA"] & H["INTERVALO"]
```

- Cada som entra **uma vez só** no mixer, mesmo aparecendo em várias cenas.
- **Para calar alguém** (num intervalo, por exemplo), use o **mudo** dele no
  mixer. Dê teclas de atalho aos mudos de `CAM coment1`, `CAM coment2`,
  `CAM apresentador` e `CAM batalha` (Configurações → Teclas de atalho).
- **Não esconda a ÁUDIO VOZES pelo ícone do olho:** uma fonte escondida fica
  inativa e o som some.
- Na cena **BANDA**, o som do celular da plateia e do celular do palco também
  toca. Se brigar com a mesa de som, abaixe esses dois no mixer.

**Filtros** (botão direito na fonte → **Filtros** → **Filtros de áudio**):
- **`CAM apresentador`:** já vem do `central.ps1` com **Compressor (entrevista)**
  (razão 4:1, limiar −20 dB, ataque 6 ms, liberação 100 ms, ganho +3 dB) →
  **Limitador** (−3 dB). Medido no OBS com um tom de teste: −30 dB vira −27 dB,
  −12 dB vira −14 dB e quase 0 dB vira −11 dB. A diferença entre voz baixa e
  alta cai pela metade. Só acrescente Supressão de ruídos se o ruído da arena
  atrapalhar: ela estraga a voz quando a banda toca.
- **`CAM coment1` e `CAM coment2`:** Supressão de ruídos
  (RNNoise) → Compressor (razão 4:1, limiar −18 dB) → Limitador (−3 dB).
- **`CAM plateia`:** Supressão de ruídos → Compressor → Limitador.
- **`CAM batalha` e Mesa de som:** só Limitador (−3 dB). Supressão de ruídos estraga música.

**Monitoramento:** use fones de ouvido no central, nunca a caixa de som. Em
**Propriedades de áudio avançadas** (engrenagem do mixer), coloque
**Monitoramento de áudio** em "Monitorar e enviar" nas fontes que quer ouvir.

### 7.3 O atraso

Tudo o que chega pela rede aparece no OBS **uns 2 segundos** depois de
acontecer. Medido com um relógio gravado na imagem:

| Trecho | Atraso |
|---|---|
| Aparelho → MediaMTX (SRT) | a **latência SRT** configurada (200 a 600 ms) |
| MediaMTX → OBS, com **Buffering de rede 0 MB** | 1,8 s |
| MediaMTX → OBS, com **Buffering de rede 1 MB** (o padrão do OBS) | 2,4 s |
| Webcam USB e mesa de som | praticamente zero |

A maior parte fica dentro do OBS: ele segura a imagem de cada fonte para
alinhar com o som dela. Não há como tirar isso sem perder a sincronia da voz
com a boca.

**Para atrasar o mínimo:**
1. **Buffering de rede 0 MB** em todas as fontes de Mídia (o script já faz).
2. **Latência SRT** (quanto maior, mais tempo para reenviar o que o Wi-Fi perde,
   e mais atraso):
   - **notebooks dos comentaristas e computador das batalhas sempre com o
     mesmo valor**, para a voz bater com a imagem da batalha: **600** com os
     notebooks no Wi-Fi (o padrão dos scripts); **200** com eles no cabo
     (`comentarista.ps1 -LatenciaMs 200` e `batalhas-linux.sh --latencia 200`);
   - celulares: **200** no palco, **500** na plateia e no apresentador.
3. O OBS aumenta sozinho um "buffer de áudio" quando o som de alguma fonte
   chega atrasado, e só zera quando é fechado e aberto de novo. Abra o OBS no
   dia com tudo já ligado e **não feche no meio do evento**.

> **Não use** o "Modo de buffer de áudio de baixa latência" (Configurações →
> Avançado): no teste, ele ganhou só 0,2 s e fez o OBS reiniciar o som dos
> comentaristas, com cortes.

**A boa notícia da nova divisão:** a tela das batalhas agora também chega pela
rede, com o mesmo atraso dos comentaristas. O comentarista vê a batalha ao
vivo no projetor e grita "que tiro!"; a voz dele e a imagem do tiro chegam ao
OBS juntas. **Não precisa atrasar a cena CAMPEONATO.**

**O que ainda precisa de ajuste:** a **webcam** (câmera geral) e a **mesa de
som** chegam na hora, ou seja, antes de todo o resto. Atrase as duas:

1. **Meça com a palma:** com a cena CÂMERA GERAL no ar, o apresentador bate
   uma palma **na frente da webcam**. A imagem da palma chega na hora (webcam)
   e o som chega atrasado (celular do apresentador).
2. Na `CAM geral`, adicione o filtro de vídeo **Atraso de vídeo (Async)**
   (botão direito → **Filtros** → **+**). Aumente o **Atraso** aos poucos,
   repetindo a palma, até a mão e o som baterem juntos. Esse valor é o
   **atraso da rede**.
3. Em **Propriedades de áudio avançadas**, ponha o mesmo valor no **Atraso na
   sincronização** da **Mesa de som**.

---

## 8. O OBS do computador central, por dentro

O script do central já cria tudo o que está nesta seção, menos os filtros de áudio e o atraso da webcam (seção 7). Use-a para **conferir**,
para **entender o que cada cena tem** e para **refazer à mão** alguma parte.

No OBS, `<OBS>` é a pasta `C:/Users/<você>/obs` (com barras `/`).

### 8.1 Configurações

| Onde | Campo | Valor |
|---|---|---|
| Transmissão | Serviço | **YouTube - RTMPS**, com a sua chave |
| Saída (modo Simples) | Taxa de bits do vídeo | **2500** Kbps (seção 3.4); áudio **96** |
| | Codificador | o da placa de vídeo (NVENC, AMD ou QuickSync); x264 se não houver |
| | Gravação | qualidade **A mesma da transmissão**, formato **MKV**: uma cópia de segurança no próprio central, sem codificar o vídeo duas vezes |
| Áudio | Taxa de amostragem | 48 kHz |
| | Canais | **Mono** (seção 3.4) |
| | Áudio do desktop | Desativado (o som das batalhas vem na `CAM batalha`) |
| | Áudio do microfone ou auxiliar | a mesa de som USB (aparece como **Mesa de som**) |
| Vídeo | Resolução base | **1920x1080**: as telas e transições foram feitas nesse tamanho. Não diminua |
| | Resolução de saída | **1280x720**, 30 fps |
| Avançado | Reconectar automaticamente | marcado |
| | Prioridade do processo | **Acima do normal** (seção 3.5) |
| | Alterar taxa de bits dinamicamente para gerenciar o congestionamento | marcado |

### 8.2 As fontes que chegam pela rede (Mídia)

Cada transmissão é uma fonte de **Mídia**, criada uma vez e usada em várias
cenas (**+ → Mídia → Adicionar existente**):

| Fonte | Entrada |
|---|---|
| `CAM batalha` | `rtsp://127.0.0.1:8554/batalha` |
| `CAM coment1`, `CAM coment2` | `rtsp://127.0.0.1:8554/coment1`, `rtsp://127.0.0.1:8554/coment2` |
| `CAM apresentador` | `rtsp://127.0.0.1:8554/apresentador` |
| `CAM plateia` | `rtsp://127.0.0.1:8554/plateia` |
| `CAM cel2` | `rtsp://127.0.0.1:8554/cel2` |

Em todas:

| Campo | Valor |
|---|---|
| Arquivo local | **desmarcado** |
| Buffering de rede | **0 MB** |
| Opções do FFmpeg | `rtsp_transport=tcp` (seção 3.5) |
| Atraso de reconexão | 1 s nas câmeras que vêm de computadores (batalha, coment1, coment2): com 5 s, a imagem e o som chegavam em câmera lenta. 5 s nos celulares (1 s fazia o OBS tentar sem parar nos celulares desligados) |
| Usar decodificação de hardware quando disponível | marcado (o instalador desmarca sozinho se não achar placa de vídeo) |
| Fechar arquivo quando não estiver ativo | `CAM plateia` e `CAM cel2`: **marcado no modo econômico** (o instalador escolhe: notebook com 4 núcleos ou 8 GB de RAM ou menos), desmarcado no modo completo. Fechadas, não decodificam nem ficam tentando reconectar. Nas outras câmeras, sempre desmarcado: elas também entregam o áudio em todas as cenas |
| Não mostrar nada quando terminar a reprodução | **marcado** |
| Reiniciar reprodução quando a fonte se tornar ativa | **desmarcado** |

**A webcam** (`CAM geral`) é um **Dispositivo de captura de vídeo**. Ligue-a
**antes** de abrir o OBS. Deixe a resolução no padrão do aparelho: webcams
simples entregam **640x480**, mais suave que os celulares, mas serve para o
plano geral. Se ela ficar preta, rode o instalador do central de novo: ele testa
as webcams e fica com a que manda imagem (ou duplo clique em `CAM geral` e escolha à mão).

### 8.3 As telas do campeonato (Navegador)

Todas as páginas ficam em `<OBS>/overlays/` e recebem parâmetros no endereço,
por exemplo `file:///C:/Users/usuario/obs/overlays/tarja.html?nome=Ana+Souza&cor=p1`.

| Campo | Valor |
|---|---|
| Arquivo local | **desmarcado** (com ele marcado, o OBS ignora os parâmetros) |
| Largura × Altura | **1920 × 1080** |
| Desativar fonte quando invisível | marcado |
| Atualizar o navegador quando a cena se tornar ativa | **marcado** (a animação de entrada toca a cada troca de cena) |

Use **`+`** no lugar dos espaços. Acentos e `★` podem ser digitados
normalmente. A lista de parâmetros está no [apêndice](#11-apêndice-parâmetros-das-telas).

### 8.4 As cenas

As fontes de cada cena estão na **ordem da lista do OBS**: a primeira fica na
frente, a última no fundo. A cena **ÁUDIO VOZES** (seção 7.2) está em todas,
na posição **4000, 0**, e não é repetida nas tabelas.

Para pôr uma fonte numa posição exata: botão direito → **Transformar → Editar
transformação…** → **Posição**, **Tipo de limites: Ajustar** e o tamanho da
caixa delimitadora.

#### Cena 1 · ABERTURA (F1)
1. Navegador `intervalo.html?titulo=ETEC+Jaraguá&sub=JÁ+VAI+COMEÇAR&min=15`
2. Mídia `Música abertura` (escolha o arquivo e marque **Loop**)

#### Cena 2 · CAMPEONATO (F2)
1. Mídia `CAM batalha`, tela cheia (botão direito → **Transformar → Ajustar à tela**)

A cena principal: o versus, a apresentação dos robôs, a arena 3D, a chave e o
pódio já vêm do programa do campeonato com o visual certo.

#### Cena 3 · COMENTARISTAS (F3)

As duas comentaristas lado a lado: à esquerda (ciano) a **Maria**, lado
**P1**; à direita (rosa) a **Lívia**, lado **P2**. O **VS** fica no meio.

```mermaid
flowchart LR
    C1["Maria · P1 (ciano)<br>x 80, y 315"] --- VS(["VS"]) --- C2["Lívia · P2 (rosa)<br>x 1040, y 315"]
```

| Ordem | Fonte | Posição | Caixa |
|---|---|---|---|
| 1 (frente) | Navegador `comentaristas.html?camada=frente&fase=COMENTÁRIOS&c1=Maria&c2=Lívia&r1=Tanquão&r2=Raio` | 0, 0 | — |
| 2 | Mídia `CAM coment1` | **80, 315** | **800 × 450** |
| 3 | Mídia `CAM coment2` | **1040, 315** | **800 × 450** |
| 4 (fundo) | Navegador `comentaristas.html?camada=fundo` | 0, 0 | — |

Cada quadro mostra a imagem inteira do notebook, sem corte. O nome de cada
comentarista aparece numa faixa na base do quadro (o da Maria à esquerda, o da Lívia à direita), por cima da barra de
tarefas do notebook. Se uma câmera cair, aparece **AGUARDANDO SINAL** no lugar dela.

**A cada partida,** atualize os nomes: duplo clique na fonte da frente → edite
`r1` (robô do lado P1), `r2` (lado P2) e, se quiser, `fase` (por exemplo
`fase=★+SEMIFINAL+★`). Deixe a próxima partida já editada durante a batalha anterior.

#### Cena 3b · COMENTARISTA 1 e COMENTARISTA 2 (F8 e F9)

A imagem do notebook em tela cheia: o que o comentarista mostra na tela e o
rosto no canto. Para a **COMENTARISTA 1** (Maria):

| Ordem | Fonte | Posição |
|---|---|---|
| 1 (frente) | Navegador `tarja.html?tag=COMENTARISTA+·+P1&nome=Maria&papel=comenta+o+robô+P1&cor=p1&lado=esq` | 0, 0 |
| 2 | Navegador `moldura.html?cor=p1` | 0, 0 |
| 3 | Mídia `CAM coment1` | **Transformar → Ajustar à tela** |
| 4 (fundo) | Navegador `intervalo.html?titulo=Maria&sub=RECONECTANDO` | 0, 0 |

| Cena | Câmera | Cor | Tarja |
|---|---|---|---|
| COMENTARISTA 1 | `CAM coment1` | `cor=p1` (ciano) | `nome=Maria`, embaixo à esquerda |
| COMENTARISTA 2 | `CAM coment2` | `cor=p2` (rosa) | `nome=Lívia`, embaixo à direita: **`lado=dir`**, e `P2` no `tag` e no `papel`; reserva com `titulo=Lívia` |

**Nomes em maiúsculas com acento:** na fonte pixelada, o **Í** maiúsculo é
desenhado igual ao **í** minúsculo ("LíVIA"). Por isso os nomes ficam como
"Maria" e "Lívia", não em maiúsculas.

**Para trocar um nome:** duplo clique na `Tarja COMENTARISTA N` (e na
`Reserva COMENTARISTA N`) → edite `nome` (e `titulo`) no endereço → OK. Na cena
COMENTARISTAS, edite `c1` e `c2` na fonte da frente.

**Por que a moldura não tem título:** o `titulo` da moldura aparece no canto de
cima à esquerda, bem onde fica o rosto do comentarista. Quem é quem já aparece na tarja.

#### Cena 4 · CÂMERA GERAL (F4)

O plano geral do evento, pela webcam do central. Serve também para mostrar a
reação dos times: aponte a webcam para a área deles.

| Ordem | Fonte | Visível | Posição | Caixa |
|---|---|---|---|---|
| 1 (frente) | Navegador `tarja.html?tag=EQUIPE&nome=Robôs+do+3ºB&papel=Tanquão&cor=info&tempo=10` | **não** (olho fechado) | 0, 0 | — |
| 2 | Navegador `moldura.html?titulo=AO+VIVO&cor=accent&aovivo=0` | sim | 0, 0 | — |
| 3 | `CAM geral` (a webcam) | sim | 0, 0 | **1920 × 1080**, tipo **Cobrir** |
| 4 (fundo) | Navegador `intervalo.html?titulo=ETEC+Jaraguá&sub=RECONECTANDO` | sim | 0, 0 | — |

**Por que "Cobrir":** a webcam é 4:3 (mais quadrada) e a transmissão é 16:9.
Com **Ajustar**, sobrariam faixas nas laterais e a tela de reserva apareceria
nelas. Com **Cobrir**, a imagem ocupa a tela toda e perde um pedacinho em cima e embaixo.

**A tarja da equipe:** fica escondida. Quando a câmera estiver num time, edite
`nome` e `papel` (duplo clique na fonte) e clique no **olho** para mostrar. Ela
entra animada e sai sozinha depois de 10 segundos. Para mostrar de novo, feche
e abra o olho.

**Atraso:** depois do teste da palma (seção 7.3), a `CAM geral` ganha o filtro
**Atraso de vídeo (Async)** com o valor medido. Esse filtro você põe à mão: o
script não sabe o atraso da sua rede.

#### Cena 5 · VOZ DA PLATEIA (F5)
1. Navegador `tarja.html?tag=PLATEIA&nome=Voz+da+plateia&cor=success&tempo=8`
2. Navegador `moldura.html?titulo=VOZ+DA+PLATEIA&cor=success`
3. Mídia `CAM plateia`, tela cheia
4. Navegador `intervalo.html?titulo=VOZ+DA+PLATEIA&sub=RECONECTANDO`

#### Cena 5b · ENTREVISTA (F12)

O celular do apresentador em tela cheia, para as entrevistas com os times
(seção 6.6). A cor laranja é só desta cena.

| Ordem | Fonte | Posição |
|---|---|---|
| 1 (frente) | Navegador `Tarja entrevista`: `tarja.html?tag=ENTREVISTA&nome=Nome+do+time&papel=Robô+do+time&cor=warning&tempo=10` | 0, 0 |
| 2 | Navegador `Moldura entrevista`: `moldura.html?titulo=ENTREVISTA&cor=warning` | 0, 0 |
| 3 | Mídia `CAM apresentador`, tela cheia | 0, 0, caixa **1920 × 1080** |
| 4 (fundo) | Navegador `Reserva entrevista`: `intervalo.html?titulo=ENTREVISTA&sub=RECONECTANDO` | 0, 0 |

**A cada entrevista,** antes de pôr a cena no ar: duplo clique em `Tarja
entrevista` → troque `nome` (o time) e `papel` (o robô, ou a turma) → OK. A
tarja entra animada quando a cena entra no ar e sai sozinha depois de 10
segundos.

A voz do apresentador e de quem ele entrevista **não** depende desta cena:
`CAM apresentador` já toca em todas as cenas pela ÁUDIO VOZES. Pôr a mesma
fonte aqui não duplica o som. Por isso, o som da entrevista sai mesmo que a cena
no ar seja outra: se a entrevista não for para o ar, peça ao apresentador para
tocar no título e em **MIC** (mudo) no RoboCam.

#### Cena 6 · BANDA (F6)

A câmera do palco ocupa quase toda a tela; ao lado, três câmeras pequenas:
geral, apresentador e plateia. Embaixo, o nome da banda e um letreiro.

```mermaid
flowchart LR
    PAL["Palco · CAM cel2<br>x 40, y 40 · 1440 × 810"]
    subgraph LADO["Coluna da direita · 360 × 203 cada"]
        direction TB
        G["Câmera geral · CAM geral<br>x 1520, y 40"]
        A["Apresentador · CAM apresentador<br>x 1520, y 343"]
        P["Plateia · CAM plateia<br>x 1520, y 646"]
    end
    PAL --- LADO
```

| Ordem | Fonte | Posição | Caixa |
|---|---|---|---|
| 1 (frente) | Navegador `banda.html?camada=frente&nome=NOME+DA+BANDA&sub=Próxima+batalha+em+instantes` | 0, 0 | — |
| 2 | Mídia `CAM cel2` | **40, 40** | **1440 × 810** |
| 3 | `CAM geral` | **1520, 40** | **360 × 203**, tipo **Cobrir**, com **Cortar pelos limites** marcado |
| 4 | Mídia `CAM apresentador` | **1520, 343** | **360 × 203** |
| 5 | Mídia `CAM plateia` | **1520, 646** | **360 × 203** |
| 6 (fundo) | Navegador `banda.html?camada=fundo` | 0, 0 | — |

**A cada banda,** duplo clique na fonte da frente e troque `nome`. As frases
do letreiro vão em `msgs`, separadas por `|`. Câmera sem sinal mostra
"SEM SINAL" (ou "AGUARDANDO O PALCO", na grande).

**Por que "Cortar pelos limites" na webcam:** com **Cobrir**, a imagem 4:3
passa um pouco da caixa. Sem o corte, ela invadiria a câmera de baixo.

#### Cena 7 · INTERVALO (F7)
1. Navegador `intervalo.html?titulo=INTERVALO&sub=VOLTAMOS+JÁ&min=10&msgs=Frase+1|Frase+2|Frase+3`
2. Mídia `Música intervalo` (escolha o arquivo e marque **Loop**)

#### Cena 8 · TESTE RAVE (sem tecla)
Para testar o Raspberry Pi da Rave ([`raspberry/`](../raspberry/README.md)) à
mão, **sem transmitir**. Clique nela (no modo estúdio, passe-a para o
programa): ela toca uma música de teste (batida de 128 BPM, com uma pausa e um
drop) e o script `rave-raspberry.lua` manda o som para o Pi. Em 1 ou 2 segundos
as imagens do Pi ficam claras e pulsam com a batida; o drop troca a cena.
A mesma fonte de música também está na cena **CÂMERA GERAL**, onde o envio ao Pi
continua quando habilitado. Em outras cenas, sem transmissão, o envio para.
1. Mídia `Música teste Rave` (`sons/teste-rave.ogg`, em loop; também toca em CÂMERA GERAL)
2. Navegador `Tela teste Rave` (`intervalo.html` com "TESTE DA RAVE · FORA DO AR")

**A música também vai ao ar em CÂMERA GERAL durante a transmissão.** Para evitar
isso, silencie ou remova a fonte dessa cena. Não use TESTE RAVE transmitindo:
a música iria para o ar. Transmitindo, o
Pi já recebe o som da transmissão. Se nada acontecer: confira em
**Ferramentas → Scripts → `rave-raspberry.lua`** o IP do Pi e o log (deve
aparecer "Rave: mandando o som para … (teste: cena TESTE RAVE)").

### 8.5 As transições

Duas transições **Stinger**, no painel **Transições de cena**:

| Nome | Arquivo de vídeo | Tipo de ponto de transição | Ponto de transição | Estilo de esmaecimento de áudio |
|---|---|---|---|---|
| `VS` | `<OBS>/transicoes/stinger_vs.webm` | Tempo | **550 ms** | Transição suave |
| `PIXEL` | `<OBS>/transicoes/stinger_pixel.webm` | Tempo | **450 ms** | Transição suave |

O ponto de transição é o instante em que a stinger cobre a tela toda e a cena
troca por baixo. Não mude esses valores.

- **PIXEL** é a transição padrão (trocas rápidas entre câmeras).
- **VS** toca sempre que entra nas cenas **CAMPEONATO**, **ABERTURA** e
  **INTERVALO** (botão direito na cena → **Sobrepor transição**).

As stingers têm som: ajuste o volume delas no mixer. **Pré-carregar** (preload) fica
**desmarcado no modo econômico** e marcado no completo (o instalador escolhe pelo
processador e pela memória do computador): marcado, o OBS guarda na memória todos os quadros decodificados
(1080p a 60 quadros, centenas de MB por stinger) e, junto com as câmeras, esgotou
a memória do notebook e derrubou o OBS (`std::bad_alloc` em `mp_media_thread`).

### 8.6 Modo estúdio e atalhos

1. Clique em **Modo estúdio**. À esquerda fica a **prévia** (o que vai entrar);
   à direita, o **programa** (o que está no ar). Você monta a próxima cena com
   calma e solta com o botão **Transição**.
2. As teclas de cada cena já vêm configuradas:

   | Tecla | Cena |
   |---|---|
   | `F1` | ABERTURA |
   | `F2` | CAMPEONATO |
   | `F3` | COMENTARISTAS |
   | `F4` | CÂMERA GERAL |
   | `F5` | VOZ DA PLATEIA |
   | `F6` | BANDA |
   | `F7` | INTERVALO |
   | `F8` e `F9` | COMENTARISTA 1 (Maria) e COMENTARISTA 2 (Lívia) |
   | `F12` | ENTREVISTA |

   Em **Configurações → Teclas de atalho**, dê também uma tecla para a
   **Transição** (por exemplo `Espaço` do teclado numérico) e para os mudos da seção 7.2.
3. Menu **Coleção de cenas → Exportar coleção de cenas**, para ter um arquivo de segurança.

### 8.7 Controle pelo celular (OBS Blade)

Com o **OBS Blade** você troca de cena, muda volumes e liga ou para a transmissão
pelo celular, longe do computador central.

1. **No central**, o `central.ps1` já liga o controle remoto do OBS (porta
   **4455**, com senha) e libera essa porta no Firewall. A senha aparece na
   mensagem final do script. Para ver de novo: no OBS, **Ferramentas →
   Configurações do servidor WebSocket → Mostrar informações de conexão**.
2. **No celular**, instale o OBS Blade: arquivo `apps/OBS-Blade.apk` desta pasta
   (versão livre 4.3.0), ou pela Play Store ou F-Droid.
3. Conecte o celular no Wi-Fi do roteador: **`Dedanha`** ou **`ROBOCODE-MOVEL`**
   (as duas redes são do mesmo roteador do central).
4. Abra o OBS Blade. Ele procura o OBS sozinho (**Autodiscover**). Se não achar,
   use **Manual**: endereço **`192.168.68.10`**, porta **`4455`** e a senha do
   passo 1.
5. Teste: troque de cena pelo celular e confira no OBS. Toque em **Sim** quando
   ele perguntar se quer salvar a conexão: nas próximas vezes não precisa da senha.

**Atenção ao modo estúdio:** tocar numa cena no OBS Blade põe a cena **direto
no ar** (programa), sem passar pela prévia. Toque só quando quiser que ela
entre. A troca feita no computador também aparece no celular: a cena no ar
fica com borda vermelha.

Além das cenas, o OBS Blade mostra os volumes do mixer (aba **Audio**, com o
nível de cada som), o tempo de **LIVE** e **REC** e as estatísticas do OBS.

**Pode usar um celular que está transmitindo com o RoboCam** (o do apresentador,
por exemplo): a partir da versão 1.2, o RoboCam continua no ar com o OBS Blade
na frente (seção 6.4). Confira a versão antes. Ainda assim, um celular só para
controlar é mais confortável: o do apresentador precisa ficar parado, apontado
para ele.

A senha protege o OBS: sem ela, qualquer pessoa no Wi-Fi poderia trocar as cenas
ou parar a transmissão. Não deixe a senha à vista.

---

## 9. Ensaio geral

Faça **no local**, de preferência no mesmo horário do evento, com tudo ligado
pelo tempo de uma rodada inteira (30 minutos ou mais).

**Rede**
- [ ] O central tem o IP `192.168.68.10` e a placa a **1000 Mbit/s**
- [ ] O computador das batalhas está no **cabo**, a 1000 Mbit/s
- [ ] `ping youtube.com` responde no central
- [ ] Os notebooks da Maria e da Lívia estão no cabo, nas portas LAN do roteador
- [ ] Latência SRT igual nos notebooks e no computador das batalhas: 600 no
      Wi-Fi, 200 no cabo (seção 7.3)

**Transmissões** (a janela do MediaMTX, no central, mostra cada uma)
- [ ] `batalha`, `coment1`, `coment2`, `apresentador`, `plateia`, `cel2`
- [ ] A webcam aparece nas cenas CÂMERA GERAL e BANDA
- [ ] Nas cenas COMENTARISTA 1 e 2, o texto da tela da comentarista dá para ler
- [ ] Os nomes **Maria** e **Lívia** aparecem certos na tela VS, nas tarjas e nas telas de reserva
- [ ] O repórter andou o trajeto inteiro sem travar a imagem
- [ ] Na cena ENTREVISTA, a imagem do celular do apresentador está nítida, e ele
      foi até a mesa mais distante dos times sem travar

**Som**
- [ ] A voz das duas comentaristas e do apresentador é ouvida em **todas** as cenas, inclusive CAMPEONATO
- [ ] O som das batalhas é ouvido em todas as cenas
- [ ] Teste da palma feito; atraso aplicado na `CAM geral` e na mesa de som (seção 7.3)
- [ ] Na cena CAMPEONATO, a reação dos comentaristas bate com o que acontece na tela

**OBS do central**
- [ ] As páginas aparecem com a fonte pixelada. Se aparecer uma fonte comum, a
      pasta `fontes` não está ao lado de `overlays`: instale as fontes de
      `<OBS>/fontes` (botão direito em cada `.ttf` → **Instalar**)
- [ ] As duas stingers tocam com som e a cena troca escondida atrás delas
- [ ] Em **Painéis → Estatísticas**, "Quadros perdidos devido à demora na
      renderização" fica em zero ou perto disso
- [ ] "Quadros perdidos (rede)" fica em zero ou perto disso. Se não
      ficar, baixe a taxa de bits (seção 3.4)
- [ ] "Quadros ignorados devido à demora na codificação" fica em zero ou perto disso
- [ ] Derrube uma câmera de propósito (desligue o Wi-Fi do celular) e veja a
      tela de reserva aparecer e a câmera voltar sozinha
- [ ] Transmissão de teste no YouTube como **Não listada**, assistida de outro
      aparelho, por 10 minutos

**Onde está o problema.** Deixe tudo transmitindo por 30 minutos, com
**Painéis → Estatísticas** aberto no central:

| O que aparece | Onde está | O que fazer |
|---|---|---|
| Só **uma** câmera picota a imagem ou o som; as Estatísticas do central ficam limpas | Wi-Fi entre o aparelho e o roteador | Cabo (notebooks), aproximar o aparelho, canal mais livre (seção 2.5). No notebook, olhe os quadros perdidos no rodapé do OBS dele |
| "Quadros perdidos devido à demora na renderização" sobe | Placa de vídeo do central no limite | Desligue o modo estúdio, feche outros programas. Se não bastar, use um computador mais forte como central |
| "Quadros ignorados devido à demora na codificação" sobe | Codificador sobrecarregado | Confira em Configurações → Saída se o codificador é o da placa de vídeo (não x264) |
| "Quadros perdidos (rede)" sobe, ou a taxa de bits cai sozinha | Internet da escola | Baixe a taxa de bits (seção 3.4) |
| Estalos no som da mesa de som | Taxa de amostragem diferente | Mesa em 48000 Hz (seção 3.5) |

---

## 10. No dia

### 10.1 Ordem para ligar

```mermaid
flowchart TD
    A["1. Roteador<br>espere 2 minutos"] --> B["2. Computador central<br>MediaMTX abre sozinho · webcam e mesa no USB"]
    B --> C["3. OBS ROBOCODE no central"]
    C --> D["4. Computador das batalhas<br>programa no projetor →<br>Robocode · Transmitir batalhas"]
    D --> E["5. Notebooks dos comentaristas<br>TRANSMITIR COMENTARISTA N"]
    E --> F["6. Celulares: palco, apresentador, plateia<br>TRANSMITIR no RoboCam"]
    F --> G["7. Confira no OBS que tudo chegou"]
    G --> H["8. ABERTURA no ar → Iniciar transmissão<br>e Iniciar gravação, 10 minutos antes"]
```

### 10.2 Roteiro de cada partida

| Momento | Cena | Transição |
|---|---|---|
| Anúncio da partida | COMENTARISTAS (com `r1`/`r2` já atualizados) | PIXEL |
| Versus, apresentação, batalha 3D (`B`, `M`, `S` no programa) | CAMPEONATO | VS |
| Comentário depois do resultado | COMENTARISTAS | PIXEL |
| Comentarista mostra algo na tela (código do robô, estatísticas) | COMENTARISTA 1 (Maria) ou 2 (Lívia) | PIXEL |
| Reação dos times | CÂMERA GERAL (com a tarja da equipe) | PIXEL |
| De vez em quando, entre partidas | VOZ DA PLATEIA | PIXEL |
| Entrevista com um time (tarja já editada) | ENTREVISTA | PIXEL |
| Pausas | INTERVALO ou BANDA | VS / PIXEL |
| Final | CAMPEONATO (pódio) | VS |

### 10.3 Se der problema

| Problema | O que fazer |
|---|---|
| A cena CAMPEONATO ficou parada ou na tela de reserva | No computador das batalhas, veja se o OBS ainda está transmitindo (rodapé). Se fechou, abra **Robocode · Transmitir batalhas** de novo. Confira o cabo de rede. |
| A tela das batalhas mostra a tela errada | No OBS do computador das batalhas, duplo clique em **Tela das batalhas** e escolha a do projetor. |
| Uma câmera travou ou sumiu | Troque de cena: a tela de reserva já cobre. No RoboCam, toque no título, em PARAR, confirme e toque em TRANSMITIR. No OBS do central, duplo clique na fonte → OK (reconecta). |
| Todas as câmeras caíram | Veja se a janela do MediaMTX ainda está aberta no central. Se fechou, abra o atalho **MediaMTX**: os aparelhos reconectam sozinhos. |
| A câmera geral (webcam) sumiu | Veja se o cabo USB soltou. Recoloque e, no OBS, duplo clique em `CAM geral` → OK. |
| O apresentador sem voz | No RoboCam: **● AO VIVO**? A barra de som se mexe? Aparece **MUDO** ou **SEM SOM**? O microfone mostrado é o certo? No central: `CAM apresentador` está no mudo no mixer? |
| Um comentarista sem voz | Veja se a `CAM coment` dele está no mudo no mixer. No notebook, veja se o OBS está transmitindo e se a barra do **Microfone** se mexe. |
| Um comentarista sem voz **e** sem imagem | O notebook caiu do Wi-Fi ou o OBS dele fechou: duplo clique em **TRANSMITIR COMENTARISTA N**. |
| A webcam fora de sincronia com a voz | Refaça o teste da palma e ajuste o **Atraso de vídeo (Async)** da `CAM geral` (seção 7.3). |
| O central não responde ao ping nem à Área de Trabalho Remota, mas a transmissão funciona | O Windows marcou a rede como **Pública**. Rode o instalador do central de novo, ou: Configurações → Rede e Internet → a rede → **Tipo de perfil de rede: Privada**. |
| O OBS Blade não conecta | Celular no Wi-Fi do roteador? Endereço `192.168.68.10`, porta `4455` e a senha certa? O OBS abriu no modo normal (veja a linha de baixo)? Se alguém clicou em **Cancelar** na pergunta do Firewall do Windows, rode `INSTALAR-CENTRAL.bat` de novo: ele apaga o bloqueio. |
| O OBS abriu com a janela **"Falha detectada no OBS Studio"** | Acontece quando o computador travou, faltou luz ou o OBS foi fechado à força. Clique em **Executar no modo normal**. No modo de segurança o controle remoto fica desligado: o OBS Blade não conecta. |
| YouTube caiu | O OBS reconecta sozinho. A gravação local continua. |
| Voz de uma comentarista picotando | Wi-Fi: passe o notebook para o cabo do roteador ou aproxime do roteador. Confira que o headset não é Bluetooth. |
| Tudo trava junto (imagem e som) | O central está sobrecarregado: veja **Estatísticas** (seção 9, "Onde está o problema"), desligue o modo estúdio e feche o que não for o OBS e o MediaMTX. |
| Imagem do YouTube travando | Veja em **Estatísticas** os quadros perdidos por rede. Baixe a taxa de bits (2500 → 1800 → 1500) em Configurações → Saída. Só vale depois de parar e iniciar a transmissão. Não mexa na resolução base (seção 3.4). |
| O programa do campeonato abriu na tela errada | `Ctrl + Q`, mude a tela principal e abra de novo (seção 4.1). |

---

## 11. Apêndice: parâmetros das telas

**Cores aceitas em `cor`:** `p1` (ciano), `p2` (rosa), `info` (ciano),
`accent` (amarelo), `success` (verde), `danger` (rosa), `warning` (laranja).

### `tarja.html`: tarja com nome
| Parâmetro | Padrão | O que faz |
|---|---|---|
| `nome` | NOME | Nome em letra pixelada |
| `papel` | — | Linha de baixo (função, time, robô) |
| `tag` | AO VIVO | Etiqueta colorida em cima |
| `cor` | accent | Cor da borda e da etiqueta |
| `lado` | esq | `dir` põe a tarja à direita |
| `tempo` | 0 | Segundos até sair sozinha (0 = fica) |

### `moldura.html`: moldura de câmera em tela cheia
| Parâmetro | Padrão | O que faz |
|---|---|---|
| `titulo` | — | Etiqueta no canto superior esquerdo |
| `cor` | info | Cor das cantoneiras e da etiqueta |
| `aovivo` | 1 | `0` esconde o "● AO VIVO" |
| `varredura` | 0.6 | Força das linhas de TV antiga (0 a 1) |

### `comentaristas.html`: tela VS dos 2 comentaristas
| Parâmetro | Padrão | O que faz |
|---|---|---|
| `camada` | frente | `fundo` (atrás das câmeras) ou `frente` (por cima) |
| `fase` | COMENTÁRIOS | Título no alto |
| `c1`, `c2` | COMENTARISTA 1, COMENTARISTA 2 | Nomes das comentaristas: `c1` à esquerda (P1), `c2` à direita (P2). No evento: `c1=Maria&c2=Lívia` |
| `r1`, `r2` | — | Robô de cada lado. Aparece na etiqueta da coluna: "P1 · Tanquão". Sem eles, só "P1" e "P2" |

As câmeras, as duas com **800 × 450**, ficam em: **1: x 80, y 315** e
**2: x 1040, y 315**.

### `banda.html`: banda no palco
| Parâmetro | Padrão | O que faz |
|---|---|---|
| `camada` | frente | `fundo` (atrás das câmeras) ou `frente` (por cima) |
| `nome` | BANDA NO PALCO | Nome da banda, embaixo |
| `sub` | Próxima batalha em instantes | Linha de baixo do nome |
| `msgs` | (3 frases) | Frases do letreiro, separadas por `\|` |
| `r1`, `r2`, `r3` | CÂMERA GERAL, APRESENTADOR, PLATEIA | Rótulos das câmeras pequenas, de cima para baixo |

Palco em **x 40, y 40, 1440 × 810**; câmeras pequenas em **x 1520**, com
**360 × 203**, nas alturas **y 40, 343 e 646**.

### `intervalo.html`: intervalo, abertura e tela de reserva
| Parâmetro | Padrão | O que faz |
|---|---|---|
| `titulo` | INTERVALO | Título grande |
| `sub` | VOLTAMOS JÁ | Texto piscando |
| `min` | — | Contagem regressiva em minutos (sem `min`, sem relógio) |
| `msgs` | (3 frases) | Frases do letreiro, separadas por `\|` |
| `janela` | — | `1` abre um buraco para câmera em **x 1060, y 250, 760 × 428** |

### Os scripts

Ficam na pasta `instalar`. Os detalhes, as opções e o que foi testado estão em
[`instalar/LEIA-ME.md`](instalar/LEIA-ME.md).

**Menus com um comando** (na raiz do repositório; mostram o menu, baixam a
pasta `obs` sem os APKs, uns 3 MB, e chamam o script certo):

| Sistema | Comando |
|---|---|
| Windows (PowerShell) | `irm https://raw.githubusercontent.com/ensismoebius/robocode/main/instalar.ps1 \| iex` |
| Linux (Terminal) | `curl -fsSL https://raw.githubusercontent.com/ensismoebius/robocode/main/instalar.sh \| bash` |

**Scripts de instalação** (um por tipo de computador e sistema):

| Computador | Rode | Seção | O que prepara |
|---|---|---|---|
| **Central** (Windows) | `INSTALAR-CENTRAL.bat` (chama `central.ps1`) | 3.2 | OBS + MediaMTX, coleção **Robocode** com todas as cenas, envio leve para o YouTube (1280 × 720, 2500 kbps, mono), voz do apresentador com compressor e limitador, prioridade acima do normal, taxa de bits dinâmica, câmeras lidas por TCP, controle remoto para o OBS Blade, atalhos **MediaMTX** e **OBS ROBOCODE** |
| **Notebooks dos comentaristas** (Windows) | `INSTALAR-COMENTARISTA.bat` (chama `comentarista.ps1`) | 5.2 | OBS com tela + webcam + microfone, envio para o central como `coment1` (Maria) ou `coment2` (Lívia) (latência 600 ms; 200 no cabo), atalho **TRANSMITIR COMENTARISTA N** |
| **Batalhas** (Linux) | `./batalhas-linux.sh` | 4.2 | OBS com a tela e o som do programa do campeonato, envio para o central como `batalha` (latência 600 ms, a mesma dos comentaristas), atalho **Robocode · Transmitir batalhas** |
| **Central** (Linux) | `./central-linux.sh` | 3.2 | O mesmo do central Windows, com MediaMTX do sistema ou baixado, firewall (ufw/firewalld) e atalhos **Robocode · MediaMTX** e **Robocode · OBS central** |
| **Notebooks dos comentaristas** (Linux) | `./comentarista-linux.sh --numero 1` (ou `2`) | 5.2 | O mesmo do comentarista Windows; no Wayland a tela vem pelo PipeWire (o sistema pergunta qual tela durante a instalação), no X11 pela captura XSHM |
| **Batalhas** (Windows) | `INSTALAR-BATALHAS.bat` (chama `batalhas.ps1`) | 4.2 | O mesmo das batalhas Linux: tela inteira e som do computador como `batalha`, atalho **TRANSMITIR BATALHAS** |

**Arquivos que os scripts usam** (não rode direto):

| Arquivo | Para quê |
|---|---|
| `instalar/conferir-fontes.ps1`, `conferir-fontes.py` | A conferência das fontes (Windows, Linux): abre o OBS, testa câmeras, telas, microfones, som do computador e páginas, e grava o que funcionou. Também pergunta o IP do central (variável `ROBOCODE_SERVIDOR` responde sem perguntar) |
| `instalar/modelos/central.json`, `central-linux.json` | Coleção de cenas do central (Windows, Linux); o script preenche webcam, mesa de som e pastas |
| `instalar/modelos/comentarista.json`, `comentarista-linux.json` | Coleção de cenas dos notebooks; o script preenche webcam e microfone |
| `instalar/modelos/batalhas.json` | Coleção do computador das batalhas no Windows |
| `instalar/comum-linux.sh` | Funções dos scripts Linux do central e do comentarista |
| `ferramentas/gerar_modelos.py` | Refaz os dois modelos a partir da coleção Robocode do computador Linux. Rode de novo depois de mudar alguma cena lá: `~/.venv/bin/python obs/ferramentas/gerar_modelos.py` |

**Apps dos celulares** (sem script: instale o arquivo direto no celular; por
cima da versão antiga, a configuração não se perde):

| Arquivo | Versão | Para quê |
|---|---|---|
| `apps/RoboCam.apk` | 1.8 | Câmera e microfone dos celulares do palco, da plateia e do apresentador (seção 6) |
| `apps/OBS-Blade.apk` | 4.3.0 | Controle do OBS do central pelo celular (seção 8.7) |

### O teste dos scripts no Windows

Em 10/12/2026, `INSTALAR-CENTRAL.bat` e `INSTALAR-COMENTARISTA.bat` foram
rodados num Windows 11 Pro limpo (máquina virtual WinBoat, PowerShell 5.1), com
a pasta `obs` copiada como se viesse de um pendrive. Os registros completos
estão em [`testes/windows/registros`](testes/windows/registros), com a senha do
controle remoto escondida.

| Etapa | Resultado | Registro |
|---|---|---|
| Máquina antes | Windows sem OBS, sem MediaMTX, sem webcam, com internet | [01](testes/windows/registros/01-maquina-antes.log) |
| Central, primeira vez | Instalou o OBS 33.0.3 (winget) e o MediaMTX 1.22.1, e configurou tudo em 169 s | [02](testes/windows/registros/02-central-primeira-vez.log) |
| Central, de novo | Em 31 s; guardou cópia do perfil e da coleção antigos e manteve a configuração de transmissão | [03](testes/windows/registros/03-central-de-novo.log) |
| Conferência | 13 cenas, telas apontando para a pasta copiada, controle remoto ligado, Firewall, atalhos e energia no lugar | [04](testes/windows/registros/04-conferencia-central.log) |
| Comentarista | Configurou o envio `coment1` em 14 s; o atalho abriu o OBS já transmitindo | [08](testes/windows/registros/08-comentarista.log) |
| Comentarista → central | O MediaMTX recebeu `coment1` por SRT e o OBS do central leu a câmera com imagem e som (H264 + AAC) | [09](testes/windows/registros/09-comentarista-chega-no-central.log) |
| Firewall | Com a correção, o aviso do Windows não aparece mais e não sobra regra de bloqueio | [10](testes/windows/registros/10-firewall-correcao.log), [11](testes/windows/registros/11-firewall-conferencia.log) |

**O que o teste corrigiu em `central.ps1`:**

1. **Endereço em branco no fim.** A primeira vez terminou com
   `Endereço deste computador:` vazio, porque a rede da máquina não começava com
   `192.168.` ([02](testes/windows/registros/02-central-primeira-vez.log)).
   Agora o script mostra o endereço da placa ligada ao roteador e avisa quando
   ele não é o 192.168.68.10 ([03](testes/windows/registros/03-central-de-novo.log)).
2. **Aviso do Firewall ao abrir o OBS.** O Windows perguntava se podia liberar o
   OBS. Quem clicasse em **Cancelar** bloqueava o OBS Blade, e isso aconteceu
   na máquina de teste (2 regras de bloqueio). Agora o script libera o OBS e
   apaga bloqueios antigos.

   ![Aviso do Firewall que aparecia ao abrir o OBS do central](testes/windows/fotos/aviso-do-firewall.png)

**O que o teste ensinou e já está no roteiro:**

- Fechar o OBS à força deixa, na abertura seguinte, a janela **Falha detectada
  no OBS Studio**; no modo de segurança o OBS Blade não conecta
  ([06](testes/windows/registros/06-aviso-falha-detectada.log); seção 10.3).
- Sem placa de vídeo, o OBS desenhou só uns 15 quadros por segundo
  ([05](testes/windows/registros/05-desempenho-sem-placa-de-video.log)). No
  central de verdade, o script escolhe o codificador da placa de vídeo.

O comentarista transmitindo, no rodapé do OBS dele: 3000 kbps e nenhum quadro
perdido.

![Rodapé do OBS do comentarista transmitindo](testes/windows/fotos/comentarista-transmitindo.png)

**As cenas no Windows** ([07](testes/windows/registros/07-fotos-das-cenas.log)).
As fotos são de antes da mudança para 2 comentaristas: hoje as cenas
COMENTARISTA 3 e 4 não existem mais, e a COMENTARISTAS tem duas câmeras lado a lado.
As câmeras aparecem vazias ou na tela de reserva porque a máquina de teste não
tem webcam nem celulares. Sem placa de vídeo, algumas telas de reserva foram
fotografadas antes de o texto terminar de desenhar. CAMPEONATO (sem o computador
das batalhas) e ÁUDIO VOZES (só som) ficam pretas e não estão aqui.

| | |
|---|---|
| ![ABERTURA](testes/windows/fotos/cena-01-abertura.png)<br>**ABERTURA** | ![COMENTARISTAS](testes/windows/fotos/cena-03-comentaristas.png)<br>**COMENTARISTAS** |
| ![COMENTARISTA 1](testes/windows/fotos/cena-03b-comentarista-1.png)<br>**COMENTARISTA 1** | ![COMENTARISTA 2](testes/windows/fotos/cena-03b-comentarista-2.png)<br>**COMENTARISTA 2** |
| ![COMENTARISTA 3](testes/windows/fotos/cena-03b-comentarista-3.png)<br>**COMENTARISTA 3** | ![COMENTARISTA 4](testes/windows/fotos/cena-03b-comentarista-4.png)<br>**COMENTARISTA 4** |
| ![CÂMERA GERAL](testes/windows/fotos/cena-04-camera-geral.png)<br>**CÂMERA GERAL** | ![VOZ DA PLATEIA](testes/windows/fotos/cena-05-voz-da-plateia.png)<br>**VOZ DA PLATEIA** |
| ![ENTREVISTA](testes/windows/fotos/cena-05b-entrevista.png)<br>**ENTREVISTA** | ![BANDA](testes/windows/fotos/cena-06-banda.png)<br>**BANDA** |
| ![INTERVALO](testes/windows/fotos/cena-07-intervalo.png)<br>**INTERVALO** | |

**O que o teste não cobre:**
- a janela de permissão de administrador (desligada na máquina de teste);
- webcam, microfone e mesa de som de verdade;
- a placa de vídeo;
- a rede da escola.

Na primeira instalação num computador da escola, confira as cenas antes de
seguir para os outros.

### Gerar as transições de novo (outro título)

Precisa de Python com Pillow e numpy, e do ffmpeg:

```bash
python ferramentas/gerar_stingers.py --titulo "ETEC Jaraguá" --subtitulo "CAMPEONATO DE ROBOCODE 2026"
```

Os arquivos novos substituem os da pasta `transicoes`.

### Telão mostrando o show em vez do programa

Hoje o projetor fica no computador das batalhas e mostra o programa do
campeonato. Para o telão mostrar o mesmo que o YouTube (com comentaristas e
entrevistas), ligue o projetor no **computador central** e, no OBS: botão
direito no programa (à direita, no modo estúdio) → **Projetar programa** → a
tela do projetor. O computador das batalhas continua rodando o programa numa
tela própria, que é a que ele compartilha.
