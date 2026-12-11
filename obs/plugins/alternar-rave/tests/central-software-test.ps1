$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../../../instalar/conferir-fontes.ps1')
$script:launches = 0
$script:iniWrites = @()
function Start-Process { $script:launches++ }
function Start-Sleep {}
function Fechar-OBS { return $true }
function CF-Conectar { return $true }
function CF-Desconectar {}
function CF-Pagina { return @{ Ok = $false } }
function CF-Tela { return @{ Ok = $false } }
function Definir-PlacaDoOBS { return '' }
function Definir-Ini { $script:iniWrites += ,@($args) }
$fontes = @(@{ Nome = 'Abertura'; Tipo = 'pagina' })
$resultados = Conferir-Fontes -Exe 'obs' -Perfil 'Robocode' -Colecao 'Robocode' `
    -Cfg ([IO.Path]::GetTempPath()) -Senha 'test' -Fontes $fontes -SemAceleracaoNavegador
if ($script:launches -ne 1 -or $script:iniWrites.Count -ne 0 -or $resultados['Abertura'].Ok) {
    throw 'A failed browser source must not re-enable acceleration or trigger an acceleration retry'
}
$script:launches = 0
$fontes += @{ Nome = 'Tela'; Tipo = 'tela' }
$resultados = Conferir-Fontes -Exe 'obs' -Perfil 'Robocode' -Colecao 'Robocode' `
    -Cfg ([IO.Path]::GetTempPath()) -Senha 'test' -Fontes $fontes -SemAceleracaoNavegador
if ($script:launches -ne 2 -or $script:iniWrites.Count -ne 0) {
    throw 'A display retry must not change browser acceleration'
}
Write-Output 'Software-only source check passed'
