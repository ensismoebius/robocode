<#
.SYNOPSIS
  Prepara um notebook de comentarista: instala o OBS Studio e deixa tudo pronto para
  transmitir a tela, a webcam e o microfone para o computador central.

.DESCRIPTION
  Rode pelo arquivo INSTALAR-COMENTARISTA.bat (duplo clique). O script:
    1. instala o OBS Studio (pede permissão de administrador só para isso);
    2. tira a economia de energia que derruba o Wi-Fi e impede o notebook de dormir;
    3. cria no OBS o perfil e a coleção "Comentarista": tela inteira, webcam no canto
       superior esquerdo, microfone (headset), 1280x720 a 30 fps, envio por SRT para o IP do
       central (pergunta; Enter = 192.168.68.10);
    4. libera a câmera e o microfone na privacidade do Windows, abre o OBS por cerca de um
       minuto e testa a webcam, a tela e o microfone (conferir-fontes.ps1), ficando com os que
       funcionam;
    5. cria na Área de Trabalho o atalho "TRANSMITIR COMENTARISTA N".

.PARAMETER LatenciaMs
  Latência do SRT. 600 no Wi-Fi (padrão); 200 se o notebook estiver no cabo. Use a mesma
  no computador das batalhas (batalhas-linux.sh --latencia), para a voz bater com a imagem.

.PARAMETER Servidor
  IP do computador central. Se não for informado, o script pergunta (Enter = 192.168.68.10).

.PARAMETER Numero
  Número do comentarista: 1 (comenta o robô P1) ou 2 (comenta o robô P2). Define o nome da
  transmissão (coment1 ou coment2).
  Se não for informado, o script pergunta.

.EXAMPLE
  .\comentarista.ps1 -Numero 2
  .\comentarista.ps1 -Numero 2 -Servidor 192.168.68.20 -Webcam "HD WebCam"   # câmera preferida
  .\comentarista.ps1 -Numero 1 -LatenciaMs 200      # notebook no cabo
