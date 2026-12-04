# Operação (runbook)

Todos os comandos `citadel …` rodam **como root dentro do Debian (WSL2)**:
abrir com `wsl -d Debian -u root` (ou `sudo -i` depois de definir a senha do usuário).

## 1. Preparar o host (uma vez)

```powershell
# Windows: instalar o Debian (já feito em 27/10, imagem oficial com SHA-256 conferido)
wsl -d Debian -u root --cd E:\citadel -- bash scripts/wsl/bootstrap.sh operador
wsl --terminate Debian               # aplica /etc/wsl.conf (systemd, hostname citadel, interop desligado)
wsl -d Debian -u root passwd operador   # defina a senha do usuário Linux
```

Para o servidor subir sozinho no boot (sem login), rode **como Administrador**:
`scripts\windows\Register-CitadelBoot.ps1`. Ícone "Citadel" no menu Iniciar (sem Admin):
`scripts\windows\Install-CitadelShortcut.ps1`. Teto do WSL para não disputar com jogos (sem Admin;
grava `%UserProfile%\.wslconfig`: 4 GB, 4 processadores, sem WSLg, sem telemetria, sem desligar por
ociosidade): `scripts\windows\Optimize-CitadelHost.ps1 -Apply` (desfazer: `-Remove -Apply`). App Citadel para PC
(Electron, [guia de uso §7](guia-de-uso.md)): `desktop\build.ps1 [-Url https://chat.<domínio>]` monta em `dist\desktop`
e `scripts\windows\Install-CitadelApp.ps1 [-Remove]` instala neste usuário (o ícone do servidor passa a abrir o app). Ligar, conferir e desligar à mão:
`scripts\windows\Start-Citadel.ps1 [-App|-Status|-Stop]` ([guia de uso](guia-de-uso.md)). Para auditar o Windows (somente leitura):
`scripts\windows\Test-CitadelHost.ps1`.

## 2. Instalar / atualizar a stack

```bash
cd /mnt/e/citadel
bash scripts/citadel.sh install    # copia deploy/ -> /srv/citadel (nunca toca .env, config/, data/)
citadel init dev                   # ou: citadel init prod <dominio>   (só na 1ª vez)
citadel up                         # render + sobe
citadel doctor                     # endpoints, bloqueios e isolamento
citadel smoke                      # (dev) login, sala E2EE, token de chamada
```

O `citadel-cli` (Go) é compilado no Windows e copiado pelo `install`:

```powershell
$env:GOOS='linux'; $env:GOARCH='amd64'; $env:CGO_ENABLED='0'
go build -trimpath -ldflags "-s -w" -o dist/citadel-cli-linux-amd64 ./cmd/citadel-cli
```

Commits: autor `Jonh0017` pelo e-mail noreply do GitHub e data em UTC ([CLAUDE.md §9](../CLAUDE.md)).

## 3. Criar o ADM Master (só o Chefe, uma vez por instalação)

```bash
citadel admin chefe                # pede a senha no terminal; ninguém mais a vê
citadel-cli login @chefe:<dominio> # token de admin fica em /root/.config/citadel/admin.token (600)
```

Depois, no Element Web: configure a **chave de recuperação** (guardar offline, em papel) e verifique cada novo dispositivo por verificação cruzada.
Nome de exibição, avatar e nomes de sessão **neutros** — outros membros veem os nomes das sessões (ADR-024).

