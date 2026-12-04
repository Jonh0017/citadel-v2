package wireguard

import (
	"fmt"
	"net"
	"net/netip"
	"regexp"
	"strconv"
	"strings"
)

// Defaults for the Citadel VPN (see docs/rede-vpn.md).
const (
	// DefaultNetwork is the only network members can reach through the tunnel (split tunnel).
	DefaultNetwork = "10.73.0.0/24"
	// DefaultMTU is safe for both paths: with the blind relay, member traffic travels inside
	// a second WireGuard tunnel (1420 - 80 bytes of overhead). The direct path uses 1420;
	// `citadel vpn-peer` always passes the server's current value.
	DefaultMTU = 1340
)

var peerName = regexp.MustCompile(`^[a-z0-9][a-z0-9-]{0,31}$`)

// Server describes how member devices reach the Citadel VPN.
type Server struct {
	PublicKey Key
	Endpoint  string       // host:port members dial: the VPS relay (path B) or the fixed IP (path A)
	Network   netip.Prefix // what the member is allowed to route through the tunnel
	MTU       int
}

// Peer is one member device.
type Peer struct {
	Name         string
	Address      netip.Addr
	PrivateKey   Key
	PresharedKey Key
}

// Validate checks the peer against the server network.
func (p Peer) Validate(s Server) error {
	if !peerName.MatchString(p.Name) {
		return fmt.Errorf("nome %q inválido: use minúsculas, números e hífen (até 32)", p.Name)
	}
	if !s.Network.IsValid() || !s.Network.Addr().Is4() {
		return fmt.Errorf("rede da VPN inválida: %v", s.Network)
	}
	if !p.Address.Is4() || !s.Network.Contains(p.Address) {
		return fmt.Errorf("IP %v fora da rede %v", p.Address, s.Network)
	}
	network := s.Network.Masked().Addr()
	server := network.Next()
	if p.Address == network || p.Address == server || isBroadcast(p.Address, s.Network) {
		return fmt.Errorf("IP %v reservado (rede, servidor ou broadcast)", p.Address)
	}
	host, port, err := net.SplitHostPort(s.Endpoint)
	if n, perr := strconv.ParseUint(port, 10, 16); err != nil || host == "" || perr != nil || n == 0 {
		return fmt.Errorf("endpoint %q inválido: use host:porta (ex.: 203.0.113.10:51820)", s.Endpoint)
	}
	return nil
}

func isBroadcast(a netip.Addr, n netip.Prefix) bool {
	b := n.Masked().Addr().As4()
	host := uint32(1)<<(32-n.Bits()) - 1
	v := uint32(b[0])<<24 | uint32(b[1])<<16 | uint32(b[2])<<8 | uint32(b[3])
	v |= host
	return a == netip.AddrFrom4([4]byte{byte(v >> 24), byte(v >> 16), byte(v >> 8), byte(v)})
}

// ClientConfig renders the wg-quick file the member imports (file or QR code).
func ClientConfig(p Peer, s Server) string {
	var b strings.Builder
	fmt.Fprintf(&b, "# Citadel — %s\n", p.Name)
	b.WriteString("[Interface]\n")
	fmt.Fprintf(&b, "PrivateKey = %s\n", p.PrivateKey)
	fmt.Fprintf(&b, "Address = %s/32\n", p.Address)
	fmt.Fprintf(&b, "MTU = %d\n", s.MTU)
	b.WriteString("\n[Peer]\n")
	fmt.Fprintf(&b, "PublicKey = %s\n", s.PublicKey)
	fmt.Fprintf(&b, "PresharedKey = %s\n", p.PresharedKey)
	fmt.Fprintf(&b, "Endpoint = %s\n", s.Endpoint)
	// Split tunnel: only Citadel traffic enters the VPN; the rest of the device's
	// internet use never touches the server.
	fmt.Fprintf(&b, "AllowedIPs = %s\n", s.Network.Masked())
	b.WriteString("PersistentKeepalive = 25\n")
	return b.String()
}

// CheckConflicts reports whether p collides with a peer already present in a
// server config: same name comment or an address covered by its AllowedIPs.
func CheckConflicts(serverConf string, p Peer) error {
	for _, line := range strings.Split(serverConf, "\n") {
		line = strings.TrimSpace(line)
		if line == "# "+p.Name {
			return fmt.Errorf("já existe um peer chamado %q", p.Name)
		}
		key, value, ok := strings.Cut(line, "=")
		if !ok || strings.TrimSpace(key) != "AllowedIPs" {
			continue
		}
		for _, cidr := range strings.Split(value, ",") {
			if pfx, err := netip.ParsePrefix(strings.TrimSpace(cidr)); err == nil && pfx.Contains(p.Address) {
				return fmt.Errorf("o IP %v já pertence a outro peer", p.Address)
			}
		}
	}
	return nil
}

// ServerPeerBlock renders the [Peer] section appended to the server's wg0.conf.
func ServerPeerBlock(p Peer) (string, error) {
	pub, err := p.PrivateKey.PublicKey()
	if err != nil {
		return "", err
	}
	var b strings.Builder
	fmt.Fprintf(&b, "\n# %s\n", p.Name)
	b.WriteString("[Peer]\n")
	fmt.Fprintf(&b, "PublicKey = %s\n", pub)
	fmt.Fprintf(&b, "PresharedKey = %s\n", p.PresharedKey)
	fmt.Fprintf(&b, "AllowedIPs = %s/32\n", p.Address)
	return b.String(), nil
}