#>
param(
    [ValidateRange(0, 2)][int]$Numero = 0,
    [string]$Servidor = "192.168.68.10",
    [int]$Porta = 8890,
    [int]$LatenciaMs = 600,         # Wi-Fi: folga para reenviar pacotes perdidos. Por cabo: 200
    [int]$TaxaKbps = 3000,
    [string]$Webcam = "",
    [string]$Microfone = "default",
    [switch]$SemInstalar,
    [switch]$EtapaAdmin
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"   # deixa o Invoke-WebRequest muito mais rápido no PowerShell 5.1

$OBS_EXE = Join-Path $env:ProgramFiles "obs-studio\bin\64bit\obs64.exe"
$PERFIL = "Comentarista"
$COLECAO = "Comentarista"

function Passo([string]$t) { Write-Host ""; Write-Host "==> $t" -ForegroundColor Yellow }
function Ok([string]$t) { Write-Host "    OK  $t" -ForegroundColor Green }
function Aviso([string]$t) { Write-Host "    !!  $t" -ForegroundColor Magenta }

. (Join-Path $PSScriptRoot "conferir-fontes.ps1")

function Eh-Admin {
    $p = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# Texto pronto para entrar entre aspas num JSON (escapa aspas, barras e acentos)
function Json-Texto([string]$s) {
    $j = ConvertTo-Json -InputObject $s -Compress
    return $j.Substring(1, $j.Length - 2)
}

# Grava em UTF-8 sem BOM: o OBS lê melhor assim
function Gravar-Texto([string]$caminho, [string]$texto) {
    $pasta = Split-Path -Parent $caminho
    if (-not (Test-Path $pasta)) { New-Item -ItemType Directory -Path $pasta -Force | Out-Null }
    [IO.File]::WriteAllText($caminho, $texto, (New-Object Text.UTF8Encoding($false)))
}

# Muda (ou cria) uma chave de um arquivo .ini, mantendo o resto
function Definir-Ini([string]$caminho, [string]$secao, [string]$chave, [string]$valor) {
    $linhas = New-Object System.Collections.Generic.List[string]
    if (Test-Path $caminho) { foreach ($l in [IO.File]::ReadAllLines($caminho)) { $linhas.Add($l) } }
    $ini = -1; $fim = $linhas.Count
    for ($i = 0; $i -lt $linhas.Count; $i++) {
        if ($linhas[$i].Trim() -eq "[$secao]") { $ini = $i; continue }
        if ($ini -ge 0 -and $i -gt $ini -and $linhas[$i].Trim().StartsWith("[")) { $fim = $i; break }
    }
    if ($ini -lt 0) {
        if ($linhas.Count -gt 0 -and $linhas[$linhas.Count - 1].Trim() -ne "") { $linhas.Add("") }
        $linhas.Add("[$secao]"); $linhas.Add("$chave=$valor")
    } else {
        $achou = $false
        for ($i = $ini + 1; $i -lt $fim; $i++) {
            if ($linhas[$i] -match "^\s*$([regex]::Escape($chave))\s*=") { $linhas[$i] = "$chave=$valor"; $achou = $true; break }
        }
        if (-not $achou) {
            while ($fim -gt $ini + 1 -and $linhas[$fim - 1].Trim() -eq "") { $fim-- }   # antes das linhas em branco
            $linhas.Insert($fim, "$chave=$valor")
        }
    }
    Gravar-Texto $caminho (($linhas -join "`r`n") + "`r`n")
}

# ---------------------------------------------------------------------------
# Parte que precisa de administrador: instalar o OBS e mexer na energia
# ---------------------------------------------------------------------------
function Instalar-OBS {
    if (Test-Path $OBS_EXE) { Ok "OBS Studio já instalado"; return }
    $winget = Get-Command winget -ErrorAction SilentlyContinue
    if ($winget) {
        Write-Host "    Instalando o OBS Studio pelo winget (o andamento aparece abaixo; pode levar alguns minutos)..."
        & winget install --id OBSProject.OBSStudio -e --silent --accept-package-agreements --accept-source-agreements
        if (Test-Path $OBS_EXE) { Ok "OBS Studio instalado (winget)"; return }
        Aviso "O winget não conseguiu. Vou baixar o instalador direto do site do OBS (GitHub)."
    }
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    Write-Host "    Procurando a versão mais nova do OBS no GitHub..."
    $rel = Invoke-RestMethod "https://api.github.com/repos/obsproject/obs-studio/releases/latest" -Headers @{ "User-Agent" = "robocode-instalador" }
    $ativo = $rel.assets | Where-Object { $_.name -match "^OBS-Studio-.*-Windows-x64-Installer\.exe$" } | Select-Object -First 1
    if (-not $ativo) { throw "Não encontrei o instalador do OBS na página de versões do GitHub." }
    $arq = Join-Path $env:TEMP $ativo.name
    Write-Host "    Baixando $($ativo.name)..."
    Baixar-Arquivo $ativo.browser_download_url $arq
    Write-Host "    Instalando (modo silencioso)..."
    Esperar-Instalador $arq "/S" "Instalando o OBS (sem janela, leva alguns minutos)"
    if (-not (Test-Path $OBS_EXE)) { throw "A instalação do OBS não terminou. Instale à mão em obsproject.com e rode este script de novo." }
    Ok "OBS Studio $($rel.tag_name) instalado"
}

function Ajustar-Energia {
    $ErrorActionPreference = "Continue"   # avisos do powercfg não podem parar o script
    # Plano "Alto desempenho" e nada de dormir na tomada
    & powercfg /setactive SCHEME_MIN 2>$null
    & powercfg /change standby-timeout-ac 0
    & powercfg /change hibernate-timeout-ac 0
    & powercfg /change monitor-timeout-ac 0
    # Wi-Fi em desempenho máximo (subgrupo "Configurações do adaptador sem fio")
    & powercfg /setacvalueindex SCHEME_CURRENT 19cab3d5-07d6-4b8e-a5a8-9d6c4a5c1c8b 12bbebe6-58d6-4636-95bb-3217ef867c1a 0 2>$null
    & powercfg /setactive SCHEME_CURRENT 2>$null
    # "O computador pode desligar o dispositivo para economizar energia": desmarcado
    $wifi = Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.InterfaceDescription -match "Wi-?Fi|Wireless|WLAN|802\.11" -or $_.Name -match "Wi-?Fi" }
    foreach ($a in $wifi) {
        try { Set-NetAdapterPowerManagement -Name $a.Name -AllowComputerToTurnOffDevice Disabled -ErrorAction Stop; Ok "Economia de energia do Wi-Fi desligada ($($a.Name))" }
        catch { Aviso "Não consegui mudar a energia do adaptador $($a.Name). Faça à mão (tutorial, seção 6.1)." }
    }
    Ok "Plano de energia: alto desempenho, sem suspender na tomada"
}

if ($EtapaAdmin) {
    try {
        Passo "Instalando o OBS Studio"; Instalar-OBS
        Passo "Ajustando a energia"; Ajustar-Energia
        Firewall-OBSSoLocal $OBS_EXE
        Passo "Liberando câmera e microfone no Windows"; Liberar-Privacidade -Maquina; Ok "Câmera e microfone liberados para o computador"
        exit 0
    } catch {
        Write-Host "ERRO: $($_.Exception.Message)" -ForegroundColor Red
        Read-Host "Aperte Enter para fechar"
        exit 1
    }
}

# ---------------------------------------------------------------------------
# Parte normal (na conta de quem vai usar o OBS)
# ---------------------------------------------------------------------------
Write-Host "=== Robocode · preparar notebook de COMENTARISTA ===" -ForegroundColor Cyan

while ($Numero -lt 1 -or $Numero -gt 2) {
    $r = Read-Host "Qual é o número deste comentarista (1 = robô P1, 2 = robô P2)?"
    [int]::TryParse($r, [ref]$Numero) | Out-Null
}
if (-not $PSBoundParameters.ContainsKey("Servidor")) { $Servidor = Perguntar-Servidor $Servidor }
$nome = "coment$Numero"
$lado = "P$Numero"     # comentarista 1 comenta o P1; comentarista 2, o P2
Write-Host "Este notebook vai transmitir como '$nome' (lado $lado) para $Servidor."

if (-not $SemInstalar) {
    if (Eh-Admin) {
        Passo "Instalando o OBS Studio"; Instalar-OBS
        Passo "Ajustando a energia"; Ajustar-Energia
        Firewall-OBSSoLocal $OBS_EXE
        Liberar-Privacidade -Maquina
    } else {
        Passo "Pedindo permissão de administrador para instalar o OBS e ajustar a energia"
        $argsAdmin = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$PSCommandPath`"", "-EtapaAdmin")
        try { $p = Start-Process powershell -Verb RunAs -ArgumentList $argsAdmin -PassThru; $null = $p.Handle }
        catch { throw "Sem a permissão de administrador não dá para instalar o OBS. Rode de novo e clique em 'Sim'." }
        Write-Host "    A instalação segue na janela de administrador que abriu. Esta aqui espera ela terminar."
        $inicio = Get-Date
        while (-not $p.WaitForExit(1000)) {
            Write-Host ("`r    esperando a janela de administrador... {0:N0} s" -f ((Get-Date) - $inicio).TotalSeconds) -NoNewline
        }
        Write-Host ""
        if ($p.ExitCode -ne 0) { throw "A etapa de administrador falhou (veja a outra janela)." }
        Ok "Etapa de administrador concluída"
    }
}
if (-not (Test-Path $OBS_EXE)) { throw "O OBS Studio não está instalado em $OBS_EXE." }

