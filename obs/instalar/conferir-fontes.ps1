<#
  Conferência das fontes do OBS no Windows. Usado por central.ps1, comentarista.ps1 e batalhas.ps1:
      . (Join-Path $PSScriptRoot "conferir-fontes.ps1")

  Gravar o nome da webcam no arquivo da coleção não basta: o nome que o Windows mostra nem sempre é o
  que o OBS enxerga, a privacidade do Windows pode bloquear a câmera e, em notebooks com duas placas de
  vídeo, a captura de tela sai preta num dos métodos. Por isso o script abre o OBS por alguns segundos,
  pergunta a ele (pelo obs-websocket, só nesta máquina) quais câmeras, telas e microfones existem e
  testa cada um: tira uma foto da fonte e vê se não está preta; mede se o microfone manda som. Fica com
  o primeiro que funciona.
#>

Add-Type -AssemblyName System.Drawing

$script:CF_PORTA = 4455
# Câmeras que não são câmeras de verdade: mostram uma imagem parada mesmo sem nada ligado
$script:CF_VIRTUAIS = "OBS Virtual|Virtual ?Cam|NVIDIA Broadcast|Snap Camera|ManyCam|XSplit|Iriun|DroidCam|Camo|EpocCam|\bIR\b|Infrared|Infravermelho"
$script:CF_ACESO = 20              # brilho (0 a 255) a partir do qual um ponto da foto conta como aceso
$script:CF_IMAGEM_MINIMA = 2       # % de pontos acesos para contar como imagem (não basta o cursor do mouse)
$script:CF_SOM_MINIMO = 0.0000316  # -90 dB: um microfone de verdade sempre capta algum chiado; zero = sem som

$script:cfWs = $null
$script:cfPendente = $null
$script:cfBuf = $null
$script:cfParcial = New-Object IO.MemoryStream
$script:cfMedidores = @{}

# ---------------------------------------------------------------------------
# Andamento: downloads e instalações demoradas mostram que o script não travou
# ---------------------------------------------------------------------------

function Texto-Baixado([long]$veio, [long]$total, [double]$segundos) {
    $mb = $veio / 1MB
    $vel = if ($segundos -gt 0) { $mb / $segundos } else { 0 }
    if ($total -gt 0) { return ("{0,6:N1} de {1:N1} MB ({2,3}%)  {3:N1} MB/s   " -f $mb, ($total / 1MB), [int](100 * $veio / $total), $vel) }
    return ("{0,6:N1} MB  {1:N1} MB/s   " -f $mb, $vel)
}

# Baixa mostrando quanto já veio. (O Invoke-WebRequest com barra de progresso fica lentíssimo no PowerShell 5.1.)
function Baixar-Arquivo([string]$url, [string]$arquivo) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $pedido = [Net.HttpWebRequest]::Create($url)
    $pedido.UserAgent = "robocode-instalador"
    $resposta = $pedido.GetResponse()
    $total = $resposta.ContentLength
    $entrada = $resposta.GetResponseStream()
    $saida = [IO.File]::Create($arquivo)
    try {
        $buf = New-Object byte[] 262144
        $veio = 0L
        $relogio = [Diagnostics.Stopwatch]::StartNew()
        $ultimo = -1000
        while (($lidos = $entrada.Read($buf, 0, $buf.Length)) -gt 0) {
            $saida.Write($buf, 0, $lidos)
            $veio += $lidos
            if ($relogio.ElapsedMilliseconds - $ultimo -ge 500) {
                $ultimo = $relogio.ElapsedMilliseconds
                Write-Host ("`r    " + (Texto-Baixado $veio $total $relogio.Elapsed.TotalSeconds)) -NoNewline
            }
        }
        Write-Host ("`r    " + (Texto-Baixado $veio $total $relogio.Elapsed.TotalSeconds) + "pronto")
    } finally { $saida.Close(); $entrada.Close(); $resposta.Close() }
}

# Roda um instalador e, enquanto ele trabalha (sem janela), conta os segundos na tela
function Esperar-Instalador([string]$exe, [string]$argumentos, [string]$texto) {
    $p = Start-Process $exe -ArgumentList $argumentos -PassThru
    $inicio = Get-Date
    while (-not $p.WaitForExit(1000)) {
        Write-Host ("`r    {0}... {1:N0} s" -f $texto, ((Get-Date) - $inicio).TotalSeconds) -NoNewline
    }
    Write-Host ("`r    {0}: terminou em {1:N0} s   " -f $texto, ((Get-Date) - $inicio).TotalSeconds)
}

# ---------------------------------------------------------------------------
# Privacidade e placa de vídeo
# ---------------------------------------------------------------------------

