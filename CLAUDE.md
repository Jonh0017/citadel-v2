# PROJETO CITADEL — memória do projeto

> Leia inteiro antes de qualquer ação. Idioma: **pt-BR**. Trate o dono como **"Chefe"**.
> Estilo: conciso, direto, tabelas e listas, pouco preâmbulo, resumo no fim, sempre antecipar o próximo passo.
> Este arquivo é a versão viva do briefing — atualize a seção 3 a cada sessão.

## 1. Autoria pública, operação neutra (revisada em 02/12 — ADR-045)

**O código é público e de autoria do Chefe** (GitHub, conta pessoal dele): ele quer ser visto como quem teve a ideia e iniciou o projeto, junto com as IAs.
**A operação continua neutra:** domínio, IPs, VPS, contas de operação, segredos e dados dos membros **nunca** entram no repositório.

| Onde | Regra |
|---|---|
| Git | Autor = conta do GitHub do Chefe, pelo e-mail **noreply** do GitHub (nunca o e-mail pessoal). Commits com data em **UTC** (`git ci`) e coautoria do Claude. Os commits até 02/12 nasceram como `Citadel <citadel@citadel.invalid>` |
| Repositório público | Nunca: o **e-mail do Citadel** (o Chefe sabe qual é; nos docs, `<e-mail do Citadel>`), `.env`, senhas, tokens, chaves, domínio real, IP da casa ou da VPS, `dev-credentials.txt`, logs, backups, dados ou mensagens de membros. Auditar o histórico antes de cada envio |
| Servidor | Hostname `citadel`, usuário `operador`. Nada derivado do nome do PC ou da conta Windows |
| Docs/código | Sem caminhos pessoais (`C:\Users\...`), nomes, apelidos, localização, specs que identifiquem |
| Contas externas | Domínio, DNS, VPS: e-mail exclusivo do Citadel `<e-mail do Citadel>` (nunca o pessoal), WHOIS privado, nomes neutros. Let's Encrypt sem e-mail |
| Matrix | ADM Master `@chefe`; nome de exibição, avatar e nomes de sessão neutros |
| Armazenamento | Repo fora de nuvem pessoal (OneDrive/Drive). Repo vive em `E:\citadel` (desde 15/11; antes `C:\citadel`), com cópia pública no GitHub |

Se uma tarefa exigir dado pessoal além da autoria, **parar e perguntar**. Na dúvida, neutro.

## 2. Missão

Plataforma de comunicação **privada estilo Discord** (texto + **voz** + tela + IA local), **auto-hospedada**, para ~**20 pessoas** convidadas.
Objetivo: **independência total de big techs e intermediários**. **Prioridade nº 1: segurança.** Prioridade funcional nº 1: **voz**.

| Ameaça | Mitigação |
|---|---|
| Plataforma de terceiro bloqueada | Self-host |
| Empresa lendo/entregando dados | Zero SaaS no runtime |
| Invasão/apreensão do servidor | **E2EE obrigatório** + disco cifrado |
| Varredura da internet | Nada exposto; acesso só por VPN |
| Ordem judicial contra o ADM | **Não eliminável** (BR). E2EE + retenção mínima + coletar o mínimo |

O projeto protege contra intermediários, não coloca ninguém fora da lei. Não hospedar conteúdo ilegal.

## 3. Estado atual (31/10/2026)

