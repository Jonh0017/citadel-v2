#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Citadel: liga o Debian (WSL2) no boot do Windows e o mantem vivo.

.DESCRIPTION
    O WSL desliga a distro quando ninguem a usa (os conteineres caem junto).
    Esta tarefa agendada roda no boot, como o seu usuario e SEM guardar senha
    (LogonType S4U), e deixa um 'sleep infinity' rodando no Debian.
    Com systemd + Docker (restart: unless-stopped) a stack do Citadel sobe sozinha.

    Se a sua versao do WSL nao iniciar sem login, rode de novo com -AtLogon
    (a tarefa passa a disparar quando voce entra no Windows).

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\Register-CitadelBoot.ps1
#>
param(
    [string]$Distro = 'Debian',
    [string]$TaskName = 'Citadel-WSL',
    [switch]$AtLogon
)
$ErrorActionPreference = 'Stop'

$user = "$env:USERDOMAIN\$env:USERNAME"
$wsl = Join-Path $env:WINDIR 'System32\wsl.exe'
$action = New-ScheduledTaskAction -Execute $wsl -Argument "-d $Distro -u root --exec /bin/sleep infinity"

if ($AtLogon) {
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
    $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
} else {
    $trigger = New-ScheduledTaskTrigger -AtStartup
    $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType S4U -RunLevel Limited
}

$settings = New-ScheduledTaskSettingsSet `
    -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
    -ExecutionTimeLimit ([TimeSpan]::Zero) `
    -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1)

Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger `
    -Principal $principal -Settings $settings -Force `
    -Description 'Citadel: mantem o Debian (WSL2) e a stack no ar' | Out-Null
Start-ScheduledTask -TaskName $TaskName

Write-Host "Tarefa '$TaskName' registrada e iniciada."
Write-Host "Teste: reinicie o PC e, ANTES de logar, abra o Citadel de outro aparelho (pela internet)."