# "Permitir que aplicativos da área de trabalho acessem a câmera / o microfone".
# Sem isso o OBS lista a câmera, mas não recebe imagem. -Maquina: a chave do computador todo (admin).
function Liberar-Privacidade([switch]$Maquina) {
    $raiz = if ($Maquina) { "HKLM:" } else { "HKCU:" }
    foreach ($cap in @("webcam", "microphone")) {
        $chaves = @("$raiz\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\$cap")
        if (-not $Maquina) { $chaves += "$($chaves[0])\NonPackaged" }
        foreach ($k in $chaves) {
            try {
                # Nada de New-Item -Force numa chave que existe: ele apagaria o que há dentro
                if (-not (Test-Path $k)) { New-Item -Path $k -Force | Out-Null }
                Set-ItemProperty -Path $k -Name "Value" -Value "Allow" -Type String -ErrorAction Stop
            } catch { Aviso "Não consegui liberar '$cap' em $k : $($_.Exception.Message)" }
        }
    }
    $politica = Get-ItemProperty "HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy" -ErrorAction SilentlyContinue
    foreach ($p in @("LetAppsAccessCamera", "LetAppsAccessMicrophone")) {
        if ($politica -and $politica.$p -eq 2) {
            Aviso "Uma política da escola bloqueia '$p' neste computador. Peça ao responsável pela rede para liberar."
        }
    }
}

# Notebooks dos comentaristas e computador das batalhas: o OBS só envia, nunca recebe da rede.
# A regra de bloqueio evita a pergunta do Firewall quando a conferência liga o obs-websocket por
# alguns segundos (conexões da própria máquina não passam pelo Firewall). Precisa de administrador.
function Firewall-OBSSoLocal([string]$exe) {
    try {
        Get-NetFirewallRule -DisplayName "Robocode - OBS só envia" -ErrorAction SilentlyContinue | Remove-NetFirewallRule
        New-NetFirewallRule -DisplayName "Robocode - OBS só envia" -Direction Inbound -Program $exe -Action Block -Profile Any | Out-Null
        Ok "Firewall: OBS não recebe conexões da rede (ele só envia), sem a pergunta do Windows"
    } catch { Aviso "Não consegui criar a regra do Firewall para o OBS: se o Windows perguntar, clique em Cancelar." }
}

# Em notebooks com duas placas de vídeo, a captura de tela pode sair preta se o OBS rodar na placa
# que não desenha a tela. "Economia de energia" = a placa integrada, a que desenha a tela.
function Definir-PlacaDoOBS([string]$exe, [string]$valor) {
    $k = "HKCU:\Software\Microsoft\DirectX\UserGpuPreferences"
    if (-not (Test-Path $k)) { New-Item -Path $k -Force | Out-Null }
    $antes = (Get-ItemProperty -Path $k -Name $exe -ErrorAction SilentlyContinue).$exe
    if ($valor) { Set-ItemProperty -Path $k -Name $exe -Value $valor -Type String }
    else { Remove-ItemProperty -Path $k -Name $exe -ErrorAction SilentlyContinue }
    return $antes
}

# Fecha o OBS como se o usuário clicasse no X: ele grava a coleção e não pede "modo de segurança"
# na próxima vez. Só força se ele não fechar (por exemplo, perguntando se pode parar a transmissão).
function Fechar-OBS([int]$segundos = 20) {
    $ps = @(Get-Process obs64 -ErrorAction SilentlyContinue)
    if ($ps.Count -eq 0) { return "fechado" }
    Write-Host "    fechando o OBS..."
    foreach ($p in $ps) { try { [void]$p.CloseMainWindow() } catch {} }
    $fim = (Get-Date).AddSeconds($segundos)
    while ((Get-Date) -lt $fim -and @(Get-Process obs64 -ErrorAction SilentlyContinue).Count -gt 0) { Start-Sleep -Milliseconds 500 }
    if (@(Get-Process obs64 -ErrorAction SilentlyContinue).Count -gt 0) {
        Write-Host "    o OBS não fechou em $segundos s: fechando à força..."
        Get-Process obs64 -ErrorAction SilentlyContinue | Stop-Process -Force
        Start-Sleep -Seconds 2
        return "forcado"
    }
    return "fechou"
}

# ---------------------------------------------------------------------------
# obs-websocket (versão 5) só com o que vem no Windows
# ---------------------------------------------------------------------------

function CF-Enviar($obj) {
    $b = [Text.Encoding]::UTF8.GetBytes(($obj | ConvertTo-Json -Depth 20 -Compress))
    $seg = New-Object 'System.ArraySegment[byte]' -ArgumentList @(, $b)
    [void]$script:cfWs.SendAsync($seg, [Net.WebSockets.WebSocketMessageType]::Text, $true, [Threading.CancellationToken]::None).Wait(5000)
}

