$ErrorActionPreference = 'Stop'
$root = Join-Path ([IO.Path]::GetTempPath()) ("robocode-rave-" + [guid]::NewGuid().ToString('N'))
$obs = Join-Path $root 'obs'
$source = Join-Path $obs 'plugins/alternar-rave'
$cfg = Join-Path $root 'config'
$dllDir = Join-Path $cfg 'plugins/robocode-rave/bin/64bit'
$dll = Join-Path $dllDir 'robocode-rave.dll'
$script:calls = @()
$script:fail = ''

function global:Ok([string]$message) {}
function global:cmake {
    $script:calls += ,@($args)
    if ($script:fail -and $args[0] -eq $script:fail) {
        $global:LASTEXITCODE = 1
        return
    }
    $global:LASTEXITCODE = 0
    if ($args[0] -eq '--install') {
        New-Item -ItemType Directory -Force $dllDir | Out-Null
        New-Item -ItemType File -Force $dll | Out-Null
    }
}

try {
    New-Item -ItemType Directory -Force $source | Out-Null
    New-Item -ItemType File -Force (Join-Path $source 'CMakeLists.txt') | Out-Null
    . (Join-Path $PSScriptRoot '../../../instalar/plugin-rave-windows.ps1')
    Instalar-PluginRave $obs $cfg
    if ($script:calls.Count -ne 3 -or $script:calls[0][0] -ne '-S' -or
        $script:calls[1][0] -ne '--build' -or $script:calls[2][0] -ne '--install') {
        throw 'CMake configure/build/install order incorrect'
    }

    foreach ($stage in @('-S', '--build')) {
        $script:calls = @()
        $script:fail = $stage
        $caught = $false
        try { Instalar-PluginRave $obs $cfg } catch { $caught = $true }
        $expected = if ($stage -eq '-S') { 1 } else { 2 }
        if (-not $caught -or $script:calls.Count -ne $expected) {
            throw "$stage failure did not stop the installation"
        }
    }
    Write-Output 'Windows installer tests passed'
} finally {
    Remove-Item -Force $dll, (Join-Path $source 'CMakeLists.txt') -ErrorAction SilentlyContinue
    foreach ($dir in @($dllDir, (Split-Path $dllDir), (Join-Path $cfg 'plugins/robocode-rave'),
            (Join-Path $cfg 'plugins'), $cfg, $source, (Join-Path $obs 'plugins'), $obs, $root)) {
        if (Test-Path $dir) { Remove-Item -Force $dir }
    }
}
