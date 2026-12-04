#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Citadel: prepara o Windows para a VPN direta (caminho A: IP fixo + port-forward, sem VPS).

.DESCRIPTION
    1. Coloca o WSL em modo de rede "mirrored": o WSL passa a receber o UDP que chega no PC.
    2. Firewall do Hyper-V (e ele que filtra o trafego do WSL): bloqueia TODA entrada por
       padrao e libera somente UDP 51820 (WireGuard - silencioso para quem nao tem chave).
    3. Reinicia o WSL e mostra o IP local do PC para o port-forward no roteador.

    Rode SO quando a operadora entregar o IP fixo. Para desfazer: -Undo.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\Enable-CitadelDirect.ps1
#>
param([switch]$Undo)
$ErrorActionPreference = 'Stop'

$wslVm = '{40E0AC32-46A5-438A-A0B2-2B479E8F2E90}'   # VMCreatorId fixo do WSL
$ruleName = 'Citadel-WireGuard'
$cfg = Join-Path $env:USERPROFILE '.wslconfig'

function Set-WslNetworking([string]$mode) {
    $lines = @()
    if (Test-Path $cfg) { $lines = @(Get-Content $cfg | Where-Object { $_ -notmatch '^\s*networkingMode\s*=' }) }
    if (-not ($lines -match '^\s*\[wsl2\]\s*$')) { $lines = @('[wsl2]') + $lines }
    if ($mode) {
        $out = @()
        foreach ($l in $lines) { $out += $l; if ($l -match '^\s*\[wsl2\]\s*$') { $out += "networkingMode=$mode" } }
        $lines = $out
    }
    Set-Content -Path $cfg -Value $lines -Encoding ASCII
}

if ($Undo) {
    Remove-NetFirewallHyperVRule -Name $ruleName -ErrorAction SilentlyContinue
    Set-WslNetworking ''
    wsl.exe --shutdown
    Write-Host 'Desfeito: regra removida e WSL de volta ao modo NAT.'
    return
}

Write-Host '1) WSL em modo mirrored'
Set-WslNetworking 'mirrored'

Write-Host '2) Firewall do Hyper-V: entrada bloqueada por padrao; so UDP 51820 liberado'
Set-NetFirewallHyperVVMSetting -Name $wslVm -Enabled True -DefaultInboundAction Block
Remove-NetFirewallHyperVRule -Name $ruleName -ErrorAction SilentlyContinue
New-NetFirewallHyperVRule -Name $ruleName -DisplayName 'Citadel WireGuard (UDP 51820)' `
    -Direction Inbound -VMCreatorId $wslVm -Protocol UDP -LocalPorts 51820 -Action Allow | Out-Null

Write-Host '3) Reiniciando o WSL'
wsl.exe --shutdown

$net = Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway } | Select-Object -First 1
Write-Host ''
Write-Host 'No roteador (pagina de administracao no gateway abaixo):'
Write-Host "  - gateway (roteador): $($net.IPv4DefaultGateway.NextHop)"
Write-Host "  - reserve no DHCP o IP deste PC: $($net.IPv4Address.IPAddress)"
Write-Host "  - encaminhe UDP 51820 -> $($net.IPv4Address.IPAddress):51820 (somente UDP, somente essa porta)"
Write-Host '  - nada de DMZ e deixe o UPnP desligado'
Write-Host 'Depois, no Debian (root): citadel vpn-direct <IP-fixo-publico>'
