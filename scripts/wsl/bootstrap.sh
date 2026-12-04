#!/usr/bin/env bash
# Citadel v2 — prepara o Debian (WSL2 hoje, Debian nativo amanhã) como servidor.
# Rodar como root, uma vez (é idempotente):
#   wsl -d Debian -u root --cd <repo> -- bash scripts/wsl/bootstrap.sh operador
# O nome do usuário é neutro de propósito: nada no servidor deriva da identidade do dono.
set -euo pipefail

ADMIN_USER="${1:-}"
DOCKER_GPG_FPR="9DC858229FC7DD38854AE2D88D81803C0EBFCD88" # chave oficial do repo apt da Docker

[[ $EUID -eq 0 ]] || { echo "rode como root" >&2; exit 1; }
log() { printf '\n==> %s\n' "$*"; }
is_wsl() { grep -qi microsoft /proc/sys/kernel/osrelease 2>/dev/null; }

export DEBIAN_FRONTEND=noninteractive

log "Pacotes base"
apt-get update -q
apt-get install -y -q --no-install-recommends \
  ca-certificates curl gnupg gettext-base jq rsync openssl iproute2 sudo openssh-client \
  wireguard-tools nftables age \
  unattended-upgrades apt-listchanges

log "Docker Engine (repositório oficial, chave verificada por fingerprint)"
install -m 0755 -d /etc/apt/keyrings
if [[ ! -s /etc/apt/keyrings/docker.asc ]]; then
  curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc
fi
fpr="$(gpg --show-keys --with-colons /etc/apt/keyrings/docker.asc 2>/dev/null | awk -F: '/^fpr/ {print $10; exit}')"
if [[ $fpr != "$DOCKER_GPG_FPR" ]]; then
  echo "ERRO: fingerprint da chave da Docker não confere ($fpr)" >&2
  rm -f /etc/apt/keyrings/docker.asc
  exit 1
fi
chmod a+r /etc/apt/keyrings/docker.asc
# shellcheck source=/dev/null
. /etc/os-release
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/debian ${VERSION_CODENAME} stable" \
  >/etc/apt/sources.list.d/docker.list
apt-get update -q
apt-get install -y -q docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

log "Daemon Docker: logs rotativos, no-new-privileges, sem IPv6"
install -d -m 0755 /etc/docker
cat >/etc/docker/daemon.json <<'EOF'
{
  "log-driver": "local",
  "log-opts": { "max-size": "10m", "max-file": "3" },
  "live-restore": true,
  "no-new-privileges": true,
  "icc": false,
  "ipv6": false
}
EOF
systemctl enable docker >/dev/null
systemctl restart docker

log "Atualizações automáticas de segurança (Debian-Security)"
cat >/etc/apt/apt.conf.d/20auto-upgrades <<'EOF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
EOF

log "Buffers UDP maiores (recomendação do LiveKit para mídia)"
cat >/etc/sysctl.d/90-citadel.conf <<'EOF'
net.core.rmem_max = 5000000
net.core.wmem_max = 5000000
EOF
sysctl -q --system

log "WireGuard carregado no boot (túnel de saída até a fachada pública)"
echo wireguard >/etc/modules-load.d/citadel-wireguard.conf
modprobe wireguard || echo "aviso: modprobe wireguard falhou — conferir o kernel" >&2

if [[ -n $ADMIN_USER ]]; then
  log "Usuário administrativo: $ADMIN_USER (senha bloqueada até o dono definir)"
  if ! id "$ADMIN_USER" >/dev/null 2>&1; then
    useradd --create-home --shell /bin/bash --uid 1000 --groups sudo "$ADMIN_USER"
    passwd --lock "$ADMIN_USER" >/dev/null
  fi
fi

if is_wsl; then
  log "WSL: systemd ligado, hostname neutro, interop com o Windows desligado"
  {
    printf '[boot]\nsystemd=true\n\n'
    printf '[network]\n# Hostname neutro: o nome do PC Windows nunca entra no servidor.\n'
    printf 'hostname=citadel\ngenerateHosts=true\n\n'
    printf '[interop]\n# O Linux não executa programas do Windows: um contêiner que escape não alcança o host.\n'
    printf 'enabled=false\nappendWindowsPath=false\n'
    [[ -n $ADMIN_USER ]] && printf '\n[user]\ndefault=%s\n' "$ADMIN_USER"
  } >/etc/wsl.conf
  echo "(aplica no próximo start da distro: wsl --terminate Debian)"
fi

log "Diretório raiz do Citadel"
install -d -m 0750 /srv/citadel

log "Pronto"
docker version --format 'Docker Engine {{.Server.Version}}'
docker compose version
wg --version
