<#
.SYNOPSIS
  Prepara o computador CENTRAL (Windows), o que junta tudo e transmite para o YouTube.

.DESCRIPTION
  Rode pelo arquivo INSTALAR-CENTRAL.bat (duplo clique), de dentro da pasta "obs" copiada
  do pendrive. O script:
    1. instala o OBS Studio e o MediaMTX (pede permissão de administrador só para isso);
    2. libera o MediaMTX no Firewall do Windows, deixa a rede como Privada, responde ao ping e
       impede o computador de dormir;
    3. copia a pasta "obs" (telas, fontes e transições) para C:\Users\<você>\obs;
    4. cria no OBS o perfil e a coleção "Robocode", com todas as cenas do campeonato;
       libera câmera e microfone na privacidade do Windows, abre o OBS por alguns segundos e
       testa a câmera geral, a mesa de som e as telas (conferir-fontes.ps1);
       pergunta o IP do Raspberry Pi da Rave: enquanto transmite, o OBS manda o som para ele
       (script obs\scripts\rave-raspberry.lua);
    5. cria na Área de Trabalho os atalhos "MediaMTX" e "OBS ROBOCODE", e põe o MediaMTX
       para abrir sozinho quando o Windows liga.
  A chave de transmissão do YouTube NÃO é tocada: você cola no OBS (Configurações > Transmissão).

.PARAMETER IpFixo
  Opcional. Fixa este endereço no adaptador de rede (por exemplo 192.168.68.10), que é o
  endereço configurado nos celulares e notebooks. O melhor é reservar o endereço no roteador
  (tutorial, seção 3.4); use este parâmetro só se não der.

.EXAMPLE
  .\central.ps1
  .\central.ps1 -Webcam "USB2.0 PC CAMERA" -MesaDeSom "USB Audio CODEC"
  .\central.ps1 -IpFixo 192.168.68.10
  .\central.ps1 -TaxaKbps 1800      # internet ainda mais fraca
  .\central.ps1 -Rave 192.168.0.8   # IP do Raspberry Pi da Rave sem perguntar ("nao" = sem Rave)
#>
param(
    [string]$Webcam = "",
    [string]$MesaDeSom = "default",
    [int]$TaxaKbps = 2500,          # 720p leve: a internet da escola é limitada
    [string]$IpFixo = "",
    [string]$Rave = "",             # IP do Raspberry Pi da Rave; vazio = pergunta; "nao" = sem Rave
    [switch]$SemInstalar,
    [switch]$EtapaAdmin
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

$OBS_EXE = Join-Path $env:ProgramFiles "obs-studio\bin\64bit\obs64.exe"
$MTX_DIR = "C:\MediaMTX"
$MTX_EXE = Join-Path $MTX_DIR "mediamtx.exe"
$PERFIL = "Robocode"
$COLECAO = "Robocode"

function Passo([string]$t) { Write-Host ""; Write-Host "==> $t" -ForegroundColor Yellow }
function Ok([string]$t) { Write-Host "    OK  $t" -ForegroundColor Green }
function Aviso([string]$t) { Write-Host "    !!  $t" -ForegroundColor Magenta }

. (Join-Path $PSScriptRoot "conferir-fontes.ps1")
. (Join-Path $PSScriptRoot "plugin-rave-windows.ps1")

function Eh-Admin {
    $p = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}
function Json-Texto([string]$s) {
    $j = ConvertTo-Json -InputObject $s -Compress
    return $j.Substring(1, $j.Length - 2)
}
function Gravar-Texto([string]$caminho, [string]$texto) {
    $pasta = Split-Path -Parent $caminho
    if (-not (Test-Path $pasta)) { New-Item -ItemType Directory -Path $pasta -Force | Out-Null }
    [IO.File]::WriteAllText($caminho, $texto, (New-Object Text.UTF8Encoding($false)))
}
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
function Ultima-Versao([string]$repo) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    return Invoke-RestMethod "https://api.github.com/repos/$repo/releases/latest" -Headers @{ "User-Agent" = "robocode-instalador" }
}

