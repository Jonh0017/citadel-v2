// Command citadel-cli is the Citadel v2 operator tool for the ADM Master:
// invites (single-use registration links) and users.
//
// It talks to Synapse through the server's local admin port (127.0.0.1:8008),
// which is never reachable from the internet. Standard library only.
package main

import (
	"bufio"
	"context"
	"errors"
	"flag"
	"fmt"
	"io"
	"net/url"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"strings"
	"text/tabwriter"
	"time"

	"citadel/internal/synapse"
)

// version is set at build time: -ldflags "-X main.version=..."
var version = "dev"

const usage = `citadel-cli — ferramenta do ADM Master do Citadel v2

Uso:
  citadel-cli login <@usuario:dominio>     autentica (senha pedida no terminal) e guarda o token
  citadel-cli logout                        invalida e apaga o token guardado
  citadel-cli invite create [--uses N] [--expires 72h]   link de convite de uso único
  citadel-cli invite list [--all]
  citadel-cli invite revoke <token>
  citadel-cli user list
  citadel-cli version

Ambiente:
  CITADEL_ADMIN_URL    padrão http://127.0.0.1:8008 (porta administrativa local do servidor)
  CITADEL_TOKEN_FILE   padrão ~/.config/citadel/admin.token (modo 600)
`

func main() {
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt)
	defer stop()
	if err := run(ctx, os.Args[1:]); err != nil {
		fmt.Fprintln(os.Stderr, "erro:", err)
		os.Exit(1)
	}
}

func run(ctx context.Context, args []string) error {
	if len(args) == 0 {
		fmt.Fprint(os.Stderr, usage)
		return errors.New("faltou o comando")
	}
	cmd, rest := args[0], args[1:]
	sub := ""
	if len(rest) > 0 && !strings.HasPrefix(rest[0], "-") {
		sub = rest[0]
	}
	switch cmd {
	case "login":
		return cmdLogin(ctx, rest)
	case "logout":
		return cmdLogout(ctx)
	case "invite":
		switch sub {
		case "create":
			return cmdInviteCreate(ctx, rest[1:])
		case "list":
			return cmdInviteList(ctx, rest[1:])
		case "revoke":
			return cmdInviteRevoke(ctx, rest[1:])
		}
	case "user":
		if sub == "list" {
			return cmdUserList(ctx)
		}
	case "version", "--version", "-v":
		fmt.Println("citadel-cli", version)
		return nil
	case "help", "--help", "-h":
		fmt.Print(usage)
		return nil
	}
	fmt.Fprint(os.Stderr, usage)
	return fmt.Errorf("comando desconhecido: %s", strings.Join(args, " "))
}

func adminURL() string {
	if u := os.Getenv("CITADEL_ADMIN_URL"); u != "" {
		return u
	}
	return "http://127.0.0.1:8008"
}

func tokenFile() (string, error) {
	if f := os.Getenv("CITADEL_TOKEN_FILE"); f != "" {
		return f, nil
	}
	dir, err := os.UserConfigDir()
	if err != nil {
		return "", err
	}
	return filepath.Join(dir, "citadel", "admin.token"), nil
}

// adminClient loads the stored token; every command that needs it goes through here.
func adminClient() (*synapse.Client, error) {
	f, err := tokenFile()
	if err != nil {
		return nil, err
	}
	b, err := os.ReadFile(f)
	if errors.Is(err, os.ErrNotExist) {
		return nil, errors.New("sem token guardado — rode: citadel-cli login @usuario:dominio")
	}
	if err != nil {
		return nil, err
	}
	return synapse.New(adminURL(), strings.TrimSpace(string(b))), nil
}

func cmdLogin(ctx context.Context, args []string) error {
	if len(args) != 1 || !strings.HasPrefix(args[0], "@") {
		return errors.New("uso: citadel-cli login @usuario:dominio")
	}
	user := args[0]
	password, err := readPassword(fmt.Sprintf("Senha de %s: ", user))
	if err != nil {
		return err
	}
	c := synapse.New(adminURL(), "")
	res, err := c.Login(ctx, user, password, "citadel-cli")
	if err != nil {
		return fmt.Errorf("login falhou: %w", err)
	}
	c.Token = res.AccessToken
	admin, err := c.IsAdmin(ctx, res.UserID)
	if err != nil || !admin {
		_ = c.Logout(ctx)
		if err != nil {
			return fmt.Errorf("não consegui confirmar que %s é admin: %w", res.UserID, err)
		}
		return fmt.Errorf("%s não é admin do servidor: o citadel-cli é só do ADM Master", res.UserID)
	}
	f, err := tokenFile()
	if err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Dir(f), 0o700); err != nil {
		return err
	}
	if err := os.WriteFile(f, []byte(res.AccessToken+"\n"), 0o600); err != nil {
		return err
	}
	fmt.Printf("ok: logado como %s (dispositivo %s). Token em %s\n", res.UserID, res.DeviceID, f)
	return nil
}

func cmdLogout(ctx context.Context) error {
	c, err := adminClient()
	if err != nil {
		return err
	}
	if err := c.Logout(ctx); err != nil {
		fmt.Fprintln(os.Stderr, "aviso: o servidor não confirmou o logout:", err)
	}
	f, err := tokenFile()
	if err != nil {
		return err
	}
	if err := os.Remove(f); err != nil && !errors.Is(err, os.ErrNotExist) {
		return err
	}
	fmt.Println("ok: token invalidado e apagado")
	return nil
}

