// Command desktop checks the packaged Citadel app for Windows (Electron) by driving a test
// instance (throwaway profile) over the DevTools protocol: it opens the Citadel page, other
// pages stay out, permissions beyond calls are refused, and screen sharing goes through our
// own picker — which the test clicks like a person would. Development stack, Windows side.
package main

import (
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"log"
	"net/http"
	"os"
	"os/exec"
	"strings"
	"time"

	"github.com/chromedp/cdproto/runtime"
	cdptarget "github.com/chromedp/cdproto/target"
	"github.com/chromedp/chromedp"
	"github.com/chromedp/chromedp/remote"
)

type devtoolsTarget struct {
	ID   string `json:"id"`
	Type string `json:"type"`
	URL  string `json:"url"`
}

var fails int

func check(desc string, ok bool, detail any) {
	if ok {
		fmt.Printf("  ok     %s\n", desc)
		return
	}
	fmt.Printf("  FALHA  %s (%v)\n", desc, detail)
	fails++
}

func main() {
	exe := flag.String("exe", `dist\desktop\Citadel-win32-x64\Citadel.exe`, "o Citadel.exe montado")
	port := flag.Int("port", 9333, "porta do DevTools da instância de teste")
	flag.Parse()

	profile, err := os.MkdirTemp("", "citadel-desktop-")
	if err != nil {
		log.Fatal(err)
	}
	defer os.RemoveAll(profile)
	cmd := exec.Command(*exe, fmt.Sprintf("--remote-debugging-port=%d", *port))
	cmd.Env = append(os.Environ(), "CITADEL_USER_DATA="+profile)
	if err := cmd.Start(); err != nil {
		log.Fatal(err)
	}
	defer func() {
		_ = cmd.Process.Kill()
		_ = cmd.Wait()
		time.Sleep(time.Second) // os processos filhos soltam o perfil
	}()

	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Minute)
	defer cancel()
	if err := run(ctx, fmt.Sprintf("http://127.0.0.1:%d", *port)); err != nil {
		fmt.Printf("  FALHA  %v\n", err)
		fails++
	}
	if fails > 0 {
		fmt.Printf("==> %d falha(s)\n", fails)
		os.Exit(1)
	}
	fmt.Println("==> app ok")
}

func run(ctx context.Context, base string) error {
	ws, err := devtoolsSocket(ctx, base)
	if err != nil {
		return fmt.Errorf("o app não abriu o DevTools de teste: %w", err)
	}
	allocCtx, cancelAlloc := remote.NewAllocator(ctx, ws)
	defer cancelAlloc()

	page, err := waitTarget(ctx, base, func(t devtoolsTarget) bool { return strings.HasPrefix(t.URL, "https://chat.") })
	if err != nil {
		return fmt.Errorf("a página do Citadel não abriu: %w", err)
	}
	pctx, cancelPage := attach(allocCtx, page)
	defer cancelPage()

	fmt.Println("### a janela")
	err = chromedp.Do(pctx, chromedp.WaitVisible(chromedp.CSS(`input[name="usernameInput"]`)))
	title, _ := chromedp.Run(pctx, chromedp.Title())
	check("abre a tela de login do Citadel", err == nil && title == "Citadel", fmt.Sprintf("%q %v", title, err))

	fmt.Println("### o que o app recusa")
	geo, _ := eval[string](pctx, `navigator.permissions.query({name: 'geolocation'}).then(r => r.state)`, false, true)
	check("localização negada sem perguntar", geo == "denied", geo)
	mic, _ := eval[string](pctx, `navigator.permissions.query({name: 'microphone'}).then(r => r.state)`, false, true)
	check("microfone liberado para o Citadel", mic == "granted", mic)
	opened, _ := eval[string](pctx, `String(window.open('file:///C:/'))`, true, false)
	check("não abre outra janela (window.open)", opened == "null", opened)
	_, _ = eval[string](pctx, `location.href = 'file:///C:/'; 'ok'`, true, false)
	time.Sleep(1500 * time.Millisecond)
	origin, _ := eval[string](pctx, `location.origin`, false, false)
	check("não sai do Citadel (navegação para fora barrada)", strings.HasPrefix(origin, "https://chat."), origin)

	fmt.Println("### compartilhar tela pelo seletor do Citadel")
	got, err := share(ctx, allocCtx, pctx, base, []chromedp.Action[chromedp.Void]{
		chromedp.WaitVisible(chromedp.CSS(`.card`)), chromedp.Click(chromedp.CSS(`.card`)), chromedp.Click(chromedp.CSS(`#audio`)),
	}, `#share`)
	check("seletor abre; tela escolhida com o som do PC", err == nil && got == "audio+video", fmt.Sprintf("%q %v", got, err))
	_, _ = eval[string](pctx, `window.__dmStream && window.__dmStream.getTracks().forEach(t => t.stop()); 'parado'`, false, false)
	got, err = share(ctx, allocCtx, pctx, base, []chromedp.Action[chromedp.Void]{
		chromedp.WaitVisible(chromedp.CSS(`.card`)),
	}, `#cancel`)
	check("cancelar no seletor recusa o compartilhamento", err == nil && strings.HasPrefix(got, "erro:"), fmt.Sprintf("%q %v", got, err))
	return nil
}

