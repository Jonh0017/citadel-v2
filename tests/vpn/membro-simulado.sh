#!/usr/bin/env bash
# Citadel — testa a VPN do lado do servidor com um MEMBRO SIMULADO (netns + veth), sem rede externa.
# Pré-requisito: wg0 no ar (citadel vpn-direct ... ou relay-provision ...). Rodar como root.
# Tudo o que o teste cria (netns, peer, contêineres de alvo) é removido ao sair.
set -euo pipefail

NS=citadel-teste
PEER=teste-netns
PEER_IP=10.73.0.250
VETH_H=vth-citadel
VETH_M=vth-membro
HOST_IP=192.0.2.1 # TEST-NET-1 (RFC 5737): nunca roteado na internet
MEMBER_IP=192.0.2.2
VPN=/srv/citadel/vpn
ALVO_IMG="$(docker compose -f /srv/citadel/compose.yaml --env-file /srv/citadel/.env config --images | grep element-web)"
fails=0

ok() { printf '  ok     %s\n' "$1"; }
bad() {
  printf '  FALHA  %s\n' "$1"
  fails=$((fails + 1))
}
in_ns() { ip netns exec "$NS" "$@"; }

cleanup() {
  ip netns del "$NS" 2>/dev/null || true
  ip link del "$VETH_H" 2>/dev/null || true
  if grep -qxF "# $PEER" "$VPN/wg0.conf" 2>/dev/null; then citadel vpn-revoke "$PEER" >/dev/null; fi
  docker rm -f citadel-teste-alvo citadel-teste-host >/dev/null 2>&1 || true
}
trap cleanup EXIT

[[ $EUID -eq 0 ]] || { echo "rode como root" >&2; exit 1; }
ip link show wg0 >/dev/null 2>&1 || { echo "wg0 não está no ar" >&2; exit 1; }
cleanup

echo "### montando o membro simulado"
ip netns add "$NS"
ip link add "$VETH_H" type veth peer name "$VETH_M"
ip link set "$VETH_M" netns "$NS"
ip addr add "$HOST_IP/30" dev "$VETH_H"
ip link set "$VETH_H" up
in_ns ip addr add "$MEMBER_IP/30" dev "$VETH_M"
in_ns ip link set "$VETH_M" up
in_ns ip link set lo up

citadel vpn-peer "$PEER" "$PEER_IP" >/dev/null
mtu="$(awk '$1 == "MTU" {print $3; exit}' "$VPN/wg0.conf")"
tmp="$(mktemp)"
wg-quick strip "$VPN/peers/$PEER.conf" | sed "s/^Endpoint = .*/Endpoint = $HOST_IP:51820/" >"$tmp"
in_ns ip link add wg-m type wireguard
in_ns wg setconf wg-m "$tmp"
rm -f "$tmp"
in_ns ip addr add "$PEER_IP/32" dev wg-m
in_ns ip link set wg-m mtu "$mtu" up
in_ns ip route add 10.73.0.0/24 dev wg-m

# Alvos: um serviço publicado no IP da VPN (porta liberada e porta proibida) e um no próprio host.
docker run -d --name citadel-teste-alvo -e ELEMENT_WEB_PORT=8080 \
  -p 10.73.0.1:443:8080 -p 10.73.0.1:8443:8080 "$ALVO_IMG" >/dev/null
docker run -d --name citadel-teste-host --network host -e ELEMENT_WEB_PORT=9999 "$ALVO_IMG" >/dev/null
sleep 2

echo "### o que precisa funcionar"
if in_ns ping -c 2 -W 2 10.73.0.1 >/dev/null; then ok "ping no servidor pela VPN"; else bad "ping no servidor pela VPN"; fi
pub="$(awk '$1 == "PrivateKey" {print $3}' "$VPN/peers/$PEER.conf" | wg pubkey)"
if wg show wg0 latest-handshakes | awk -v k="$pub" '$1 == k && $2 > 0' | grep -q .; then
  ok "handshake WireGuard concluído"
else bad "sem handshake"; fi
if in_ns ping -c 1 -W 2 -M 'do' -s $((mtu - 28)) 10.73.0.1 >/dev/null; then
  ok "pacote do tamanho do MTU ($mtu) passa sem fragmentar"
else bad "MTU $mtu não passa inteiro"; fi
code="$(in_ns curl -s -o /dev/null -m 5 -w '%{http_code}' http://10.73.0.1:443/ || true)"
if [[ $code == 200 ]]; then ok "porta 443 do Citadel acessível ($code)"; else bad "porta 443 inacessível (veio '$code')"; fi

echo "### o que precisa ser bloqueado"
if in_ns curl -s -o /dev/null -m 4 http://10.73.0.1:8443/; then bad "porta 8443 publicada no IP da VPN NÃO foi bloqueada"; else ok "porta fora da lista (8443) bloqueada"; fi
if curl -s -o /dev/null -m 3 http://127.0.0.1:9999/ && ! in_ns curl -s -o /dev/null -m 4 http://10.73.0.1:9999/; then
  ok "serviço do host (9999) existe, mas é invisível pela VPN"
else bad "serviço do host alcançável pela VPN (ou alvo não subiu)"; fi
# Membro malicioso: edita a própria config para rotear a rede do host pelo túnel.
# O pacote chega ao servidor; quem tem de barrar é o firewall dele (chain forward).
gw="$(ip route show default | awk '{print $3; exit}')"
spub="$(wg pubkey <"$VPN/wg0.key")"
in_ns wg set wg-m peer "$spub" allowed-ips "10.73.0.0/24,$gw/32"
in_ns ip route add "$gw/32" dev wg-m
before="$(nft list chain inet citadel_vpn forward | awk '/nada além do Citadel/ {for (i = 1; i <= NF; i++) if ($i == "packets") print $(i + 1)}')"
in_ns ping -c 2 -W 2 "$gw" >/dev/null 2>&1 && reached=1 || reached=0
after="$(nft list chain inet citadel_vpn forward | awk '/nada além do Citadel/ {for (i = 1; i <= NF; i++) if ($i == "packets") print $(i + 1)}')"
if ((reached == 0 && after > before)); then
  ok "membro malicioso barrado pelo firewall do servidor (+$((after - before)) pacotes descartados)"
else bad "membro malicioso alcançou a rede do host ou o descarte não foi do firewall"; fi

echo
if ((fails == 0)); then echo "==> VPN ok (membro↔membro: regra presente, não testada aqui)"; else echo "==> $fails falha(s)"; exit 1; fi
