# CITADEL v2 — memória do projeto

> Leia inteiro antes de qualquer ação. Idioma: **pt-BR**. Trate o dono como **"Chefe"**.
> Estilo: conciso, direto, tabelas e listas, pouco preâmbulo, resumo no fim, sempre antecipar o próximo passo.
> Este arquivo é a versão viva do briefing — atualize a seção 3 a cada sessão.
> **Citadel v2 é um projeto próprio** (ADR-048): reaproveita o núcleo validado do Citadel original e muda a entrada dos membros. Não apresentar este repositório como o Citadel original.

## 1. Autoria pública, operação neutra (ADR-045)

**O código é público e de autoria do Chefe** (GitHub, conta pessoal dele): ele quer ser visto como quem teve a ideia e iniciou o projeto, junto com as IAs.
**A operação continua neutra:** domínio, IPs, VPS, contas de operação, segredos e dados dos membros **nunca** entram no repositório.

| Onde | Regra |
|---|---|
| Git | Autor = `Jonh0017 <254534749+Jonh0017@users.noreply.github.com>` (e-mail **noreply** do GitHub, na config local do repo; nunca o e-mail pessoal nem a identidade global). Datas em **UTC** e coautoria do Claude |
| Repositório público | Nunca: o **e-mail do Citadel** (o Chefe sabe qual é; nos docs, `<e-mail do Citadel>`), `.env`, senhas, tokens, chaves, domínio real, IP da casa ou da VPS, `dev-credentials.txt`, logs, backups, dados ou mensagens de membros. Auditar o histórico antes de cada envio |
| Servidor | Hostname `citadel`, usuário `operador`. Nada derivado do nome do PC ou da conta Windows |
| Docs/código | Sem caminhos pessoais (`C:\Users\...`), nomes, apelidos, localização, specs que identifiquem |
| Contas externas | Domínio, DNS, VPS: e-mail exclusivo do Citadel `<e-mail do Citadel>` (nunca o pessoal), WHOIS privado, nomes neutros. Let's Encrypt sem e-mail |
| Matrix | ADM Master `@chefe`; nome de exibição, avatar e nomes de sessão neutros |
| Armazenamento | O v2 vive **só no GitHub** (`Jonh0017/citadel-v2`, público). O Chefe **não** mantém cópia no PC: o trabalho é feito em sessões do Claude Code na nuvem. O Citadel original fica em repositório privado |

Se uma tarefa exigir dado pessoal além da autoria, **parar e perguntar**. Na dúvida, neutro.

## 2. Missão

Plataforma de comunicação **privada estilo Discord** (texto + **voz** + tela + IA local), **auto-hospedada**, para ~**20 pessoas** convidadas.
Objetivo: **independência total de big techs e intermediários**. **Prioridade nº 1: segurança.** Prioridade funcional nº 1: **voz**.
No v2: **entrar como num site** — o membro abre `https://chat.<domínio>`, sem VPN e sem instalar nada antes.

| Ameaça | Mitigação |
|---|---|
| Plataforma de terceiro bloqueada | Self-host |
| Empresa lendo/entregando dados | Zero SaaS no runtime |
| Invasão/apreensão do servidor | **E2EE obrigatório** + disco cifrado |
| Varredura da internet | **Fachada na VPS** com só 443/tcp, 7881/tcp e 7882/udp (+ SSH só com chave); IP de casa nunca exposto; cadastro só por **link de convite de uso único**; limites de tentativa do Synapse com o IP real; Admin API só local; cabeçalhos de segurança do Caddy; versões em dia |
| Ordem judicial contra o ADM | **Não eliminável** (BR). E2EE + retenção mínima + coletar o mínimo |

O projeto protege contra intermediários, não coloca ninguém fora da lei. Não hospedar conteúdo ilegal.

## 3. Estado atual (03/12/2026)

**Herdado do Citadel original (out–nov/2026)** — validado no modo dev, em `/srv/citadel` (Debian 13/WSL2):

