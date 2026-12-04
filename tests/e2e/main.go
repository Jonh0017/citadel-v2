// Command e2e drives two headless browsers through the Citadel interface (Cinny):
// login, a Discord-like space with a text and a voice channel, and a real voice
// call through the LiveKit SFU. It saves screenshots (browser A with a light system
// theme, B with a dark one) and fails unless the SFU sees both participants with
// their media connected; -hold keeps the call up and keeps checking. It runs in a
// container inside the server (run.sh) or on Windows with Edge (run-windows.ps1),
// the path the server PC's own window uses. Development stack only.
package main

import (
	"bufio"
	"bytes"
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"crypto/tls"
	"crypto/x509"
	"encoding/base64"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"github.com/chromedp/cdproto/cdp"
	"github.com/chromedp/cdproto/emulation"
	cdplog "github.com/chromedp/cdproto/log"
	"github.com/chromedp/cdproto/runtime"
	"github.com/chromedp/chromedp"
	"github.com/chromedp/chromedp/kb"
)

type step = chromedp.Action[chromedp.Void]

type user struct{ name, password string }

type env struct {
	domain   string
	out      string
	browser  string
	hold     time.Duration
	hc       *http.Client
	lkKey    string
	lkSecret string
}

func main() {
	credsPath := flag.String("creds", "/creds", "arquivo 'usuario senha'; as duas primeiras linhas são usadas")
	caPath := flag.String("ca", "/ca.crt", "CA interna do Caddy (modo dev)")
	out := flag.String("out", "/out", "pasta das capturas de tela")
	browser := flag.String("browser", "/usr/bin/chromium", "navegador Chromium (no Windows: o msedge.exe)")
	hold := flag.Duration("hold", 0, "depois de conectar, segura a chamada e confere a mídia a cada 15 s (ex.: 6m)")
	flag.Parse()

	e := env{
		domain:   os.Getenv("CITADEL_DOMAIN"),
		out:      *out,
		browser:  *browser,
		hold:     *hold,
		lkKey:    os.Getenv("LIVEKIT_API_KEY"),
		lkSecret: os.Getenv("LIVEKIT_API_SECRET"),
	}
	if e.domain == "" || e.lkKey == "" || e.lkSecret == "" {
		log.Fatal("faltam CITADEL_DOMAIN, LIVEKIT_API_KEY ou LIVEKIT_API_SECRET")
	}
	hc, err := httpClient(e.domain, *caPath)
	if err != nil {
		log.Fatal(err)
	}
	e.hc = hc
	users, err := readCreds(*credsPath)
	if err != nil {
		log.Fatal(err)
	}

	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Minute+e.hold)
	defer cancel()
	if err := run(ctx, e, users); err != nil {
		log.Fatalf("FALHA: %v", err)
	}
	log.Print("==> e2e ok")
}

