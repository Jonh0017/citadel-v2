<#
.SYNOPSIS
    Citadel: auditoria SOMENTE LEITURA do host Windows (CLAUDE.md, secao 5).

.DESCRIPTION
    Nao altera nada. Mostra OK / ATENCAO para cada item do endurecimento.
    Alguns itens (BitLocker) so aparecem completos rodando como Administrador.
#>
$ErrorActionPreference = 'SilentlyContinue'
$rows = New-Object System.Collections.Generic.List[object]
function Add-Row([string]$item, [bool]$ok, [string]$detail) {
    $rows.Add([pscustomobject]@{ Status = $(if ($ok) { 'OK' } else { 'ATENCAO' }); Item = $item; Detalhe = $detail })
}

# Conta local x conta Microsoft
$lu = Get-LocalUser -Name $env:USERNAME
if ($lu) { Add-Row 'Conta local (sem conta Microsoft)' ($lu.PrincipalSource -eq 'Local') "origem: $($lu.PrincipalSource)" }
else { Add-Row 'Conta local (sem conta Microsoft)' $false 'usuario nao e local (provavel conta Microsoft)' }

# BitLocker
$bl = Get-BitLockerVolume -MountPoint 'C:'
if ($bl) { Add-Row 'BitLocker no C:' ($bl.ProtectionStatus -eq 'On') "protecao: $($bl.ProtectionStatus), $($bl.EncryptionPercentage)%" }
else { Add-Row 'BitLocker no C:' $false 'nao consegui ler (rode como Administrador)' }

# RDP
$rdp = (Get-ItemProperty 'HKLM:\System\CurrentControlSet\Control\Terminal Server').fDenyTSConnections
Add-Row 'RDP desligado' ($rdp -eq 1) "fDenyTSConnections=$rdp"

# Servidor SMB (compartilhamento de arquivos)
$smb = Get-Service -Name LanmanServer
Add-Row 'Servidor SMB parado' ($smb.Status -ne 'Running') "LanmanServer: $($smb.Status) / $($smb.StartType)"

# Firewall
foreach ($p in Get-NetFirewallProfile) {
    Add-Row "Firewall perfil $($p.Name)" ($p.Enabled -and $p.DefaultInboundAction -ne 'Allow') "ativo=$($p.Enabled), entrada=$($p.DefaultInboundAction)"
}

# Telemetria
$tel = (Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection').AllowTelemetry
Add-Row 'Telemetria no minimo' ($null -ne $tel -and $tel -le 1) "AllowTelemetry=$(if ($null -eq $tel) { 'padrao (nao definido)' } else { $tel })"

# OneDrive sincronizando Documentos (o repo esta la)
$docs = [Environment]::GetFolderPath('MyDocuments')
Add-Row 'Documentos fora do OneDrive' ($docs -notmatch 'OneDrive') "Documentos = $docs"

# WSL
$env:WSL_UTF8 = '1'
$distros = (wsl.exe -l -q) -join ','
Add-Row 'Distro Debian no WSL2' ($distros -match 'Debian') "distros: $distros"

# Tarefa de boot
$task = Get-ScheduledTask -TaskName 'Citadel-WSL'
Add-Row 'Tarefa de boot Citadel-WSL' ($null -ne $task) $(if ($task) { "estado: $($task.State)" } else { 'nao registrada (scripts\windows\Register-CitadelBoot.ps1)' })

# IPv6 quebrado (enderecos globais sem rota) atrasa conexoes
$v6 = Get-NetIPAddress -AddressFamily IPv6 | Where-Object { $_.IPAddress -match '^[23]' -and $_.AddressState -eq 'Preferred' }
if ($v6) {
    $okv6 = Test-Connection -ComputerName '2606:4700:4700::1111' -Count 1 -Quiet
    Add-Row 'IPv6 funcional (ou ausente)' $okv6 $(if ($okv6) { 'IPv6 com rota' } else { 'ha IPv6 global SEM rota: corrigir no roteador ou desativar IPv6 no adaptador' })
} else { Add-Row 'IPv6 funcional (ou ausente)' $true 'sem IPv6 global' }

# Horario ativo do Windows Update
$wu = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings'
Add-Row 'Windows Update com horario ativo' ($null -ne $wu.ActiveHoursStart) "inicio=$($wu.ActiveHoursStart) fim=$($wu.ActiveHoursEnd)"

$rows | Format-Table -AutoSize -Wrap