# Próxima mensagem, ou $null se nada chegar em $ms. Uma leitura que não terminou fica guardada para a
# próxima chamada (o ClientWebSocket só aceita uma leitura por vez).
function CF-Receber([int]$ms) {
    $relogio = [Diagnostics.Stopwatch]::StartNew()
    while ($true) {
        if (-not $script:cfPendente) {
            $script:cfBuf = New-Object byte[] 65536
            $seg = New-Object 'System.ArraySegment[byte]' -ArgumentList @(, $script:cfBuf)
            $script:cfPendente = $script:cfWs.ReceiveAsync($seg, [Threading.CancellationToken]::None)
        }
        $resto = [Math]::Max(0, $ms - [int]$relogio.ElapsedMilliseconds)
        try { if (-not $script:cfPendente.Wait($resto)) { return $null } } catch { $script:cfPendente = $null; return $null }
        $r = $script:cfPendente.Result
        $script:cfPendente = $null
        if ($r.MessageType -eq [Net.WebSockets.WebSocketMessageType]::Close) { return $null }
        $script:cfParcial.Write($script:cfBuf, 0, $r.Count)
        if ($r.EndOfMessage) {
            $texto = [Text.Encoding]::UTF8.GetString($script:cfParcial.ToArray())
            $script:cfParcial.SetLength(0)
            $m = $texto | ConvertFrom-Json
            if ($m.op -eq 5 -and $m.d.eventType -eq "InputVolumeMeters") { CF-AnotarMedidores $m.d.eventData; continue }
            return $m
        }
    }
}

function CF-AnotarMedidores($dados) {
    foreach ($e in $dados.inputs) {
        $max = 0.0
        foreach ($canal in $e.inputLevelsMul) { foreach ($v in $canal) { if ([double]$v -gt $max) { $max = [double]$v } } }
        if (-not $script:cfMedidores.ContainsKey($e.inputName) -or $script:cfMedidores[$e.inputName] -lt $max) {
            $script:cfMedidores[$e.inputName] = $max
        }
    }
}

# Só lê eventos (os medidores de som) por $ms milissegundos
function CF-Escutar([int]$ms) {
    $relogio = [Diagnostics.Stopwatch]::StartNew()
    while ($relogio.ElapsedMilliseconds -lt $ms) { [void](CF-Receber ([Math]::Max(1, $ms - [int]$relogio.ElapsedMilliseconds))) }
}

# Faz um pedido ao OBS. Devolve o "d" da resposta (veja .requestStatus.result), ou $null sem resposta.
function CF-Pedir([string]$tipo, $dados = $null, [int]$ms = 10000) {
    $id = [guid]::NewGuid().ToString()
    $d = @{ requestType = $tipo; requestId = $id }
    if ($dados) { $d.requestData = $dados }
    CF-Enviar @{ op = 6; d = $d }
    $relogio = [Diagnostics.Stopwatch]::StartNew()
    while ($relogio.ElapsedMilliseconds -lt $ms) {
        $m = CF-Receber ([Math]::Max(1, $ms - [int]$relogio.ElapsedMilliseconds))
        if (-not $m) { return $null }
        if ($m.op -eq 7 -and $m.d.requestId -eq $id) { return $m.d }
    }
    return $null
}

function CF-Conectar([string]$senha, [int]$segundos = 60) {
    $fim = (Get-Date).AddSeconds($segundos)
    $script:cfWs = $null
    Write-Host "    esperando o OBS abrir e responder" -NoNewline
    while ((Get-Date) -lt $fim) {
        $ws = New-Object Net.WebSockets.ClientWebSocket
        try {
            if ($ws.ConnectAsync([Uri]"ws://127.0.0.1:$($script:CF_PORTA)", [Threading.CancellationToken]::None).Wait(3000) -and
                $ws.State -eq [Net.WebSockets.WebSocketState]::Open) { $script:cfWs = $ws; break }
        } catch {}
        $ws.Dispose()
        Write-Host "." -NoNewline
        Start-Sleep -Milliseconds 800
    }
    if (-not $script:cfWs) { Write-Host " sem resposta"; return $false }
    Write-Host " ok"
    $script:cfPendente = $null
    $script:cfParcial.SetLength(0)
    $ola = CF-Receber 5000
    if (-not $ola -or $ola.op -ne 0) { return $false }
    $d = @{ rpcVersion = 1; eventSubscriptions = 0 }
    if ($ola.d.authentication) {
        $sha = [Security.Cryptography.SHA256]::Create()
        $segredo = [Convert]::ToBase64String($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($senha + $ola.d.authentication.salt)))
        $d.authentication = [Convert]::ToBase64String($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($segredo + $ola.d.authentication.challenge)))
    }
    CF-Enviar @{ op = 1; d = $d }
    $r = CF-Receber 5000
    return ($r -and $r.op -eq 2)
}

