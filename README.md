# Robocode · transmissão do campeonato (ETEC Jaraguá)

Tudo o que é preciso para transmitir o Campeonato de Robocode no YouTube: as
configurações do OBS de cada computador, as telas no visual do campeonato, o
app de câmera dos celulares e os troféus.

## Instalar com um comando

Em cada computador, rode **um** destes comandos. Aparece um menu: escolha o
papel daquele computador. O instalador baixa só o que precisa (uns 3 MB) e
configura tudo.

**Windows** (abra o **PowerShell**: tecla Windows, digite `powershell`, Enter):

```powershell
irm https://raw.githubusercontent.com/ensismoebius/robocode/main/instalar.ps1 | iex
```

**Linux** (abra o **Terminal**):

```bash
curl -fsSL https://raw.githubusercontent.com/ensismoebius/robocode/main/instalar.sh | bash
```

No menu, use as setas e **Enter** (ou o número da opção):

| Opção | Em qual computador | O que prepara |
|---|---|---|
| **Computador CENTRAL** | O que transmite para o YouTube (endereço `192.168.68.10`) | OBS com todas as cenas, MediaMTX (recebe as câmeras), controle remoto pelo celular (OBS Blade) |
| **Notebook da COMENTARISTA 1** | O da Maria (comenta o robô P1) | OBS que envia a tela, a webcam e o headset como `coment1` |
| **Notebook da COMENTARISTA 2** | O da Lívia (comenta o robô P2) | OBS que envia a tela, a webcam e o headset como `coment2` |
| **Computador das BATALHAS** | O que roda o programa do campeonato | OBS que envia a tela e o som do programa como `batalha` |
| **Só baixar a pasta obs** | Qualquer um | Baixa as telas, os scripts e o tutorial, sem instalar nada |

Os três papéis funcionam tanto no Windows quanto no Linux. Quando o script
precisa de permissão de administrador, o Windows mostra a janela de
permissão (clique em **Sim**) e o Linux pede a senha do `sudo`.

Pode rodar de novo quando quiser: o instalador guarda uma cópia do que havia
antes e não apaga a chave do YouTube nem a senha do controle remoto.

### Direto numa opção, sem menu

```powershell
# Windows
$env:ROBOCODE_OPCAO = "comentarista 1"; irm https://raw.githubusercontent.com/ensismoebius/robocode/main/instalar.ps1 | iex
```

```bash
# Linux: central, comentarista 1, comentarista 2, batalhas ou baixar
curl -fsSL https://raw.githubusercontent.com/ensismoebius/robocode/main/instalar.sh | bash -s -- comentarista 1
# opções a mais vão para o script do papel, por exemplo, notebook no cabo:
curl -fsSL https://raw.githubusercontent.com/ensismoebius/robocode/main/instalar.sh | bash -s -- comentarista 1 --latencia 200
```

### Se der problema

| O que aparece | O que fazer |
|---|---|
| Windows: erro de "SSL/TLS" ou "conexão segura" | Windows antigo. Rode antes, na mesma janela: `[Net.ServicePointManager]::SecurityProtocol = 'Tls12'` |
| Windows: `irm` não é reconhecido | Você está no Prompt de Comando (cmd), não no PowerShell. Abra o PowerShell |
| Linux: `curl: command not found` | Instale o curl: `sudo apt install curl` (Ubuntu/Mint) ou `sudo pacman -S curl` (Arch) |
| "Não consegui baixar os arquivos" | Confira a internet. Se o GitHub limitar a lista de arquivos, o instalador baixa o pacote completo sozinho (demora mais) |
| Sem internet no computador | Leve a pasta `obs` num pendrive e rode o script direto: veja [`obs/instalar/LEIA-ME.md`](obs/instalar/LEIA-ME.md) |

## O que tem aqui

| Pasta | O que é |
|---|---|
| [`obs/`](obs/) | A transmissão: [tutorial completo](obs/TUTORIAL.md), scripts de instalação ([`obs/instalar`](obs/instalar/LEIA-ME.md)), telas do campeonato (`overlays`), fontes, transições e os APKs dos celulares (`apps`) |
| [`robocam/`](robocam/README.md) | Código do RoboCam, o app Android que transmite a câmera e o microfone dos celulares |
| [`Trofeus_Robocode_ETEC_2026/`](Trofeus_Robocode_ETEC_2026/) | Modelos 3D (STL) dos troféus e placas |

```mermaid
flowchart LR
    BAT["Computador das batalhas<br>batalha"] --> MTX
    C1["Notebook da Maria<br>coment1"] --> MTX
    C2["Notebook da Lívia<br>coment2"] --> MTX
    CEL["Celulares (RoboCam)<br>apresentador · plateia · cel2"] --> MTX
    subgraph CEN["Computador central · 192.168.68.10"]
        MTX["MediaMTX"] --> OBS["OBS · cenas do campeonato"]
    end
    OBS --> YT["YouTube"]
```

Para montar o evento do zero (roteador, áudio, celulares, ensaio e o roteiro
do dia), siga o [tutorial](obs/TUTORIAL.md).

## Para quem mexe no código

- `instalar.ps1` e `instalar.sh` só mostram o menu, baixam a pasta `obs`
  (sem `apps` e `testes`) para `%LOCALAPPDATA%\robocode-instalador` ou
  `~/.cache/robocode-instalador` e chamam o script do papel em `obs/instalar`.
- Variáveis para testar outro ramo ou uma cópia local: `ROBOCODE_REPO`,
  `ROBOCODE_REF`, `ROBOCODE_DESTINO` e `ROBOCODE_LOCAL` (pasta que tenha `obs/`).
- Depois de mudar as cenas na coleção Robocode do OBS (Linux), refaça os
  modelos: `python3 obs/ferramentas/gerar_modelos.py`.
