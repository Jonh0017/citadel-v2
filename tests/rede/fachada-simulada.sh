#!/usr/bin/env bash
# Citadel v2 — teste da FACHADA PÚBLICA (VPS que repassa só 443/tcp, 7881/tcp e 7882/udp até a
# casa pelo túnel wg-relay), com ou sem VPS de verdade. Rodar como root no servidor.
#
#   bash tests/rede/fachada-simulada.sh              ENSAIO (só modo dev, sem fachada ligada): a "VPS" é
#                                                    um contêiner Ubuntu com systemd e o firewall das
#                                                    imagens da Oracle; o relay-provision a configura por
#                                                    SSH; um membro SEM VPN, numa "internet" de teste,
#                                                    entra por ela; a VPS tenta alcançar o resto da casa;
#                                                    e é reiniciada para provar que tudo volta sozinho
#   bash tests/rede/fachada-simulada.sh --real <IP>  VPS DE VERDADE (produção): um membro simulado sai
#                                                    pela internet, entra pela VPS e chega ao Citadel com
#                                                    o certificado público; o resto fica fechado
#
# No ensaio, no lugar do Citadel fica um "alvo" que responde com o IP de quem conectou, como a
# casa o vê: é assim que o teste prova que não há SNAT (ADR-047). Tudo o que o teste cria
# (contêineres, rede, túnel do ensaio) é removido ao sair. A "VPS" do ensaio é um contêiner
# privilegiado: só para este teste.
set -euo pipefail

ROOT=/srv/citadel
RELAY=$ROOT/relay
NET=citadel-fachada-teste
SUBNET=172.31.250.0/24
FAKE_VPS=172.31.250.10
MEMBRO_IP=172.31.250.20
HOME_IP=10.74.0.2
UBUNTU=docker.io/library/ubuntu:24.04@sha256:fe81560990fae86dc4743202b2cb4d3df98d0bcf949173cecef15ce1127ef852
GRANDE=200000 # bytes: passa de muitos pacotes cheios pelo túnel (MTU 1420)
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
equal() { # descrição esperado obtido
  if [[ $3 == "$2" ]]; then ok "$1"; else bad "$1 (esperado '$2', veio '$3')"; fi
}
die() { echo "erro: $*" >&2; exit 1; }
vps() { docker exec citadel-fachada-vps "$@"; }
# Espera o systemd da "VPS" terminar o boot (logo depois do start ele nem atende ainda).
vps_boot() {
  local _ st
  for _ in $(seq 1 90); do
    st="$(docker exec citadel-fachada-vps systemctl is-system-running 2>/dev/null || true)"
    [[ $st == running || $st == degraded ]] && return 0
    sleep 1
  done
}
membro() { docker exec citadel-fachada-membro "$@"; }
compose() { docker compose --project-directory "$ROOT" -f "$ROOT/compose.yaml" --env-file "$ROOT/.env" "$@"; }
# Pacotes que contadores de descarte do firewall da casa já pegaram (comentário da regra).
drops() { nft list chain inet citadel_relay "$1" 2>/dev/null | awk -v c="$2" 'index($0, c) {for (i = 1; i <= NF; i++) if ($i == "packets") s += $(i + 1)} END {print s + 0}'; }

[[ $EUID -eq 0 ]] || die "rode como root"
mode=ensaio vps_ip=$FAKE_VPS
if [[ ${1:-} == --real ]]; then
  mode=real vps_ip="${2:-}"
  [[ $vps_ip =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]] || die "uso: fachada-simulada.sh --real <IP-da-VPS>"
fi
set -a
# shellcheck source=/dev/null
. "$ROOT/.env"
set +a
if [[ $mode == ensaio ]]; then
  [[ $CITADEL_MODE == dev ]] || die "o ensaio liga e desliga a fachada: só no modo dev (na produção use --real <IP>)"
  if systemctl is-enabled --quiet wg-quick@wg-relay 2>/dev/null || ip link show wg-relay >/dev/null 2>&1; then
    die "a fachada já está ligada nesta casa: use --real <IP>"
  fi
  [[ -f $RELAY/ssh/relay_ed25519.pub ]] || citadel relay-key >/dev/null