function CF-Desconectar {
    if ($script:cfWs) {
        try { [void]$script:cfWs.CloseAsync([Net.WebSockets.WebSocketCloseStatus]::NormalClosure, "", [Threading.CancellationToken]::None).Wait(2000) } catch {}
        $script:cfWs.Dispose()
        $script:cfWs = $null
        $script:cfPendente = $null
    }
}

# Medidores de som ligados (eles chegam 20 vezes por segundo) ou desligados
function CF-OuvirMedidores([bool]$ligar) {
    CF-Enviar @{ op = 3; d = @{ eventSubscriptions = $(if ($ligar) { 65536 } else { 0 }) } }
    CF-Escutar 300
}

function CF-Itens([string]$fonte, [string]$propriedade) {
    $r = CF-Pedir "GetInputPropertiesListPropertyItems" @{ inputName = $fonte; propertyName = $propriedade }
    if (-not $r -or -not $r.requestStatus.result) { return @() }
    return @($r.responseData.propertyItems | Where-Object { $_.itemEnabled -ne $false -and "$($_.itemValue)" -ne "" })
}

function CF-Ajustar([string]$fonte, [hashtable]$ajustes) {
    $r = CF-Pedir "SetInputSettings" @{ inputName = $fonte; inputSettings = $ajustes; overlay = $true }
    return ($r -and $r.requestStatus.result)
}

# % de pontos acesos numa foto pequena da fonte (0 a 100); -1 se o OBS ainda não tem imagem dela.
# Uma foto quase preta, mas não totalmente (câmera tampada), devolve um valor entre 0 e 1.
function CF-Brilho([string]$fonte) {
    $r = CF-Pedir "GetSourceScreenshot" @{ sourceName = $fonte; imageFormat = "png"; imageWidth = 64; imageHeight = 36 }
    if (-not $r -or -not $r.requestStatus.result) { return -1 }
    $b64 = $r.responseData.imageData -replace "^data:image/[a-z]+;base64,", ""
    $ms = New-Object IO.MemoryStream(, [Convert]::FromBase64String($b64))
    $bmp = New-Object Drawing.Bitmap($ms)
    $acesos = 0; $total = 0; $max = 0
    for ($y = 0; $y -lt $bmp.Height; $y += 2) {
        for ($x = 0; $x -lt $bmp.Width; $x += 2) {
            $c = $bmp.GetPixel($x, $y)
            $l = ($c.R + $c.G + $c.B) / 3 * $c.A / 255
            if ($l -ge $script:CF_ACESO) { $acesos++ }
            if ($l -gt $max) { $max = $l }
            $total++
        }
    }
    $bmp.Dispose(); $ms.Dispose()
    $pct = 100.0 * $acesos / [Math]::Max(1, $total)
    if ($pct -eq 0 -and $max -gt 3) { return 0.5 }   # quase preta, mas há alguma luz
    return $pct
}

# Espera a fonte mostrar imagem (não preta) por até $segundos. Devolve o melhor resultado de CF-Brilho.
function CF-EsperarImagem([string]$fonte, [int]$segundos) {
    $fim = (Get-Date).AddSeconds($segundos)
    $melhor = -1
    do {
        $b = CF-Brilho $fonte
        if ($b -gt $melhor) { $melhor = $b }
        if ($b -ge $script:CF_IMAGEM_MINIMA) { return $b }
        Start-Sleep -Milliseconds 700
    } while ((Get-Date) -lt $fim)
    return $melhor
}

# Maior nível de som (0 a 1) que a fonte mandou em $ms milissegundos
function CF-NivelDeSom([string]$fonte, [int]$ms) {
    $script:cfMedidores = @{}
    CF-Escutar $ms
    if ($script:cfMedidores.ContainsKey($fonte)) { return $script:cfMedidores[$fonte] }
    return 0.0
}

# Um tom curto e baixo nas caixas de som, para ver se o "som do computador" chega ao OBS
function CF-TocarTom {
    $taxa = 48000; $n = [int]($taxa * 1.5)
    $ms = New-Object IO.MemoryStream
    $w = New-Object IO.BinaryWriter($ms)
    $w.Write([Text.Encoding]::ASCII.GetBytes("RIFF")); $w.Write([int](36 + $n * 2)); $w.Write([Text.Encoding]::ASCII.GetBytes("WAVEfmt "))
    $w.Write([int]16); $w.Write([int16]1); $w.Write([int16]1); $w.Write([int]$taxa); $w.Write([int]($taxa * 2)); $w.Write([int16]2); $w.Write([int16]16)
    $w.Write([Text.Encoding]::ASCII.GetBytes("data")); $w.Write([int]($n * 2))
    for ($i = 0; $i -lt $n; $i++) { $w.Write([int16](3000 * [Math]::Sin(2 * [Math]::PI * 660 * $i / $taxa))) }
    $w.Flush(); $ms.Position = 0
    $player = New-Object Media.SoundPlayer($ms)
    $player.Play()
    return $player
}