func run(ctx context.Context, e env, users [2]user) error {
	hs := "https://matrix." + e.domain
	a, userA, err := login(ctx, e.hc, hs, users[0])
	if err != nil {
		return fmt.Errorf("login de API (%s): %w", users[0].name, err)
	}
	defer a.logout(context.Background())
	b, userB, err := login(ctx, e.hc, hs, users[1])
	if err != nil {
		return fmt.Errorf("login de API (%s): %w", users[1].name, err)
	}
	defer b.logout(context.Background())

	space, text, voice, err := seed(ctx, a, b, userA, userB, e.domain)
	if err != nil {
		return fmt.Errorf("preparando o servidor de teste: %w", err)
	}
	log.Printf("servidor %s, canal de texto %s, canal de voz %s (%s, %s)", space, text, voice, userA, userB)

	base := "https://chat." + e.domain
	spaceURL := base + "/" + url.PathEscape(space) + "/"
	textURL := spaceURL + url.PathEscape(text) + "/"
	voiceURL := spaceURL + url.PathEscape(voice) + "/"

	ba, closeA, logA := newBrowser(ctx, e.out, e.browser, "a")
	defer closeA()
	bb, closeB, logB := newBrowser(ctx, e.out, e.browser, "b")
	defer closeB()
	defer writeConsole(e.out, "console-a.txt", logA)
	defer writeConsole(e.out, "console-b.txt", logB)
	// The interface follows the device theme by default: A stays light, B gets a dark system theme.
	if err := chromedp.Do(bb, darkSystemTheme()); err != nil {
		return fmt.Errorf("tema escuro no navegador b: %w", err)
	}

	composer := chromedp.CSS(`div[data-slate-editor="true"]`)
	join := chromedp.Search(joinXPath)
	steps := []struct {
		name string
		ctx  context.Context
		acts []step
	}{
		{"a: login", ba, append(loginActions(base, users[0], e.out, "01-login"),
			chromedp.Sleep(10*time.Second), shot(e.out, "02-inicio"))},
		{"a: canal de texto", ba, []step{
			chromedp.Navigate(textURL), chromedp.WaitVisible(composer), chromedp.Sleep(2 * time.Second),
			chromedp.SendKeys(composer, "Bem-vindos ao Citadel! Texto, voz e tela, sem big tech no meio."+kb.Enter),
			chromedp.Sleep(3 * time.Second), shot(e.out, "03-canal-de-texto")}},
		{"a: entra no canal de voz", ba, []step{
			chromedp.Navigate(voiceURL), chromedp.WaitVisible(join), chromedp.Sleep(time.Second), shot(e.out, "04-canal-de-voz"),
			chromedp.Click(join), chromedp.Sleep(12 * time.Second), shot(e.out, "05-na-chamada")}},
		{"b: login e entra no canal de voz", bb, append(loginActions(base, users[1], e.out, "01b-login-escuro"),
			chromedp.Sleep(8*time.Second), chromedp.Navigate(voiceURL), chromedp.WaitVisible(join),
			chromedp.Click(join), chromedp.Sleep(12*time.Second), shot(e.out, "06-segundo-membro"))},
		{"a: dois na chamada", ba, []step{chromedp.Sleep(3 * time.Second), shot(e.out, "07-dois-na-chamada")}},
	}
	for _, s := range steps {
		log.Printf("passo: %s", s.name)
		if err := chromedp.Do(s.ctx, s.acts...); err != nil {
			_ = chromedp.Do(s.ctx, shot(e.out, "erro-"+strings.Fields(s.name)[0]))
			return fmt.Errorf("%s: %w", s.name, err)
		}
	}

	n, err := waitActive(ctx, e, 2)
	if err != nil {
		_ = chromedp.Do(ba, shot(e.out, "erro-midia"))
		return err
	}
	log.Printf("SFU: %d participantes com mídia conectada na mesma sala", n)
	if e.hold > 0 {
		// What the Chefe hit on 31/10: the call looked fine, then dropped minutes later.
		log.Printf("segurando a chamada por %s", e.hold)
		start := time.Now()
		for time.Since(start) < e.hold {
			time.Sleep(15 * time.Second)
			if n, err = activeParticipants(ctx, e); err != nil || n < 2 {
				_ = chromedp.Do(ba, shot(e.out, "erro-queda"))
				return fmt.Errorf("a chamada caiu depois de %s: %d participante(s) com mídia (%v)",
					time.Since(start).Round(time.Second), n, err)
			}
		}
		log.Printf("chamada estável por %s com %d participantes", e.hold, n)
	}

	// Only after the SFU check: leaving the voice channel page may end B's call.
	if err := chromedp.Do(bb, chromedp.Navigate(textURL), chromedp.WaitVisible(composer),
		chromedp.Sleep(3*time.Second), shot(e.out, "08-tema-escuro")); err != nil {
		return fmt.Errorf("b: canal de texto no tema escuro: %w", err)
	}
	return nil
}

func darkSystemTheme() step {
	return chromedp.Func(func(ctx context.Context, t *chromedp.Target) error {
		_, err := cdp.Call(ctx, t, emulation.SetEmulatedMedia, emulation.SetEmulatedMediaParams{
			Features: []*emulation.MediaFeature{{Name: "prefers-color-scheme", Value: "dark"}},
		})
		return err
	})
}

