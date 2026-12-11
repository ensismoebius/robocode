# Chamado pelo instalador do central com o OBS fechado.
function Instalar-PluginRave([string]$destino, [string]$cfg) {
    $fonte = Join-Path $destino "plugins\alternar-rave"
    $build = Join-Path $fonte "build"
    $prefixo = Join-Path $cfg "plugins\robocode-rave"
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
    & cmake --install $build --config Release --prefix $prefixo
    if ($LASTEXITCODE -ne 0) { throw "Falha ao instalar o plugin da Rave em $prefixo." }
    if (-not (Test-Path (Join-Path $prefixo "bin\64bit\robocode-rave.dll"))) {
        throw "O arquivo do plugin da Rave não foi instalado em $prefixo."
    }
    Ok "Plugin da Rave compilado e instalado em $prefixo"
}