| Peça | Estado |
|---|---|
| Stack (Synapse, Postgres, Cinny, Element Web, LiveKit, lk-jwt, Caddy) | `doctor`, `smoke` e e2e de interface (2 navegadores → canal de voz → mídia conectada no LiveKit, 0 violações de CSP), também do Windows |
| Windows | `Start-Citadel.ps1`, ícone "Citadel" no menu Iniciar, teto do WSL para jogar (ADR-035), tarefa de boot |
| App | PWA com a marca Citadel, temas Claro/Escuro, app para PC em Electron (`desktop/`, ADR-038) |
| VPS | Oracle Always Free em SP escolhida (ADR-033); `setup-relay.sh` pronto para a imagem da Oracle (ADR-034) |
| Dev | ADM Master de teste `@chefe` (senha em `dev-credentials.txt`) e servidor de demonstração (`citadel demo`, ADR-036) |

**03/12 — Citadel v2, pacote A** (ADR-046 a 048; PR em rascunho para `main`):

| Mudou | Como |
|---|---|
| Entrada | **sem VPN**: a VPS é a **fachada pública** e repassa só 443/tcp, 7881/tcp e 7882/udp pelo túnel de saída da casa (`wg-relay`). Saíram `wg0`, caminho A, `citadel vpn-*`, `citadel-cli vpn`, `internal/wireguard`, `Enable-CitadelDirect.ps1`, `membro-simulado.sh` |
| IP de origem | sem SNAT na VPS; a casa devolve as respostas pelo túnel (marca `0x51821` → tabela 51821), **falha fechada** (ADR-047) |
| Convite | **link de uso único** (`citadel-cli invite create` → `https://chat.<dom>/register/<dom>/?token=…`); o Cinny preenche sozinho; o Caddy tira o token da URL |
| Proteções | `rc_login`/`rc_registration`/`rc_registration_token_validity` explícitos; IPs por 1 dia; LiveKit em ICE-lite anunciando o IP da VPS |
| Comandos novos | `citadel relay-setup`, `citadel relay-off`; `doctor` confere a fachada na produção |
| Testes | `tests/rede/fachada-simulada.sh`: ensaio com VPS em contêiner, **34/34** (IP real do membro em 443/7881/7882, VPS maliciosa barrada, reinício da VPS, zero pacote fora do túnel). `go vet`, `go test`, `shellcheck` limpos; config de produção do Synapse carregada pelo Synapse 1.164 |
| Não testado na nuvem | stack completa, e2e com navegadores, VPS real, voz com WebRTC real pela fachada, Windows/Electron |

Pendências **do Chefe**:

| # | Pendência | Doc |
|---|---|---|
| 1 | Revisar e fazer o merge do PR do pacote A; decidir o **nome definitivo** do projeto | PR, ADR-048 |
| 2 | Criar a conta e a VM da Oracle com as **4 regras de entrada** (TCP 443, TCP 7881, UDP 7882, UDP 51821) e passar **só o IP** → `citadel relay-provision <IP> ubuntu` + `fachada-simulada.sh --real <IP>` | `docs/vps-oracle.md` |
| 3 | Domínio **neutro** + conta deSEC; registros A no **IP da VPS**. Caminho mais curto: **grátis** `<nome>.dedyn.io` (é o `server_name` para sempre) | `docs/dominio-tls.md` |
| 4 | E-mail do Citadel: 2FA por app/chave, **sem** telefone pessoal de recuperação, perfil de navegador separado | ADR-024 |
| 5 | Esvaziar a **lixeira online do OneDrive** (a 1ª versão do repo original foi sincronizada) | — |
| 6 | Rodar `scripts\windows\Register-CitadelBoot.ps1` como Admin e `scripts\windows\Test-CitadelHost.ps1` (auditoria só leitura) | `docs/operacao.md` |
| 7 | Senha do usuário Linux: `wsl -d Debian -u root passwd operador` | — |
| 8 | IPv6 da rede quebrado (endereço sem rota) — corrigir no roteador ou desativar | `docs/rede.md` |