# ---------------------------------------------------------------------------
# Um teste para cada tipo de fonte
# ---------------------------------------------------------------------------

function CF-Camera($f) {
    $todas = CF-Itens $f.Nome "video_device_id"
    $itens = @($todas | Where-Object { $_.itemName -notmatch "OBS Virtual" })
    if ($itens.Count -eq 0) {
        return @{ Ok = $false; Motivo = "o OBS não encontrou nenhuma câmera neste computador (está ligada? o driver está instalado?)" }
    }
    # Ordem: a preferida, depois câmeras de verdade, por último as virtuais e de celular
    $pref = @($itens | Where-Object { $f.Preferir -and $_.itemName -match $f.Preferir })
    $reais = @($itens | Where-Object { $_.itemName -notmatch $script:CF_VIRTUAIS -and $pref -notcontains $_ })
    $resto = @($itens | Where-Object { $pref -notcontains $_ -and $reais -notcontains $_ })
    $melhor = -1
    foreach ($it in ($pref + $reais + $resto)) {
        Write-Host "      testando a câmera '$($it.itemName)'..."
        [void](CF-Ajustar $f.Nome @{ video_device_id = "$($it.itemValue)"; active = $true; res_type = 0 })
        $b = CF-EsperarImagem $f.Nome 12
        if ($b -ge $script:CF_IMAGEM_MINIMA) { return @{ Ok = $true; Valor = "$($it.itemValue)"; Escolha = $it.itemName } }
        if ($b -gt $melhor) { $melhor = $b }
    }
    $primeira = ($pref + $reais + $resto)[0]
    [void](CF-Ajustar $f.Nome @{ video_device_id = "$($primeira.itemValue)" })
    $motivo = if ($melhor -gt 0 -and $melhor -lt $script:CF_IMAGEM_MINIMA) { "a imagem está quase preta: a câmera tem tampa ou botão de privacidade? Abra e rode de novo" }
              else { "nenhuma câmera mandou imagem: feche Teams, Zoom, Meet e o app Câmera e rode de novo" }
    return @{ Ok = $false; Valor = "$($primeira.itemValue)"; Escolha = $primeira.itemName; Motivo = $motivo }
}

function CF-Tela($f) {
    $telas = CF-Itens $f.Nome "monitor_id"
    $metodos = @(CF-Itens $f.Nome "method" | ForEach-Object { [int]$_.itemValue })
    if ($metodos.Count -eq 0) { $metodos = @(0, 2, 1) }   # automático, Windows 10 (1903+), DXGI
    # A tela principal é a que fica em 0,0
    $ordem = @($telas | Where-Object { $_.itemName -match "@ ?0, ?0\b" }) + @($telas | Where-Object { $_.itemName -notmatch "@ ?0, ?0\b" })
    if ($ordem.Count -eq 0) { $ordem = @($null) }
    # Sem o cursor durante o teste: o OBS o desenha mesmo sobre uma captura preta
    [void](CF-Ajustar $f.Nome @{ capture_cursor = $false })
    foreach ($t in $ordem) {
        foreach ($m in $metodos) {
            $aj = @{ method = $m }
            if ($t) { $aj.monitor_id = "$($t.itemValue)" }
            Write-Host "      testando a tela '$(if ($t) { $t.itemName } else { 'principal' })', método $m..."
            [void](CF-Ajustar $f.Nome $aj)
            $b = CF-EsperarImagem $f.Nome 5
            if ($b -ge $script:CF_IMAGEM_MINIMA) {
                return @{ Ok = $true; Monitor = $(if ($t) { "$($t.itemValue)" } else { "DUMMY" }); Metodo = $m; Escolha = $(if ($t) { $t.itemName } else { "principal" }) }
            }
        }
    }
    return @{ Ok = $false; Monitor = "DUMMY"; Metodo = 0; Motivo = "a captura da tela ficou preta em todos os métodos" }
}