const joinXPath = `//button[.//*[normalize-space(text())='Join']]`

func loginActions(base string, u user, out, shotName string) []step {
	userInput := chromedp.CSS(`input[name="usernameInput"]`)
	acts := []step{
		chromedp.Navigate(base + "/login"),
		chromedp.WaitVisible(userInput),
		chromedp.Sleep(time.Second),
	}
	if shotName != "" {
		acts = append(acts, shot(out, shotName))
	}
	return append(acts,
		chromedp.SendKeys(userInput, u.name),
		chromedp.SendKeys(chromedp.CSS(`input[name="passwordInput"]`), u.password),
		chromedp.Click(chromedp.CSS(`button[type="submit"]`)),
	)
}

func shot(dir, name string) step {
	return chromedp.Func(func(ctx context.Context, t *chromedp.Target) error {
		buf, err := chromedp.CaptureScreenshot()(ctx, t)
		if err != nil {
			return err
		}
		return os.WriteFile(filepath.Join(dir, name+".png"), buf, 0o600)
	})
}

type consoleLog struct {
	mu    sync.Mutex
	lines []string
}

func (c *consoleLog) add(s string) {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.lines = append(c.lines, s)
}

func newBrowser(parent context.Context, out, browser, name string) (context.Context, func(), *consoleLog) {
	browserLog, err := os.Create(filepath.Join(out, "browser-"+name+".log"))
	if err != nil {
		browserLog = os.Stderr
	}
	// Fresh profile every run: a session left by the previous run skips the login page.
	profile := filepath.Join(os.TempDir(), "citadel-e2e-"+name)
	_ = os.RemoveAll(profile)
	opts := append(chromedp.DefaultExecAllocatorOptions[:],
		chromedp.CombinedOutput(browserLog),
		chromedp.ExecPath(browser),
		chromedp.Flag("headless", "new"),
		chromedp.Flag("ignore-certificate-errors", true), // CA interna do modo dev
		chromedp.Flag("use-fake-ui-for-media-stream", true),
		chromedp.Flag("use-fake-device-for-media-stream", true),
		// The dev SFU announces 127.0.0.1; Windows refuses LAN-address -> loopback, so the
		// browser must offer its own loopback candidate (same flag as Start-Citadel.ps1).
		chromedp.Flag("allow-loopback-in-peer-connection", true),
		chromedp.Flag("autoplay-policy", "no-user-gesture-required"),
		chromedp.Flag("disable-dev-shm-usage", true),
		chromedp.Flag("lang", "pt-BR"),
		chromedp.WindowSize(1440, 900),
		chromedp.UserDataDir(profile),
	)
	if os.Geteuid() == 0 {
		opts = append(opts, chromedp.NoSandbox) // root dentro de um contêiner descartável
	}
	actx, acancel := chromedp.NewExecAllocator(parent, opts...)
	bctx, bcancel := chromedp.NewContext(actx)
	cl := &consoleLog{}
	// The first call on a fresh context starts the browser: do it once, synchronously,
	// before the event subscriptions (concurrent first calls would each start one).
	if err := chromedp.Do(bctx, chromedp.Func(func(ctx context.Context, t *chromedp.Target) error {
		_, err := cdp.Call(ctx, t, cdplog.Enable, cdp.Empty{})
		return err
	})); err != nil {
		cl.add("[erro ao iniciar o navegador] " + err.Error())
	}
	go func() {
		for ev, err := range chromedp.Events(bctx, cdplog.EntryAdded) {
			if err != nil {
				return
			}
			cl.add(fmt.Sprintf("[%s/%s] %s", ev.Entry.Source, ev.Entry.Level, ev.Entry.Text))
		}
	}()
	go func() {
		for ev, err := range chromedp.Events(bctx, runtime.ExceptionThrown) {
			if err != nil {
				return
			}
			msg := ev.ExceptionDetails.Text
			if ev.ExceptionDetails.Exception != nil {
				msg += " " + ev.ExceptionDetails.Exception.Description
			}
			cl.add("[exceção] " + msg)
		}
	}()
	go func() {
		for ev, err := range chromedp.Events(bctx, runtime.ConsoleAPICalled) {
			if err != nil {
				return
			}
			if ev.Type != runtime.ConsoleAPICalledTypeError && ev.Type != runtime.ConsoleAPICalledTypeWarning {
				continue
			}
			parts := make([]string, 0, len(ev.Args))
			for _, a := range ev.Args {
				parts = append(parts, strings.Trim(string(a.Value), `"`)+a.Description)
			}
			cl.add(fmt.Sprintf("[console/%s] %s", ev.Type, strings.Join(parts, " ")))
		}
	}()
	return bctx, func() { bcancel(); acancel() }, cl
}