# ---------------------------------------------------------------------------
# Parte que precisa de administrador
# ---------------------------------------------------------------------------
function Instalar-OBS {
    if (Test-Path $OBS_EXE) { Ok "OBS Studio já instalado"; return }
    if (Get-Command winget -ErrorAction SilentlyContinue) {
        Write-Host "    Instalando o OBS Studio pelo winget (o andamento aparece abaixo; pode levar alguns minutos)..."
        & winget install --id OBSProject.OBSStudio -e --silent --accept-package-agreements --accept-source-agreements
        if (Test-Path $OBS_EXE) { Ok "OBS Studio instalado (winget)"; return }
        Aviso "O winget não conseguiu. Vou baixar o instalador direto do GitHub do OBS."
    }
    Write-Host "    Procurando a versão mais nova do OBS no GitHub..."
    $rel = Ultima-Versao "obsproject/obs-studio"
    $ativo = $rel.assets | Where-Object { $_.name -match "^OBS-Studio-.*-Windows-x64-Installer\.exe$" } | Select-Object -First 1
    if (-not $ativo) { throw "Não encontrei o instalador do OBS na página de versões do GitHub." }
    $arq = Join-Path $env:TEMP $ativo.name
    Write-Host "    Baixando $($ativo.name)..."
    Baixar-Arquivo $ativo.browser_download_url $arq
    Esperar-Instalador $arq "/S" "Instalando o OBS (sem janela, leva alguns minutos)"
    if (-not (Test-Path $OBS_EXE)) { throw "A instalação do OBS não terminou. Instale à mão em obsproject.com e rode de novo." }
    Ok "OBS Studio $($rel.tag_name) instalado"
}

function Instalar-MediaMTX {
    if (Test-Path $MTX_EXE) { Ok "MediaMTX já instalado em $MTX_DIR" }
    else {
        Write-Host "    Procurando a versão mais nova do MediaMTX no GitHub..."
        $rel = Ultima-Versao "bluenviron/mediamtx"
        $ativo = $rel.assets | Where-Object { $_.name -match "^mediamtx_v.*_windows_amd64\.zip$" } | Select-Object -First 1
        if (-not $ativo) { throw "Não encontrei o MediaMTX para Windows na página de versões do GitHub." }
        $zip = Join-Path $env:TEMP $ativo.name
        Write-Host "    Baixando $($ativo.name)..."
        Baixar-Arquivo $ativo.browser_download_url $zip
        Write-Host "    Extraindo em $MTX_DIR..."
        New-Item -ItemType Directory -Path $MTX_DIR -Force | Out-Null
        Expand-Archive $zip -DestinationPath $MTX_DIR -Force
        if (-not (Test-Path $MTX_EXE)) { throw "O MediaMTX não foi extraído em $MTX_DIR." }
        Ok "MediaMTX $($rel.tag_name) instalado em $MTX_DIR"
    }
    # Celulares e notebooks chegam pela rede: o Firewall precisa deixar entrar
    Get-NetFirewallRule -DisplayName "Robocode - MediaMTX" -ErrorAction SilentlyContinue | Remove-NetFirewallRule
    New-NetFirewallRule -DisplayName "Robocode - MediaMTX" -Direction Inbound -Program $MTX_EXE -Action Allow -Profile Any | Out-Null
    Ok "Firewall: MediaMTX liberado para receber as câmeras"
    # Controle remoto do OBS pelo celular (OBS Blade): servidor WebSocket na porta 4455.
    # A regra é do programa OBS: sem ela, o Windows pergunta "Deseja permitir...?" ao abrir o OBS, e quem
    # clica em Cancelar cria uma regra que BLOQUEIA o OBS (bloqueio vale mais que liberação).
    $bloqueios = Get-NetFirewallApplicationFilter -Program $OBS_EXE -ErrorAction SilentlyContinue |
        Get-NetFirewallRule -ErrorAction SilentlyContinue | Where-Object { $_.Action -eq "Block" -and $_.Direction -eq "Inbound" }
    if ($bloqueios) {
        $bloqueios | Remove-NetFirewallRule
        Ok "Firewall: removidas $(@($bloqueios).Count) regra(s) que bloqueavam o OBS"
    }
    Get-NetFirewallRule -DisplayName "Robocode - OBS controle remoto" -ErrorAction SilentlyContinue | Remove-NetFirewallRule
    New-NetFirewallRule -DisplayName "Robocode - OBS controle remoto" -Direction Inbound -Program $OBS_EXE -Action Allow -Profile Any | Out-Null
    Ok "Firewall: OBS liberado para o controle remoto (porta 4455), sem a pergunta do Windows"
}

