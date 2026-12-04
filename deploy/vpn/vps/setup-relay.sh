#!/usr/bin/env bash
# Citadel — transforma uma VPS Debian 13 ou Ubuntu (ex.: Oracle grátis) recém-criada em RELÉ CEGO. Rodar como root:
#   bash setup-relay.sh <chave-publica-do-wg-relay-da-casa>
#
# O que a VPS faz: recebe UDP 51820 dos membros e repassa, sem abrir, para a casa pelo túnel
# wg-relay (que a própria casa abre, atravessando o CGNAT).
# O que a VPS NÃO tem: nenhuma chave dos membros nem do wg0 -> não lê nem injeta tráfego.
# O que a VPS vê: IPs dos membros, horários e volume (metadados). Por isso: logs só na memória.
# Contrato com o 'citadel relay-provision': a ÚLTIMA linha da saída é a chave pública da VPS.
set -euo pipefail

HOME_PUB="${1:?uso: setup-relay.sh <chave-publica-do-wg-relay-da-casa>}"
WAN_IF="$(ip route show default | awk '{print $5; exit}')"
[[ $EUID -eq 0 ]] || { echo "rode como root" >&2; exit 1; }
[[ -n $WAN_IF ]] || { echo "não achei a interface de saída" >&2; exit 1; }

export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -y -q --no-install-recommends wireguard-tools nftables unattended-upgrades

# Imagens da Oracle trazem regras iptables (netfilter-persistent) cujo REJECT final em INPUT e
# FORWARD barraria a VPN mesmo com as nossas regras aceitando. Saem só esses dois REJECT: as
# regras da Oracle que protegem o disco (iSCSI só para o root, cadeia InstanceServices) ficam.
for v in 4 6; do
  f=/etc/iptables/rules.v$v
  [[ -f $f ]] && grep -qE '^-A (INPUT|FORWARD) -j REJECT' "$f" || continue
  sed -i -E '/^-A (INPUT|FORWARD) -j REJECT/d' "$f"
  if [[ $v == 4 ]]; then iptables-restore <"$f"; else ip6tables-restore <"$f"; fi
done

umask 077
install -d -m 0700 /etc/wireguard
[[ -s /etc/wireguard/vps.key ]] || wg genkey >/etc/wireguard/vps.key
cat >/etc/wireguard/wg-relay.conf <<EOF
[Interface]
Address = 10.74.0.1/30
ListenPort = 51821
PrivateKey = $(cat /etc/wireguard/vps.key)
MTU = 1420

[Peer]
# Servidor Citadel (casa). É ele que conecta aqui.
PublicKey = $HOME_PUB
AllowedIPs = 10.74.0.2/32
EOF

echo 'net.ipv4.ip_forward = 1' >/etc/sysctl.d/90-citadel-relay.conf
sysctl -q -p /etc/sysctl.d/90-citadel-relay.conf

# Tabela própria e idempotente (sem 'flush ruleset'): não apaga as regras de mais ninguém.
cat >/etc/nftables.conf <<EOF
#!/usr/sbin/nft -f
table inet relay
delete table inet relay

table inet relay {
	chain prerouting {
		type nat hook prerouting priority dstnat;
		iifname "$WAN_IF" udp dport 51820 dnat ip to 10.74.0.2:51820
	}
	chain postrouting {
		type nat hook postrouting priority srcnat;
		oifname "wg-relay" masquerade
	}
	chain input {
		type filter hook input priority filter; policy drop;
		ct state established,related accept
		ct state invalid drop
		iif lo accept
		udp dport 51821 accept comment "túnel da casa"
		tcp dport 22 ct state new limit rate 10/minute burst 20 packets accept comment "SSH, só com chave"
		icmp type echo-request limit rate 5/second accept
		icmpv6 type { echo-request, nd-neighbor-solicit, nd-neighbor-advert, nd-router-advert } accept
	}
	chain forward {
		type filter hook forward priority filter; policy drop;
		ct state established,related accept
		iifname "$WAN_IF" oifname "wg-relay" udp dport 51820 accept
	}
}
EOF
systemctl enable nftables >/dev/null
nft -f /etc/nftables.conf
systemctl enable wg-quick@wg-relay >/dev/null
systemctl restart wg-quick@wg-relay

# Metadados mínimos: journal só na memória (some a cada reinício), sem rsyslog, e o histórico
# de logins (com o IP de quem entrou) zerado. Enquanto roda, a VPS ainda vê o IP da casa: é o
# endereço para onde ela repassa.
install -d /etc/systemd/journald.conf.d
printf '[Journal]\nStorage=volatile\nRuntimeMaxUse=32M\n' >/etc/systemd/journald.conf.d/90-citadel.conf
systemctl restart systemd-journald
rm -rf /var/log/journal/*
if systemctl is-enabled --quiet rsyslog 2>/dev/null; then systemctl disable --now rsyslog >/dev/null 2>&1; fi
rm -f /var/log/auth.log* /var/log/syslog* /var/log/kern.log*
for f in wtmp btmp lastlog; do if [[ -f /var/log/$f ]]; then : >"/var/log/$f"; fi; done

# Atualizações de segurança automáticas; se o kernel mudar, reinicia de madrugada (relé fora ~1 min).
cat >/etc/apt/apt.conf.d/52citadel-relay <<'EOF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
Unattended-Upgrade::Automatic-Reboot "true";
Unattended-Upgrade::Automatic-Reboot-Time "05:00";
EOF

# SSH só com chave — mas nunca trancar o dono do lado de fora (a chave pode estar no root ou no
# usuário que chamou o sudo, como o 'ubuntu' da Oracle).
keys=/root/.ssh/authorized_keys
if [[ -n ${SUDO_USER:-} ]]; then keys="$(getent passwd "$SUDO_USER" | cut -d: -f6)/.ssh/authorized_keys"; fi
if [[ -s $keys ]]; then
  cat >/etc/ssh/sshd_config.d/90-citadel.conf <<'EOF'
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin prohibit-password
EOF
  systemctl try-reload-or-restart ssh
else
  echo "AVISO: sem chave SSH em $keys — login por senha continua ligado." >&2
fi

echo
echo "Relé pronto. Chave pública da VPS (use no servidor: citadel vpn-setup <esta-chave> <IP-da-VPS>):"
wg pubkey </etc/wireguard/vps.key
