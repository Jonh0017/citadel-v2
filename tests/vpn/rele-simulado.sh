#!/usr/bin/env bash
# Citadel — teste do caminho B (VPS relé cego), com ou sem VPS de verdade. Rodar como root.
#
#   bash tests/vpn/rele-simulado.sh              ENSAIO (só modo dev, VPN no caminho A): a "VPS" é um
#                                                contêiner Ubuntu com systemd e o firewall das imagens
#                                                da Oracle; o relay-provision a configura por SSH, um
#                                                membro simulado entra por ela, e ela é reiniciada para
#                                                provar que tudo volta sozinho
#   bash tests/vpn/rele-simulado.sh --real <IP>  VPS DE VERDADE já provisionada: um membro simulado
#                                                sai pela internet, entra pela VPS e volta pelo túnel
#
# No ensaio a VPN volta ao caminho anterior no fim. Tudo o que o teste cria (contêineres, rede,
# peer) é removido ao sair. A "VPS" do ensaio é um contêiner privilegiado: só para este teste.
set -euo pipefail

ROOT=/srv/citadel
VPN=$ROOT/vpn
NET=citadel-rele-teste
SUBNET=172.31.250.0/24
FAKE_VPS=172.31.250.10
MEMBRO_IP=172.31.250.20
PEER=teste-rele
PEER_IP=10.73.0.249
UBUNTU=docker.io/library/ubuntu:24.04@sha256:fe81560990fae86dc4743202b2cb4d3df98d0bcf949173cecef15ce1127ef852
DEBIAN=docker.io/library/debian:trixie-slim@sha256:62bd423aeee912639ca8ee681c2b762cb3e25137e0a92b20be455898a9f034ad
fails=0

ok() { printf '  ok     %s\n' "$1"; }
bad() {
  printf '  FALHA  %s\n' "$1"
  fails=$((fails + 1))
}
check() { # descrição comando...
  local desc=$1
  shift
  if "$@" >/dev/null 2>&1; then ok "$desc"; else bad "$desc"; fi
}
refute() { # descrição comando... (tem de FALHAR)
  local desc=$1
  shift
  if "$@" >/dev/null 2>&1; then bad "$desc"; else ok "$desc"; fi
}
die() { echo "erro: $*" >&2; exit 1; }
vps() { docker exec citadel-rele-vps "$@"; }
membro() { docker exec citadel-rele-membro "$@"; }

[[ $EUID -eq 0 ]] || die "rode como root"
mode=ensaio vps_ip=$FAKE_VPS
if [[ ${1:-} == --real ]]; then
  mode=real vps_ip="${2:-}"
  [[ $vps_ip =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]] || die "uso: rele-simulado.sh --real <IP-da-VPS>"
fi
set -a
# shellcheck source=/dev/null
. "$ROOT/.env"
set +a
ip link show wg0 >/dev/null 2>&1 || die "wg0 não está no ar"
old_endpoint="$(<"$VPN/endpoint")"
if [[ $mode == ensaio ]]; then
  [[ $CITADEL_MODE == dev ]] || die "o ensaio troca a VPN de caminho: só no modo dev (na produção use --real)"
  systemctl is-enabled --quiet wg-quick@wg-relay 2>/dev/null && die "a VPN já está no caminho B: use --real <IP>"
else
  systemctl is-active --quiet wg-quick@wg-relay || die "o túnel até a VPS (wg-relay) não está no ar"
  [[ $old_endpoint == "$vps_ip:51820" ]] || die "o endpoint dos membros é $old_endpoint, não $vps_ip:51820"
fi

