<#
.SYNOPSIS
    Citadel: liga, confere ou desliga a plataforma neste PC (sem Administrador).

.DESCRIPTION
    Ligar: mantem o Debian (WSL2) vivo com um 'sleep infinity' oculto (o mesmo
    da tarefa Citadel-WSL), espera o Docker, roda 'citadel up' (sobe ou
    atualiza os conteineres) e 'citadel doctor' (checagem ponta a ponta) e abre
    o Citadel numa janela de aplicativo.

    -App e o modo do atalho (Install-CitadelShortcut.ps1): se o servidor ja
    esta pronto, abre na hora; se nao, liga primeiro. Sem o doctor, e erros
    aparecem numa janela de aviso.

    A janela usa um perfil proprio do Edge, fora da sincronizacao da conta
    pessoal: historico, senhas e a sessao do Citadel nao sobem para a conta
    Microsoft (regra de anonimato do CLAUDE.md). Sem trafego de fundo do
    navegador: a janela so fala com o Citadel.

    Modo de teste (*.citadel.localhost): na primeira vez pergunta se pode
    confiar no certificado de teste do servidor (o Windows confirma de novo).
    -UntrustDevCA tira esse certificado.

    Para ligar sozinho junto com o Windows, ate sem login, rode uma vez
    Register-CitadelBoot.ps1 (Administrador).

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\Start-Citadel.ps1
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\Start-Citadel.ps1 -App
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\Start-Citadel.ps1 -Status
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\Start-Citadel.ps1 -Stop
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\Start-Citadel.ps1 -UntrustDevCA
#>
param(
    [string]$Distro = 'Debian',
    [switch]$App,
    [switch]$Status,
    [switch]$Stop,
    [switch]$NoBrowser,
    [switch]$UntrustDevCA
)
$ErrorActionPreference = 'Stop'
# As mensagens do Debian chegam em UTF-8 (acentos).
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$wsl = Join-Path $env:WINDIR 'System32\wsl.exe'

function Invoke-Citadel {
    & $wsl -d $Distro -u root --exec /usr/local/sbin/citadel @args
    if ($LASTEXITCODE -ne 0) { throw "citadel $args falhou (codigo $LASTEXITCODE)" }
}

function Show-Notice([string]$Text, [int]$Seconds, [int]$Icon) {
    (New-Object -ComObject WScript.Shell).Popup($Text, $Seconds, 'Citadel', $Icon) | Out-Null
}

function Open-CitadelWindow([string]$Url, [bool]$Dev) {
    # Com o app para PC instalado (Install-CitadelApp.ps1), abre ele: sem a barra de
    # "compartilhando sua tela" do navegador e com a bandeja. Sem ele, a janela do Edge.
    $app = Join-Path $env:LOCALAPPDATA 'Programs\Citadel\Citadel.exe'
    if (Test-Path $app) { Start-Process -FilePath $app; return }
    $profileDir = Join-Path $env:LOCALAPPDATA 'Citadel\Navegador'
    $key = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe'
    $edge = (Get-ItemProperty -Path $key -ErrorAction SilentlyContinue).'(default)'
    if (-not $edge) { Start-Process $Url; return }
    # Sem trafego de fundo (atualizacao de componentes, listas, experimentos): pesa menos no jogo.
    $flags = @("--user-data-dir=`"$profileDir`"", '--no-first-run', '--no-default-browser-check',
        '--disable-background-networking')
    # Modo de teste: a voz chega ao WSL so pelo localhost (o firewall do Hyper-V bloqueia o resto)
    # e o Windows so liga loopback com loopback: o navegador precisa oferecer o proprio 127.0.0.1.
    if ($Dev) { $flags += '--allow-loopback-in-peer-connection' }
    Start-Process -FilePath $edge -ArgumentList ($flags + "--app=$Url")
}

# Modo de teste: o certificado vem de uma CA criada pelo proprio servidor (muda a cada reset-dev).
function Confirm-DevCATrust {
    $pem = (& $wsl -d $Distro -u root --exec cat /srv/citadel/data/caddy/caddy/pki/authorities/local/root.crt) -join "`n"
    if (-not $pem) { return }
    $file = Join-Path $env:TEMP 'citadel-teste.crt'
    Set-Content -Path $file -Value $pem -Encoding Ascii
    try {
        $cert = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2($file)
        if (Test-Path ('Cert:\CurrentUser\Root\' + $cert.Thumbprint)) { return }
        $msg = "Modo de teste: o Citadel usa um certificado proprio, criado neste PC.`n`n" +
            "Confiar nele (so neste usuario do Windows)? O Windows vai pedir confirmacao.`n" +
            'Para tirar depois: Start-Citadel.ps1 -UntrustDevCA'
        if ((New-Object -ComObject WScript.Shell).Popup($msg, 0, 'Citadel', 36) -ne 6) { return }
        try {
            Import-Certificate -FilePath $file -CertStoreLocation Cert:\CurrentUser\Root | Out-Null
        } catch {
            Show-Notice 'Sem o certificado de teste o navegador vai avisar que a conexao nao e segura.' 8 48
        }
    } finally {
        Remove-Item $file -ErrorAction SilentlyContinue
    }
}

try {
    if ($UntrustDevCA) {
        Get-ChildItem Cert:\CurrentUser\Root | Where-Object { $_.Subject -like 'CN=Caddy Local Authority*' } | Remove-Item
        Write-Host 'Certificados de teste do Citadel removidos deste usuario do Windows.'
        return
    }
    if ($Stop) {
        Invoke-Citadel down
        Write-Host 'Citadel desligado (os dados ficam). Para ligar de novo: Start-Citadel.ps1'
        return
    }
    if ($Status) {
        Invoke-Citadel doctor
        return
    }

    # O WSL desliga a distro ociosa e os conteineres caem junto: um processo vivo a segura.
    $alive = Get-CimInstance Win32_Process -Filter "Name = 'wsl.exe'" |
        Where-Object { $_.CommandLine -like '*sleep infinity*' }
    if (-not $alive) {
        Start-Process -FilePath $wsl -ArgumentList "-d $Distro -u root --exec /bin/sleep infinity" -WindowStyle Hidden
    }

    Write-Host 'Esperando o Docker...'
    $deadline = (Get-Date).AddMinutes(2)
    while ($true) {
        & $wsl -d $Distro -u root --exec systemctl is-active --quiet docker
        if ($LASTEXITCODE -eq 0) { break }
        if ((Get-Date) -gt $deadline) {
            throw "o Docker nao subiu em 2 minutos (veja: wsl -d $Distro -u root -- systemctl status docker)"
        }
        Start-Sleep -Seconds 2
    }

    $ready = $false
    if ($App) {
        & $wsl -d $Distro -u root --exec /usr/local/sbin/citadel ready
        $ready = ($LASTEXITCODE -eq 0)
        if (-not $ready) { Show-Notice 'Ligando o Citadel... na primeira vez leva cerca de 1 minuto.' 4 64 }
    }
    if (-not $ready) { Invoke-Citadel up }
    if (-not $App) { Invoke-Citadel doctor }

    $domain = (& $wsl -d $Distro -u root --exec cat /srv/citadel/data/.server_name | Select-Object -First 1).Trim()
    $url = "https://chat.$domain"
    Write-Host ''
    Write-Host "Citadel no ar: $url"
    if (-not $NoBrowser) {
        $dev = $domain -like '*.localhost'
        if ($dev) { Confirm-DevCATrust }
        Open-CitadelWindow $url $dev
    }
} catch {
    if ($App) { Show-Notice "O Citadel nao ligou: $($_.Exception.Message)" 0 16 }
    throw
}