# Rede "Privada" e resposta ao ping. Numa rede que o Windows acha nova, ele escolhe "Pública" e
# desliga ping, Área de Trabalho Remota e compartilhamento: de fora, o central parece sumido, mesmo
# transmitindo. A regra do ping vale em qualquer perfil, então continua mesmo se a rede voltar a ser
# "Pública" (por exemplo, num Wi-Fi novo no dia do evento).
function Abrir-Rede {
    $perfis = @(Get-NetConnectionProfile -ErrorAction SilentlyContinue)
    if ($perfis.Count -eq 0) { Aviso "Nenhuma rede conectada agora: rode o instalador de novo já na rede do evento." }
    foreach ($pf in $perfis) {
        $nome = "'$($pf.Name)' ($($pf.InterfaceAlias))"
        if ("$($pf.NetworkCategory)" -eq "Public") {
            try {
                Set-NetConnectionProfile -InterfaceIndex $pf.InterfaceIndex -NetworkCategory Private -ErrorAction Stop
                Ok "Rede $nome passou de Pública para Privada"
            } catch {
                Aviso "Não consegui passar a rede $nome para Privada. Faça à mão: Configurações > Rede e Internet > a rede > Tipo de perfil de rede > Privada."
            }
        } elseif ("$($pf.NetworkCategory)" -eq "DomainAuthenticated") { Ok "Rede $nome é de domínio (da escola): mantida" }
        else { Ok "Rede $nome já é Privada" }
    }
    Get-NetFirewallRule -DisplayName "Robocode - ping" -ErrorAction SilentlyContinue | Remove-NetFirewallRule
    New-NetFirewallRule -DisplayName "Robocode - ping" -Direction Inbound -Protocol ICMPv4 -IcmpType 8 -Action Allow -Profile Any | Out-Null
    Ok "Firewall: o central responde ao ping (para testar a rede no dia)"
}

function Ajustar-Energia {
    $ErrorActionPreference = "Continue"
    & powercfg /setactive SCHEME_MIN 2>$null
    & powercfg /change standby-timeout-ac 0
    & powercfg /change hibernate-timeout-ac 0
    & powercfg /change monitor-timeout-ac 0
    Ok "Plano de energia: alto desempenho, sem suspender nem desligar a tela"
}

function Fixar-IP([string]$ip) {
    $rota = Get-NetRoute -DestinationPrefix "0.0.0.0/0" -ErrorAction SilentlyContinue | Sort-Object RouteMetric | Select-Object -First 1
    if (-not $rota) { throw "Não achei a rede com internet para fixar o IP. Ligue o cabo do roteador e rode de novo." }
    $idx = $rota.InterfaceIndex
    $atual = Get-NetIPAddress -InterfaceIndex $idx -AddressFamily IPv4 | Select-Object -First 1
    $dns = (Get-DnsClientServerAddress -InterfaceIndex $idx -AddressFamily IPv4).ServerAddresses
    $alias = (Get-NetAdapter -InterfaceIndex $idx).Name
    if ($atual.IPAddress -eq $ip) { Ok "O adaptador '$alias' já está com $ip"; return }
    Write-Host "    Adaptador '$alias': $($atual.IPAddress)/$($atual.PrefixLength) -> $ip/$($atual.PrefixLength), roteador $($rota.NextHop)"
    Set-NetIPInterface -InterfaceIndex $idx -Dhcp Disabled
    Get-NetIPAddress -InterfaceIndex $idx -AddressFamily IPv4 | Remove-NetIPAddress -Confirm:$false
    Remove-NetRoute -InterfaceIndex $idx -DestinationPrefix "0.0.0.0/0" -Confirm:$false -ErrorAction SilentlyContinue
    New-NetIPAddress -InterfaceIndex $idx -IPAddress $ip -PrefixLength $atual.PrefixLength -DefaultGateway $rota.NextHop | Out-Null
    if ($dns) { Set-DnsClientServerAddress -InterfaceIndex $idx -ServerAddresses $dns }
    Ok "IP fixo $ip no adaptador '$alias'"
}