work="$(mktemp -d)"
cleanup() {
  set +e
  docker rm -f citadel-rele-vps citadel-rele-membro citadel-rele-alvo >/dev/null 2>&1
  docker network rm "$NET" >/dev/null 2>&1
  if grep -qxF "# $PEER" "$VPN/wg0.conf" 2>/dev/null; then citadel vpn-revoke "$PEER" >/dev/null; fi
  if [[ $mode == ensaio ]]; then
    # De volta ao caminho A (endpoint, MTU 1420, wg-relay desligado) e ao wg-relay.conf de antes.
    citadel vpn-direct "${old_endpoint%:*}" >/dev/null
    if [[ -f $work/wg-relay.conf ]]; then install -m 0600 "$work/wg-relay.conf" "$VPN/wg-relay.conf"; fi
    ssh-keygen -q -R "$FAKE_VPS" -f "$VPN/ssh/known_hosts" >/dev/null 2>&1
    rm -f "$VPN/ssh/known_hosts.old"
  fi
  rm -rf "$work"
}
trap cleanup EXIT
[[ -f $VPN/wg-relay.conf ]] && cp -a "$VPN/wg-relay.conf" "$work/"

echo "### preparando ($mode)"
docker rm -f citadel-rele-vps citadel-rele-membro citadel-rele-alvo >/dev/null 2>&1 || true
docker network rm "$NET" >/dev/null 2>&1 || true
docker network create --subnet "$SUBNET" -o com.docker.network.bridge.enable_icc=true "$NET" >/dev/null

