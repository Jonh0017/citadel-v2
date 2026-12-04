<#
.SYNOPSIS
    Citadel: cria o atalho "Citadel" (com o icone do Citadel) no menu Iniciar e,
    se ela nao estiver no OneDrive, na area de trabalho. Sem Administrador.

.DESCRIPTION
    O atalho roda Start-Citadel.ps1 -App: liga o servidor se for preciso e abre
    o Citadel numa janela de aplicativo, como o Discord. Para a barra de tarefas:
    botao direito no "Citadel" do menu Iniciar -> Fixar na barra de tarefas.

    Area de trabalho dentro do OneDrive: o atalho subiria para a nuvem pessoal e
    ligaria o Citadel a conta Microsoft (regra de anonimato) - entao fica so no
    menu Iniciar, que e local.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\Install-CitadelShortcut.ps1
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\Install-CitadelShortcut.ps1 -Remove
#>
param([switch]$Remove)
$ErrorActionPreference = 'Stop'

$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$start = Join-Path $PSScriptRoot 'Start-Citadel.ps1'
$icon = Join-Path $repo 'deploy\cinny\icons\citadel.ico'
if (-not (Test-Path $icon)) { throw "icone nao encontrado: $icon" }

$places = @([Environment]::GetFolderPath('Programs'))
$desktop = [Environment]::GetFolderPath('Desktop')
if ($desktop -match 'OneDrive') {
    Write-Host 'A area de trabalho esta no OneDrive: atalho so no menu Iniciar.'
} else {
    $places += $desktop
}

$shell = New-Object -ComObject WScript.Shell
foreach ($dir in $places) {
    $lnk = Join-Path $dir 'Citadel.lnk'
    if ($Remove) {
        if (Test-Path $lnk) { Remove-Item -LiteralPath $lnk; Write-Host "Removido: $lnk" }
        continue
    }
    $sc = $shell.CreateShortcut($lnk)
    $sc.TargetPath = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $sc.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Minimized -File `"$start`" -App"
    $sc.WorkingDirectory = $PSScriptRoot
    $sc.IconLocation = "$icon,0"
    $sc.Description = 'Citadel'
    $sc.WindowStyle = 7
    $sc.Save()
    Write-Host "Atalho criado: $lnk"
}