func writeConsole(dir, name string, cl *consoleLog) {
	cl.mu.Lock()
	defer cl.mu.Unlock()
	csp := 0
	for _, l := range cl.lines {
		if strings.Contains(l, "Content Security Policy") {
			csp++
		}
	}
	_ = os.WriteFile(filepath.Join(dir, name), []byte(strings.Join(cl.lines, "\n")+"\n"), 0o600)
	log.Printf("%s: %d mensagens de erro/aviso, %d violações de CSP", name, len(cl.lines), csp)
}

// --- Matrix (só para preparar o cenário) ---

type matrix struct {
	base, token string
	hc          *http.Client
}

func (m *matrix) do(ctx context.Context, method, path string, in, out any) error {
	var body io.Reader
	if in != nil {
		b, err := json.Marshal(in)
		if err != nil {
			return err
		}
		body = bytes.NewReader(b)
	}
	req, err := http.NewRequestWithContext(ctx, method, m.base+path, body)
	if err != nil {
		return err
	}
	req.Header.Set("Content-Type", "application/json")
	if m.token != "" {
		req.Header.Set("Authorization", "Bearer "+m.token)
	}
	resp, err := m.hc.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	data, err := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
	if err != nil {
		return err
	}
	if resp.StatusCode/100 != 2 {
		return fmt.Errorf("%s %s: HTTP %d %s", method, path, resp.StatusCode, data)
	}
	if out == nil {
		return nil
	}
	return json.Unmarshal(data, out)
}

func login(ctx context.Context, hc *http.Client, base string, u user) (*matrix, string, error) {
	m := &matrix{base: base, hc: hc}
	var r struct {
		AccessToken string `json:"access_token"`
		UserID      string `json:"user_id"`
	}
	err := m.do(ctx, http.MethodPost, "/_matrix/client/v3/login", map[string]any{
		"type":                        "m.login.password",
		"identifier":                  map[string]string{"type": "m.id.user", "user": u.name},
		"password":                    u.password,
		"initial_device_display_name": "e2e-preparo",
	}, &r)
	m.token = r.AccessToken
	return m, r.UserID, err
}

func (m *matrix) logout(ctx context.Context) {
	_ = m.do(ctx, http.MethodPost, "/_matrix/client/v3/logout", map[string]any{}, nil)
}

func (m *matrix) createRoom(ctx context.Context, req map[string]any) (string, error) {
	var r struct {
		RoomID string `json:"room_id"`
	}
	err := m.do(ctx, http.MethodPost, "/_matrix/client/v3/createRoom", req, &r)
	return r.RoomID, err
}

func (m *matrix) state(ctx context.Context, room, typ, key string, content any) error {
	path := "/_matrix/client/v3/rooms/" + url.PathEscape(room) + "/state/" + url.PathEscape(typ) + "/" + url.PathEscape(key)
	return m.do(ctx, http.MethodPut, path, content, nil)
}

func (m *matrix) join(ctx context.Context, room string) error {
	return m.do(ctx, http.MethodPost, "/_matrix/client/v3/join/"+url.PathEscape(room), map[string]any{}, nil)
}

