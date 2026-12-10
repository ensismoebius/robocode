<#
.SYNOPSIS
  Acha o computador central na rede, como o OBS Blade acha o OBS.
.DESCRIPTION
  Só a MediaMTX do central responde ao primeiro pacote do aperto de mão SRT na porta das câmeras (8890):
  é o mesmo "olá" do Testar-Central (conferir-fontes.ps1), nada é transmitido. O endereço já conhecido é
  testado primeiro; se ele não responde, todos os endereços da rede deste computador (a rede inteira da
  placa da rota padrão, até /22: o roteador do evento usa /22) são testados de uma vez, e o primeiro que
  responde é o central.

  Os instaladores carregam este arquivo (. achar-central.ps1) para achar o central sozinhos. Os atalhos
  "TRANSMITIR ..." o rodam com -Abrir: ele procura o central até ele aparecer, põe o IP dele no envio do
  perfil do OBS (service.json) e abre o OBS.
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File achar-central.ps1 -Abrir -Servico "...\service.json" -Obs "...\obs64.exe" -Argumentos "--profile ..."
#>
param(
    [switch]$Abrir,
    [string]$Servico,
    [string]$Obs,
    [string]$Argumentos
)

$PORTA_CENTRAL = 8890
$CENTRAL_PADRAO = "192.168.68.10"
# Cada pacote para um endereço sem ninguém pode esperar a resposta ARP ocupando o buffer do socket:
# os endereços vão em grupos, um socket cada
$POR_SOCKET = 50
$MAIOR_REDE = 22

# Primeiro pacote do aperto de mão SRT (indução): é de controle, nada é transmitido
function Pacote-Ola {
    $p = New-Object byte[] 64
    function Por32([int]$pos, [uint32]$v) { for ($i = 0; $i -lt 4; $i++) { $p[$pos + $i] = [byte](($v -shr (24 - 8 * $i)) -band 0xFF) } }
    $p[0] = 0x80
    Por32 16 4; Por32 20 2
    Por32 24 ([uint32](Get-Random -Maximum 0x7FFFFFFF))
    Por32 28 1500; Por32 32 8192; Por32 36 1
    Por32 40 ([uint32](Get-Random -Maximum 0x7FFFFFFF))
    $p[48] = 127; $p[51] = 1
    return , $p
}

# O primeiro endereço cuja MediaMTX responde ao olá dentro do tempo, ou $null
function Central-Responde([string[]]$enderecos, [int]$porta = $PORTA_CENTRAL, [int]$esperaMs = 2000) {
    if (-not $enderecos) { return $null }
    $ola = Pacote-Ola
    $socks = New-Object System.Collections.Generic.List[Net.Sockets.Socket]
    try {
        for ($i = 0; $i -lt $enderecos.Count; $i += $POR_SOCKET) {
            $s = New-Object Net.Sockets.Socket([Net.Sockets.AddressFamily]::InterNetwork, [Net.Sockets.SocketType]::Dgram, [Net.Sockets.ProtocolType]::Udp)
            $s.Bind((New-Object Net.IPEndPoint([Net.IPAddress]::Any, 0)))
            $socks.Add($s)
            foreach ($ip in $enderecos[$i..([Math]::Min($i + $POR_SOCKET, $enderecos.Count) - 1)]) {
                try { [void]$s.SendTo($ola, (New-Object Net.IPEndPoint([Net.IPAddress]::Parse($ip), $porta))) } catch { }
            }
        }
        $fim = [DateTime]::UtcNow.AddMilliseconds($esperaMs)
        $buffer = New-Object byte[] 2048
        while ($true) {
            $falta = ($fim - [DateTime]::UtcNow).TotalMilliseconds
            if ($falta -le 0) { return $null }
            $prontos = New-Object System.Collections.ArrayList
            foreach ($s in $socks) { [void]$prontos.Add($s) }
            [Net.Sockets.Socket]::Select($prontos, $null, $null, [int]($falta * 1000))
            foreach ($s in $prontos) {
                $de = [Net.EndPoint](New-Object Net.IPEndPoint([Net.IPAddress]::Any, 0))
                try { $n = $s.ReceiveFrom($buffer, [ref]$de) } catch { continue }   # ICMP "porta fechada" de algum endereço
                if ($n -ge 24 -and $buffer[0] -eq 0x80) { return $de.Address.ToString() }
            }
        }
    } finally {
        foreach ($s in $socks) { $s.Close() }
    }
}

