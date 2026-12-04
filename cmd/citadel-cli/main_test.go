package main

import (
	"net/url"
	"testing"
)

func TestInviteLink(t *testing.T) {
	got := inviteLink("exemplo.dedyn.io", "AbC123_x-y.z~")
	want := "https://chat.exemplo.dedyn.io/register/exemplo.dedyn.io/?token=AbC123_x-y.z~"
	if got != want {
		t.Fatalf("inviteLink = %q, want %q", got, want)
	}
}

// The token must survive a round trip through the URL even if it had characters that need
// escaping (Synapse tokens are [A-Za-z0-9._~-], but a custom one could differ).
func TestInviteLinkEscapes(t *testing.T) {
	tok := "a b&c=d#e"
	u, err := url.Parse(inviteLink("exemplo.dedyn.io", tok))
	if err != nil {
		t.Fatal(err)
	}
	if u.Fragment != "" {
		t.Fatalf("token leaked into the fragment: %q", u.Fragment)
	}
	if got := u.Query().Get("token"); got != tok {
		t.Fatalf("token = %q, want %q", got, tok)
	}
	if u.Host != "chat.exemplo.dedyn.io" || u.Path != "/register/exemplo.dedyn.io/" {
		t.Fatalf("unexpected host/path: %s %s", u.Host, u.Path)
	}
}