function Etapa-Admin {
    Passo "Instalando o OBS Studio"; Instalar-OBS
    Passo "Instalando o MediaMTX"; Instalar-MediaMTX
    Passo "Ajustando a energia"; Ajustar-Energia
    Passo "Rede Privada e resposta ao ping"; Abrir-Rede
    Liberar-Privacidade -Maquina
    if ($IpFixo) { Passo "Fixando o endereço de rede"; Fixar-IP $IpFixo }
}

if ($EtapaAdmin) {
    try { Etapa-Admin; exit 0 }
    catch { Write-Host "ERRO: $($_.Exception.Message)" -ForegroundColor Red; Read-Host "Aperte Enter para fechar"; exit 1 }
}

# ---------------------------------------------------------------------------
# Raspberry Pi da Rave (pasta raspberry/ do repositório): imagens que dançam com o som. O Pi fica
# em outra rede e não alcança o central, então é o OBS que empurra o som para ele: o script
# obs\scripts\rave-raspberry.lua abre, enquanto o OBS transmite, uma segunda saída RTMP para
# rtmp://<Pi>:1935/live (chave "rave") com os mesmos codificadores, e tenta de novo a cada 5 s.
# ---------------------------------------------------------------------------
function Perguntar-Rave([string]$sugerido) {
    $perguntar = -not ($Rave -or $env:ROBOCODE_RAVE)
    if ($Rave) { $sugerido = $Rave } elseif ($env:ROBOCODE_RAVE) { $sugerido = $env:ROBOCODE_RAVE }
    while ($true) {
        $ip = $sugerido
        if ($perguntar) {
            $r = Read-Host "IP do Raspberry Pi da Rave (Enter = $sugerido; n = sem Rave)"
            if ($r.Trim()) { $ip = $r.Trim() }
        }
        if ($ip -match '^(n|nao|não|sem|nenhum)$') { return "" }
        $ok = $ip -match '^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$' -and
              @($Matches[1], $Matches[2], $Matches[3], $Matches[4] | Where-Object { [int]$_ -gt 255 }).Count -eq 0
        if ($ok) { return $ip }
        Aviso "'$ip' não é um IP (exemplo: 192.168.0.8)."
        if (-not $perguntar) { throw "'$ip' não é um IP para o Raspberry Pi da Rave." }
    }
}
# O rave.py espera o OBS na porta 1935 (TCP). Uma conexão vazia não atrapalha: ele volta a esperar.
function Testar-Rave([string]$ip) {
    $c = New-Object Net.Sockets.TcpClient
    try { return ($c.ConnectAsync($ip, 1935).Wait(2500) -and $c.Connected) } catch { return $false } finally { $c.Close() }
}

# ---------------------------------------------------------------------------
# Parte normal (na conta de quem vai operar a transmissão)
# ---------------------------------------------------------------------------
Write-Host "=== Robocode · preparar o computador CENTRAL ===" -ForegroundColor Cyan

$origem = Split-Path -Parent $PSScriptRoot            # a pasta "obs" (este script fica em obs\instalar)
if (-not (Test-Path (Join-Path $origem "overlays\tema.css"))) { throw "Rode este script de dentro da pasta 'obs' (obs\instalar\central.ps1)." }