## 4. Decisões

Todas em **`docs/decisoes.md`**. As que mais pesam:

| Área | Decisão |
|---|---|
| Núcleo | Synapse, federação desligada (3 camadas) |
| Interface | **Cinny** (estilo Discord, marca Citadel) em `chat.` com CSP rígida; **app para PC em Electron** (`desktop/`); Element Web reserva em `element.`; Element X no celular |
| Voz | Element Call embutido + LiveKit (ICE-lite na produção) + lk-jwt-service **standalone** (sem token de personificação) |
| Rede | **Fachada pública na VPS Oracle grátis em SP** (ADR-033/046/047): membros sem VPN; a VPS repassa só 443/7881/7882 pelo túnel de saída da casa; sem SNAT, respostas só pelo túnel. A internet só vê o IP da VPS |
| Entrada | **Link de convite de uso único** (ADR-046). A dupla chave (convite + peer da VPN) saiu |
| Desempenho | **Leve para jogar** (ADR-035): teto do WSL, teto por contêiner, voz com prioridade de CPU, app comprimido e em cache |
| TLS | Domínio neutro + **deSEC** + Let's Encrypt DNS-01 wildcard (registros no IP da VPS) |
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

Entrada: **link de convite de uso único** (`citadel-cli invite create`), mandado só para a pessoa por canal privado. Sem VPN (ADR-046).
Salas versão 12 (padrão do Synapse 1.164): quem **cria** a sala tem poder acima de 100 e não entra na lista `users` dos power levels — o ADM Master cria os canais e fica acima de todos.

## 6. Host

| Fase | Host |
|---|---|
| 0–1 (agora) | PC principal (Windows 11) — stack no **WSL2 Debian 13** — atrás da fachada na VPS |
| 2 | PC secundário — Windows 11 (conta local com nome neutro) + WSL2 |
| 2.5+ | Debian 13 nativo + LUKS — copiar `/srv/citadel` |

