// Package wireguard generates WireGuard keys and renders peer configurations
// for the Citadel VPN using only the Go standard library (X25519 via crypto/ecdh).
package wireguard

import (
	"crypto/ecdh"
	"crypto/rand"
	"encoding/base64"
	"fmt"
)

// KeyLen is the size in bytes of WireGuard private, public and preshared keys.
const KeyLen = 32

// Key is a WireGuard key: private, public or preshared.
type Key [KeyLen]byte

// GeneratePrivateKey returns a random Curve25519 private key, clamped like `wg genkey`.
func GeneratePrivateKey() (Key, error) {
	k, err := randomKey()
	if err != nil {
		return Key{}, err
	}
	k[0] &= 248
	k[31] = (k[31] & 127) | 64
	return k, nil
}

// GeneratePresharedKey returns a random symmetric key, like `wg genpsk`.
// Preshared keys add a symmetric layer on top of Curve25519 (defence against
// "store now, decrypt later" with future quantum computers).
func GeneratePresharedKey() (Key, error) {
	return randomKey()
}

func randomKey() (Key, error) {
	var k Key
	if _, err := rand.Read(k[:]); err != nil {
		return Key{}, fmt.Errorf("gerando chave aleatória: %w", err)
	}
	return k, nil
}

// PublicKey derives the public key of a private key, like `wg pubkey`.
func (k Key) PublicKey() (Key, error) {
	priv, err := ecdh.X25519().NewPrivateKey(k[:])
	if err != nil {
		return Key{}, fmt.Errorf("derivando chave pública: %w", err)
	}
	var pub Key
	copy(pub[:], priv.PublicKey().Bytes())
	return pub, nil
}

// String returns the base64 form used in WireGuard configuration files.
func (k Key) String() string {
	return base64.StdEncoding.EncodeToString(k[:])
}

// ParseKey decodes a base64 WireGuard key.
func ParseKey(s string) (Key, error) {
	b, err := base64.StdEncoding.DecodeString(s)
	if err != nil {
		return Key{}, fmt.Errorf("chave inválida: %w", err)
	}
	if len(b) != KeyLen {
		return Key{}, fmt.Errorf("chave inválida: %d bytes, esperado %d", len(b), KeyLen)
	}
	var k Key
	copy(k[:], b)
	return k, nil
}