Passo "Fechando o OBS, se estiver aberto"
$r = Fechar-OBS
Ok $(if ($r -eq "fechado") { "OBS não estava aberto" } else { "OBS fechado" })

Passo "Procurando a webcam"
# Só uma pista: o nome que o Windows dá à câmera. A escolha final é feita testando no próprio OBS.
if (-not $Webcam) {
    $cams = Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue |
        Where-Object { ($_.Class -eq "Camera" -or $_.Class -eq "Image") -and $_.Status -eq "OK" -and $_.FriendlyName -notmatch "\bIR\b|Infravermelho|Infrared" }
    $cam = $cams | Select-Object -First 1
    if ($cam) { $Webcam = $cam.FriendlyName }
}
if ($Webcam) { Ok "O Windows mostra a webcam '$Webcam' (será testada no OBS)" } else { Aviso "O Windows não mostra nenhuma webcam; o OBS vai procurar mesmo assim." }

Passo "Configurando o OBS (perfil e coleção '$PERFIL')"
$cfg = Join-Path $env:APPDATA "obs-studio"
$dirPerfil = Join-Path $cfg "basic\profiles\$PERFIL"
$arqColecao = Join-Path $cfg "basic\scenes\$COLECAO.json"
$carimbo = Get-Date -Format "yyyyMMdd-HHmmss"
# A cópia de segurança fica FORA de basic\profiles: lá dentro, o OBS acharia dois perfis com o
# mesmo nome e poderia abrir o antigo
$copia = Join-Path $cfg "backups-robocode\$carimbo"
if (Test-Path $dirPerfil) {
    New-Item -ItemType Directory -Path (Join-Path $copia "profiles") -Force | Out-Null
    Copy-Item $dirPerfil (Join-Path $copia "profiles\$PERFIL") -Recurse
    Ok "Perfil antigo guardado em $copia"
}
if (Test-Path $arqColecao) {
    New-Item -ItemType Directory -Path (Join-Path $copia "scenes") -Force | Out-Null
    Copy-Item $arqColecao (Join-Path $copia "scenes")
    Ok "Coleção antiga guardada em $copia"
}