**Regra de ouro:** todo o Citadel vive em `/srv/citadel` dentro do WSL2. Nada de caminhos `C:\` na stack.
WSL: systemd, hostname `citadel`, usuário `operador` (sudo), **interop Linux→Windows desligado**, Docker Engine do repo oficial.

## 7. Roadmap

| Fase | Entrega | Estado |
|---|---|---|
| **0** | Repo, CGNAT, Compose, fachada pública, teste com amigos | dev ✅ · fachada ensaiada ✅ · prod ⏳ (VPS + domínio) |
| 1 | Política (A), power levels, retenção, backup automático cifrado, ntfy, ACLs | — |
| 2 | PC secundário | — |
| 2.5 | Debian 13 nativo + LUKS | — |
| 3 | Go: `citadel-cli` completo, bot de IA local (mautrix-go + Ollama), painel do ADM Master | CLI base ✅ |

## 8. Time de IAs

| IA | Papel |
|---|---|
| **Claude Code** | Engenheiro-chefe / único implementador |
| **Gemini** | Auxiliar e complemento (consultar só com descrição neutra); auditor de segurança no fim de cada fase (`docs/revisao-argon.md`) |
| **ChatGPT** | Ajuda **temporária** na criação e no refino. **Sem integração**: nada no projeto depende dele (o Chefe não vai manter) |

1. Um só implementador. Achados das outras IAs voltam como tarefas aqui.
2. **NUNCA** colar em IA: `.env`, senhas, tokens, chaves, dados pessoais, dados/mensagens de usuários.
3. IAs de big tech só para **construir**. Zero IA de nuvem no runtime.

## 9. Convenções do repositório

- Repo só no GitHub: `Jonh0017/citadel-v2` (**público**). Cada sessão trabalha numa branch própria e abre **PR em rascunho** para `main`; o merge é do Chefe. Antes de cada `git push`: auditoria do §1 (nada de domínio real, IPs reais, e-mails, segredos ou caminhos pessoais).
- Commits: autor do §1 (config local do repo), datas em UTC (`GIT_AUTHOR_DATE`/`GIT_COMMITTER_DATE` em `+0000`), trailer de coautoria do Claude. Nunca a identidade global.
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
- Cinny 4.12.8: a rota `/register/<servidor>/?token=…` preenche e envia o convite (`m.login.registration_token`) sozinha — o link de convite não precisa de página própria.
- chromedp v0.21 mudou a API (`Action[T]`, `chromedp.Do`, seletores `CSS(...)`/`Search(...)`, eventos via `chromedp.Events`); iniciar o navegador antes de assinar eventos.
- `citadel up` só termina com tudo saudável (`compose up --wait`); antes, o `doctor` logo depois pegava 502 do Synapse ainda iniciando.
- `curl.exe` do Windows (Schannel) recusa a CA de teste por falta de lista de revogação → `--ssl-no-revoke` (só teste). Windows → `https://chat.citadel.localhost` funciona.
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
- **Fachada sem SNAT**: as respostas voltam pelo túnel pela marca do conntrack (`0x51821` → `ip rule` → tabela 51821). Não usar regra `from 10.74.0.2` (quebraria o acesso do próprio host às portas publicadas). Hooks `PostUp`/`PostDown` do `wg-quick` rodam com `set -e` → `|| true` nas remoções.
- Regras de "mídia fora do túnel" só com `ct direction original`: pela porta de origem sozinha, pegavam respostas legítimas na ponte do ensaio.
- **Ensaio da fachada no mesmo host**: o Docker 28+ descarta (tabela `raw`) pacote para IP de contêiner que chega por outra interface → rede do ensaio com `gateway_mode_ipv4=nat-unprotected`; e sem o masquerade do Docker nela (senão a casa vê o IP do host, não o do membro).
- `socat ... SYSTEM:'printf "%s %s" ...'` come as aspas → comando do socat em arquivo (`EXEC:/script.sh`). `systemctl is-system-running --wait` logo depois de subir o contêiner falha antes do D-Bus: repetir em laço.
- Sessão do Claude na nuvem: kernel sem módulo WireGuard (usar `wireguard-go`), sem systemd no host (shim de `systemctl` só para o ensaio) e contêineres sem internet direta (apt pelo proxy com a CA da sessão) — ajustes ficam numa cópia na pasta de rascunho, nunca no repo.

## 11. Comandos

```bash
citadel install|init dev|init prod <dom>|render|up|down|ps|ready|logs|doctor|smoke|backup|reset-dev|admin <user>
citadel demo [admin]                                                             # dev: servidor de demonstração do ADM Master
citadel relay-key|relay-provision <IP> [ubuntu]|relay-setup [<chave-pub> <IP>]|relay-off   # fachada pública (VPS; Oracle = ubuntu)
scripts\windows\Start-Citadel.ps1 [-App|-Status|-Stop|-UntrustDevCA]            # Windows, sem Admin
scripts\windows\Install-CitadelShortcut.ps1 [-Remove]                            # ícone "Citadel" no menu Iniciar
scripts\windows\Optimize-CitadelHost.ps1 [-Apply] [-Remove]                      # teto do WSL (jogar no mesmo PC)
desktop\build.ps1 [-Url https://chat.<dom>] ; scripts\windows\Install-CitadelApp.ps1 [-Remove]   # app para PC
dist\desktop-check.exe -exe dist\desktop\Citadel-win32-x64\Citadel.exe          # testa o app (abre janelas)
bash deploy/cinny/icons/gerar.sh                                                 # regenera os ícones do app
bash tests/rede/fachada-simulada.sh [--real <IP>] | bash tests/e2e/run.sh
tests\e2e\run-windows.ps1 [-Hold 6m]                                             # chamada vista do Windows (Edge headless)
citadel-cli login|logout|invite create [--uses N] [--expires 72h]|invite list|invite revoke|user list|version
```