if (-not $SemInstalar) {
    if (Eh-Admin) { Etapa-Admin }
    else {
        Passo "Pedindo permissão de administrador para instalar e configurar o Windows"
        $argsAdmin = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$PSCommandPath`"", "-EtapaAdmin")
        if ($IpFixo) { $argsAdmin += @("-IpFixo", $IpFixo) }
        try { $p = Start-Process powershell -Verb RunAs -ArgumentList $argsAdmin -PassThru; $null = $p.Handle }
        catch { throw "Sem a permissão de administrador não dá para instalar. Rode de novo e clique em 'Sim'." }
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

Passo "Copiando a pasta 'obs' (telas, fontes, transições)"
$destino = Join-Path $env:USERPROFILE "obs"
if ((Resolve-Path $origem).Path.TrimEnd("\") -ne $destino.TrimEnd("\")) {
    New-Item -ItemType Directory -Path $destino -Force | Out-Null
    Copy-Item (Join-Path $origem "*") $destino -Recurse -Force
    Ok "Copiada para $destino"
} else { Ok "Já está em $destino" }

Passo "Fechando o OBS, se estiver aberto"
$r = Fechar-OBS
Ok $(if ($r -eq "fechado") { "OBS não estava aberto" } else { "OBS fechado" })

Passo "Compilando e instalando o plugin da Rave"
$cfg = Join-Path $env:APPDATA "obs-studio"
Instalar-PluginRave $destino $cfg $OBS_EXE

Passo "Procurando a webcam (câmera geral) e a mesa de som"
if (-not $Webcam) {
    $cams = Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue |
        Where-Object { ($_.Class -eq "Camera" -or $_.Class -eq "Image") -and $_.Status -eq "OK" -and $_.FriendlyName -notmatch "\bIR\b|Infravermelho|Infrared" }
    # prefere uma webcam USB a uma câmera embutida
    $cam = ($cams | Where-Object { $_.InstanceId -like "USB*" -and $_.FriendlyName -notmatch "Integrated|Integrada" } | Select-Object -First 1)
    if (-not $cam) { $cam = $cams | Select-Object -First 1 }
    if ($cam) { $Webcam = $cam.FriendlyName }
}
if ($Webcam) { Ok "O Windows mostra a webcam '$Webcam' (será testada no OBS)" } else { Aviso "O Windows não mostra nenhuma webcam; o OBS vai procurar mesmo assim." }
if ($MesaDeSom -eq "default") { Ok "Mesa de som: entrada de áudio padrão do Windows (deixe a mesa USB como padrão)" } else { Ok "Mesa de som: $MesaDeSom" }

Passo "Raspberry Pi da Rave (imagens que dançam com o som)"
$ipRave = Perguntar-Rave "192.168.0.8"
if (-not $ipRave) { Ok "Sem Rave: o OBS não manda o som para nenhum Raspberry Pi" }
elseif (Testar-Rave $ipRave) { Ok "Raspberry Pi $ipRave respondeu: enquanto o OBS transmite, ele recebe o som" }
else {
    Aviso "O Raspberry Pi $ipRave não respondeu agora (desligado, ou em outro endereço). Tudo bem: enquanto"
    Write-Host "        transmite, o OBS tenta de novo a cada 5 s. Para trocar o IP depois: OBS > Ferramentas > Scripts."
}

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

Ok "Codificador: software (x264)"

# Ajuste pelo computador: processador e memória decidem quanto o OBS carrega ao mesmo
# tempo. Num notebook fraco (4 núcleos ou 8 GB), as câmeras que só aparecem em 2 cenas ficam fechadas
# enquanto não são usadas e as stingers não são pré-carregadas na memória (queda por falta de memória).
$nucleos = [int]((Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue | Measure-Object NumberOfLogicalProcessors -Sum).Sum)
$ramGb = [math]::Round((Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue).TotalPhysicalMemory / 1GB, 1)
$fraco = ($nucleos -gt 0 -and $nucleos -le 4) -or ($ramGb -gt 0 -and $ramGb -le 8)
$ajHw = "false"; $ajPreload = "$(-not $fraco)".ToLower(); $ajFechar = "$fraco".ToLower()
$presetX264 = if ($fraco) { "ultrafast" } else { "veryfast" }
$cpuNome = (Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1).Name
if ($fraco) { Ok "Computador modesto ($($cpuNome.Trim()), $nucleos threads, $ramGb GB): modo econômico (stingers sem pré-carregar, câmeras da plateia/cel2 fechadas quando fora de cena)" }
else { Ok "Computador folgado ($nucleos threads, $ramGb GB): modo completo (stingers pré-carregadas, todas as câmeras sempre abertas)" }

$basic = @"
[General]
Name=$PERFIL

[Video]
BaseCX=1920
BaseCY=1080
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
DynamicBitrate=true

[SimpleOutput]
StreamEncoder=x264
VBitrate=$TaxaKbps
ABitrate=96
UseAdvanced=false
Preset=$presetX264
StreamAudioEncoder=aac
RecQuality=Stream
RecFormat2=mkv
"@
Gravar-Texto (Join-Path $dirPerfil "basic.ini") ($basic -replace "`r?`n", "`r`n")

# YouTube: só cria o arquivo se ainda não houver um (para não apagar uma chave já colada)
$arqServico = Join-Path $dirPerfil "service.json"
if ((Test-Path "$copia\profiles\$PERFIL\service.json") -and -not (Test-Path $arqServico)) {
    Copy-Item "$copia\profiles\$PERFIL\service.json" $arqServico
}
if (Test-Path $arqServico) { Ok "Transmissão: mantida a configuração que já existia (com a sua chave)" }
else {
    Gravar-Texto $arqServico '{"type":"rtmp_common","settings":{"service":"YouTube - RTMPS","server":"rtmps://a.rtmps.youtube.com:443/live2","key":"","bwtest":false}}'
    Ok "Transmissão: YouTube (falta colar a chave no OBS)"
}

$modelo = Join-Path $PSScriptRoot "modelos\central.json"
if (-not (Test-Path $modelo)) { throw "Não achei $modelo." }
$textoModelo = [IO.File]::ReadAllText($modelo, [Text.Encoding]::UTF8)
$urlObs = ([Uri](Join-Path $destino ".")).AbsoluteUri.TrimEnd("/")    # file:///C:/Users/Fulano/obs (com %20 nos espaços)
$dirObs = $destino.Replace("\", "/")
function Montar-Colecao([string]$cam, [string]$mesa) {
    $j = $textoModelo.Replace("__OBS_URL__", (Json-Texto $urlObs)).Replace("__OBS_DIR__", (Json-Texto $dirObs))
    $j = $j.Replace('"__HW_DECODE__"', $ajHw).Replace('"__PRELOAD__"', $ajPreload).Replace('"__FECHAR_RARAS__"', $ajFechar)
    $scriptsLista = ''
    if ($ipRave) {
        $scriptsLista = '{"path": "' + (Json-Texto "$dirObs/scripts/rave-raspberry.lua") +
            '", "settings": {"ip": "' + $ipRave + '", "ligado": true}}'
    }
    $j = $j.Replace('"modules": {}', '"modules": {"scripts-tool": [' + $scriptsLista +
        '], "robocode-alternar-rave": {"ativo": true, "cena_rave": "RAVE", "cena_camera": "C\u00c2MERA GERAL", "min_seg": 8, "max_seg": 25}}')
    Gravar-Texto $arqColecao $j.Replace("__WEBCAM__", (Json-Texto $cam)).Replace("__MESA__", (Json-Texto $mesa))
}
# Primeiro palpite ("Nome:" = o OBS procura a webcam pelo nome); a conferência abaixo acerta
$camGeral = if ($Webcam) { "${Webcam}:" } else { "" }
Montar-Colecao $camGeral $MesaDeSom
Ok "Coleção 'Robocode' com todas as cenas (telas em $urlObs)"
Aviso "Crie ou configure a cena RAVE na coleção; ela não vem no modelo do central."

$userIni = Join-Path $cfg "user.ini"
Definir-Ini $userIni "General" "FirstRun" "true"
Definir-Ini $userIni "Basic" "Profile" $PERFIL
Definir-Ini $userIni "Basic" "ProfileDir" $PERFIL
Definir-Ini $userIni "Basic" "SceneCollection" $COLECAO
Definir-Ini $userIni "Basic" "SceneCollectionFile" "$COLECAO.json"

# Prioridade "Acima do normal": o Windows não tira processador do OBS no meio da transmissão
# ("Alta" pode piorar o som). Fica no global.ini, que vale para todos os perfis.
Definir-Ini (Join-Path $cfg "global.ini") "General" "ProcessPriority" "AboveNormal"
Definir-Ini (Join-Path $cfg "global.ini") "General" "BrowserHWAccel" "false"
Ok "OBS: prioridade acima do normal; taxa de bits se ajusta se a internet apertar; câmeras lidas por TCP"

# Controle remoto pelo celular (OBS Blade): liga o servidor WebSocket do OBS, que vem desligado.
# Mantém a senha que já existir; senão, cria uma.
$arqWs = Join-Path $cfg "plugin_config\obs-websocket\config.json"
$senhaWs = ""
if (Test-Path $arqWs) {
    try { $senhaWs = [string](Get-Content $arqWs -Raw | ConvertFrom-Json).server_password } catch { $senhaWs = "" }
}
if (-not $senhaWs) {
    $letras = "abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789"
    $senhaWs = -join (1..12 | ForEach-Object { $letras[(Get-Random -Maximum $letras.Length)] })
}
Gravar-Texto $arqWs ('{"alerts_enabled":false,"auth_required":true,"first_load":false,"server_enabled":true,"server_password":"' + (Json-Texto $senhaWs) + '","server_port":4455}')
Ok "Controle remoto do OBS ligado (porta 4455, com senha)"

Passo "Conferindo a câmera geral, a mesa de som e as telas no OBS"
Liberar-Privacidade
Ok "Câmera e microfone liberados para programas da área de trabalho (privacidade do Windows)"
Write-Host "    O OBS vai abrir sozinho por alguns segundos. Não mexa nele; deixe a mesa de som ligada,"
Write-Host "    com algum microfone aberto, e a câmera geral destampada."
$fontes = @(
    @{ Nome = "CAM geral"; Tipo = "camera"; Preferir = $(if ($Webcam) { [regex]::Escape($Webcam) } else { "" }) },
    @{ Nome = "Mesa de som"; Tipo = "microfone"; Valor = $MesaDeSom; SoEste = $true; Opcional = $true },
    @{ Nome = "Abertura"; Tipo = "pagina" }
)
$logAnterior = Get-ChildItem (Join-Path $cfg "logs\*.txt") -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending | Select-Object -First 1
$res = Conferir-Fontes -Exe $OBS_EXE -Perfil $PERFIL -Colecao $COLECAO -Cfg $cfg -Senha $senhaWs -Fontes $fontes -SemAceleracaoNavegador
if ($res -and $res["CAM geral"].Valor) { $camGeral = $res["CAM geral"].Valor; Montar-Colecao $camGeral $MesaDeSom }
$tudoOk = Mostrar-Conferencia $res $fontes
$logObs = Get-ChildItem (Join-Path $cfg "logs\*.txt") -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending | Select-Object -First 1
if (-not $logObs -or ($logAnterior -and $logObs.FullName -eq $logAnterior.FullName)) {
    Write-Host "    XX  Rave: não foi possível confirmar o carregamento do plugin no OBS." -ForegroundColor Red
    $tudoOk = $false
} elseif (Select-String -Path $logObs.FullName -SimpleMatch "[robocode-rave] Plugin carregado." -Quiet) {
    Ok "Rave: o OBS carregou o plugin nativo"
} else {
    Write-Host "    XX  Rave: o OBS não carregou o plugin nativo (veja $($logObs.FullName))." -ForegroundColor Red
    $tudoOk = $false
}
if ($res -and -not $res["Mesa de som"].Ok) {
    Write-Host "    A mesa de som não mandou som: ligue-a, abra um microfone e confira em Configurações > Sistema > Som"
    Write-Host "    que ela é a entrada padrão (ou rode com -MesaDeSom `"nome`")."
}