No **modo dev** o `citadel admin chefe` não pergunta nada: gera a senha e a guarda em `dev-credentials.txt` (com teste1 e teste2). `citadel demo` monta o servidor de demonstração dele (espaço "Citadel": #geral, #jogos, #avisos só para ADM, Voz geral, Jogando; teste1 = ADM PL 50, teste2 = usuário PL 0). As salas nascem na **versão 12**: quem cria a sala tem poder acima de 100 e não pode aparecer na lista `users` dos power levels (o Synapse recusa com 400 e ainda deixa uma sala vazia para trás).

## 4. Convidar um membro (link de uso único — ADR-046)

```bash
citadel-cli invite create                # padrão: 1 cadastro, vale 72 h (--uses N, --expires 24h)
# Link de convite: https://chat.<dominio>/register/<dominio>/?token=…
```

Mande **o link** só para a pessoa, por um canal privado. Ela abre no navegador e a tela de cadastro do Cinny já vem com o convite preenchido: escolhe usuário (apelido) e senha e pronto — sem VPN, sem instalar nada antes. O convite queima no primeiro cadastro; o Caddy tira o `?token=` do endereço antes de repassar ao contêiner do Cinny (o token não chega a log nenhum do servidor).
Acompanhar: `citadel-cli invite list`, `citadel-cli user list`. Revogar convite ainda não usado: `citadel-cli invite revoke <token>`. Interface reserva (sessões e chaves avançadas): `https://element.<dominio>`.
Tirar alguém: desativar a conta pela Admin API, de dentro do servidor (o `citadel-cli` ainda não tem esse comando). Aparelho perdido: o membro encerra a sessão dele de outro aparelho (Configurações → Sessões) e troca a senha.

## 5. Backup e restauração

```bash
citadel backup     # pg_dump (consistente) + mídia + chaves + config; guarda os 7 mais recentes
```

- Defina `BACKUP_AGE_RECIPIENT=age1…` no `.env` para o backup sair **cifrado** (`age-keygen` gera o par; a chave privada fica **offline** com o Chefe).
- Nunca copiar `data/postgres` com `tar` (banco rodando corrompe). O `pg_dump -Fc` é o caminho.
- Restaurar (instalação nova, mesmo domínio): `citadel install && citadel init …` → repor `.env`, `data/synapse/keys`, `media_store` → subir só o postgres → `pg_restore -U synapse -d synapse --clean` → `citadel up`.
- Teste de restauração: obrigatório antes de encerrar a Fase 1.

## 6. Atualizar versões

1. Ler as notas de versão e o `docs/upgrade.md` do Synapse (há mudanças que quebram config).
2. Trocar **tag e digest** no `deploy/compose.yaml` (digest: `docker pull <imagem:tag>` → `docker image inspect -f '{{index .RepoDigests 0}}'`).
3. `citadel backup` → `bash scripts/citadel.sh install` → `citadel up` → `citadel doctor` (+ `smoke` no dev).
4. Commit com as versões novas e atualizar a tabela em `docs/decisoes.md`.

Nunca usar `latest`. Synapse e Element Web publicam RC uma semana antes; preferir versões finais.

## 7. Testes automáticos

| Teste | Comando (root no Debian) | O que prova |
|---|---|---|
| Saúde | `citadel doctor` | endpoints, bloqueios (Admin API/federação), Synapse sem internet |
| API | `citadel smoke` (dev) | login, sala E2EE, token de chamada |
| Fachada (ensaio, dev) | `bash tests/rede/fachada-simulada.sh` | "VPS" em contêiner com o firewall da Oracle: provisionamento por SSH; membro **sem VPN** chega a 443, 7881 e 7882 pela VPS com o IP real; pacotes cheios pelo túnel; o resto fechado; VPS sem acesso à casa (inclusive maliciosa); tudo de volta após reiniciar a VPS; nenhuma resposta fora do túnel |
| Fachada (VPS real) | `bash tests/rede/fachada-simulada.sh --real <IP>` (produção) | membro simulado sai pela internet, entra pela VPS: Cinny com certificado público, Synapse responde, Admin API 404, mídia TCP conecta; portas fechadas; VPS sem acesso à casa |
| Interface | `bash tests/e2e/run.sh` (dev) | 2 navegadores: login no Cinny, mensagem, entrada no canal de voz e **2 participantes com mídia conectada** no LiveKit; capturas em `/srv/citadel/e2e-out` |
| Interface pelo Windows | `tests\e2e\run-windows.ps1 [-Hold 6m]` (dev, PowerShell) | o mesmo, com 2 Edge no **Windows** — o caminho da janela do Citadel neste PC; `-Hold` segura a chamada e confere a mídia a cada 15 s |
| App para PC | `dist\desktop-check.exe -exe dist\desktop\Citadel-win32-x64\Citadel.exe` (dev; compilar com `$env:GOOS='windows'; go -C tests/e2e build -trimpath -o ../../dist/desktop-check.exe ./desktop`) | uma cópia de teste do app (perfil descartável) abre o Citadel; nega localização, janelas e navegação para fora; o seletor de tela próprio entrega tela + som do PC, e cancelar recusa. Abre janelas na tela por alguns segundos |

O e2e precisa do binário: `go -C tests/e2e build -trimpath -o ../../dist/e2e-linux-amd64 .` (com `GOOS=linux GOARCH=amd64 CGO_ENABLED=0`).
Ao atualizar o Cinny, rode o e2e: se ele acusar violação de CSP, o console mostra o hash novo para o Caddyfile.

## 8. Acessar o modo dev pelo navegador do Windows

`https://chat.citadel.localhost` (e `element.`, `matrix.`, `rtc.`). O certificado vem da CA interna do Caddy, então o navegador avisa. Duas opções:

- **Aceitar o aviso** em cada um dos endereços (chat, matrix, rtc) — simples, só para teste.
- Ou confiar na CA (Usuário atual → Autoridades de Certificação Raiz Confiáveis): o ícone Citadel pergunta na primeira vez e o Windows confirma ([guia de uso §2](guia-de-uso.md)). Ela fica em `/srv/citadel/data/caddy/caddy/pki/authorities/local/root.crt` e muda a cada `reset-dev` (o ícone pergunta de novo). **Remova depois do teste** com `Start-Citadel.ps1 -UntrustDevCA`: uma CA confiável pode assinar qualquer site.
- `curl.exe` do Windows precisa de `--ssl-no-revoke` com essa CA (ela não publica lista de revogação).

Usuários de teste: `/srv/citadel/dev-credentials.txt` (modo 600). Zerar tudo: `citadel reset-dev`.

Tema escuro (como o Discord): no Cinny, Configurações → Aparência.

## 9. Diagnóstico

| Sintoma | Verificar |
|---|---|
| Tudo caiu de repente | o WSL desliga a distro ociosa → tarefa `Citadel-WSL` (item 1) |
| Chamada não conecta, ou cai com "Something went wrong" depois de alguns minutos | a mídia nunca conectou: `citadel logs livekit` mostra `removing participant without connection` a cada 15 s (o cliente desiste e tenta de novo). No dev o LiveKit tem de anunciar `127.0.0.1` (o Windows só alcança o WSL pelo localhost; o firewall do Hyper-V bloqueia o IP do WSL) e a janela tem de ser aberta pelo ícone (Edge com `--allow-loopback-in-peer-connection`; feche a janela antiga por completo antes). Prova: `tests\e2e\run-windows.ps1 -Hold 6m` |
| 502 no proxy | `citadel ps` (contêiner reiniciando?) e `citadel logs caddy` |
| Erro de `server_name` | o banco foi criado para outro domínio — é permanente |
| Login com 429 | limite do Synapse contra força bruta (por IP e por conta; `rc_login` no `homeserver.yaml`); aguarde |
| Túnel até a VPS sem handshake | `wg show wg-relay`; falta a regra UDP `51821` no firewall do provedor ([vps-oracle.md §4](vps-oracle.md)) ou a VPS caiu. Sem o túnel, ninguém de fora alcança o Citadel (e as respostas não saem por outro caminho) |
| Site abre, chamada não conecta (produção) | regras TCP `7881` e UDP `7882` no firewall do provedor; `citadel doctor` (bloco "fachada pública") |
| VPS da Oracle sumiu ou parou | recolhida por ociosidade → [vps-oracle.md §5](vps-oracle.md), recriar e `citadel relay-provision <IP-novo> ubuntu`; o IP muda: trocar os registros A do domínio (os membros não reinstalam nada) |
| PC lento jogando | `Optimize-CitadelHost.ps1 -Apply` aplicado? (`wsl -d Debian -- nproc` tem de dar 4) |