install -d "$work/membro"
cat >"$work/membro/Dockerfile" <<EOF
FROM $DEBIAN
RUN apt-get update -q && apt-get install -y -q --no-install-recommends wireguard-tools iproute2 iputils-ping curl ca-certificates \
 && rm -rf /var/lib/apt/lists/*
EOF
docker build -q -t citadel/rele-membro:local "$work/membro" >/dev/null

if [[ $mode == ensaio ]]; then
  install -d "$work/vps"
  # Igual às imagens Ubuntu da Oracle: usuário 'ubuntu' com sudo sem senha, root sem login e o
  # firewall que só aceita SSH (REJECT no fim de INPUT/FORWARD; cadeia que protege o disco iSCSI).
  cat >"$work/vps/rules.v4" <<'EOF'
*filter
:INPUT ACCEPT [0:0]
:FORWARD ACCEPT [0:0]
:OUTPUT ACCEPT [0:0]
:InstanceServices - [0:0]
-A INPUT -m state --state RELATED,ESTABLISHED -j ACCEPT
-A INPUT -p icmp -j ACCEPT
-A INPUT -i lo -j ACCEPT
-A INPUT -p udp --sport 123 -j ACCEPT
-A INPUT -p tcp -m state --state NEW -m tcp --dport 22 -j ACCEPT
-A INPUT -j REJECT --reject-with icmp-host-prohibited
-A FORWARD -j REJECT --reject-with icmp-host-prohibited
-A OUTPUT -d 169.254.0.0/16 -j InstanceServices
-A InstanceServices -d 169.254.0.2/32 -p tcp -m owner --uid-owner 0 -m tcp --dport 3260 -j ACCEPT
-A InstanceServices -d 169.254.2.0/24 -p tcp -m owner --uid-owner 0 -m tcp --dport 3260 -j ACCEPT
-A InstanceServices -d 169.254.169.254/32 -p udp -m udp --dport 53 -j ACCEPT
-A InstanceServices -d 169.254.169.254/32 -p tcp -m tcp --dport 80 -j ACCEPT
-A InstanceServices -d 169.254.0.0/16 -p tcp -m tcp -j REJECT --reject-with tcp-reset
-A InstanceServices -d 169.254.0.0/16 -p udp -m udp -j REJECT --reject-with icmp-port-unreachable
COMMIT
EOF
  # O contêiner é privilegiado (systemd + WireGuard + nftables): nada de udev, relógio, módulos
  # nem sysctl globais mexendo no kernel do servidor.
  cat >"$work/vps/Dockerfile" <<EOF
FROM $UBUNTU
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update -q && apt-get install -y -q --no-install-recommends systemd systemd-sysv openssh-server sudo \
      iproute2 iptables iptables-persistent procps iputils-ping ca-certificates \
 && rm -rf /var/lib/apt/lists/* /etc/sysctl.d/*.conf /usr/lib/sysctl.d/*.conf \
 && systemctl mask systemd-udevd.service systemd-udevd-kernel.socket systemd-udevd-control.socket \
      systemd-udev-trigger.service systemd-timesyncd.service systemd-modules-load.service console-getty.service \
 && (id ubuntu >/dev/null 2>&1 || useradd -m -s /bin/bash ubuntu) \
 && printf 'ubuntu ALL=(ALL) NOPASSWD:ALL\n' >/etc/sudoers.d/90-cloud-init-users \
 && install -d -m 0700 -o ubuntu -g ubuntu /home/ubuntu/.ssh \
 && systemctl enable netfilter-persistent
COPY rules.v4 /etc/iptables/rules.v4
STOPSIGNAL SIGRTMIN+3
CMD ["/sbin/init"]
EOF
  docker build -q -t citadel/rele-vps:local "$work/vps" >/dev/null
  docker run -d --name citadel-rele-vps --hostname relay --privileged --cgroupns=private \
    --security-opt no-new-privileges=false --tmpfs /run --tmpfs /run/lock \
    --network "$NET" --ip "$FAKE_VPS" citadel/rele-vps:local >/dev/null
  timeout 90 docker exec citadel-rele-vps systemctl is-system-running --wait >/dev/null 2>&1 || true
  install -m 0600 "$VPN/ssh/relay_ed25519.pub" "$work/authorized_keys"
  docker cp "$work/authorized_keys" citadel-rele-vps:/home/ubuntu/.ssh/authorized_keys >/dev/null
  vps chown ubuntu:ubuntu /home/ubuntu/.ssh/authorized_keys

  echo "### a VPS antes: o firewall da Oracle barra a VPN"
  check "REJECT da Oracle ativo em INPUT e FORWARD" sh -c "docker exec citadel-rele-vps iptables -S | grep -c -- '-j REJECT --reject-with icmp-host-prohibited' | grep -qx 2"

  echo "### provisionando por SSH (citadel relay-provision $FAKE_VPS ubuntu)"
  if citadel relay-provision "$FAKE_VPS" ubuntu >"$work/provision.log" 2>&1; then
    ok "relay-provision terminou com handshake"
  else
    bad "relay-provision falhou (log abaixo)"
    sed 's/^/         /' "$work/provision.log"
    exit 1
  fi

  echo "### a VPS depois"
  refute "REJECT da Oracle removido" sh -c "docker exec citadel-rele-vps iptables -S | grep -q -- '-j REJECT --reject-with icmp-host-prohibited'"
  check "proteção do disco (InstanceServices) mantida" sh -c "docker exec citadel-rele-vps iptables -S InstanceServices | grep -q 3260"
  check "SSH só com chave" sh -c "docker exec citadel-rele-vps sshd -T | grep -qx 'passwordauthentication no'"
  check "SSH com limite de tentativas" sh -c "docker exec citadel-rele-vps nft list chain inet relay input | grep -q 'limit rate 10/minute'"
  check "logs só na memória (journal volátil)" sh -c "docker exec citadel-rele-vps journalctl --header | grep -q '/run/log/journal'"
  check "atualizações automáticas com reinício às 05:00" vps grep -q 'Automatic-Reboot-Time "05:00"' /etc/apt/apt.conf.d/52citadel-relay
fi

# Alvo: um serviço publicado no IP da VPN (no modo dev o Caddy escuta só no 127.0.0.1).
use_alvo=0
if [[ $CITADEL_BIND_IP != 10.73.0.1 ]]; then
  use_alvo=1
  alvo_img="$(docker compose -f "$ROOT/compose.yaml" --env-file "$ROOT/.env" config --images | grep element-web)"
  docker run -d --name citadel-rele-alvo -e ELEMENT_WEB_PORT=8080 -p 10.73.0.1:443:8080 "$alvo_img" >/dev/null
fi

membro_up() {
  citadel vpn-peer "$PEER" "$PEER_IP" >/dev/null
  docker run -d --name citadel-rele-membro --cap-add NET_ADMIN --network "$NET" --ip "$MEMBRO_IP" \
    citadel/rele-membro:local sleep infinity >/dev/null
  wg-quick strip "$VPN/peers/$PEER.conf" >"$work/membro.conf"
  docker cp "$work/membro.conf" citadel-rele-membro:/membro.conf >/dev/null
  mtu="$(awk '$1 == "MTU" {print $3; exit}' "$VPN/wg0.conf")"
  membro sh -c "ip link add wg-m type wireguard && wg setconf wg-m /membro.conf && ip addr add $PEER_IP/32 dev wg-m \
    && ip link set wg-m mtu $mtu up && ip route add 10.73.0.0/24 dev wg-m"
}

caminho_do_membro() {
  local pub code
  check "membro alcança o servidor pela VPS (ping)" membro ping -c 3 -W 3 10.73.0.1
  pub="$(awk '$1 == "PrivateKey" {print $3}' "$VPN/peers/$PEER.conf" | wg pubkey)"
  if wg show wg0 latest-handshakes | awk -v k="$pub" '$1 == k && $2 > 0' | grep -q .; then
    ok "handshake do membro com o wg0 (via VPS)"
  else bad "sem handshake do membro"; fi
  check "pacote do tamanho do MTU ($mtu) passa pelos dois túneis" membro ping -c 1 -W 3 -M 'do' -s $((mtu - 28)) 10.73.0.1
  if ((use_alvo)); then
    code="$(membro curl -s -o /dev/null -m 8 -w '%{http_code}' http://10.73.0.1:443/ || true)"
  else
    code="$(membro curl -s -o /dev/null -m 8 -w '%{http_code}' --resolve "chat.$CITADEL_DOMAIN:443:10.73.0.1" "https://chat.$CITADEL_DOMAIN/" || true)"
  fi
  if [[ $code == 200 ]]; then ok "porta 443 do Citadel pela VPS ($code)"; else bad "porta 443 pela VPS (veio '$code')"; fi
}

echo "### membro simulado entrando por $vps_ip:51820"
membro_up
caminho_do_membro

if [[ $mode == ensaio ]]; then
  echo "### a VPS não enxerga a casa (só entrega UDP ao WireGuard)"
  refute "VPS não pinga o servidor pelo túnel" vps ping -c 1 -W 2 10.74.0.2
  refute "VPS não abre conexão com o servidor pelo túnel (443)" vps timeout 3 bash -c '</dev/tcp/10.74.0.2/443'

  echo "### reiniciando a VPS (atualização de kernel, queda da Oracle...)"
  docker restart -t 10 citadel-rele-vps >/dev/null
  timeout 90 docker exec citadel-rele-vps systemctl is-system-running --wait >/dev/null 2>&1 || true
  refute "depois do reinício o REJECT da Oracle não volta" sh -c "docker exec citadel-rele-vps iptables -S | grep -q -- '-j REJECT --reject-with icmp-host-prohibited'"
  check "depois do reinício as regras do relé voltam" vps nft list table inet relay
  check "depois do reinício o túnel volta" vps systemctl is-active --quiet wg-quick@wg-relay
  # A casa só refaz o handshake quando o keepalive (25 s) fica sem resposta: até ~40 s.
  for _ in $(seq 1 60); do membro ping -c 1 -W 1 10.73.0.1 >/dev/null 2>&1 && break; sleep 1; done
  caminho_do_membro
fi

echo
if ((fails == 0)); then echo "==> caminho B ok ($mode)"; else echo "==> $fails falha(s)"; exit 1; fi