Passo "Criando os atalhos"
$shell = New-Object -ComObject WScript.Shell
$desk = [Environment]::GetFolderPath("Desktop")
$inicio = [Environment]::GetFolderPath("Startup")
foreach ($lugar in @($desk, $inicio)) {
    $a = $shell.CreateShortcut((Join-Path $lugar "MediaMTX.lnk"))
    $a.TargetPath = $MTX_EXE; $a.WorkingDirectory = $MTX_DIR
    $a.Description = "Recebe as câmeras dos celulares, notebooks e do computador das batalhas"
    $a.WindowStyle = 7     # minimizado
    $a.Save()
}
Ok "MediaMTX: atalho na Área de Trabalho e abertura automática com o Windows"
$a = $shell.CreateShortcut((Join-Path $desk "OBS ROBOCODE.lnk"))
$a.TargetPath = $OBS_EXE; $a.WorkingDirectory = Split-Path -Parent $OBS_EXE
$a.Arguments = "--profile `"$PERFIL`" --collection `"$COLECAO`" --disable-updater"
$a.IconLocation = "$OBS_EXE,0"
$a.Save()
Ok "Atalho 'OBS ROBOCODE'"

# The address of the adapter that reaches the router (the one with a default gateway)
$ips = (Get-NetIPConfiguration -ErrorAction SilentlyContinue | Where-Object { $_.IPv4DefaultGateway } |
    ForEach-Object { $_.IPv4Address.IPAddress }) -join ", "