func cmdInviteCreate(ctx context.Context, args []string) error {
	fs := flag.NewFlagSet("invite create", flag.ContinueOnError)
	uses := fs.Int("uses", 1, "quantos cadastros o convite permite (0 = ilimitado)")
	expires := fs.Duration("expires", 72*time.Hour, "validade do convite (0 = nunca expira)")
	if err := fs.Parse(args); err != nil {
		return err
	}
	c, err := adminClient()
	if err != nil {
		return err
	}
	var until time.Time
	if *expires > 0 {
		until = time.Now().Add(*expires)
	}
	tok, err := c.CreateRegistrationToken(ctx, *uses, until)
	if err != nil {
		return err
	}
	me, err := c.WhoAmI(ctx)
	if err != nil {
		return err
	}
	domain := me[strings.IndexByte(me, ':')+1:]
	fmt.Printf("Link de convite: %s\n", inviteLink(domain, tok.Token))
	fmt.Printf("Convite: %s | Usos: %s | Expira: %s\n", tok.Token, usesLabel(tok), expiryLabel(tok))
	fmt.Println("Mande o link só para a pessoa, por um canal privado. Quem abrir cria a conta (o convite já vem preenchido).")
	return nil
}

// inviteLink is the single-use sign-up link: Cinny's register page reads the token from the
// query string and submits it by itself. Caddy strips it before proxying (no access log).
func inviteLink(domain, token string) string {
	u := url.URL{
		Scheme:   "https",
		Host:     "chat." + domain,
		Path:     "/register/" + domain + "/",
		RawQuery: url.Values{"token": {token}}.Encode(),
	}
	return u.String()
}

func cmdInviteList(ctx context.Context, args []string) error {
	fs := flag.NewFlagSet("invite list", flag.ContinueOnError)
	all := fs.Bool("all", false, "inclui convites usados e expirados")
	if err := fs.Parse(args); err != nil {
		return err
	}
	c, err := adminClient()
	if err != nil {
		return err
	}
	toks, err := c.ListRegistrationTokens(ctx, !*all)
	if err != nil {
		return err
	}
	w := tabwriter.NewWriter(os.Stdout, 0, 2, 2, ' ', 0)
	fmt.Fprintln(w, "CONVITE\tUSOS\tCONCLUÍDOS\tPENDENTES\tEXPIRA")
	for _, t := range toks {
		fmt.Fprintf(w, "%s\t%s\t%d\t%d\t%s\n", t.Token, usesLabel(t), t.Completed, t.Pending, expiryLabel(t))
	}
	return w.Flush()
}

func cmdInviteRevoke(ctx context.Context, args []string) error {
	if len(args) != 1 {
		return errors.New("uso: citadel-cli invite revoke <token>")
	}
	c, err := adminClient()
	if err != nil {
		return err
	}
	if err := c.DeleteRegistrationToken(ctx, args[0]); err != nil {
		return err
	}
	fmt.Println("ok: convite revogado")
	return nil
}

func cmdUserList(ctx context.Context) error {
	c, err := adminClient()
	if err != nil {
		return err
	}
	users, err := c.ListUsers(ctx)
	if err != nil {
		return err
	}
	w := tabwriter.NewWriter(os.Stdout, 0, 2, 2, ' ', 0)
	fmt.Fprintln(w, "USUÁRIO\tNOME\tPAPEL\tSITUAÇÃO\tCRIADO")
	for _, u := range users {
		role := "usuário"
		if u.Admin {
			role = "ADM Master"
		}
		state := "ativo"
		switch {
		case u.Deactivated:
			state = "desativado"
		case u.Locked:
			state = "bloqueado"
		}
		fmt.Fprintf(w, "%s\t%s\t%s\t%s\t%s\n", u.Name, u.DisplayName, role, state, time.UnixMilli(u.CreationTS).Format("2006-01-02"))
	}
	return w.Flush()
}

func usesLabel(t synapse.RegistrationToken) string {
	if t.UsesAllowed == nil {
		return "ilimitado"
	}
	return fmt.Sprint(*t.UsesAllowed)
}

func expiryLabel(t synapse.RegistrationToken) string {
	exp, ok := t.Expiry()
	if !ok {
		return "nunca"
	}
	return exp.Local().Format("2006-01-02 15:04")
}

// readPassword reads a line without echo using stty (no external Go dependencies).
func readPassword(prompt string) (string, error) {
	fmt.Fprint(os.Stderr, prompt)
	if err := stty("-echo"); err != nil {
		fmt.Fprint(os.Stderr, "(aviso: a digitação ficará visível) ")
	} else {
		defer func() {
			_ = stty("echo")
			fmt.Fprintln(os.Stderr)
		}()
	}
	line, err := bufio.NewReader(os.Stdin).ReadString('\n')
	if err != nil && !errors.Is(err, io.EOF) {
		return "", err
	}
	line = strings.TrimRight(line, "\r\n")
	if line == "" {
		return "", errors.New("senha vazia")
	}
	return line, nil
}

func stty(arg string) error {
	cmd := exec.Command("stty", arg)
	cmd.Stdin = os.Stdin
	return cmd.Run()
}