else
  systemctl is-active --quiet wg-quick@wg-relay || die "o túnel até a VPS (wg-relay) não está no ar"
  [[ $(<"$RELAY/vps-ip") == "$vps_ip" ]] || die "a fachada configurada é $(<"$RELAY/vps-ip"), não $vps_ip"
fi

work="$(mktemp -d)"
livekit_parado=0
cleanup() {
  set +e
  docker rm -f citadel-fachada-vps citadel-fachada-membro citadel-fachada-alvo citadel-fachada-host >/dev/null 2>&1
  docker network rm "$NET" >/dev/null 2>&1
  nft destroy table ip citadel_fachada_teste 2>/dev/null
  if [[ $mode == ensaio ]]; then
    # Desliga a fachada do ensaio e devolve os arquivos de antes (se havia).
    citadel relay-off >/dev/null
    for f in vps-ip wg-relay.conf; do
      if [[ -f $work/antes/$f ]]; then install -m 0600 "$work/antes/$f" "$RELAY/$f"; else rm -f "$RELAY/$f"; fi
    done
    ssh-keygen -q -R "$FAKE_VPS" -f "$RELAY/ssh/known_hosts" >/dev/null 2>&1
    rm -f "$RELAY/ssh/known_hosts.old"
    if ((livekit_parado)); then compose start livekit >/dev/null; fi
  fi
  rm -rf "$work"
}
trap cleanup EXIT
install -d "$work/antes"
for f in vps-ip wg-relay.conf; do if [[ -f $RELAY/$f ]]; then cp -a "$RELAY/$f" "$work/antes/"; fi; done

echo "### preparando ($mode)"
docker rm -f citadel-fachada-vps citadel-fachada-membro citadel-fachada-alvo citadel-fachada-host >/dev/null 2>&1 || true
docker network rm "$NET" >/dev/null 2>&1 || true
net_opts=(-o com.docker.network.bridge.enable_icc=true)
if [[ $mode == ensaio ]]; then
  # A "internet" do ensaio passa pelo próprio host da casa. Sem o masquerade do Docker nesta
  # rede: ele trocaria o IP do membro pelo do host antes de chegar à casa e esconderia justamente
  # o que o teste prova. Só a VPS sai mascarada, para o apt dela. E o membro aqui é um contêiner
  # do próprio host: o Docker 28+ descartaria a resposta que volta a ele pelo túnel (proteção de
  # acesso direto a IP de contêiner), que na vida real vai para a internet.
  net_opts+=(-o com.docker.network.bridge.name=ct-fachada -o com.docker.network.bridge.enable_ip_masquerade=false
    -o com.docker.network.bridge.gateway_mode_ipv4=nat-unprotected)
fi
docker network create --subnet "$SUBNET" "${net_opts[@]}" "$NET" >/dev/null
if [[ $mode == ensaio ]]; then
  nft -f - <<EOF
table ip citadel_fachada_teste {
	chain postrouting {
		type nat hook postrouting priority srcnat; policy accept;
		ip saddr $FAKE_VPS oifname != "ct-fachada" masquerade
	}
}
EOF
fi