function CF-Microfone($f) {
    $itens = @(CF-Itens $f.Nome "device_id")
    $ordem = @()
    if ($f.Valor) { $ordem += [pscustomobject]@{ itemName = $(if ($f.Valor -eq "default") { "padrão do Windows" } else { $f.Valor }); itemValue = $f.Valor } }
    # SoEste: só o dispositivo pedido (a mesa de som do central: trocar por outro microfone seria pior)
    if (-not $f.SoEste) { $ordem += @($itens | Where-Object { "$($_.itemValue)" -ne "$($f.Valor)" }) }
    if ($ordem.Count -eq 0) { return @{ Ok = $false; Valor = "default"; Motivo = "o OBS não encontrou nenhum microfone" } }
    CF-OuvirMedidores $true
    try {
        foreach ($it in $ordem) {
            Write-Host "      ouvindo '$($it.itemName)'..."
            [void](CF-Ajustar $f.Nome @{ device_id = "$($it.itemValue)" })
            CF-Escutar 800   # o dispositivo leva um instante para abrir
            $nivel = CF-NivelDeSom $f.Nome 2500
            if ($nivel -gt $script:CF_SOM_MINIMO) {
                return @{ Ok = $true; Valor = "$($it.itemValue)"; Escolha = $it.itemName; Db = [int](20 * [Math]::Log10($nivel)) }
            }
        }
    } finally { CF-OuvirMedidores $false }
    [void](CF-Ajustar $f.Nome @{ device_id = "$($ordem[0].itemValue)" })
    return @{ Ok = $false; Valor = "$($ordem[0].itemValue)"; Escolha = $ordem[0].itemName
              Motivo = "nenhum microfone mandou som: o headset está ligado e sem o botão de mudo?" }
}

function CF-SomDoPC($f) {
    CF-OuvirMedidores $true
    try {
        $player = CF-TocarTom
        $nivel = CF-NivelDeSom $f.Nome 2500
        $player.Stop(); $player.Dispose()
    } finally { CF-OuvirMedidores $false }
    if ($nivel -gt $script:CF_SOM_MINIMO) { return @{ Ok = $true; Escolha = "saída padrão do Windows"; Db = [int](20 * [Math]::Log10($nivel)) } }
    return @{ Ok = $false; Motivo = "o tom de teste não chegou ao OBS: o som do Windows está no mudo ou saindo por outro aparelho?" }
}

function CF-Pagina($f) {
    $b = CF-EsperarImagem $f.Nome 10
    if ($b -ge $script:CF_IMAGEM_MINIMA) { return @{ Ok = $true; Escolha = "página carregada" } }
    return @{ Ok = $false; Motivo = "a página não apareceu (a pasta 'obs' foi copiada inteira?)" }
}

# ---------------------------------------------------------------------------
# A conferência inteira
# ---------------------------------------------------------------------------

<#
  -Fontes: lista de @{ Nome = "Câmera"; Tipo = "camera" | "tela" | "microfone" | "som-pc" | "pagina";
                        Preferir = "regex do nome" (câmera); Valor = "default" (microfone);
                        SoEste = $true (microfone: não tentar outros); Opcional = $true (só avisa) }
  -Senha: a senha do obs-websocket já configurado (central). Vazia: liga um temporário, com senha
          aleatória, e devolve a configuração de antes no fim.
  Devolve um hashtable Nome -> resultado (.Ok, .Escolha, .Motivo e os valores escolhidos), ou $null
  se não deu para conversar com o OBS.
