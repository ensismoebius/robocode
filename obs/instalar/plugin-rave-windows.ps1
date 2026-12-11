param([switch]$RavePublicar, [string]$RaveDll, [string]$RaveObsDir)

function Publicar-PluginRave([string]$dll, [string]$obsDir) {
    if (-not $env:ProgramData) { throw "A pasta ProgramData do Windows não está definida." }
    if (-not (Test-Path -LiteralPath $dll -PathType Leaf)) { throw "DLL do plugin não encontrada em $dll." }
    if (-not $obsDir) { throw "A pasta do OBS não foi informada." }
    $prefixo = Join-Path $env:ProgramData "obs-studio\plugins\robocode-rave"
    New-Item -ItemType Directory -Force -Path $prefixo | Out-Null
    Copy-Item -LiteralPath $dll -Destination (Join-Path $prefixo "robocode-rave.dll") -Force
    $antigos = @(
        (Join-Path $prefixo "bin\64bit\robocode-rave.dll"),
        (Join-Path $obsDir "obs-plugins\64bit\robocode-rave.dll")
    )
    foreach ($antigo in $antigos) {
        if (Test-Path -LiteralPath $antigo) { Remove-Item -LiteralPath $antigo -Force -ErrorAction Stop }
    }
}

if ($RavePublicar) {
    $ErrorActionPreference = "Stop"
    Publicar-PluginRave $RaveDll $RaveObsDir
    exit 0
}

# Chamado pelo instalador do central com o OBS fechado.
function Instalar-PluginRave([string]$destino, [string]$cfg, [string]$obsExe) {
    $fonte = Join-Path $destino "plugins\alternar-rave"
    $build = Join-Path $fonte "build"
    $preparacao = Join-Path $build "instalacao"
    $dll = Join-Path $preparacao "robocode-rave.dll"
    if (-not [Environment]::Is64BitOperatingSystem) {
        throw "O plugin da Rave requer um OBS de 64 bits."
    }
    if (-not (Test-Path (Join-Path $fonte "CMakeLists.txt"))) {
        throw "Código do plugin da Rave não encontrado em $fonte."
    }
    if (-not (Get-Command cmake -ErrorAction SilentlyContinue)) {
        throw "Instale CMake e Visual Studio C++ Build Tools, configure o SDK do OBS e Qt correspondentes em CMAKE_PREFIX_PATH e rode novamente."
    }

    & cmake -S $fonte -B $build -DBUILD_TESTING=OFF
    if ($LASTEXITCODE -ne 0) {
        throw "Não foi possível configurar o plugin da Rave. Instale o SDK de desenvolvimento do OBS e Qt da mesma versão do OBS, configure CMAKE_PREFIX_PATH e rode novamente."
    }
    & cmake --build $build --config Release --target robocode-rave
    if ($LASTEXITCODE -ne 0) { throw "Falha ao compilar o plugin da Rave." }
    & cmake --install $build --config Release --prefix $preparacao
    if ($LASTEXITCODE -ne 0) { throw "Falha ao preparar o plugin da Rave em $preparacao." }
    if (-not (Test-Path -LiteralPath $dll -PathType Leaf)) {
        throw "O arquivo do plugin da Rave não foi preparado em $preparacao."
    }
    $obsDir = Split-Path (Split-Path (Split-Path $obsExe -Parent) -Parent) -Parent
    if (Eh-Admin) {
        Publicar-PluginRave $dll $obsDir
    } else {
        $script = Join-Path $destino "instalar\plugin-rave-windows.ps1"
        $argumentos = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$script`"",
                        "-RavePublicar", "-RaveDll", "`"$dll`"", "-RaveObsDir", "`"$obsDir`"")
        try { $processo = Start-Process powershell.exe -Verb RunAs -ArgumentList $argumentos -Wait -PassThru }
        catch { throw "Permissão de administrador necessária para instalar o plugin da Rave: $($_.Exception.Message)" }
        if ($processo.ExitCode -ne 0) { throw "Falha ao instalar o plugin da Rave na pasta ProgramData." }
    }
    $prefixo = Join-Path $env:ProgramData "obs-studio\plugins\robocode-rave"
    if (-not (Test-Path -LiteralPath (Join-Path $prefixo "robocode-rave.dll") -PathType Leaf)) {
        throw "O arquivo do plugin da Rave não foi instalado em $prefixo."
    }
    $antigoUsuario = Join-Path $cfg "plugins\robocode-rave\bin\64bit\robocode-rave.dll"
    if (Test-Path -LiteralPath $antigoUsuario) { Remove-Item -LiteralPath $antigoUsuario -Force -ErrorAction Stop }
    Ok "Plugin da Rave compilado e instalado em $prefixo"
}
