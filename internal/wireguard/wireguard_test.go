package wireguard

import (
	"encoding/hex"
	"net/netip"
	"strings"
	"testing"
)

// RFC 7748, section 6.1 (Alice).
const (
	rfcPrivate = "77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a"
	rfcPublic  = "8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a"
)

func mustHexKey(t *testing.T, s string) Key {
	t.Helper()
	b, err := hex.DecodeString(s)
	if err != nil || len(b) != KeyLen {
		t.Fatalf("hex inválido: %v", err)
	}
	var k Key
	copy(k[:], b)
	return k
}

func TestPublicKeyRFC7748(t *testing.T) {
	pub, err := mustHexKey(t, rfcPrivate).PublicKey()
	if err != nil {
		t.Fatal(err)
	}
	if got := hex.EncodeToString(pub[:]); got != rfcPublic {
		t.Fatalf("chave pública = %s, esperado %s", got, rfcPublic)
	}
}

func TestGeneratePrivateKeyIsClamped(t *testing.T) {
	for range 64 {
		k, err := GeneratePrivateKey()
		if err != nil {
			t.Fatal(err)
		}
		if k[0]&7 != 0 || k[31]&128 != 0 || k[31]&64 == 0 {
			t.Fatalf("chave não está clamped: %x", k)
		}
	}
}

func TestParseKeyRoundTrip(t *testing.T) {
	k, err := GeneratePresharedKey()
	if err != nil {
		t.Fatal(err)
	}
	got, err := ParseKey(k.String())
	if err != nil {
		t.Fatal(err)
	}
	if got != k {
		t.Fatal("ida e volta em base64 alterou a chave")
	}
	if _, err := ParseKey("curta"); err == nil {
		t.Fatal("esperava erro para chave inválida")
	}
}

func testServer(t *testing.T) Server {
	t.Helper()
	priv, err := GeneratePrivateKey()
	if err != nil {
		t.Fatal(err)
	}
	pub, err := priv.PublicKey()
	if err != nil {
		t.Fatal(err)
	}
	return Server{PublicKey: pub, Endpoint: "203.0.113.10:51820", Network: netip.MustParsePrefix(DefaultNetwork), MTU: DefaultMTU}
}

func TestPeerValidate(t *testing.T) {
	s := testServer(t)
	cases := []struct {
		name, ip string
		ok       bool
	}{
		{"dispositivo-01", "10.73.0.10", true},
		{"Celular", "10.73.0.10", false},  // maiúscula
		{"pc-bob", "10.73.0.0", false},    // endereço de rede
		{"pc-bob", "10.73.0.1", false},    // o servidor
		{"pc-bob", "10.73.0.255", false},  // broadcast
		{"pc-bob", "10.74.0.10", false},   // fora da rede
		{"pc-bob", "192.168.0.10", false}, // fora da rede
		{"nome-com-mais-de-trinta-e-dois-chars", "10.73.0.20", false},
	}
	for _, c := range cases {
		err := Peer{Name: c.name, Address: netip.MustParseAddr(c.ip)}.Validate(s)
		if (err == nil) != c.ok {
			t.Errorf("Validate(%s, %s) erro = %v, ok esperado = %v", c.name, c.ip, err, c.ok)
		}
	}
}

func TestServerEndpoint(t *testing.T) {
	s := testServer(t)
	p := Peer{Name: "dispositivo-01", Address: netip.MustParseAddr("10.73.0.10")}
	for _, e := range []string{"203.0.113.10:51820", "192.168.0.50:51820", "vpn.exemplo.invalid:51820"} {
		s.Endpoint = e
		if err := p.Validate(s); err != nil {
			t.Errorf("endpoint %q recusado: %v", e, err)
		}
	}
	for _, e := range []string{"", "203.0.113.10", "203.0.113.10:", ":51820", "203.0.113.10:0", "203.0.113.10:99999"} {
		s.Endpoint = e
		if p.Validate(s) == nil {
			t.Errorf("endpoint %q aceito", e)
		}
	}
}

func TestCheckConflicts(t *testing.T) {
	conf := "[Interface]\nAddress = 10.73.0.1/24\nListenPort = 51820\n\n# dispositivo-01\n[Peer]\nPublicKey = x\nAllowedIPs = 10.73.0.10/32\n"
	cases := []struct {
		name, ip string
		ok       bool
	}{
		{"dispositivo-02", "10.73.0.11", true},
		{"dispositivo-01", "10.73.0.12", false}, // nome repetido
		{"dispositivo-03", "10.73.0.10", false}, // IP repetido
		{"dispositivo-04", "10.73.0.1", true},   // o Address do servidor não é AllowedIPs (Validate cuida dele)
	}
	for _, c := range cases {
		err := CheckConflicts(conf, Peer{Name: c.name, Address: netip.MustParseAddr(c.ip)})
		if (err == nil) != c.ok {
			t.Errorf("CheckConflicts(%s, %s) erro = %v, ok esperado = %v", c.name, c.ip, err, c.ok)
		}
	}
}

func TestConfigsMatch(t *testing.T) {
	s := testServer(t)
	priv, _ := GeneratePrivateKey()
	psk, _ := GeneratePresharedKey()
	p := Peer{Name: "dispositivo-01", Address: netip.MustParseAddr("10.73.0.10"), PrivateKey: priv, PresharedKey: psk}

	client := ClientConfig(p, s)
	for _, want := range []string{
		"PrivateKey = " + priv.String(),
		"Address = 10.73.0.10/32",
		"MTU = 1340",
		"PublicKey = " + s.PublicKey.String(),
		"PresharedKey = " + psk.String(),
		"Endpoint = 203.0.113.10:51820",
		"AllowedIPs = 10.73.0.0/24",
	} {
		if !strings.Contains(client, want) {
			t.Errorf("config do cliente sem %q:\n%s", want, client)
		}
	}

	block, err := ServerPeerBlock(p)
	if err != nil {
		t.Fatal(err)
	}
	pub, _ := priv.PublicKey()
	for _, want := range []string{"PublicKey = " + pub.String(), "PresharedKey = " + psk.String(), "AllowedIPs = 10.73.0.10/32"} {
		if !strings.Contains(block, want) {
			t.Errorf("bloco do servidor sem %q:\n%s", want, block)
		}
	}
	if strings.Contains(block, priv.String()) {
		t.Fatal("bloco do servidor vazou a chave privada do membro")
	}
}