// leaveSeeded empties what earlier runs left in a test account (leave + forget every
// room the e2e creator made), so each run leaves exactly one test server behind.
// Rooms made by anyone else, such as the ADM Master's demo server, stay.
func (m *matrix) leaveSeeded(ctx context.Context, creator string) error {
	var r struct {
		JoinedRooms []string `json:"joined_rooms"`
	}
	if err := m.do(ctx, http.MethodGet, "/_matrix/client/v3/joined_rooms", nil, &r); err != nil {
		return err
	}
	for _, room := range r.JoinedRooms {
		p := "/_matrix/client/v3/rooms/" + url.PathEscape(room)
		var create struct {
			Sender string `json:"sender"`
		}
		if err := m.do(ctx, http.MethodGet, p+"/state/m.room.create/?format=event", nil, &create); err != nil {
			return err
		}
		if create.Sender != creator {
			continue
		}
		if err := m.do(ctx, http.MethodPost, p+"/leave", map[string]any{}, nil); err != nil {
			return err
		}
		if err := m.do(ctx, http.MethodPost, p+"/forget", map[string]any{}, nil); err != nil {
			return err
		}
	}
	return nil
}

// seed builds what a Discord user expects: a "server" (Matrix space) with a text
// channel and a voice channel (Cinny's call room type), and puts both users in it.
func seed(ctx context.Context, a, b *matrix, userA, userB, domain string) (space, text, voice string, err error) {
	for _, m := range []*matrix{a, b} {
		if err = m.leaveSeeded(ctx, userA); err != nil {
			return
		}
	}
	space, err = a.createRoom(ctx, map[string]any{
		"name":                         "Teste e2e",
		"topic":                        "servidor de teste",
		"preset":                       "private_chat",
		"creation_content":             map[string]any{"type": "m.space"},
		"invite":                       []string{userB},
		"power_level_content_override": map[string]any{"events_default": 50},
	})
	if err != nil {
		return
	}
	parent := map[string]any{"type": "m.space.parent", "state_key": space, "content": map[string]any{"canonical": true, "via": []string{domain}}}
	restricted := map[string]any{"type": "m.room.join_rules", "state_key": "", "content": map[string]any{
		"join_rule": "restricted",
		"allow":     []map[string]string{{"type": "m.room_membership", "room_id": space}},
	}}
	if text, err = a.createRoom(ctx, map[string]any{
		"name": "geral", "topic": "conversa geral", "preset": "private_chat",
		"initial_state": []any{parent, restricted},
	}); err != nil {
		return
	}
	if voice, err = a.createRoom(ctx, map[string]any{
		"name": "Voz", "preset": "private_chat",
		"creation_content":             map[string]any{"type": "org.matrix.msc3417.call"},
		"initial_state":                []any{parent, restricted, map[string]any{"type": "org.matrix.msc3401.call", "state_key": "", "content": map[string]any{}}},
		"power_level_content_override": map[string]any{"events": map[string]int{"org.matrix.msc3401.call.member": 0}},
	}); err != nil {
		return
	}
	for _, r := range []string{text, voice} {
		if err = a.state(ctx, space, "m.space.child", r, map[string]any{"via": []string{domain}, "suggested": true}); err != nil {
			return
		}
	}
	for _, r := range []string{space, text, voice} {
		if err = b.join(ctx, r); err != nil {
			return
		}
	}
	return
}

// --- LiveKit: confirma que a mídia passou pelo nosso SFU ---

func waitActive(ctx context.Context, e env, want int) (int, error) {
	deadline := time.Now().Add(40 * time.Second)
	best := 0
	for time.Now().Before(deadline) {
		n, err := activeParticipants(ctx, e)
		if err == nil && n > best {
			best = n
		}
		if best >= want {
			return best, nil
		}
		time.Sleep(2 * time.Second)
	}
	return best, fmt.Errorf("o SFU viu no máximo %d participante(s) com mídia conectada numa sala; esperado %d", best, want)
}