# Codificador: placa de vídeo se houver; o próprio OBS volta para x264 se ela não servir
$gpus = (Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | ForEach-Object { $_.Name }) -join " | "
$codificador = "x264"
if ($gpus -match "NVIDIA") { $codificador = "nvenc" }
elseif ($gpus -match "AMD|Radeon") { $codificador = "amd" }
elseif ($gpus -match "Intel") { $codificador = "qsv" }
Ok "Placa de vídeo: $gpus -> codificador '$codificador'"

$basic = @"
[General]
Name=$PERFIL

[Video]
BaseCX=1280
BaseCY=720
OutputCX=1280
OutputCY=720
FPSType=0
FPSCommon=30
ScaleType=bicubic

[Audio]
SampleRate=48000
ChannelSetup=Mono

[Output]
Mode=Simple
Reconnect=true
RetryDelay=2
MaxRetries=999

[SimpleOutput]
StreamEncoder=$codificador
VBitrate=$TaxaKbps
ABitrate=96
UseAdvanced=true
Preset=veryfast
x264Settings=tune=zerolatency
StreamAudioEncoder=aac
"@
Gravar-Texto (Join-Path $dirPerfil "basic.ini") ($basic -replace "`r?`n", "`r`n")

$url = "srt://${Servidor}:${Porta}?streamid=publish:${nome}&latency=$($LatenciaMs * 1000)&pkt_size=1316"
$servico = '{"type":"rtmp_custom","settings":{"server":"' + (Json-Texto $url) + '","key":"","use_auth":false,"bwtest":false}}'
Gravar-Texto (Join-Path $dirPerfil "service.json") $servico
Ok "Envio: $url"

$modelo = Join-Path $PSScriptRoot "modelos\comentarista.json"
if (-not (Test-Path $modelo)) { throw "Não achei $modelo. Copie a pasta 'instalar' inteira, com a subpasta 'modelos'." }
$textoModelo = [IO.File]::ReadAllText($modelo, [Text.Encoding]::UTF8)
# Escreve a coleção com a câmera, o microfone e a tela escolhidos
function Montar-Colecao([string]$cam, [string]$mic, [string]$tela, [int]$metodo) {
    $j = $textoModelo.Replace("__WEBCAM__", (Json-Texto $cam)).Replace("__MIC__", (Json-Texto $mic))
    $j = $j.Replace("__TELA_ID__", (Json-Texto $tela)).Replace('"__TELA_METODO__"', "$metodo")
    Gravar-Texto $arqColecao $j
}
# Primeiro palpite ("Nome:" = o OBS procura a webcam pelo nome); a conferência abaixo acerta
$escolha = @{ Cam = $(if ($Webcam) { "${Webcam}:" } else { "" }); Mic = $Microfone; Tela = "DUMMY"; Metodo = 0 }
Montar-Colecao $escolha.Cam $escolha.Mic $escolha.Tela $escolha.Metodo
Ok "Coleção: tela inteira, webcam no canto superior esquerdo (480x360), microfone"

