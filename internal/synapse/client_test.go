package synapse

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

func TestCreateRegistrationToken(t *testing.T) {
	expires := time.Date(2026, 11, 1, 12, 0, 0, 0, time.UTC)
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost || r.URL.Path != "/_synapse/admin/v1/registration_tokens/new" {
			t.Errorf("requisição inesperada: %s %s", r.Method, r.URL.Path)
		}
		if got := r.Header.Get("Authorization"); got != "Bearer segredo" {
			t.Errorf("Authorization = %q", got)
		}
		var body map[string]any
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			t.Fatal(err)
		}
		if body["uses_allowed"] != float64(1) || body["expiry_time"] != float64(expires.UnixMilli()) {
			t.Errorf("corpo inesperado: %v", body)
		}
		_, _ = w.Write([]byte(`{"token":"abc","uses_allowed":1,"pending":0,"completed":0,"expiry_time":1793534400000}`))
	}))
	defer srv.Close()

	tok, err := New(srv.URL, "segredo").CreateRegistrationToken(context.Background(), 1, expires)
	if err != nil {
		t.Fatal(err)
	}
	if tok.Token != "abc" || tok.UsesAllowed == nil || *tok.UsesAllowed != 1 {
		t.Fatalf("token inesperado: %+v", tok)
	}
	if exp, ok := tok.Expiry(); !ok || !exp.Equal(time.UnixMilli(1793534400000)) {
		t.Fatalf("expiração = %v %v", exp, ok)
	}
}

func TestMatrixError(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusForbidden)
		_, _ = w.Write([]byte(`{"errcode":"M_FORBIDDEN","error":"You are not a server admin"}`))
	}))
	defer srv.Close()

	_, err := New(srv.URL, "x").ListRegistrationTokens(context.Background(), true)
	var me *Error
	if !errors.As(err, &me) || me.Status != 403 || me.Code != "M_FORBIDDEN" {
		t.Fatalf("erro = %v", err)
	}
}

func TestListUsersPaginates(t *testing.T) {
	calls := 0
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		calls++
		switch r.URL.Query().Get("from") {
		case "0":
			_, _ = w.Write([]byte(`{"users":[{"name":"@a:x"},{"name":"@b:x"}],"next_token":"2","total":3}`))
		case "2":
			_, _ = w.Write([]byte(`{"users":[{"name":"@c:x","admin":true}],"total":3}`))
		default:
			t.Errorf("from inesperado: %q", r.URL.Query().Get("from"))
		}
	}))
	defer srv.Close()

	users, err := New(srv.URL, "x").ListUsers(context.Background())
	if err != nil {
		t.Fatal(err)
	}
	if len(users) != 3 || calls != 2 || !users[2].Admin {
		t.Fatalf("users = %+v, chamadas = %d", users, calls)
	}
}

func TestDeleteRegistrationTokenEscapesPath(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodDelete || r.URL.EscapedPath() != "/_synapse/admin/v1/registration_tokens/a%2Fb" {
			t.Errorf("requisição inesperada: %s %s", r.Method, r.URL.EscapedPath())
		}
		_, _ = w.Write([]byte(`{}`))
	}))
	defer srv.Close()

	if err := New(srv.URL, "x").DeleteRegistrationToken(context.Background(), "a/b"); err != nil {
		t.Fatal(err)
	}
}
