<#
.SYNOPSIS
  Prepara um notebook de comentarista: instala o OBS Studio e deixa tudo pronto para
  transmitir a tela, a webcam e o microfone para o computador central.

.DESCRIPTION
  Rode pelo arquivo INSTALAR-COMENTARISTA.bat (duplo clique). O script:
    1. instala o OBS Studio (pede permissão de administrador só para isso);
    2. tira a economia de energia que derruba o Wi-Fi e impede o notebook de dormir;
    3. cria no OBS o perfil e a coleção "Comentarista": tela inteira, webcam no canto
       superior esquerdo, microfone (headset), 1280x720 a 30 fps, envio por SRT;
    4. cria na Área de Trabalho o atalho "TRANSMITIR COMENTARISTA N".

.PARAMETER LatenciaMs
  Latência do SRT. 600 no Wi-Fi (padrão); 200 se o notebook estiver no cabo. Use a mesma
  no computador das batalhas (batalhas-linux.sh --latencia), para a voz bater com a imagem.

.PARAMETER Numero
  Número do comentarista: 1 (comenta o robô P1) ou 2 (comenta o robô P2). Define o nome da
  transmissão (coment1 ou coment2).
  Se não for informado, o script pergunta.

.EXAMPLE
  .\comentarista.ps1 -Numero 2
  .\comentarista.ps1 -Numero 2 -Servidor 192.168.68.20 -Webcam "HD WebCam"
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
        Write-Host "    Instalando o OBS Studio pelo winget..."
        & winget install --id OBSProject.OBSStudio -e --silent --accept-package-agreements --accept-source-agreements
        if (Test-Path $OBS_EXE) { Ok "OBS Studio instalado (winget)"; return }
        Aviso "O winget não conseguiu. Vou baixar o instalador direto do site do OBS (GitHub)."
    }
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $rel = Invoke-RestMethod "https://api.github.com/repos/obsproject/obs-studio/releases/latest" -Headers @{ "User-Agent" = "robocode-instalador" }
    $ativo = $rel.assets | Where-Object { $_.name -match "^OBS-Studio-.*-Windows-x64-Installer\.exe$" } | Select-Object -First 1
    if (-not $ativo) { throw "Não encontrei o instalador do OBS na página de versões do GitHub." }
    $arq = Join-Path $env:TEMP $ativo.name
    Write-Host "    Baixando $($ativo.name)..."
    Invoke-WebRequest $ativo.browser_download_url -OutFile $arq -UseBasicParsing
    Write-Host "    Instalando (modo silencioso)..."
    Start-Process $arq -ArgumentList "/S" -Wait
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
$nome = "coment$Numero"
$lado = "P$Numero"     # comentarista 1 comenta o P1; comentarista 2, o P2
Write-Host "Este notebook vai transmitir como '$nome' (lado $lado) para $Servidor."

if (-not $SemInstalar) {
    if (Eh-Admin) {
        Passo "Instalando o OBS Studio"; Instalar-OBS
        Passo "Ajustando a energia"; Ajustar-Energia
    } else {
        Passo "Pedindo permissão de administrador para instalar o OBS e ajustar a energia"
        $argsAdmin = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$PSCommandPath`"", "-EtapaAdmin")
        try { $p = Start-Process powershell -Verb RunAs -ArgumentList $argsAdmin -Wait -PassThru }
        catch { throw "Sem a permissão de administrador não dá para instalar o OBS. Rode de novo e clique em 'Sim'." }
        if ($p.ExitCode -ne 0) { throw "A etapa de administrador falhou (veja a outra janela)." }
        Ok "Etapa de administrador concluída"
    }
}
if (-not (Test-Path $OBS_EXE)) { throw "O OBS Studio não está instalado em $OBS_EXE." }

Passo "Fechando o OBS, se estiver aberto"
$aberto = Get-Process obs64 -ErrorAction SilentlyContinue
if ($aberto) { $aberto | Stop-Process -Force; Start-Sleep -Seconds 2; Ok "OBS fechado" } else { Ok "OBS não estava aberto" }

Passo "Procurando a webcam e o microfone"
if (-not $Webcam) {
    $cams = Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue |
        Where-Object { ($_.Class -eq "Camera" -or $_.Class -eq "Image") -and $_.Status -eq "OK" -and $_.FriendlyName -notmatch "\bIR\b|Infravermelho|Infrared" }
    $cam = $cams | Select-Object -First 1
    if ($cam) { $Webcam = $cam.FriendlyName }
}
if ($Webcam) { Ok "Webcam: $Webcam" } else { Aviso "Nenhuma webcam encontrada. Depois, no OBS: duplo clique em 'Câmera' e escolha a webcam." }
if ($Microfone -eq "default") {
    Ok "Microfone: o padrão do Windows. Deixe o headset como dispositivo de entrada padrão (Configurações > Sistema > Som)."
} else { Ok "Microfone: $Microfone" }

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
$json = [IO.File]::ReadAllText($modelo, [Text.Encoding]::UTF8)
$idWebcam = if ($Webcam) { "${Webcam}:" } else { "" }   # "Nome:" = o OBS acha a webcam pelo nome
$json = $json.Replace("__WEBCAM__", (Json-Texto $idWebcam)).Replace("__MIC__", (Json-Texto $Microfone))
Gravar-Texto $arqColecao $json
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

Passo "Criando os atalhos na Área de Trabalho"
$shell = New-Object -ComObject WScript.Shell
$desk = [Environment]::GetFolderPath("Desktop")
$at = $shell.CreateShortcut((Join-Path $desk "TRANSMITIR COMENTARISTA $Numero.lnk"))
$at.TargetPath = $OBS_EXE
$at.WorkingDirectory = Split-Path -Parent $OBS_EXE      # o OBS precisa abrir de dentro da própria pasta
$at.Arguments = "--profile `"$PERFIL`" --collection `"$COLECAO`" --startstreaming --disable-updater"
$at.Description = "Abre o OBS e já começa a transmitir como $nome"
$at.IconLocation = "$OBS_EXE,0"
$at.Save()
Ok "Atalho 'TRANSMITIR COMENTARISTA $Numero' (abre o OBS e já transmite)"

Write-Host ""
Write-Host "=== Pronto! ===" -ForegroundColor Cyan
Write-Host "No dia: notebook na tomada, Wi-Fi 'Dedanha', headset ligado, e duplo clique em"
Write-Host "'TRANSMITIR COMENTARISTA $Numero'. Não feche o OBS até o fim (pode minimizar)."
Write-Host ""
Write-Host "Confira agora, abrindo o OBS pelo atalho:"
Write-Host "  - a tela aparece inteira e o rosto no canto de cima à esquerda;"
Write-Host "  - a barra do 'Microfone' se mexe quando você fala (e a da 'Câmera' não);"
Write-Host "  - no rodapé aparece o tempo de transmissão com um quadradinho verde."
Write-Host "Se a câmera ficar preta: duplo clique em 'Câmera' e escolha a webcam."
Write-Host "Se o envio falhar: Configurações > Saída > Codificador de vídeo > 'Software (x264)'."
