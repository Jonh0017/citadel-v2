<#
.SYNOPSIS
    Citadel: teste de interface rodando no WINDOWS (Edge headless), como a janela do Citadel.

.DESCRIPTION
    O run.sh testa de dentro do servidor (WSL). Este testa o caminho que o PC usa de verdade:
    Windows -> localhost -> WSL. Dois Edge headless entram no canal de voz e o LiveKit tem de
    ver os dois com a midia conectada; com -Hold, a chamada fica no ar e e conferida a cada 15 s.

    Usa os usuarios de TESTE e a CA de teste: copiados para uma pasta temporaria, apagada no
    fim. Nada aparece na tela. Modo dev apenas.

    Binario (compilar uma vez):
      $env:GOOS='windows'; go -C tests/e2e build -trimpath -o ../../dist/e2e-windows-amd64.exe .

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File tests\e2e\run-windows.ps1 -Hold 6m
#>
param(
    [string]$Hold = '0s',
    [string]$Distro = 'Debian'
)
$ErrorActionPreference = 'Stop'
$wsl = Join-Path $env:WINDIR 'System32\wsl.exe'
$repo = Split-Path (Split-Path $PSScriptRoot)
$bin = Join-Path $repo 'dist\e2e-windows-amd64.exe'
if (-not (Test-Path $bin)) { throw "binario ausente: $bin (veja o cabecalho deste script)" }
$edge = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe').'(default)'
$out = Join-Path $env:TEMP 'citadel-e2e-windows'
$work = Join-Path $env:TEMP ('citadel-e2e-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $out | Out-Null
New-Item -ItemType Directory $work | Out-Null
try {
    & $wsl -d $Distro -u root --exec cat /srv/citadel/dev-credentials.txt |
        Set-Content -Encoding Ascii (Join-Path $work 'creds')
    & $wsl -d $Distro -u root --exec cat /srv/citadel/data/caddy/caddy/pki/authorities/local/root.crt |
        Set-Content -Encoding Ascii (Join-Path $work 'ca.crt')
    foreach ($line in (& $wsl -d $Distro -u root --exec grep -E '^(CITADEL_MODE|CITADEL_DOMAIN|LIVEKIT_API_KEY|LIVEKIT_API_SECRET)=' /srv/citadel/.env)) {
        $k, $v = $line -split '=', 2
        Set-Item -Path "Env:$k" -Value $v
    }
    if ($env:CITADEL_MODE -ne 'dev') { throw 'o teste de interface so roda no modo dev' }
    Get-ChildItem $out -File | Remove-Item
    & $bin -browser $edge -creds (Join-Path $work 'creds') -ca (Join-Path $work 'ca.crt') -out $out -hold $Hold
    if ($LASTEXITCODE -ne 0) { throw "e2e falhou (codigo $LASTEXITCODE); capturas em $out" }
    Write-Host "capturas em $out"
} finally {
    Remove-Item Env:LIVEKIT_API_KEY, Env:LIVEKIT_API_SECRET -ErrorAction SilentlyContinue
    Remove-Item -Recurse -Force $work
}
