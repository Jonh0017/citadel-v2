<#
.SYNOPSIS
    Citadel: limita o WSL para o servidor nao disputar memoria e processador com jogos.

.DESCRIPTION
    Grava %UserProfile%\.wslconfig (vale para todo o WSL deste usuario do Windows):
      memory / processors / swap   teto do servidor, pelo tamanho do PC (o Citadel
                                   usa ~0,5-1,5 GB; sem teto o WSL pode pegar
                                   metade da RAM e todos os nucleos)
      guiApplications=false        sem WSLg: o Citadel nao abre janelas do Linux
      telemetry=false              o WSL nao manda diagnostico para a Microsoft
      instanceIdleTimeout=-1       o Debian nao desliga sozinho quando ocioso

    Nao sobrescreve um .wslconfig que nao seja do Citadel (mostra a sugestao).
    -Apply reinicia o WSL na hora: o Citadel sai do ar por ~1 minuto e volta.
    Para a IA local (Fase 3, Ollama) o teto de memoria precisa subir.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\Optimize-CitadelHost.ps1 -Apply
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\Optimize-CitadelHost.ps1 -Remove -Apply
#>
param(
    [switch]$Apply,
    [switch]$Remove
)
$ErrorActionPreference = 'Stop'
$path = Join-Path $env:USERPROFILE '.wslconfig'
$marker = '# Citadel (Optimize-CitadelHost.ps1)'
$ours = (Test-Path $path) -and ((Get-Content $path -TotalCount 1) -eq $marker)

if ($Remove) {
    if ($ours) {
        Remove-Item $path
        Write-Host 'Limites do Citadel removidos do WSL.'
    } else {
        Write-Host 'Nada a remover: nao ha .wslconfig do Citadel.'
    }
} else {
    $cs = Get-CimInstance Win32_ComputerSystem
    $ramGB = [math]::Floor($cs.TotalPhysicalMemory / 1GB)
    $mem = if ($ramGB -ge 12) { 4 } else { 3 }
    $proc = [math]::Min(4, [math]::Max(2, [math]::Floor($cs.NumberOfLogicalProcessors / 4)))
    $content = @"
$marker
# Teto do WSL para o servidor do Citadel nao disputar com jogos. Desfazer: -Remove -Apply
[wsl2]
memory=${mem}GB
processors=$proc
swap=2GB
guiApplications=false
telemetry=false

[general]
instanceIdleTimeout=-1
"@
    if ((Test-Path $path) -and -not $ours) {
        Write-Host "Ja existe um $path que nao e do Citadel; nada foi mudado. Sugestao para juntar a ele:"
        Write-Host $content
        exit 1
    }
    Set-Content -Path $path -Value $content -Encoding Ascii
    Write-Host "Gravado $path (memoria ${mem} GB, $proc processadores)."
}

if ($Apply) {
    Write-Host 'Reiniciando o WSL (o Citadel volta em ~1 minuto)...'
    & (Join-Path $env:WINDIR 'System32\wsl.exe') --shutdown
    & (Join-Path $PSScriptRoot 'Start-Citadel.ps1') -NoBrowser
} else {
    Write-Host 'Vale a partir do proximo inicio do WSL (ou rode de novo com -Apply).'
}
