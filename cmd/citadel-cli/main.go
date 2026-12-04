// Command citadel-cli is the Citadel operator tool for the ADM Master:
// invites (registration tokens), users and VPN peers.
//
// It talks to Synapse through the server's local admin port (127.0.0.1:8008),
// which is not reachable through the VPN. Standard library only.
package main

import (
	"bufio"
	"context"
	"errors"
	"flag"
	"fmt"
	"io"
	"net/netip"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"strings"
	"text/tabwriter"
	"time"

	"citadel/internal/synapse"
	"citadel/internal/wireguard"
)

// version is set at build time: -ldflags "-X main.version=..."
var version = "dev"

const usage = `citadel-cli — ferramenta do ADM Master do Citadel

Uso:
  citadel-cli login <@usuario:dominio>     autentica (senha pedida no terminal) e guarda o token
  citadel-cli logout                        invalida e apaga o token guardado
  citadel-cli invite create [--uses N] [--expires 72h]
  citadel-cli invite list [--all]
  citadel-cli invite revoke <token>
  citadel-cli user list
  citadel-cli vpn keygen                    novo par de chaves WireGuard (+ PSK)
  citadel-cli vpn peer --name NOME --ip 10.73.0.X --server-pubkey CHAVE --endpoint HOST:PORTA [--out DIR] [--append-to wg0.conf]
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
	case "vpn":
		switch sub {
		case "keygen":
			return cmdVPNKeygen()
		case "peer":
			return cmdVPNPeer(rest[1:])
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
	fmt.Printf("Convite: %s\n", tok.Token)
	fmt.Printf("Usos: %s | Expira: %s\n", usesLabel(tok), expiryLabel(tok))
	fmt.Printf("Cadastro (dentro da VPN): https://chat.%s/register — informe o convite quando pedido.\n", domain)
	fmt.Println("Entregue o convite por um canal seguro e separado do acesso à VPN (dupla chave).")
	return nil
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

func cmdVPNKeygen() error {
	priv, err := wireguard.GeneratePrivateKey()
	if err != nil {
		return err
	}
	pub, err := priv.PublicKey()
	if err != nil {
		return err
	}
	psk, err := wireguard.GeneratePresharedKey()
	if err != nil {
		return err
	}
	fmt.Printf("PrivateKey   = %s\nPublicKey    = %s\nPresharedKey = %s\n", priv, pub, psk)
	return nil
}

func cmdVPNPeer(args []string) error {
	fs := flag.NewFlagSet("vpn peer", flag.ContinueOnError)
	name := fs.String("name", "", "nome neutro do dispositivo (ex.: dispositivo-01), nunca o nome do membro")
	ip := fs.String("ip", "", "IP do membro na VPN (ex.: 10.73.0.10)")
	serverPub := fs.String("server-pubkey", "", "chave pública do wg0 do servidor")
	endpoint := fs.String("endpoint", "", "host:porta que o dispositivo chama: a VPS (relé) ou o IP fixo")
	network := fs.String("network", wireguard.DefaultNetwork, "rede da VPN")
	mtu := fs.Int("mtu", wireguard.DefaultMTU, "MTU do túnel")
	out := fs.String("out", ".", "pasta onde gravar <nome>.conf (modo 600)")
	appendTo := fs.String("append-to", "", "wg0.conf do servidor: checa conflitos e acrescenta o [Peer] (em vez de imprimir)")
	if err := fs.Parse(args); err != nil {
		return err
	}
	addr, err := netip.ParseAddr(*ip)
	if err != nil {
		return fmt.Errorf("--ip: %w", err)
	}
	prefix, err := netip.ParsePrefix(*network)
	if err != nil {
		return fmt.Errorf("--network: %w", err)
	}
	spub, err := wireguard.ParseKey(*serverPub)
	if err != nil {
		return fmt.Errorf("--server-pubkey: %w", err)
	}
	server := wireguard.Server{PublicKey: spub, Endpoint: *endpoint, Network: prefix, MTU: *mtu}
	priv, err := wireguard.GeneratePrivateKey()
	if err != nil {
		return err
	}
	psk, err := wireguard.GeneratePresharedKey()
	if err != nil {
		return err
	}
	peer := wireguard.Peer{Name: *name, Address: addr, PrivateKey: priv, PresharedKey: psk}
	if err := peer.Validate(server); err != nil {
		return err
	}
	if *appendTo != "" {
		existing, err := os.ReadFile(*appendTo)
		if err != nil {
			return err
		}
		if err := wireguard.CheckConflicts(string(existing), peer); err != nil {
			return err
		}
	}
	block, err := wireguard.ServerPeerBlock(peer)
	if err != nil {
		return err
	}
	path := filepath.Join(*out, peer.Name+".conf")
	if err := writeNew(path, wireguard.ClientConfig(peer, server)); err != nil {
		return err
	}
	fmt.Printf("Config do membro: %s (entregue em mãos ou por QR: qrencode -t ansiutf8 < %s)\n", path, path)
	if *appendTo == "" {
		fmt.Println("Acrescente ao wg0.conf do servidor e aplique com: wg syncconf wg0 <(wg-quick strip wg0)")
		fmt.Print(block)
		return nil
	}
	f, err := os.OpenFile(*appendTo, os.O_WRONLY|os.O_APPEND, 0)
	if err != nil {
		return err
	}
	if _, err := io.WriteString(f, block); err != nil {
		f.Close()
		return err
	}
	if err := f.Close(); err != nil {
		return err
	}
	fmt.Printf("[Peer] acrescentado em %s\n", *appendTo)
	return nil
}

// writeNew refuses to overwrite: a peer file holds a private key.
func writeNew(path, content string) error {
	f, err := os.OpenFile(path, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0o600)
	if err != nil {
		return err
	}
	if _, err := io.WriteString(f, content); err != nil {
		f.Close()
		return err
	}
	return f.Close()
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
