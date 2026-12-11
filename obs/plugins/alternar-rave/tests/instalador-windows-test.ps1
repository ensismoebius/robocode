$ErrorActionPreference = 'Stop'
$root = Join-Path ([IO.Path]::GetTempPath()) ("robocode-rave-" + [guid]::NewGuid().ToString('N'))
$sourceRoot = Join-Path $root 'source files'
$source = Join-Path $sourceRoot 'plugins/alternar-rave'
$cfg = Join-Path $root 'config'
$obsDir = Join-Path $root 'installed obs'
$obsExe = Join-Path $obsDir 'bin/64bit/obs64.exe'
$originalProgramData = $env:ProgramData
$env:ProgramData = Join-Path $root 'program data'
$prefix = Join-Path $env:ProgramData 'obs-studio/plugins/robocode-rave'
$dll = Join-Path $prefix 'robocode-rave.dll'
$legacy = @(
    (Join-Path $prefix 'bin/64bit/robocode-rave.dll'),
    (Join-Path $obsDir 'obs-plugins/64bit/robocode-rave.dll'),
    (Join-Path $cfg 'plugins/robocode-rave/bin/64bit/robocode-rave.dll')
)
$script:calls = @()
$script:fail = ''
$script:admin = $true
$script:elevation = ''

function global:Ok([string]$message) {}
function Eh-Admin { return $script:admin }
function global:cmake {
    $script:calls += ,@($args)
    if ($script:fail -and $args[0] -eq $script:fail) {
        $global:LASTEXITCODE = 1
        return
    }
    $global:LASTEXITCODE = 0
    if ($args[0] -eq '--install') {
        $dir = $args[([array]::IndexOf($args, '--prefix') + 1)]
        New-Item -ItemType Directory -Force $dir | Out-Null
        Set-Content -LiteralPath (Join-Path $dir 'robocode-rave.dll') -Value 'new'
    }
}
function Start-Process {
    param($FilePath, $Verb, $ArgumentList, [switch]$Wait, [switch]$PassThru)
    if ($Verb -ne 'RunAs' -or -not $Wait -or -not $PassThru) { throw 'Elevation was not requested correctly' }
    if ($script:elevation -eq 'deny') { throw 'denied' }
    if ($script:elevation -eq 'fail') { return [pscustomobject]@{ ExitCode = 1 } }
    $staged = $ArgumentList[([array]::IndexOf($ArgumentList, '-RaveDll') + 1)].Trim('"')
    $installedObs = $ArgumentList[([array]::IndexOf($ArgumentList, '-RaveObsDir') + 1)].Trim('"')
    Publicar-PluginRave $staged $installedObs
    return [pscustomobject]@{ ExitCode = 0 }
}

try {
    New-Item -ItemType Directory -Force $source | Out-Null
    New-Item -ItemType File -Force (Join-Path $source 'CMakeLists.txt') | Out-Null
    foreach ($path in $legacy) {
        New-Item -ItemType Directory -Force (Split-Path $path) | Out-Null
        Set-Content -LiteralPath $path -Value 'old'
    }
    . (Join-Path $PSScriptRoot '../../../instalar/plugin-rave-windows.ps1')

    foreach ($stage in @('-S', '--build', '--install')) {
        $script:calls = @()
        $script:fail = $stage
        $caught = $false
        try { Instalar-PluginRave $sourceRoot $cfg $obsExe } catch { $caught = $true }
        if (-not $caught -or (Test-Path $dll) -or @($legacy | Where-Object { -not (Test-Path $_) }).Count) {
            throw "$stage failure changed the installed plugin"
        }
    }
    $script:fail = ''
    $script:admin = $false
    foreach ($outcome in @('deny', 'fail')) {
        $script:elevation = $outcome
        $caught = $false
        try { Instalar-PluginRave $sourceRoot $cfg $obsExe } catch { $caught = $true }
        if (-not $caught -or (Test-Path $dll) -or @($legacy | Where-Object { -not (Test-Path $_) }).Count) {
            throw "Elevation $outcome did not preserve the old plugin"
        }
    }
    $script:elevation = ''
    $script:calls = @()
    Instalar-PluginRave $sourceRoot $cfg $obsExe
    if ($script:calls.Count -ne 3 -or $script:calls[0][0] -ne '-S' -or
        $script:calls[1][0] -ne '--build' -or $script:calls[2][0] -ne '--install' -or
        -not (Test-Path $dll) -or @($legacy | Where-Object { Test-Path $_ }).Count) {
        throw 'Plugin was not installed or migrated to the current ProgramData layout'
    }
    foreach ($path in $legacy[0..1]) {
        New-Item -ItemType Directory -Force (Split-Path $path) | Out-Null
        Set-Content -LiteralPath $path -Value 'old'
    }
    $staged = Join-Path $source 'build/instalacao/robocode-rave.dll'
    $helper = Join-Path $PSScriptRoot '../../../instalar/plugin-rave-windows.ps1'
    & (Get-Process -Id $PID).Path -NoProfile -File $helper -RavePublicar -RaveDll $staged -RaveObsDir $obsDir
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path $dll) -or @($legacy[0..1] | Where-Object { Test-Path $_ }).Count) {
        throw 'Elevated helper did not install and migrate the plugin'
    }
    Write-Output 'Windows installer tests passed'
} finally {
    $env:ProgramData = $originalProgramData
    if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Recurse -Force }
}