# Membro: só um navegador de linha de comando. Nada de WireGuard nem de configuração.
install -d "$work/membro"
cat >"$work/membro/Dockerfile" <<EOF
FROM $UBUNTU
RUN apt-get update -q && apt-get install -y -q --no-install-recommends curl socat iputils-ping ca-certificates \
 && rm -rf /var/lib/apt/lists/*
EOF
docker build -q -t citadel/fachada-membro:local "$work/membro" >/dev/null

if [[ $mode == ensaio ]]; then
  # Alvo no lugar do Citadel: responde com o IP de quem conectou (como a casa o vê).
  install -d "$work/alvo"
  cat >"$work/alvo/responde.sh" <<'EOF'
#!/bin/bash
# HTTP mínimo: GET /grande devolve muitos bytes; o resto devolve o IP de quem conectou.
read -r _ caminho _
while IFS= read -r l && [[ ${l%$'\r'} ]]; do :; done
if [[ $caminho == /grande ]]; then
  printf 'HTTP/1.0 200 OK\r\nContent-Length: %s\r\n\r\n' "$GRANDE"
  head -c "$GRANDE" /dev/zero
else
  printf 'HTTP/1.0 200 OK\r\n\r\n%s' "$SOCAT_PEERADDR"
fi
EOF
  # 7881: lê tudo o que chegar (subida pelo túnel) e responde "IP bytes". Em arquivo: o socat
  # come as aspas de um comando escrito na própria linha dele.
  cat >"$work/alvo/midia.sh" <<'EOF'
#!/bin/bash
printf '%s %s' "$SOCAT_PEERADDR" "$(wc -c)"
EOF
  cat >"$work/alvo/inicia.sh" <<'EOF'
#!/bin/bash
socat TCP-LISTEN:443,fork,reuseaddr EXEC:/responde.sh &
socat TCP-LISTEN:7881,fork,reuseaddr EXEC:/midia.sh &
socat UDP-RECVFROM:7882,fork SYSTEM:'printf "%s" "$SOCAT_PEERADDR"' &
wait
EOF
  cat >"$work/alvo/Dockerfile" <<EOF
FROM $UBUNTU
RUN apt-get update -q && apt-get install -y -q --no-install-recommends socat && rm -rf /var/lib/apt/lists/*
COPY --chmod=0755 responde.sh midia.sh inicia.sh /
ENV GRANDE=$GRANDE
CMD ["/inicia.sh"]
EOF
  docker build -q -t citadel/fachada-alvo:local "$work/alvo" >/dev/null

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
  docker build -q -t citadel/fachada-vps:local "$work/vps" >/dev/null
  docker run -d --name citadel-fachada-vps --hostname relay --privileged --cgroupns=private \
    --security-opt no-new-privileges=false --tmpfs /run --tmpfs /run/lock \
    --network "$NET" --ip "$FAKE_VPS" citadel/fachada-vps:local >/dev/null
  vps_boot
  install -m 0600 "$RELAY/ssh/relay_ed25519.pub" "$work/authorized_keys"
  docker cp "$work/authorized_keys" citadel-fachada-vps:/home/ubuntu/.ssh/authorized_keys >/dev/null
  vps chown ubuntu:ubuntu /home/ubuntu/.ssh/authorized_keys

  echo "### a VPS antes: o firewall da Oracle barra tudo menos SSH"
  check "REJECT da Oracle ativo em INPUT e FORWARD" sh -c "docker exec citadel-fachada-vps iptables -S | grep -c -- '-j REJECT --reject-with icmp-host-prohibited' | grep -qx 2"

  echo "### provisionando por SSH (citadel relay-provision $FAKE_VPS ubuntu)"
  if citadel relay-provision "$FAKE_VPS" ubuntu >"$work/provision.log" 2>&1; then
    ok "relay-provision terminou com handshake"
  else
    bad "relay-provision falhou (log abaixo)"
    sed 's/^/         /' "$work/provision.log"
    exit 1
  fi

  echo "### a VPS depois"
  refute "REJECT da Oracle removido" sh -c "docker exec citadel-fachada-vps iptables -S | grep -q -- '-j REJECT --reject-with icmp-host-prohibited'"
  check "proteção do disco (InstanceServices) mantida" sh -c "docker exec citadel-fachada-vps iptables -S InstanceServices | grep -q 3260"
  refute "sem SNAT/masquerade na VPS (a casa vê o IP real)" sh -c "docker exec citadel-fachada-vps nft list table inet relay | grep -q masquerade"
  check "SSH só com chave" sh -c "docker exec citadel-fachada-vps sshd -T | grep -qx 'passwordauthentication no'"
  check "SSH com limite de tentativas" sh -c "docker exec citadel-fachada-vps nft list chain inet relay input | grep -q 'limit rate 10/minute'"
  check "logs só na memória (journal volátil)" sh -c "docker exec citadel-fachada-vps journalctl --header | grep -q '/run/log/journal'"
  check "atualizações automáticas com reinício às 05:00" vps grep -q 'Automatic-Reboot-Time "05:00"' /etc/apt/apt.conf.d/52citadel-relay

  echo "### a casa depois"
  check "firewall do túnel carregado" nft list table inet citadel_relay
  check "respostas da fachada roteadas pelo túnel (regra fwmark -> tabela 51821)" sh -c "ip -4 rule show | grep -q 'fwmark 0x51821 lookup 51821'"
  check "a internet da casa continua saindo pela operadora (sem rota padrão no túnel)" sh -c "! ip -4 route show default | grep -q wg-relay"

  # No dev o LiveKit publica 7881/7882 em 0.0.0.0: sai de cena durante o ensaio.
  if [[ -n $(compose ps -q livekit 2>/dev/null) ]]; then
    compose stop livekit >/dev/null
    livekit_parado=1
  fi
  docker run -d --name citadel-fachada-alvo -p "$HOME_IP:443:443" -p "$HOME_IP:7881:7881" \
    -p "$HOME_IP:7882:7882/udp" -p "$HOME_IP:8443:443" citadel/fachada-alvo:local >/dev/null
  # Serviço no próprio host da casa (fora do Docker publicado): a VPS não pode enxergá-lo.
  docker run -d --name citadel-fachada-host --network host citadel/fachada-alvo:local \
    socat TCP-LISTEN:9999,fork,reuseaddr SYSTEM:'echo casa' >/dev/null
  sleep 2
fi

membro_ip=()
if [[ $mode == ensaio ]]; then membro_ip=(--ip "$MEMBRO_IP"); fi
docker run -d --name citadel-fachada-membro --network "$NET" "${membro_ip[@]}" \
  citadel/fachada-membro:local sleep infinity >/dev/null

caminho_do_membro() {
  local got
  if [[ $mode == ensaio ]]; then
    got="$(membro curl -s -m 8 "http://$vps_ip:443/" || true)"
    equal "HTTPS (443) chega à casa pela VPS, com o IP real do membro" "$MEMBRO_IP" "$got"
    got="$(membro curl -s -m 15 -o /dev/null -w '%{size_download}' "http://$vps_ip:443/grande" || true)"
    equal "download grande pela VPS (pacotes cheios pelo túnel)" "$GRANDE" "$got"
    got="$(membro bash -c "head -c $GRANDE /dev/zero | socat -t 5 - TCP:$vps_ip:7881" || true)"
    equal "mídia TCP (7881) pela VPS, com upload grande e IP real" "$MEMBRO_IP $GRANDE" "$got"
    got="$(membro bash -c "echo oi | socat -t 3 - UDP:$vps_ip:7882" || true)"
    equal "mídia UDP (7882) pela VPS, com o IP real" "$MEMBRO_IP" "$got"
  else
    got="$(membro curl -s -o /dev/null -m 15 -w '%{http_code}' --resolve "chat.$CITADEL_DOMAIN:443:$vps_ip" "https://chat.$CITADEL_DOMAIN/" || true)"
    equal "Interface (Cinny) pela VPS com o certificado público" 200 "$got"
    got="$(membro curl -s -o /dev/null -m 15 -w '%{http_code}' --resolve "matrix.$CITADEL_DOMAIN:443:$vps_ip" "https://matrix.$CITADEL_DOMAIN/_matrix/client/versions" || true)"
    equal "Synapse pela VPS" 200 "$got"
    got="$(membro curl -s -o /dev/null -m 15 -w '%{http_code}' --resolve "matrix.$CITADEL_DOMAIN:443:$vps_ip" "https://matrix.$CITADEL_DOMAIN/_synapse/admin/v1/server_version" || true)"
    equal "Admin API pela VPS continua 404" 404 "$got"
    check "mídia TCP (7881) aceita conexão pela VPS" membro timeout 5 bash -c "</dev/tcp/$vps_ip/7881"
    echo "  info   mídia UDP (7882): só um cliente WebRTC prova (chamada real / tests/e2e)"
  fi
}

echo "### membro sem VPN entrando por $vps_ip (443/tcp, 7881/tcp, 7882/udp)"
caminho_do_membro

echo "### o resto fica fechado para a internet"
for p in 80 7880 8008 8443 8448; do
  refute "porta $p da VPS fechada" membro timeout 4 bash -c "</dev/tcp/$vps_ip/$p"
done

if [[ $mode == ensaio ]]; then
  echo "### a VPS não enxerga o resto da casa"
  refute "VPS não pinga a casa pelo túnel" vps ping -c 1 -W 2 "$HOME_IP"
  refute "VPS não alcança serviço do host da casa (9999)" vps timeout 3 bash -c "</dev/tcp/$HOME_IP/9999"
  refute "VPS não alcança porta publicada fora da lista (8443)" vps timeout 3 bash -c "</dev/tcp/$HOME_IP/8443"
  # VPS maliciosa: passa a rotear a rede da casa pelo túnel. O pacote chega; quem barra é o
  # firewall da casa (a casa aceita qualquer origem do túnel, porque recebe o IP real de quem acessa).
  gw="$(ip -4 route show default | awk '{print $3; exit}')"
  if [[ -n $gw ]]; then
    hpub="$(wg pubkey <"$RELAY/wg-relay.key")"
    vps wg set wg-relay peer "$hpub" allowed-ips "$HOME_IP/32,$gw/32"
    vps ip route add "$gw/32" dev wg-relay
    before="$(drops forward 'nada além do Citadel')"
    vps ping -c 2 -W 2 "$gw" >/dev/null 2>&1 && reached=1 || reached=0
    after="$(drops forward 'nada além do Citadel')"
    if ((reached == 0 && after > before)); then
      ok "VPS maliciosa barrada pelo firewall da casa (+$((after - before)) pacotes descartados)"
    else bad "VPS maliciosa alcançou a rede da casa ou o descarte não foi do firewall"; fi
    vps ip route del "$gw/32" dev wg-relay
    vps wg set wg-relay peer "$hpub" allowed-ips "$HOME_IP/32"
  fi

  echo "### reiniciando a VPS (atualização de kernel, queda da Oracle...)"
  docker restart -t 10 citadel-fachada-vps >/dev/null
  vps_boot
  refute "depois do reinício o REJECT da Oracle não volta" sh -c "docker exec citadel-fachada-vps iptables -S | grep -q -- '-j REJECT --reject-with icmp-host-prohibited'"
  check "depois do reinício as regras da fachada voltam" vps nft list table inet relay
  check "depois do reinício o túnel volta" vps systemctl is-active --quiet wg-quick@wg-relay
  # A casa só refaz o handshake quando o keepalive (25 s) fica sem resposta: até ~40 s.
  for _ in $(seq 1 60); do
    [[ $(membro curl -s -m 2 "http://$vps_ip:443/" 2>/dev/null) == "$MEMBRO_IP" ]] && break
    sleep 1
  done
  caminho_do_membro
fi

echo "### o IP de casa não aparece"
equal "nenhuma resposta saiu fora do túnel" 0 "$(drops forward 'resposta fora do túnel')"
equal "nenhuma mídia saiu fora do túnel" 0 "$(drops forward 'mídia fora do túnel')"

echo
if ((fails == 0)); then echo "==> fachada ok ($mode)"; else echo "==> $fails falha(s)"; exit 1; fi