# Abre direto no perfil e na coleção certos e não mostra o assistente da primeira vez
$userIni = Join-Path $cfg "user.ini"
Definir-Ini $userIni "General" "FirstRun" "true"
Definir-Ini $userIni "Basic" "Profile" $PERFIL
Definir-Ini $userIni "Basic" "ProfileDir" $PERFIL
Definir-Ini $userIni "Basic" "SceneCollection" $COLECAO
Definir-Ini $userIni "Basic" "SceneCollectionFile" "$COLECAO.json"

# Prioridade "Acima do normal": o Windows não tira processador do OBS no meio da transmissão
# ("Alta" pode piorar o som). Fica no global.ini, que vale para todos os perfis.
Definir-Ini (Join-Path $cfg "global.ini") "General" "ProcessPriority" "AboveNormal"
Ok "OBS vai abrir no perfil '$PERFIL'"

Passo "Conferindo a webcam, a tela e o microfone no OBS"
Liberar-Privacidade
Ok "Câmera e microfone liberados para programas da área de trabalho (privacidade do Windows)"
Write-Host "    O OBS vai abrir sozinho por cerca de um minuto. Não mexa nele; fale normalmente perto do"
Write-Host "    microfone (o headset ligado) e deixe a câmera destampada."
$fontes = @(
    @{ Nome = "Câmera"; Tipo = "camera"; Preferir = $(if ($Webcam) { [regex]::Escape($Webcam) } else { "" }) },
    @{ Nome = "Tela"; Tipo = "tela" },
    @{ Nome = "Microfone"; Tipo = "microfone"; Valor = $Microfone }
)
$res = Conferir-Fontes -Exe $OBS_EXE -Perfil $PERFIL -Colecao $COLECAO -Cfg $cfg -Fontes $fontes
if ($res) {
    if ($res["Câmera"].Valor) { $escolha.Cam = $res["Câmera"].Valor }
    if ($res["Microfone"].Valor) { $escolha.Mic = $res["Microfone"].Valor }
    if ($res["Tela"].Ok) { $escolha.Tela = $res["Tela"].Monitor; $escolha.Metodo = $res["Tela"].Metodo }
    Montar-Colecao $escolha.Cam $escolha.Mic $escolha.Tela $escolha.Metodo
}
$tudoOk = Mostrar-Conferencia $res $fontes

Passo "Conferindo o caminho até o central"
Testar-Central $Servidor

Passo "Criando os atalhos na Área de Trabalho"
Criar-Atalho-Transmitir "TRANSMITIR COMENTARISTA $Numero" "Procura o computador central na rede, abre o OBS e já transmite como $nome" $OBS_EXE $PERFIL $COLECAO (Join-Path $dirPerfil "service.json")
Ok "Atalho 'TRANSMITIR COMENTARISTA $Numero' (acha o central na rede, abre o OBS e já transmite)"

Write-Host ""
if ($tudoOk) { Write-Host "=== Pronto! Webcam, tela e microfone conferidos. ===" -ForegroundColor Cyan }
else {
    Write-Host "=== Instalado, mas algo acima ficou em vermelho (XX). ===" -ForegroundColor Red
    Write-Host "Resolva o que a linha diz e rode o instalador de novo: ele testa tudo outra vez."
}
Write-Host "No dia: notebook na tomada, Wi-Fi 'Dedanha', headset ligado, e duplo clique em"
Write-Host "'TRANSMITIR COMENTARISTA $Numero'. Não feche o OBS até o fim (pode minimizar)."
Write-Host ""
Write-Host "Ao abrir pelo atalho, no rodapé do OBS aparece o tempo de transmissão com um quadradinho verde."
Write-Host "Se trocar de webcam ou de headset, rode o instalador de novo."
Write-Host "Se o envio falhar: Configurações > Saída > Codificador de vídeo > 'Software (x264)'."
