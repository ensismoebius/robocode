# Instalador da transmissão do Campeonato de Robocode (Windows), com menu.
#
# Um comando só, no PowerShell (sem baixar nada antes):
#   irm https://raw.githubusercontent.com/ensismoebius/robocode/main/instalar.ps1 | iex
#
# Direto numa opção (sem menu):
#   $env:ROBOCODE_OPCAO = "comentarista 1"; irm https://raw.githubusercontent.com/ensismoebius/robocode/main/instalar.ps1 | iex
#   (opções: central, comentarista 1, comentarista 2, batalhas, baixar)
#
# Variáveis: ROBOCODE_REPO (dono/repositório), ROBOCODE_REF (ramo), ROBOCODE_DESTINO (pasta),
# ROBOCODE_LOCAL (copia de uma pasta local que tenha obs\, em vez de baixar).

function Start-RobocodeInstalador {
    $ErrorActionPreference = "Stop"
    $ProgressPreference = "SilentlyContinue"     # o Invoke-WebRequest fica muito mais rápido no PowerShell 5.1
    try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { $null = $_ }

    $repo = if ($env:ROBOCODE_REPO) { $env:ROBOCODE_REPO } else { "ensismoebius/robocode" }
    $ref = if ($env:ROBOCODE_REF) { $env:ROBOCODE_REF } else { "main" }
    $destino = if ($env:ROBOCODE_DESTINO) { $env:ROBOCODE_DESTINO } else { Join-Path $env:LOCALAPPDATA "robocode-instalador" }
    $obs = Join-Path $destino "obs"
    $script:baixado = $false

    function Escrever([string]$t, [string]$cor = "Gray") { Write-Host $t -ForegroundColor $cor }

    function Cabecalho {
        Clear-Host
        Escrever "  ╔══════════════════════════════════════════════════════╗" Yellow
        Escrever "  ║   ROBOCODE · TRANSMISSÃO DO CAMPEONATO               ║" Yellow
        Write-Host "  ║   " -ForegroundColor Yellow -NoNewline
        Write-Host "ETEC Jaraguá · instalador para Windows" -ForegroundColor Cyan -NoNewline
        Write-Host "             ║" -ForegroundColor Yellow
        Escrever "  ╚══════════════════════════════════════════════════════╝" Yellow
        Write-Host ""
    }

    # Menu com setas; devolve o índice escolhido (-1 = sair)
    function Escolher([string]$titulo, [string[]]$itens) {
        $sel = 0
        $temTeclado = $true
        try { [void][Console]::KeyAvailable } catch { $temTeclado = $false }
        try { [Console]::CursorVisible = $false } catch { $null = $_ }
        try {
            while ($true) {
                Cabecalho
                Escrever "  $titulo" White
                Write-Host ""
                for ($i = 0; $i -lt $itens.Count; $i++) {
                    if ($i -eq $sel -and $temTeclado) {
                        Write-Host ("   > " + $itens[$i].PadRight(53)) -ForegroundColor Black -BackgroundColor Yellow
                    } else {
                        Write-Host ("     " + ($i + 1) + ". ") -ForegroundColor Yellow -NoNewline
                        Write-Host $itens[$i]
                    }
                }
                Write-Host ""
                if (-not $temTeclado) {
                    $r = Read-Host "  Digite o número da opção"
                    $n = 0
                    if ([int]::TryParse($r, [ref]$n) -and $n -ge 1 -and $n -le $itens.Count) { return ($n - 1) }
                    continue
                }
                Escrever "  ↑ ↓ escolhe · Enter confirma · número vai direto · Q sai" DarkGray
                $k = [Console]::ReadKey($true)
                switch ($k.Key) {
                    "UpArrow" { $sel = ($sel - 1 + $itens.Count) % $itens.Count }
                    "DownArrow" { $sel = ($sel + 1) % $itens.Count }
                    "Enter" { return $sel }
                    "Escape" { return -1 }
                    "Q" { return -1 }
                    default {
                        if ([char]::IsDigit($k.KeyChar)) { $n = [int]::Parse([string]$k.KeyChar); if ($n -ge 1 -and $n -le $itens.Count) { return ($n - 1) } }
                    }
                }
            }
        } finally { try { [Console]::CursorVisible = $true } catch { $null = $_ } }
    }

    # Baixa só a pasta obs (sem os APKs dos celulares e sem os registros de teste): uns 3 MB
    function Baixar {
        $tmp = Join-Path $env:TEMP ("robocode-" + [guid]::NewGuid().ToString("N"))
        New-Item -ItemType Directory -Path $tmp -Force | Out-Null
        try {
            if ($env:ROBOCODE_LOCAL) {
                Escrever "  Copiando de $($env:ROBOCODE_LOCAL)..."
                Copy-Item (Join-Path $env:ROBOCODE_LOCAL "obs") (Join-Path $tmp "obs") -Recurse
                Remove-Item (Join-Path $tmp "obs\apps"), (Join-Path $tmp "obs\testes") -Recurse -Force -ErrorAction SilentlyContinue
            } else {
                Escrever "  Baixando a lista de arquivos de github.com/$repo ($ref)..."
                $lista = $null
                try {
                    $arvore = Invoke-RestMethod "https://api.github.com/repos/$repo/git/trees/${ref}?recursive=1" -Headers @{ "User-Agent" = "robocode-instalador" }
                    $lista = @($arvore.tree | Where-Object { $_.type -eq "blob" -and $_.path -like "obs/*" -and $_.path -notmatch "^obs/(apps|testes)/" } | ForEach-Object { $_.path })
                } catch { $lista = $null }
                if ($lista -and $lista.Count -gt 0) {
                    $n = 0
                    foreach ($p in $lista) {
                        $n++
                        Write-Host ("`r  [{0,3}/{1,3}] {2,-60}" -f $n, $lista.Count, $p) -ForegroundColor Yellow -NoNewline
                        $alvo = Join-Path $tmp ($p -replace "/", "\")
                        New-Item -ItemType Directory -Path (Split-Path -Parent $alvo) -Force | Out-Null
                        Invoke-WebRequest "https://raw.githubusercontent.com/$repo/$ref/$($p -replace ' ', '%20')" -OutFile $alvo -UseBasicParsing
                    }
                    Write-Host ""
                } else {
                    # Sem a lista (limite da API do GitHub, por exemplo): baixa o pacote inteiro, bem maior
                    Escrever "  Sem a lista de arquivos. Baixando o pacote completo (mais demorado)..."
                    $zip = Join-Path $tmp "pacote.zip"
                    $ProgressPreference = "Continue"   # pacote grande: mostra a barra de progresso
                    Invoke-WebRequest "https://codeload.github.com/$repo/zip/refs/heads/$ref" -OutFile $zip -UseBasicParsing
                    $ProgressPreference = "SilentlyContinue"
                    Escrever "  Extraindo o pacote..."
                    Expand-Archive $zip -DestinationPath (Join-Path $tmp "x") -Force
                    $raiz = Get-ChildItem (Join-Path $tmp "x") -Directory | Select-Object -First 1
                    Move-Item (Join-Path $raiz.FullName "obs") (Join-Path $tmp "obs")
                    Remove-Item (Join-Path $tmp "obs\apps"), (Join-Path $tmp "obs\testes") -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
            if (-not (Test-Path (Join-Path $tmp "obs\overlays\tema.css"))) { throw "O pacote veio incompleto." }
            New-Item -ItemType Directory -Path $destino -Force | Out-Null
            if (Test-Path $obs) { Remove-Item $obs -Recurse -Force }
            Move-Item (Join-Path $tmp "obs") $obs
            Escrever "  OK  arquivos em $obs" Green
            return $true
        } catch {
            Write-Host ""
            Escrever "  Não consegui baixar os arquivos: $($_.Exception.Message)" Red
            Escrever "  Confira a internet e tente de novo." Red
            return $false
        } finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
    }

    function Desinstalar {
        Write-Host ""
        Escrever "  Isso vai remover os arquivos em $destino, atalhos e o perfil/coleção 'Robocode' do OBS." Yellow
        $resp = Read-Host "  Tem certeza que deseja desinstalar? [s/N]"
        if ($resp -notmatch "^(s|sim|y|yes)$") {
            Escrever "  Desinstalação cancelada." DarkGray
            return
        }
        $atalhos = @(
            [Environment]::GetFolderPath("Desktop"),
            [Environment]::GetFolderPath("Programs")
        )
        foreach ($dir in $atalhos) {
            if ($dir -and (Test-Path $dir)) {
                Get-ChildItem -Path $dir -Filter "*Robocode*.lnk" -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
            }
        }
        $obsCfg = Join-Path $env:APPDATA "obs-studio\basic"
        if (Test-Path (Join-Path $obsCfg "profiles\Robocode")) { Remove-Item -Recurse -Force (Join-Path $obsCfg "profiles\Robocode") }
        foreach ($f in @("scenes\Robocode.json", "scenes\Robocode.json.bak")) {
            $p = Join-Path $obsCfg $f
            if (Test-Path $p) { Remove-Item -Force $p }
        }
        if (Test-Path $destino) { Remove-Item -Recurse -Force $destino }
        $script:baixado = $false
        Escrever "  OK  Robocode desinstalado." Green
    }

    function Executar([string]$papel, [string[]]$extras) {
        if ($papel -eq "desinstalar") { Desinstalar; return }
        if (-not $script:baixado) {
            Write-Host ""
            if (-not (Baixar)) { return }
            $script:baixado = $true
        }
        Write-Host ""
        $arq = switch ($papel) {
            "central" { "central.ps1" }
            "comentarista" { "comentarista.ps1" }
            "batalhas" { "batalhas.ps1" }
            default { "" }
        }
        if (-not $arq) {
            Escrever "  A pasta obs está em $obs (o tutorial é $obs\TUTORIAL.md)."
            return
        }
        # Sempre o Windows PowerShell 5.1, para o qual os scripts foram escritos (mesmo se este for o pwsh 7)
        $ps = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"
        & $ps -NoProfile -ExecutionPolicy Bypass -File (Join-Path $obs "instalar\$arq") @extras
        if ($LASTEXITCODE -ne 0) { Escrever "  O script terminou com erro (código $LASTEXITCODE). Leia as mensagens acima." Red }
    }

    if ($env:ROBOCODE_OPCAO) {
        $partes = @($env:ROBOCODE_OPCAO -split "\s+" | Where-Object { $_ })
        $env:ROBOCODE_OPCAO = $null       # para não repetir na próxima vez que a janela rodar o instalador
        $resto = @($partes | Select-Object -Skip 1)
        switch ($partes[0]) {
            "comentarista" {
                if ($resto.Count -lt 1 -or $resto[0] -notin @("1", "2")) { Escrever "Use: comentarista 1 ou comentarista 2" Red; return }
                Executar "comentarista" (@("-Numero", $resto[0]) + @($resto | Select-Object -Skip 1))
            }
            { $_ -in @("central", "batalhas", "baixar", "desinstalar") } { Executar $partes[0] $resto }
            default { Escrever "Opção desconhecida: $($partes[0]) (use central, comentarista 1, comentarista 2, batalhas, baixar ou desinstalar)" Red }
        }
        return
    }

    $itens = @(
        "Computador CENTRAL · recebe tudo e vai para o YouTube",
        "Notebook da COMENTARISTA 1 · Maria · robô P1",
        "Notebook da COMENTARISTA 2 · Lívia · robô P2",
        "Computador das BATALHAS · envia a tela do campeonato",
        "Só baixar a pasta obs (telas, tutorial)",
        "Desinstalar (remover arquivos, atalhos e config do OBS)",
        "Sair"
    )
    while ($true) {
        $e = Escolher "O que este computador vai fazer na transmissão?" $itens
        switch ($e) {
            0 { Executar "central" @() }
            1 { Executar "comentarista" @("-Numero", "1") }
            2 { Executar "comentarista" @("-Numero", "2") }
            3 { Executar "batalhas" @() }
            4 { Executar "baixar" @() }
            5 { Executar "desinstalar" @() }
            default { Clear-Host; Escrever "  Até a próxima!"; return }
        }
        Write-Host ""
        Read-Host "  Aperte Enter para voltar ao menu" | Out-Null
    }
}

Start-RobocodeInstalador