#>
function Conferir-Fontes {
    param([string]$Exe, [string]$Perfil, [string]$Colecao, [string]$Cfg, [string]$Senha = "", [object[]]$Fontes, [switch]$SemAceleracaoNavegador)

    $arqWs = Join-Path $Cfg "plugin_config\obs-websocket\config.json"
    $wsAntes = $null
    $temporario = -not $Senha
    if ($temporario) {
        if (Test-Path $arqWs) { $wsAntes = [IO.File]::ReadAllText($arqWs) }
        $letras = "abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789"
        $Senha = -join (1..20 | ForEach-Object { $letras[(Get-Random -Maximum $letras.Length)] })
        Gravar-Texto $arqWs ('{"alerts_enabled":false,"auth_required":true,"first_load":false,"server_enabled":true,"server_password":"' + $Senha + '","server_port":' + $script:CF_PORTA + '}')
    }

    $resultados = @{}
    $placaAntes = $null; $mudouPlaca = $false
    $globalIni = Join-Path $Cfg "global.ini"
    $mudouAceleracao = $false
    try {
        foreach ($rodada in 1..2) {
            [void](Fechar-OBS)
            Write-Host "    abrindo o OBS por alguns segundos para testar as fontes$(if ($rodada -eq 2) { ' (2ª tentativa)' })..."
            $argumentos = "--profile `"$Perfil`" --collection `"$Colecao`" --disable-updater --disable-shutdown-check"
            Start-Process $Exe -WorkingDirectory (Split-Path -Parent $Exe) -ArgumentList $argumentos | Out-Null
            if (-not (CF-Conectar $Senha)) {
                Aviso "Não consegui conversar com o OBS para conferir as fontes. Confira à mão (veja abaixo)."
                return $null
            }
            Start-Sleep -Seconds 2   # as fontes acabam de abrir
            foreach ($f in $Fontes) {
                if ($rodada -eq 2 -and $resultados[$f.Nome].Ok) { continue }   # 2ª rodada: só o que falhou
                if ($rodada -eq 2 -and $f.Tipo -notin @("tela", "pagina")) { continue }
                Write-Host "    conferindo '$($f.Nome)'..."
                $r = switch ($f.Tipo) {
                    "camera" { CF-Camera $f }
                    "tela" { CF-Tela $f }
                    "microfone" { CF-Microfone $f }
                    "som-pc" { CF-SomDoPC $f }
                    "pagina" { CF-Pagina $f }
                }
                $resultados[$f.Nome] = $r
            }
            CF-Desconectar
            [void](Fechar-OBS)
            $telaFalhou = @($Fontes | Where-Object { $_.Tipo -eq "tela" -and -not $resultados[$_.Nome].Ok }).Count -gt 0
            $paginaFalhou = @($Fontes | Where-Object { $_.Tipo -eq "pagina" -and -not $resultados[$_.Nome].Ok }).Count -gt 0
            if ($rodada -eq 1 -and ($telaFalhou -or ($paginaFalhou -and -not $SemAceleracaoNavegador))) {
                if ($telaFalhou) {
                    # Notebook com duas placas de vídeo: o OBS na placa integrada enxerga a tela
                    Write-Host "    a tela ficou preta: tentando de novo com o OBS na placa de vídeo integrada..."
                    $placaAntes = Definir-PlacaDoOBS $Exe "GpuPreference=1;"
                    $mudouPlaca = $true
                }
                if ($paginaFalhou -and -not $SemAceleracaoNavegador) {
                    # Driver de vídeo que não se dá com o navegador do OBS: sem aceleração, as páginas aparecem
                    Write-Host "    a página ficou preta: tentando de novo com a aceleração do navegador do OBS desligada..."
                    Definir-Ini $globalIni "General" "BrowserHWAccel" "false"
                    $mudouAceleracao = $true
                }
                continue
            }
            if ($rodada -eq 2 -and $telaFalhou -and $mudouPlaca) { [void](Definir-PlacaDoOBS $Exe $placaAntes); $mudouPlaca = $false }
            if ($rodada -eq 2 -and $paginaFalhou -and $mudouAceleracao) { Definir-Ini $globalIni "General" "BrowserHWAccel" "true"; $mudouAceleracao = $false }
            break
        }
    } finally {
        CF-Desconectar
        [void](Fechar-OBS)
        if ($temporario) {
            if ($null -ne $wsAntes) { Gravar-Texto $arqWs $wsAntes } else { Remove-Item $arqWs -ErrorAction SilentlyContinue }
        }
    }
    if ($mudouPlaca) { $resultados["_placa"] = "integrada" }
    if ($mudouAceleracao) { $resultados["_aceleracao"] = "desligada" }
    return $resultados
}

# Mostra o resultado de cada fonte. Devolve $true se todas as obrigatórias funcionaram.
function Mostrar-Conferencia($resultados, [object[]]$Fontes) {
    if ($null -eq $resultados) { return $false }
    $tudo = $true
    foreach ($f in $Fontes) {
        $r = $resultados[$f.Nome]
        $extra = if ($null -ne $r.Db) { " (som em $($r.Db) dB)" } else { "" }
        if ($r.Ok) { Ok "$($f.Nome): funcionando - $($r.Escolha)$extra" }
        elseif ($f.Opcional) { Aviso "$($f.Nome): $($r.Motivo)" }
        else { Write-Host "    XX  $($f.Nome): NÃO FUNCIONOU - $($r.Motivo)" -ForegroundColor Red; $tudo = $false }
    }
    if ($resultados["_placa"]) { Ok "OBS ajustado para a placa de vídeo integrada (assim ele enxerga a tela deste notebook)" }
    if ($resultados["_aceleracao"]) { Ok "Aceleração do navegador do OBS desligada (assim as telas aparecem neste computador)" }
    return $tudo
}

# ---------------------------------------------------------------------------
# Endereço do computador central
# ---------------------------------------------------------------------------

# A busca do central na rede (Achar-Central), a mesma que os atalhos fazem a cada vez que abrem
. (Join-Path $PSScriptRoot "achar-central.ps1")