// activeParticipants counts, in the busiest SFU room, the participants whose media
// connection is up (state ACTIVE). Being in the room is not enough: a browser that
// cannot reach the media ports joins, fails ICE and is dropped after 15 s.
func activeParticipants(ctx context.Context, e env) (int, error) {
	var rooms struct {
		Rooms []struct {
			Name string `json:"name"`
		} `json:"rooms"`
	}
	if err := e.livekit(ctx, "ListRooms", map[string]any{}, map[string]any{"roomList": true}, &rooms); err != nil {
		return 0, err
	}
	best := 0
	for _, r := range rooms.Rooms {
		var ps struct {
			Participants []struct {
				State any `json:"state"`
			} `json:"participants"`
		}
		grant := map[string]any{"roomAdmin": true, "room": r.Name}
		if err := e.livekit(ctx, "ListParticipants", map[string]any{"room": r.Name}, grant, &ps); err != nil {
			return 0, err
		}
		n := 0
		for _, p := range ps.Participants {
			if p.State == "ACTIVE" || p.State == float64(2) {
				n++
			}
		}
		best = max(best, n)
	}
	return best, nil
}

// livekit calls the SFU's room API (Twirp, through the proxy) with an admin token.
func (e env) livekit(ctx context.Context, method string, in, grant, out any) error {
	body, err := json.Marshal(in)
	if err != nil {
		return err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost,
		"https://rtc."+e.domain+"/livekit/sfu/twirp/livekit.RoomService/"+method, bytes.NewReader(body))
	if err != nil {
		return err
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Authorization", "Bearer "+livekitToken(e.lkKey, e.lkSecret, grant))
	resp, err := e.hc.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		data, _ := io.ReadAll(io.LimitReader(resp.Body, 1<<10))
		return fmt.Errorf("LiveKit %s: HTTP %d %s", method, resp.StatusCode, data)
	}
	return json.NewDecoder(resp.Body).Decode(out)
}

// livekitToken signs a short-lived admin token (HS256) with just the given video grant.
func livekitToken(key, secret string, grant any) string {
	enc := base64.RawURLEncoding
	now := time.Now().Unix()
	header := enc.EncodeToString([]byte(`{"alg":"HS256","typ":"JWT"}`))
	claims, _ := json.Marshal(map[string]any{
		"iss": key, "sub": "citadel-e2e", "nbf": now - 10, "exp": now + 120,
		"video": grant,
	})
	payload := enc.EncodeToString(claims)
	mac := hmac.New(sha256.New, []byte(secret))
	mac.Write([]byte(header + "." + payload))
	return header + "." + payload + "." + enc.EncodeToString(mac.Sum(nil))
}

// --- utilidades ---

// httpClient resolves every Citadel name to the local proxy and trusts only the dev CA.
func httpClient(domain, caPath string) (*http.Client, error) {
	pem, err := os.ReadFile(caPath)
	if err != nil {
		return nil, err
	}
	pool := x509.NewCertPool()
	if !pool.AppendCertsFromPEM(pem) {
		return nil, errors.New("CA de dev inválida")
	}
	dialer := &net.Dialer{Timeout: 5 * time.Second}
	tr := &http.Transport{
		TLSClientConfig: &tls.Config{RootCAs: pool, MinVersion: tls.VersionTLS12},
		DialContext: func(ctx context.Context, network, addr string) (net.Conn, error) {
			host, port, err := net.SplitHostPort(addr)
			if err == nil && (host == domain || strings.HasSuffix(host, "."+domain)) {
				addr = net.JoinHostPort("127.0.0.1", port)
			}
			return dialer.DialContext(ctx, network, addr)
		},
	}
	return &http.Client{Transport: tr, Timeout: 20 * time.Second}, nil
}

func readCreds(path string) ([2]user, error) {
	var users [2]user
	f, err := os.Open(path)
	if err != nil {
		return users, err
	}
	defer f.Close()
	sc := bufio.NewScanner(f)
	for i := 0; i < 2 && sc.Scan(); i++ {
		parts := strings.Fields(sc.Text())
		if len(parts) != 2 {
			return users, fmt.Errorf("linha %d de %s inválida", i+1, path)
		}
		users[i] = user{parts[0], parts[1]}
	}
	if users[1].name == "" {
		return users, errors.New("são necessários dois usuários de teste (rode citadel smoke)")
	}
	return users, sc.Err()
}
