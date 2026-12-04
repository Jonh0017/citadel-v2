<#
.SYNOPSIS
    Restaura o Debian do Citadel (backup wsl-debian.tar.gz) num disco que nao e o C:.

.DESCRIPTION
    Etapa 1 (Administrador, so na primeira vez): instala a plataforma do WSL sem distro
            (wsl --install --no-distribution). Pede reiniciar o Windows.
    Etapa 2 (usuario comum): confere o SHA-256 do backup, grava %UserProfile%\.wslconfig
            com o teto do Citadel e o swap no disco de destino, e importa o Debian
            (wsl --import) na pasta de destino. Disco virtual, Docker e imagens ficam la.

    Nao sobrescreve uma distro "Debian" ja existente nem um .wslconfig que nao seja do Citadel.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts\windows\Restore-CitadelWSL.ps1 -Backup E:\Backup-Citadel-2026-11-01 -Target E:\WSL
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Backup,
    [string]$Target = 'E:\WSL',
    [string]$Distro = 'Debian'
)

$ErrorActionPreference = 'Stop'

function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    (New-Object Security.Principal.WindowsPrincipal $id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Test-WslReady {
    $exe = Join-Path $env:SystemRoot 'System32\wsl.exe'
    if (-not (Test-Path $exe)) { return $false }
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try { $null = & $exe --status 2>&1 } catch { return $false } finally { $ErrorActionPreference = $old }
    return ($LASTEXITCODE -eq 0)
}

$tar = Join-Path $Backup 'wsl-debian.tar.gz'
$sum = Join-Path $Backup 'wsl-debian.tar.gz.sha256'
if (-not (Test-Path $tar)) { throw "Backup nao encontrado: $tar" }
if ($Target.Substring(0, 2) -ieq $env:SystemDrive) { throw "O destino $Target esta no disco do sistema. Use outro disco." }

# --- Etapa 1: plataforma do WSL ---------------------------------------------------------
if (-not (Test-WslReady)) {
    if (-not (Test-Admin)) {
        Write-Host 'O WSL nao esta instalado. Rode este script UMA vez como Administrador.' -ForegroundColor Yellow
        exit 2
    }
    Write-Host 'Instalando a plataforma do WSL (sem distro)...'
    & wsl.exe --install --no-distribution
    if ($LASTEXITCODE -ne 0) { throw "wsl --install falhou (codigo $LASTEXITCODE)." }
    Write-Host 'Pronto. REINICIE o Windows e rode este script de novo (sem Administrador).' -ForegroundColor Green
    exit 0
}

# --- Etapa 2a: conferir o backup --------------------------------------------------------
if (Test-Path $sum) {
    Write-Host 'Conferindo o SHA-256 do backup (3 GB, leva um tempo)...'
    $expected = ((Get-Content $sum -Raw).Trim() -split '\s+')[0].ToLower()
    $actual = (Get-FileHash $tar -Algorithm SHA256).Hash.ToLower()
    if ($expected -ne $actual) { throw "SHA-256 nao confere. Esperado $expected, obtido $actual." }
    Write-Host 'SHA-256 ok.' -ForegroundColor Green
} else {
    Write-Host 'Aviso: sem arquivo .sha256; pulando a conferencia.' -ForegroundColor Yellow
}

# --- Etapa 2b: .wslconfig com swap fora do C: -------------------------------------------
$cfgPath = Join-Path $env:USERPROFILE '.wslconfig'
$swap = (Join-Path $Target 'swap.vhdx') -replace '\\', '\\'
$cfg = @"
# Citadel (Optimize-CitadelHost.ps1)
# Teto do WSL para o servidor do Citadel nao disputar com jogos. Desfazer: -Remove -Apply
[wsl2]
memory=4GB
processors=4
swap=2GB
swapFile=$swap
guiApplications=false
telemetry=false

[general]
instanceIdleTimeout=-1
"@
if ((Test-Path $cfgPath) -and -not ((Get-Content $cfgPath -Raw) -match '^# Citadel')) {
    Write-Host "Ja existe um .wslconfig que nao e do Citadel; nao mexi. Sugestao:`n$cfg" -ForegroundColor Yellow
} else {
    [IO.File]::WriteAllText($cfgPath, $cfg.Replace("`r`n", "`n"), (New-Object Text.UTF8Encoding $false))
    Write-Host ".wslconfig gravado (swap em $Target)."
}

# --- Etapa 2c: importar o Debian --------------------------------------------------------
$list = (& wsl.exe --list --quiet) -replace "`0", '' | Where-Object { $_.Trim() }
if ($list -contains $Distro) {
    Write-Host "A distro '$Distro' ja existe; nada a importar." -ForegroundColor Yellow
} else {
    $dir = Join-Path $Target $Distro
    New-Item -ItemType Directory -Force $dir | Out-Null
    Write-Host "Importando o Debian em $dir (alguns minutos)..."
    & wsl.exe --import $Distro $dir $tar --version 2
    if ($LASTEXITCODE -ne 0) { throw "wsl --import falhou (codigo $LASTEXITCODE)." }
}

& wsl.exe --shutdown
$hostName = & wsl.exe -d $Distro -- hostname
$userName = & wsl.exe -d $Distro -- whoami
Write-Host "Debian no ar: $hostName / $userName (esperado: citadel / operador)" -ForegroundColor Green
Write-Host 'Proximo: pedir ao Claude para conferir (doctor, smoke e os testes).'
