<#
.SYNOPSIS
    Citadel para PC: monta o app do Windows (Electron) em dist\desktop.

.DESCRIPTION
    npm ci (versoes fixas do package-lock.json), empacota o app com o endereco do Citadel
    gravado dentro e gera um .zip para entregar a membros, com o SHA-256 ao lado.
    Sem assinatura digital (exigiria identificar o dono): na primeira vez o Windows avisa
    "O Windows protegeu o computador" - Mais informacoes > Executar assim mesmo.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File desktop\build.ps1
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File desktop\build.ps1 -Url https://chat.exemplo.dedyn.io
#>
param(
    [string]$Url = 'https://chat.citadel.localhost'
)
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$repo = Split-Path $root
Push-Location $root
try {
    # O IPv6 da rede de casa nao tem rota: sem isto os downloads podem travar (CLAUDE.md s10).
    $env:NODE_OPTIONS = '--dns-result-order=ipv4first'
    npm ci --no-audit --no-fund
    if ($LASTEXITCODE -ne 0) { throw 'npm ci falhou' }
    $appDir = node scripts/pack.mjs $Url | Select-Object -Last 1
    if ($LASTEXITCODE -ne 0) { throw 'o empacotamento falhou' }
    Copy-Item (Join-Path $root 'LEIA-ME.txt') $appDir
    $version = (Get-Content (Join-Path $root 'package.json') -Raw | ConvertFrom-Json).version
    $zip = Join-Path $repo "dist\desktop\Citadel-$version-win64.zip"
    if (Test-Path $zip) { Remove-Item $zip }
    Compress-Archive -Path $appDir -DestinationPath $zip
    $hash = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower()
    Set-Content -Path "$zip.sha256" -Value ($hash + '  ' + (Split-Path $zip -Leaf)) -Encoding Ascii
    Write-Host "App:     $appDir"
    Write-Host "Zip:     $zip"
    Write-Host "SHA-256: $hash"
} finally {
    Remove-Item Env:NODE_OPTIONS -ErrorAction SilentlyContinue
    Pop-Location
}