**Fase 0 validada no modo dev**: stack em `/srv/citadel` (Debian 13/WSL2); `doctor`, `smoke`, teste da VPN (membro simulado e malicioso) e **e2e de interface** (2 navegadores no Cinny → canal de voz → 2 participantes no LiveKit, 0 violações de CSP) passando.
Interface estilo Discord = **Cinny** em `chat.` (ADR-026). VPN direta (`wg0`, MTU 1420) já no ar com IP de documentação.
Rastros pessoais removidos (commit, hostname, usuário Linux, logs antigos, repo fora do OneDrive).
28/10: `Start-Citadel.ps1` (ligar/conferir/desligar sem Admin) e `docs/guia-de-uso.md` (este PC, mesma rede, outra rede). O Chefe questionou o IP fixo (fica no CPF dele e todo membro o vê) → **VPS em SP recomendada** (ADR-025 em revisão; troca A↔B testada no servidor).
28/10 (tarde): **ícone "Citadel"** no menu Iniciar (`Install-CitadelShortcut.ps1` → abre em 1,4 s se o servidor já está no ar, janela de app do Edge em perfil próprio — ADR-030); **app instalável com a marca Citadel** no PC e no celular (PWA, ícones próprios, logo do login trocado — ADR-031); **temas Claro e Escuro** seguindo o aparelho (ADR-032). Opção de VPS **grátis**: Oracle Always Free em SP (com poréns, `rede-vpn.md`); NordVPN não serve.
31/10: o Chefe **escolheu a Oracle grátis** (ADR-033) → `docs/vps-oracle.md` (passo a passo: A1.Flex 1 OCPU/**1 GB**, Ubuntu 24.04, UDP 51820-51821 na Security List). `setup-relay.sh` pronto para a imagem da Oracle (ADR-034) e **ensaiado** (`tests/vpn/rele-simulado.sh`: "VPS" em contêiner com o firewall da Oracle, membro pela VPS, VPS reiniciada). **Leve para jogar** (ADR-035): `.wslconfig` (4 GB/4 CPUs, sem WSLg/telemetria/desligar ocioso), teto por contêiner, voz com prioridade, app 12 → 3,6 MB comprimido + cache. **ADM Master de teste** `@chefe` (senha em `dev-credentials.txt`) e servidor de demonstração `citadel demo` (ADR-036); o ícone pergunta antes de confiar na CA de teste.
31/10 (noite): o Chefe entrou como `chefe`, compartilhou a tela e a chamada "caiu" em ~5 min → a mídia **nunca conectava** do Windows (firewall do Hyper-V + relé do localhost só TCP). Corrigido: no dev o LiveKit anuncia `127.0.0.1` (ADR-037); e2e agora exige mídia conectada e roda também do Windows (`run-windows.ps1 -Hold`).
31/10 (noite, 2): **app Citadel para PC** (Electron 44.10.1, `desktop/`, ADR-038): sem a barra "está compartilhando sua tela", seletor de tela/janela próprio com som do PC, bandeja, só abre o Citadel. Instalado neste PC (o ícone do servidor abre o app); `.zip` de ~140 MB para amigos (montar com `-Url` do domínio real). Domínio grátis da deSEC (`dedyn.io`) documentado como caminho mais curto.
01/11: **backup antes de formatar o C:** (só o C: será formatado) → `F:\Backup-Citadel-2026-11-01` (repo + `citadel.bundle`, `srv-citadel.tar.gz` com segredos, **`wsl-debian.tar.gz` = o Debian inteiro**, `RESTAURAR.txt`) e `F:\Backup-PC-2026-11-01` (arquivos pessoais do Chefe, fora do projeto). Depois de reinstalar o Windows: restaurar pelo `RESTAURAR.txt` (`wsl --import`) e rodar `doctor`, `smoke` e os testes. Jogos ficaram de fora (o Chefe baixa de novo).
15/11: C: formatado; o backup está em **`E:`** (não `F:`). O Chefe não quer o Citadel no C: → repo copiado para **`E:\citadel`** e `scripts\windows\Restore-CitadelWSL.ps1` (WSL sem distro + `wsl --import` do Debian em `E:\WSL`, swap em `E:`). Neste PC ainda falta o WSL (Node e a CLI do Gemini já estão).
15/11 (2): o Chefe pediu e **aprovou a reestruturação** → `docs/reestruturacao.md` (ADR-039 a 044). **R1 feita**: Git 2.56.1 e Go 1.27.4 portáteis em `E:\tools` (`. E:\tools\env.ps1` em cada terminal), `go vet` e `go test` limpos. **Próxima: R2** (porta pela chave, teste sem servidor). Resumo: núcleo Matrix/LiveKit/Cinny fica; entrar em 3 passos com **porta embutida no app pela chave** (iroh 1.0, sem VPN separada, sem domínio, atravessa o CGNAT), convite único, instalador único, atalhos, funções liberadas. Decisões do Chefe: porta = escolha do Claude (direto + relé cego público, temporário); **só PC por enquanto**; **VPS e Debian adiados**.
02/12: **publicado no GitHub, público**: `https://github.com/Jonh0017/citadel` (ADR-045). Autoria dos commits = `Jonh0017` (e-mail noreply do GitHub); e-mail do Citadel tirado de todo o histórico; auditoria limpa antes do envio. `gh` 2.106.0 portátil em `E:\tools` (login em `E:\tools\gh-config`, token no cofre do Windows). **Próxima: R2.**

Pendências **do Chefe**:

| # | Pendência | Doc |
|---|---|---|
| 1 | ✅ Porta de entrada escolhida (Oracle grátis). Falta: **criar a conta e a VM** e passar **só o IP** → `citadel relay-provision <IP> ubuntu` + `rele-simulado.sh --real <IP>` | `docs/vps-oracle.md` |
| 2 | ✅ E-mail exclusivo criado (Gmail). Falta: 2FA por app/chave, **sem** telefone pessoal de recuperação, usar num perfil de navegador separado do pessoal | ADR-024 |
| 3 | Domínio **neutro** + conta deSEC. Caminho mais curto: **grátis** `<nome>.dedyn.io` da própria deSEC (sem registrador, sem WHOIS; é o `server_name` para sempre) | `docs/dominio-tls.md` |
| 4 | Esvaziar a **lixeira online do OneDrive** (a 1ª versão do repo, com o e-mail no commit, foi sincronizada) | — |
| 5 | Rodar `scripts\windows\Register-CitadelBoot.ps1` como Admin (o WSL desliga ocioso) | `docs/operacao.md` |
| 6 | Rodar `scripts\windows\Test-CitadelHost.ps1` (auditoria só leitura) | — |
| 7 | Senha do usuário Linux: `wsl -d Debian -u root passwd operador` | — |
| 8 | IPv6 da rede quebrado (endereço sem rota) — corrigir no roteador ou desativar | `docs/rede-vpn.md` |

## 4. Decisões

Todas em **`docs/decisoes.md`**. As que mais pesam:

| Área | Decisão |
|---|---|
| Núcleo | Synapse, federação desligada (3 camadas) |
| Interface | **Cinny** (estilo Discord, marca Citadel) em `chat.` com CSP rígida; **app para PC em Electron** (`desktop/`); Element Web reserva em `element.`; Element X no celular |
| Voz | Element Call embutido + LiveKit + lk-jwt-service **standalone** (sem token de personificação) |
| Rede | **VPS Oracle grátis em SP como relé cego** (ADR-033/034): os membros só veem o IP da Oracle; a casa só faz conexão de saída. Caminho A (IP fixo, ADR-025) segue no código como reserva |
| Desempenho | **Leve para jogar** (ADR-035): teto do WSL, teto por contêiner, voz com prioridade de CPU, app comprimido e em cache |
| TLS | Domínio neutro + **deSEC** + Let's Encrypt DNS-01 wildcard |
| Push | Nenhum agora; ntfy (Android) na Fase 1; iPhone sem push |
| ADM Master | **Política (A)**: membro forçado dos canais; DMs privadas; membros avisados |
| Isolamento | Rede Docker `internal` sem saída para Synapse/Postgres/Element/lk-jwt |
| Imagens | Tag fixa + digest SHA-256 |

## 5. Hierarquia de acesso

| Papel | Quem | Matrix |
|---|---|---|
| **ADM Master** | **Somente o Chefe** | Único `admin: true` (Admin API só via `127.0.0.1:8008`) + PL **100** |
| ADM | Escolhidos pelo Chefe | PL **50** — moderar, convidar, remover. Sem Admin API |
| Usuário | Convidados | PL **0** |

Entrada: **dupla chave** = convite Matrix de uso único (`citadel-cli invite create`) + peer WireGuard aprovado (`citadel-cli vpn peer`), por canais diferentes.
Salas versão 12 (padrão do Synapse 1.164): quem **cria** a sala tem poder acima de 100 e não entra na lista `users` dos power levels — o ADM Master cria os canais e fica acima de todos.

## 6. Host

| Fase | Host |
|---|---|
| 0–1 (agora) | PC principal (Windows 11) — stack no **WSL2 Debian 13** |
| 2 | PC secundário — Windows 11 (conta local com nome neutro) + WSL2 |
| 2.5+ | Debian 13 nativo + LUKS — copiar `/srv/citadel` |

**Regra de ouro:** todo o Citadel vive em `/srv/citadel` dentro do WSL2. Nada de caminhos `C:\` na stack.
WSL: systemd, hostname `citadel`, usuário `operador` (sudo), **interop Linux→Windows desligado**, Docker Engine do repo oficial.

## 7. Roadmap

| Fase | Entrega | Estado |
|---|---|---|
| **0** | Repo, CGNAT, Compose, teste com amigos | dev ✅ · prod ⏳ (VPN + domínio) |
| 1 | Política (A), power levels, retenção, backup automático cifrado, ntfy, ACLs | — |
| 2 | PC secundário + VPN definitiva | — |
| 2.5 | Debian 13 nativo + LUKS | — |
| 3 | Go: `citadel-cli` completo, bot de IA local (mautrix-go + Ollama), painel do ADM Master | CLI base ✅ |

## 8. Time de IAs

| IA | Papel |
|---|---|
| **Claude Code** | Engenheiro-chefe / único implementador |
| **Gemini** | Auxiliar e complemento (CLI instalada: consultar de pasta vazia, só com descrição neutra); auditor de segurança no fim de cada fase (`docs/revisao-argon.md`) |
| **ChatGPT** | Ajuda **temporária** na criação e no refino. **Sem integração**: nada no projeto depende dele (o Chefe não vai manter) |

1. Um só implementador. Achados das outras IAs voltam como tarefas aqui.
2. **NUNCA** colar em IA: `.env`, senhas, tokens, chaves, dados pessoais, dados/mensagens de usuários.
3. IAs de big tech só para **construir**. Zero IA de nuvem no runtime.

## 9. Convenções do repositório

- Repo em `E:\citadel` (no WSL: `/mnt/e/citadel`), **público no GitHub** na conta do Chefe (ADR-045). Antes de cada `git push`: conferir que nada da lista do §1 entrou.
- Neste PC, `git` e `go` são portáteis: rodar `. E:\tools\env.ps1` antes (põe os dois no PATH, caches do Go no `E:` e a config global do Git em `E:\tools\gitconfig`, vazia).
- Commits: `git ci -m "..."` (alias local: data em UTC + identidade neutra). Nunca `git commit` com identidade global.
- `deploy/` é copiado para `/srv/citadel` por `scripts/citadel.sh install`; templates renderizados com `envsubst` (lista explícita).
- Shell: `bash` com `set -euo pipefail`, limpo no `shellcheck`. Arquivos com **LF** (`.gitattributes`).
- PowerShell (`scripts/windows`): **somente ASCII** (o PowerShell 5.1 lê arquivo sem BOM como ANSI).
- Go: só biblioteca padrão; código/comentários em inglês, mensagens em pt-BR; `go vet` + `go test` limpos; build com `-trimpath`.
- Atualizar versão = tag **e** digest + linha em `docs/decisoes.md`.

## 10. Lições do ambiente

- **WSL desliga a distro ociosa** → contêineres caem. Resolvido por `.wslconfig` `[general] instanceIdleTimeout=-1` (`Optimize-CitadelHost.ps1`); o `sleep infinity` do `Start-Citadel`/tarefa `Citadel-WSL` fica de reserva. Sem teto, o WSL usa metade da RAM e todos os núcleos — e o nginx sobe **um worker por núcleo** (eram 32 por contêiner).
- **IPv6 quebrado** na rede: downloads no Windows podem travar → `curl.exe -4`.
- **PowerShell 5.1 + `wsl -- sh -c '...'`** mutila aspas → escrever um script e rodar `wsl -d Debian -u root -- bash /mnt/c/.../script.sh`.
- Element Web escuta na 80 por padrão → fixado em 8080 via `ELEMENT_WEB_PORT`.
- CA interna do Caddy (dev): `/srv/citadel/data/caddy/caddy/pki/authorities/local/root.crt`.
- Logins repetidos em teste batem no rate-limit do Synapse (429) — no dev o `zz-dev.yaml` relaxa; em prod é proteção.
- `citadel up` reinicia caddy/synapse/livekit quando a config deles muda (soma de verificação em `data/.cfgsum-*`).
- Cinny: scripts embutidos liberados por hash na CSP; ao atualizar, rodar `tests/e2e/run.sh` (o console mostra o hash novo).
- chromedp v0.21 mudou a API (`Action[T]`, `chromedp.Do`, seletores `CSS(...)`/`Search(...)`, eventos via `chromedp.Events`); iniciar o navegador antes de assinar eventos.
- `citadel up` só termina com tudo saudável (`compose up --wait`); antes, o `doctor` logo depois pegava 502 do Synapse ainda iniciando.
- `curl.exe` do Windows (Schannel) recusa a CA de teste por falta de lista de revogação → `--ssl-no-revoke` (só teste). Windows → `https://chat.citadel.localhost` funciona.
- Trocar de caminho da VPN (A↔B) muda endpoint e MTU: `vpn_base` ajusta o `wg0`; configs já entregues precisam ser reemitidas.
- Imagem do Cinny: arquivos nossos entram com `COPY --chmod=0644` (o `install` deixa 0640 e o nginx roda como usuário `nginx` → 403). O nginx do Cinny só serve arquivo de `/assets` e `/public` (e poucos na raiz); o resto vira `index.html`.
- Ícones do app: `bash deploy/cinny/icons/gerar.sh` (contêiner descartável) a partir dos SVGs; PNG/ICO vão para o repo.
- A área de trabalho do Chefe está no OneDrive: atalhos só no menu Iniciar (local).
- O e2e esvazia as contas de teste antes de semear (só o que o teste1 criou): fica um só espaço "Teste e2e"; o servidor de demonstração do `@chefe` não é tocado.
- Synapse 1.164 cria salas **v12**: o criador não pode estar em `power_levels.users` (400) — e o erro **deixa uma sala vazia** para trás.
- Imagens Ubuntu da Oracle: iptables (netfilter-persistent) com `REJECT` no fim de INPUT/FORWARD → o `setup-relay.sh` tira só esses dois; nunca `flush ruleset` (apagaria as regras que protegem o disco iSCSI).
- `ubuntu:24.04` (Docker) já tem o usuário `ubuntu`. Contêiner que precisa de `sudo` exige `--security-opt no-new-privileges=false` (o daemon liga `no-new-privileges` para todos).
- Sem `encode` no Caddy o app ia **sem compressão** (12 MB por aparelho novo) e sem `Cache-Control`; agora zstd/gzip + `immutable` nos arquivos com hash.
- Saída de tarefa em segundo plano pode vir embaralhada (stdout × stderr); o código de saída é o que vale — repetir o teste em primeiro plano para ter a evidência.
- **Windows → WSL**: o firewall do Hyper-V bloqueia toda entrada no IP do WSL (`DefaultInboundAction Block`, bom para a segurança) e o relé do localhost só passa **TCP**. No dev o LiveKit anuncia `127.0.0.1` → a janela do Citadel conecta por ICE/TCP 7881 — e só com o Edge aberto com `--allow-loopback-in-peer-connection` (o Windows recusa placa de rede → `127.0.0.1`; loopback → loopback passa). "Something went wrong" + `removing participant without connection` a cada 15 s nos logs = mídia que nunca conectou.
- **LiveKit numa rede Docker só**: com duas redes o ICE/TCP anuncia o mesmo `node_ip` duas vezes ("Ignore duplicate candidate"), e as conexões TCP caem no candidato descartado — nunca conecta por TCP.
- App Electron: com o fuse `GrantFileProtocolExtraPrivileges` desligado, `loadFile` de dentro do `.asar` vira `chrome-error://` → telas locais pelo protocolo próprio `citadel-app://local/` (`protocol.handle`). O `npm` precisa de `NODE_OPTIONS=--dns-result-order=ipv4first` (IPv6 quebrado). chromedp v0.21: anexar a app aberto com `remote.NewAllocator` + `WithTargetID` + `remote.WithKeepOpen()`.
- Teste de chamada tem de conferir **mídia conectada** (estado ACTIVE no `ListParticipants`), não `num_participants`; e rodar também do Windows (`tests\e2e\run-windows.ps1`), que é o caminho real deste PC.

## 11. Comandos

```bash
citadel install|init dev|init prod <dom>|render|up|down|ps|ready|logs|doctor|smoke|backup|reset-dev|admin <user>
citadel demo [admin]                                                             # dev: servidor de demonstração do ADM Master
citadel vpn-direct <IP-fixo>|vpn-peer <nome> <IP> [endpoint]|vpn-revoke <nome>   # caminho A
citadel vpn-setup|relay-key|relay-provision <IP> [ubuntu]                        # caminho B (VPS; Oracle = ubuntu)
scripts\windows\Start-Citadel.ps1 [-App|-Status|-Stop|-UntrustDevCA]            # Windows, sem Admin
scripts\windows\Install-CitadelShortcut.ps1 [-Remove]                            # ícone "Citadel" no menu Iniciar
scripts\windows\Optimize-CitadelHost.ps1 [-Apply] [-Remove]                      # teto do WSL (jogar no mesmo PC)
desktop\build.ps1 [-Url https://chat.<dom>] ; scripts\windows\Install-CitadelApp.ps1 [-Remove]   # app para PC
dist\desktop-check.exe -exe dist\desktop\Citadel-win32-x64\Citadel.exe          # testa o app (abre janelas)
bash deploy/cinny/icons/gerar.sh                                                 # regenera os ícones do app
bash tests/vpn/membro-simulado.sh | bash tests/vpn/rele-simulado.sh [--real <IP>] | bash tests/e2e/run.sh
tests\e2e\run-windows.ps1 [-Hold 6m]                                             # chamada vista do Windows (Edge headless)
citadel-cli login|logout|invite create|invite list|invite revoke|user list|vpn keygen|vpn peer|version
```