# Os endereços IPv4 deste computador na rede do roteador, como "IP/prefixo" (só as placas da rota padrão:
# as redes internas de máquinas virtuais ficam de fora)
function Meus-Enderecos {
    $placas = Get-NetRoute -DestinationPrefix "0.0.0.0/0" -ErrorAction SilentlyContinue | Select-Object -ExpandProperty InterfaceIndex -Unique
    Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Where-Object { $placas -contains $_.InterfaceIndex -and $_.IPAddress -notlike "169.254.*" } |
        ForEach-Object { "$($_.IPAddress)/$($_.PrefixLength)" }
}

# Os outros endereços da rede de cada endereço ("IP/prefixo"); rede maior que /22: só o /22 do endereço
function Enderecos-Da-Rede([string[]]$meus) {
    $todos = New-Object System.Collections.Generic.List[string]
    foreach ($meu in $meus) {
        $ip, $prefixo = $meu -split "/"
        $bits = [Math]::Max([int]$(if ($prefixo) { $prefixo } else { 24 }), $MAIOR_REDE)
        $b = [Net.IPAddress]::Parse($ip).GetAddressBytes()
        $numero = ([uint32]$b[0] -shl 24) -bor ([uint32]$b[1] -shl 16) -bor ([uint32]$b[2] -shl 8) -bor [uint32]$b[3]
        $tamanho = [uint32]1 -shl (32 - $bits)
        $rede = $numero - ($numero % $tamanho)
        for ($n = $rede + 1; $n -lt $rede + $tamanho - 1; $n++) {
            if ($n -eq $numero) { continue }
            $outro = "{0}.{1}.{2}.{3}" -f (($n -shr 24) -band 255), (($n -shr 16) -band 255), (($n -shr 8) -band 255), ($n -band 255)
            if (-not $todos.Contains($outro)) { $todos.Add($outro) }
        }
    }
    return $todos.ToArray()   # um endereço por item: o @() de quem chama monta a lista
}

# O IP do central: o preferido, se responder; senão o primeiro da rede que responder; $null se nenhum
function Achar-Central([string]$preferido = $CENTRAL_PADRAO, [int]$porta = $PORTA_CENTRAL) {
    if ($preferido -and (Central-Responde @($preferido) $porta 1200)) { return $preferido }
    $rede = @(Enderecos-Da-Rede @(Meus-Enderecos) | Where-Object { $_ -ne $preferido })
    return Central-Responde $rede $porta 2000
}

# O atalho do OBS: procura o central até ele aparecer, corrige o envio do perfil e abre o OBS
function Abrir-OBS {
    $json = [IO.File]::ReadAllText($Servico, [Text.Encoding]::UTF8) | ConvertFrom-Json
    $conhecido = if ($json.settings.server -match '^srt://([^:/?]+)') { $Matches[1] } else { $CENTRAL_PADRAO }
    Write-Host "Procurando o computador central na rede..." -ForegroundColor Cyan
    $avisou = $false
    while (-not ($ip = Achar-Central $conhecido)) {
        if (-not $avisou) {
            Write-Host "Ainda não achei o central. Ligue o computador central e abra a MediaMTX nele:" -ForegroundColor Yellow
            Write-Host "o OBS abre sozinho assim que o central aparecer. (Feche esta janela para desistir.)" -ForegroundColor Yellow
            $avisou = $true
        }
        Start-Sleep -Seconds 2
    }
    if ($ip -ne $conhecido) {
        $json.settings.server = $json.settings.server -replace '^srt://[^:/?]+', "srt://$ip"
        [IO.File]::WriteAllText($Servico, ($json | ConvertTo-Json -Compress -Depth 5), (New-Object Text.UTF8Encoding($false)))
        Write-Host "O central mudou de endereço: agora é $ip."
    }
    Write-Host "Central em $ip. Abrindo o OBS..." -ForegroundColor Green
    # O OBS precisa abrir de dentro da própria pasta
    Start-Process -FilePath $Obs -ArgumentList $Argumentos -WorkingDirectory (Split-Path -Parent $Obs)
    Start-Sleep -Seconds 1
}

if ($Abrir) {
    try { Abrir-OBS } catch {
        Write-Host "ERRO: $($_.Exception.Message)" -ForegroundColor Red
        Read-Host "Aperte Enter para fechar"
        exit 1
    }
}