if (-not $ips) {
    $ips = (Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Where-Object { $_.IPAddress -notlike "127.*" -and $_.IPAddress -notlike "169.254.*" }).IPAddress -join ", "
}
if (-not $ips) { $ips = "(sem rede)" }
Write-Host ""
if ($tudoOk) { Write-Host "=== Pronto! Câmera geral e telas conferidas. ===" -ForegroundColor Cyan }
else {
    Write-Host "=== Instalado, mas algo acima ficou em vermelho (XX). ===" -ForegroundColor Red
    Write-Host "Resolva o que a linha diz e rode o instalador de novo: ele testa tudo outra vez."
}
Write-Host "Endereço deste computador: $ips"
if ($ips -notmatch '(^|, )192\.168\.68\.10($|,)') {
    Write-Host "    !!  No evento o central precisa ter 192.168.68.10: reserve no roteador (tutorial, seção 2.4) ou rode com -IpFixo 192.168.68.10." -ForegroundColor Yellow
}
Write-Host "Celulares, notebooks e o computador das batalhas precisam enviar para esse endereço."
if ($ipRave) { Write-Host "Rave: enquanto o OBS transmite, o som vai também para o Raspberry Pi $ipRave (OBS > Ferramentas > Scripts)." }
Write-Host ""
Write-Host "Falta fazer, uma vez:"
Write-Host "  1. Abra o atalho 'MediaMTX' (ou reinicie o Windows: ele abre sozinho)."
Write-Host "  2. Abra o atalho 'OBS ROBOCODE' > Configurações > Transmissão > cole a chave do YouTube."
Write-Host "  3. Confira as cenas: as câmeras aparecem quando cada aparelho começar a transmitir."
Write-Host ""
Write-Host "Controle pelo celular (app OBS Blade, no Wi-Fi do roteador: Dedanha ou ROBOCODE-MOVEL):" -ForegroundColor Cyan
Write-Host "  endereço: $ips   porta: 4455   senha: $senhaWs"
Write-Host "  (a senha também aparece no OBS: Ferramentas > Configurações do servidor WebSocket > Mostrar informações de conexão)"