// attach drives an existing window of the app without closing it at the end.
func attach(allocCtx context.Context, t devtoolsTarget) (context.Context, context.CancelFunc) {
	return chromedp.NewContext(allocCtx, chromedp.WithTargetID(cdptarget.ID(t.ID)), remote.WithKeepOpen())
}

// share asks the page for getDisplayMedia, drives our picker window and returns what the
// page got: the track kinds ("audio+video") or "erro:<name>".
func share(ctx, allocCtx, pctx context.Context, base string, prepare []chromedp.Action[chromedp.Void], button string) (string, error) {
	start := `window.__dm = 'pendente';
navigator.mediaDevices.getDisplayMedia({video: true, audio: true})
  .then(s => { window.__dmStream = s; window.__dm = s.getTracks().map(t => t.kind).sort().join('+'); })
  .catch(e => { window.__dm = 'erro:' + e.name; });
'ok'`
	if _, err := eval[string](pctx, start, true, false); err != nil {
		return "", err
	}
	picker, err := waitTarget(ctx, base, func(t devtoolsTarget) bool { return strings.HasSuffix(t.URL, "picker.html") })
	if err != nil {
		return "", fmt.Errorf("o seletor não abriu: %w", err)
	}
	pk, cancelPk := attach(allocCtx, picker)
	defer cancelPk()
	cards := 0
	for range 40 {
		if cards, _ = eval[int](pk, `document.querySelectorAll('.card').length`, false, false); cards > 0 {
			break
		}
		time.Sleep(250 * time.Millisecond)
	}
	if cards == 0 {
		diag, _ := eval[string](pk, `JSON.stringify({api: typeof window.citadelPicker, scripts: document.scripts.length,
  url: location.href, ready: document.readyState, html: document.documentElement.outerHTML.slice(0, 300)})`, false, false)
		return "", fmt.Errorf("o seletor abriu sem nenhuma tela/janela: %s", diag)
	}
	if err := chromedp.Do(pk, prepare...); err != nil {
		return "", fmt.Errorf("seletor: %w", err)
	}
	// The picker closes right after the click: an error from a vanished window is expected.
	_ = chromedp.Do(pk, chromedp.Click(chromedp.CSS(button)))
	deadline := time.Now().Add(15 * time.Second)
	for time.Now().Before(deadline) {
		if dm, err := eval[string](pctx, `String(window.__dm)`, false, false); err == nil && dm != "pendente" {
			return dm, nil
		}
		time.Sleep(300 * time.Millisecond)
	}
	return "", errors.New("a página não recebeu resposta do seletor")
}

func eval[T any](ctx context.Context, expr string, gesture, await bool) (T, error) {
	var opts []chromedp.EvaluateOption
	if gesture {
		yes := true
		opts = append(opts, func(p *runtime.EvaluateParams) { p.UserGesture = &yes })
	}
	if await {
		opts = append(opts, chromedp.EvalAwaitPromise)
	}
	return chromedp.Run(ctx, chromedp.Evaluate[T](expr, opts...))
}

func devtoolsSocket(ctx context.Context, base string) (string, error) {
	for {
		var v struct {
			WS string `json:"webSocketDebuggerUrl"`
		}
		if err := getJSON(ctx, base+"/json/version", &v); err == nil && v.WS != "" {
			return v.WS, nil
		}
		select {
		case <-ctx.Done():
			return "", ctx.Err()
		case <-time.After(500 * time.Millisecond):
		}
	}
}

func waitTarget(ctx context.Context, base string, match func(devtoolsTarget) bool) (devtoolsTarget, error) {
	deadline := time.Now().Add(45 * time.Second)
	for time.Now().Before(deadline) {
		var ts []devtoolsTarget
		if err := getJSON(ctx, base+"/json/list", &ts); err == nil {
			for _, t := range ts {
				if t.Type == "page" && match(t) {
					return t, nil
				}
			}
		}
		time.Sleep(300 * time.Millisecond)
	}
	return devtoolsTarget{}, errors.New("tempo esgotado")
}

func getJSON(ctx context.Context, url string, out any) error {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
	if err != nil {
		return err
	}
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	return json.NewDecoder(resp.Body).Decode(out)
}
