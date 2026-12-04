<#
.SYNOPSIS
    Citadel para PC: instala (ou remove) o app neste usuario do Windows, sem Administrador.

.DESCRIPTION
    Copia o app montado por desktop\build.ps1 para %LOCALAPPDATA%\Programs\Citadel e cria o
    atalho "Citadel" no menu Iniciar. No PC do servidor o atalho do Start-Citadel continua
    sendo o "Citadel": ele liga o servidor se preciso e abre o app.
    A conta e as configuracoes do app ficam em %LOCALAPPDATA%\Citadel\App (o -Remove nao apaga).

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\Install-CitadelApp.ps1
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\Install-CitadelApp.ps1 -Remove
#>
param(
    [string]$Source,
    [switch]$Remove
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path (Split-Path $PSScriptRoot)
if (-not $Source) { $Source = Join-Path $repo 'dist\desktop\Citadel-win32-x64' }
$dest = Join-Path $env:LOCALAPPDATA 'Programs\Citadel'
$lnk = Join-Path ([Environment]::GetFolderPath('Programs')) 'Citadel.lnk'
$shell = New-Object -ComObject WScript.Shell

function Test-ServerShortcut {
    if (-not (Test-Path $lnk)) { return $false }
    return $shell.CreateShortcut($lnk).Arguments -like '*Start-Citadel.ps1*'
}

if (Get-Process -Name Citadel -ErrorAction SilentlyContinue) {
    throw 'Feche o Citadel antes (icone da bandeja: botao direito > Sair) e rode de novo.'
}
if ($Remove) {
    if (Test-Path $dest) { Remove-Item -Recurse -Force $dest }
    if ((Test-Path $lnk) -and -not (Test-ServerShortcut)) { Remove-Item $lnk }
    Write-Host 'Citadel para PC removido (conta e configuracoes ficam em %LOCALAPPDATA%\Citadel\App).'
    return
}
if (-not (Test-Path (Join-Path $Source 'Citadel.exe'))) {
    throw "App nao encontrado em $Source (monte com desktop\build.ps1)"
}
if (Test-Path $dest) { Remove-Item -Recurse -Force $dest }
New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
Copy-Item -Recurse $Source $dest
$exe = Join-Path $dest 'Citadel.exe'
if (Test-ServerShortcut) {
    Write-Host "App instalado em $dest. O atalho Citadel do menu Iniciar (servidor) agora abre o app."
} else {
    $s = $shell.CreateShortcut($lnk)
    $s.TargetPath = $exe
    $s.WorkingDirectory = $dest
    $s.IconLocation = "$exe,0"
    $s.Description = 'Citadel'
    $s.Save()
    Write-Host "App instalado em $dest, com o atalho Citadel no menu Iniciar."
}