# Acha o central na rede, como o OBS Blade; se ele não responder agora, pergunta o IP (Enter = o sugerido).
# Variável ROBOCODE_SERVIDOR: responde sem procurar nem perguntar.
function Perguntar-Servidor([string]$sugerido) {
    if ($env:ROBOCODE_SERVIDOR) { $sugerido = $env:ROBOCODE_SERVIDOR; $perguntar = $false } else { $perguntar = $true }
    if ($perguntar) {
        Write-Host "Procurando o computador central na rede..."
        $achado = Achar-Central $sugerido
        if ($achado) { Ok "Central achado na rede: $achado"; return $achado }
        Aviso "Não achei o central na rede agora (desligado, ou com a MediaMTX fechada). Tudo bem: o atalho procura de novo a cada vez que abre."
    }
    while ($true) {
        $ip = $sugerido
        if ($perguntar) {
            $r = Read-Host "IP do computador central (Enter = $sugerido)"
            if ($r.Trim()) { $ip = $r.Trim() }
        }
        $ok = $ip -match '^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$' -and
              @($Matches[1], $Matches[2], $Matches[3], $Matches[4] | Where-Object { [int]$_ -gt 255 }).Count -eq 0
        if ($ok) { return $ip }
        Aviso "'$ip' não é um IP (exemplo: 192.168.68.10)."
        if (-not $perguntar) { throw "ROBOCODE_SERVIDOR='$ip' não é um IP." }
    }
}

# Cria na Área de Trabalho o atalho que transmite: ele procura o central na rede (achar-central.ps1, copiado
# para %LOCALAPPDATA%\Robocode), põe o IP dele no envio do perfil e só então abre o OBS já transmitindo.
# Os nomes do perfil e da coleção não podem ter espaços.
function Criar-Atalho-Transmitir([string]$titulo, [string]$descricao, [string]$obsExe, [string]$perfil, [string]$colecao, [string]$servicoJson) {
    $pasta = Join-Path $env:LOCALAPPDATA "Robocode"
    New-Item -ItemType Directory -Force $pasta | Out-Null
    $buscador = Join-Path $pasta "achar-central.ps1"
    Copy-Item (Join-Path $PSScriptRoot "achar-central.ps1") $buscador -Force
    $obsArgs = "--profile $perfil --collection $colecao --startstreaming --disable-updater"
    $shell = New-Object -ComObject WScript.Shell
    $at = $shell.CreateShortcut((Join-Path ([Environment]::GetFolderPath("Desktop")) "$titulo.lnk"))
    $at.TargetPath = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"
    $at.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$buscador`" -Abrir -Servico `"$servicoJson`" -Obs `"$obsExe`" -Argumentos `"$obsArgs`""
    $at.WorkingDirectory = $pasta
    $at.Description = $descricao
    $at.IconLocation = "$obsExe,0"
    $at.Save()
}

# Manda o primeiro pacote do aperto de mão SRT (só um "olá": nada é transmitido) para a porta 8890,
# a mesma que os celulares e notebooks usam. Se a MediaMTX responder, o endereço está certo e a rede
# chega lá. (Ping e RTSP não servem: o Firewall do Windows do central pode bloqueá-los.)
function Testar-Central([string]$ip, [int]$porta = 8890) {
    $p = New-Object byte[] 64
    function Por32([int]$pos, [uint32]$v) { for ($i = 0; $i -lt 4; $i++) { $p[$pos + $i] = [byte](($v -shr (24 - 8 * $i)) -band 0xFF) } }
    $p[0] = 0x80                            # pacote de controle, tipo 0 = aperto de mão
    Por32 16 4                              # versão 4 (fase de indução)
    Por32 20 2                              # sem criptografia; extensão 2
    Por32 24 ([uint32](Get-Random -Maximum 0x7FFFFFFF))
    Por32 28 1500; Por32 32 8192; Por32 36 1  # MTU, janela, tipo 1 = indução
    Por32 40 ([uint32](Get-Random -Maximum 0x7FFFFFFF))
    $p[48] = 127; $p[51] = 1
    $u = New-Object Net.Sockets.UdpClient
    $ok = $false
    try {
        $u.Client.ReceiveTimeout = 2500
        $u.Connect($ip, $porta)
        [void]$u.Send($p, $p.Length)
        $de = New-Object Net.IPEndPoint([Net.IPAddress]::Any, 0)
        $r = $u.Receive([ref]$de)
        $ok = $r.Length -ge 24 -and $r[0] -eq 0x80
    } catch { $ok = $false } finally { $u.Close() }
    if ($ok) { Ok "O central ($ip) respondeu: a MediaMTX está aberta e a rede chega lá (SRT, porta $porta)" }
    else { Aviso "O central ($ip) não respondeu agora. Normal se ele estiver desligado ou com a MediaMTX fechada; no dia, confira que este computador e o central estão na mesma rede." }
}
