# Registro de decisões (ADR)

> Uma linha por decisão, com o motivo. Não reabrir sem **motivo novo**. Datas em 2026.

## Herdadas do briefing (out/2026)

| # | Decisão | Motivo |
|---|---|---|
| 001 | **Matrix / Synapse**, federação desligada | Única opção madura com E2EE; melhor suporte a MatrixRTC |
| 002 | **Element Web** (auto-hospedado) + **Element X** no celular | E2EE nativo |
| 003 | **PostgreSQL** | Padrão do Synapse |
| 004 | **Mídia nativa do Synapse** (sem S3/MinIO) | MinIO Community em modo manutenção |
| 005 | **Go** como linguagem do código próprio | Linguagem do Chefe, binário único, portfólio |
| 006 | **Docker Compose**, raiz única `/srv/citadel` | Simples; migração = copiar a pasta |
| 007 | IA só **local** (Ollama/llama.cpp) via bot Go, instância separada do assistente pessoal do Chefe | Zero nuvem no runtime |

## Tomadas em 27/10 (Fase 0)

| # | Decisão | Motivo |
|---|---|---|
| 008 | **VPN = WireGuard puro + VPS como relé cego** (substitui o Headscale previsto para CGNAT) — **em revisão pela ADR-025** | CGNAT confirmado. No Headscale o servidor de coordenação (na VPS de terceiro) vira raiz de confiança e pode injetar nós; o relé DERP é TCP (pior para voz). No relé cego a VPS só repassa UDP já cifrado, **não tem chave nenhuma**, a casa não abre porta e o IP residencial fica oculto dos membros. Escolha do Chefe. |
| 009 | **Domínio próprio + DNS na deSEC + Let's Encrypt (DNS-01), certificado wildcard** | Android/Element X só confiam em CA pública. deSEC = ONG, grátis, API, DNSSEC. Wildcard esconde os subdomínios dos logs de CT. Registros apontam para o IP da VPN. Escolha do Chefe. |
| 010 | **Push: nenhum na Fase 0; UnifiedPush + ntfy próprio (Android) na Fase 1; iPhone sem push** | Push padrão vaza metadados para Element, Google e Apple. Escolha do Chefe. |
| 011 | **ADM Master: opção (A)** — membro forçado de todo canal do Space; DMs privadas; membros avisados | Equilíbrio controle × privacidade. Escolha do Chefe. Implementação na Fase 1 (ver ADR-021). |
| 012 | **Element Call embutido** nos clientes (Element Web/X); **sem** o app web standalone | A doc oficial (out/2026) diz que chamadas dentro do app só precisam do backend (LiveKit + lk-jwt). O standalone serve a convidados sem conta e pede registro aberto — o oposto do Citadel. Menos superfície. |
| 013 | **lk-jwt-service em modo standalone** (sem appservice) na Fase 0 | O modo appservice dá verificação de membro da sala, mas exige um token capaz de **se passar por qualquer usuário** (namespace `.*`). Comprometer o lk-jwt viraria escalada total. No standalone o risco residual é metadado (um membro entrar na sala SFU de uma chamada de sala em que não está — a mídia segue cifrada E2EE). Reavaliar na Fase 1 com o Argon. |
| 014 | **Rede interna sem saída** para Synapse, Postgres, Element Web e lk-jwt | Mesmo com configuração errada, nada vaza (push, federação, previews). Testado: o Synapse não alcança a internet. |
| 015 | **Admin API só na porta local 127.0.0.1:8008**; pela VPN responde 404 | Admin API é poder total; só quem está no servidor usa (via `citadel-cli`). |
| 016 | **STUN do Google neutralizado** no LiveKit | O padrão manda os clientes consultarem o STUN do Google (IP + horário de chamada). Apontamos para um endereço morto dentro da VPN; dentro da VPN STUN é desnecessário. |
| 017 | **Imagens com tag fixa + digest SHA-256** | Tag pode ser reescrita no registry; digest não. |
| 018 | **Element Web endurecido**: sem integration manager (Scalar), sem analytics, sem rageshake, sem previews de URL, sem compartilhamento de localização, permalinks internos, sem login por e-mail | Cada um desses recursos fala com terceiros. |
| 019 | **PostgreSQL 17** (não 18) | Maturidade; Synapse 1.164 exige PG ≥ 14. |
| 020 | **Debian 13 no WSL2** instalado da **imagem oficial do Debian**, SHA-256 conferido com o catálogo do WSL; systemd ligado; **interop Linux→Windows desligado** | Mesmo SO do alvo (Fase 2.5). Interop desligado: um contêiner que escape não executa programas do Windows. |
| 021 | **Fase 1 decide** como impor a política (A): módulo Python do Synapse (bloqueia sala sem o ADM Master — robusto, mas exceção ao "só Go") × bot/appservice em Go (convida/força entrada via Admin API — sem exceção, menos robusto) | Precisa de prova de conceito; não bloqueia a Fase 0. |
| 022 | **`citadel-cli` só com biblioteca padrão do Go** | Menos dependências = menos cadeia de suprimentos. |
| 023 | ~~Repo no OneDrive aceito provisoriamente~~ → **repo movido para `C:\citadel`**, fora de qualquer nuvem pessoal | Superada pela ADR-024: código na nuvem pessoal associa a plataforma à conta Microsoft do dono. |
| 024 | **Anonimato do operador**: nada na plataforma se associa ao Chefe — git com identidade neutra e data UTC, hostname `citadel`, usuário `operador`, docs sem caminhos/nomes pessoais, contas externas com e-mail exclusivo e WHOIS privado | Exigência do Chefe (27/10). Detalhes em CLAUDE.md §1. |
| 025 | ~~**VPN = (A) IP fixo da operadora, sem VPS**~~ → **superada pela ADR-033** (31/10). Decidida pelo Chefe em 27/10; reaberta em 28/10: o Chefe apontou que o IP fixo fica no CPF dele e todo membro o vê; achada VPS em SP que aceita cripto (Hostinger). Comparação em `rede-vpn.md` | Reaberta pela ADR-024. Medição da conexão do servidor: relé no exterior soma 2–3× a latência de um relé em SP — ruim para voz. Nenhum provedor sem KYC com datacenter em SP; em SP o provedor saberia quem paga. Com (A) não surge parte nova: a operadora já conhece a conexão. |
| 026 | **Interface principal = Cinny** (layout estilo Discord: servidores, canais de texto e de **voz**) em `chat.`, com a marca Citadel; **Element Web** vira reserva em `element.`; Element X no celular | Pedido do Chefe (interface visual como a do Discord). O Cinny 4.12 tem salas de voz com o Element Call embutido, que descobrem o **nosso** LiveKit pelo `.well-known` — sem serviço externo. Ativo, AGPL-3.0. Personalização só por patch no build (`deploy/cinny/patch.sh`), sem fork. Descartados: Commet (chamadas experimentais), Zam (chamadas via Jitsi), cliente próprio (meses de trabalho). |
| 027 | **CSP rígida no `chat.`**: só a própria origem e os nomes do Citadel; scripts embutidos liberados **por hash** (os 3 polyfills do Cinny/Element Call) | Mesmo que o cliente tente, o navegador não fala com CDN nem API de terceiro. Sem `unsafe-inline`. O teste e2e acusa hash novo quando o Cinny atualizar. |
| 028 | **Testes automáticos de ponta a ponta**: `tests/vpn/membro-simulado.sh` (membro na VPN, inclusive malicioso) e `tests/e2e` (2 navegadores reais + LiveKit) | Prova o que importa: o firewall barra o membro e a voz passa pelo nosso SFU. O e2e é um módulo Go separado (chromedp); o `citadel-cli` segue só com a biblioteca padrão. |
| 029 | **`zz-dev.yaml` só no modo dev** (limite de login frouxo para os testes) | Em produção o arquivo não existe e valem os limites padrão do Synapse (anti força bruta). |

## Tomadas em 28/10

| # | Decisão | Motivo |
|---|---|---|
| 030 | **Ícone "Citadel" no Windows** (`Install-CitadelShortcut.ps1` → `Start-Citadel.ps1 -App`): liga o servidor se preciso e abre o Citadel numa **janela de aplicativo do Edge com perfil próprio** (`%LOCALAPPDATA%\Citadel\Navegador`). Atalho no menu Iniciar; na área de trabalho só se ela não estiver no OneDrive | Perfil próprio = histórico, senhas e sessão do Citadel fora da sincronização da conta Microsoft/Google pessoal (ADR-024). Desktop no OneDrive levaria o atalho para a nuvem pessoal. `citadel ready` deixa o ícone abrir na hora quando o servidor já está pronto. |
| 031 | **App instalável com a marca Citadel** (PWA): ícones próprios (PC, Android maskable, iPhone), logo do login/aba/notificações trocado, `manifest.json` próprio | Celular e PC ganham o ícone "Citadel" sem loja de apps e sem build nativo. Achados no caminho: o logo dava **403** (arquivo 0640 lido pelo usuário `nginx` → `COPY --chmod=0644`) e o aviso AGPL era reescrito para o `index.html` (movido para `/assets`). |
| 032 | **Temas: só Claro e Escuro**, seguindo o tema do aparelho por padrão (Silver e Butter removidos) | Pedido do Chefe: dois temas, branco e escuro. O e2e fotografa os dois (navegador A claro, B escuro). |

## Tomadas em 31/10

| # | Decisão | Motivo |
|---|---|---|
| 033 | **VPN = caminho B na Oracle Always Free (São Paulo)**: Ampere **A1.Flex 1 OCPU / 1 GB**, Ubuntu 24.04; plano B E2.1.Micro + Pay As You Go. Passo a passo em `vps-oracle.md` | Escolha do Chefe (grátis). Membros veem só o IP da Oracle. A1 = 1 Gbps (a Micro tem 50 Mbps); com 1 GB o uso de memória passa de 20% e a VM não conta como ociosa (a regra de recolhimento exige CPU, rede **e** memória abaixo de 20% na A1). A Oracle sabe quem é o dono (cartão/CPF) — aceito pelo Chefe. |
| 034 | **Relé endurecido para a imagem da Oracle**: o `setup-relay.sh` tira só os dois `REJECT` finais do iptables da Oracle e mantém as regras que protegem o disco (iSCSI só para o root); tabela nftables própria sem `flush ruleset`; SSH com chave e limite de tentativas; journal só na memória, sem rsyslog, histórico de logins zerado; atualização automática com reinício às 05:00 UTC | Sem isso a VPN morreria no firewall da própria Oracle. Metadados mínimos na VPS. Provado no **ensaio** `tests/vpn/rele-simulado.sh` (contêiner Ubuntu com o firewall da Oracle), inclusive depois de reiniciar a VPS. |
| 035 | **Leve para jogar no mesmo PC**: teto do WSL (`.wslconfig`: 4 GB, 4 processadores, sem WSLg, sem telemetria, sem desligar por ociosidade — `Optimize-CitadelHost.ps1`); teto de memória por contêiner e prioridade de CPU para a voz (LiveKit); um processo nginx em vez de um por núcleo; app comprimido (zstd/gzip) e com cache longo dos arquivos com hash; janela do Edge sem tráfego de fundo | Pedido do Chefe: usar como Discord para jogar, inclusive em PC fraco. Antes o WSL podia tomar metade da RAM e todos os núcleos, o app viajava sem compressão (~12 MB por aparelho novo) e sem cache, e havia dezenas de processos nginx parados. Medidas em `guia-de-uso.md` §6. |
| 037 | **Dev: o LiveKit anuncia `127.0.0.1`** (antes: o IP do eth0 do WSL). O e2e passou a exigir **mídia conectada** (estado ACTIVE no SFU, não só "entrou na sala") e ganhou a versão **Windows** (`run-windows.ps1`, Edge headless) com `-Hold` | Achado do Chefe em 31/10: a chamada "caía" depois de uns minutos compartilhando a tela. Na verdade a mídia **nunca conectou**: o firewall do Hyper-V bloqueia toda entrada do Windows no IP do WSL (`DefaultInboundAction Block`) e o relé do localhost do WSL só passa TCP. Com `127.0.0.1` o navegador do Windows conecta por ICE/TCP (7881) pelo localhost — sem abrir o firewall, que continua bloqueando. Detalhe: o Windows recusa ligar uma placa de rede ao `127.0.0.1`, então a janela do Citadel (e o e2e) abre o Edge com `--allow-loopback-in-peer-connection` no modo de teste, para ele oferecer o próprio loopback. E o LiveKit passou a ter **uma rede só** (`rtc`; o Caddy entrou nela): com duas, o ICE/TCP gerava o mesmo candidato duas vezes, descartava um e as conexões TCP chegavam pelo descartado — isso também derrubaria o TCP de reserva dos membros em produção (rede que bloqueia UDP). De quebra: o log do LiveKit fica em `warn` na produção, porque o `info` grava os endereços de rede (LAN e IPv6 público) de cada participante. O e2e antigo passava porque rodava dentro do WSL e contava quem só tinha entrado na sala. Em produção o PC servidor entra pela VPN, como qualquer membro (UDP). |
| 038 | **App Citadel para PC (Windows) em Electron** (`desktop/`): carrega só `https://chat.<domínio>` (gravado no build), seletor de tela/janela próprio (sem a barra do navegador), bandeja, página de "sem conexão". Endurecido: `sandbox`/`contextIsolation`, navegação e janelas só no Citadel (links de fora no navegador do sistema), permissões só de chamada/notificação para a origem do Citadel, fuses (`RunAsNode`, `NODE_OPTIONS`, `--inspect` desligados; só carrega do `.asar`; `file://` sem privilégios — telas locais por `citadel-app://local/`). Sem assinatura digital e sem atualização automática | Pedido do Chefe: "como um app" e sem a barra "está compartilhando sua tela" (proteção do navegador que nenhum site esconde). Electron é a base do Discord e dá o seletor próprio; WebView2 (mais leve) não garante o fim da barra nem o controle de links. Custo aceito: ~140 MB de download, ~0,35 GB de memória aberto (como o Discord) e o aviso do SmartScreen na 1ª execução — assinar exigiria identificar o dono (ADR-024). Teste: `dist\desktop-check.exe`. |
| 036 | **ADM Master de teste + servidor de demonstração** (`citadel admin chefe` no dev gera a senha em `dev-credentials.txt`; `citadel demo` cria o espaço "Citadel" com #geral, #jogos, #avisos, Voz geral e Jogando, teste1 = ADM e teste2 = usuário). Padrões do Brasil no Cinny: 24 h e dd/mm/aaaa | Pedido do Chefe: entrar já como usuário master e testar. Em produção nada muda: a senha do ADM Master é digitada só pelo Chefe. O e2e passou a limpar só o que ele mesmo criou. |

## Tomadas em 15/11 (reestruturação — [reestruturacao.md](reestruturacao.md))

| # | Decisão | Motivo |
|---|---|---|
| 039 | **Repo em `E:\citadel` e ferramentas portáteis em `E:\tools`** (Git for Windows e Go, extraídos de arquivo com SHA-256 conferido; nada instalado no disco do sistema). Em cada terminal: `. E:\tools\env.ps1`. A config global do Git aponta para `E:\tools\gitconfig` (vazia) | Pedido do Chefe depois de formatar o C:: não ocupar o disco principal. Config global fora do perfil do Windows = nenhuma identidade pessoal alcança o Git (ADR-024). Caches do Go também ficam no `E:` |
| 040 | **Reestruturação "Citadel 2": o núcleo fica, muda a casca.** Matrix (Synapse) com E2EE + LiveKit + Cinny continuam; mudam a entrada do membro, a instalação do servidor e a operação. Nada validado é movido enquanto `doctor`, `smoke` e e2e não puderem rodar | Pedido do Chefe: fácil de instalar em outra máquina e de entrar de outra rede, criar conta fácil e segura, atalhos, mais funções liberadas. O núcleo é a parte auditável; a dificuldade estava em volta dele (VPN separada, domínio, certificado, ~10 comandos) |
| 041 | **Porta de entrada pela chave, embutida no app** (iroh 1.0): o app disca a chave pública do servidor; conexão direta quando a rede deixa, **relé público cego** como apresentação e reserva; o servidor só aceita chaves de aparelho da lista; no aparelho o servidor aparece como `localhost` (sem domínio nem certificado). **A implementar (R2).** | Sem VPS e com CGNAT, alguém de fora precisa ao menos apresentar os dois lados. O relé não lê conteúdo (cifrado de ponta a ponta entre as chaves), mas vê IPs e volume: **exceção temporária** ao "zero SaaS no runtime", até o relé próprio na VPS. Em conexão direta os membros veem o IP compartilhado da operadora. O Chefe deixou a escolha com o Claude. Descartados agora: Tor (voz com atraso de até 1 s) e esperar a VPS |
| 042 | **Convite único**: um código = chave pública do servidor + token de registro de uso único, com validade curta; o primeiro uso amarra a chave do aparelho; aparelho extra do mesmo membro exige aprovação do ADM Master; o app mostra a impressão digital do servidor. **A implementar (R5).** | Entrar em 3 passos sem perder a dupla chave (convite + aparelho autorizado). Reforços sugeridos pelo Gemini e aceitos |
| 043 | **Só PC por enquanto; VPS, celular e Debian adiados** | Decisões do Chefe em 15/11. R1 a R3 da reestruturação não dependem do servidor ligado |
| 044 | **Time de IAs**: Gemini = auxiliar e complemento (CLI, de pasta vazia, só descrição neutra) e auditor de fim de fase; ChatGPT = ajuda temporária na criação e no refino, **sem integração** | Pedido do Chefe: ele não vai manter o ChatGPT, então nada no projeto pode depender dele |

## Tomadas em 02/12

| # | Decisão | Motivo |
|---|---|---|
| 045 | **Código público no GitHub, na conta pessoal do Chefe, com ele como autor**; revisa a ADR-024 só para o código. A operação segue neutra: domínio, IPs, VPS, contas de operação e segredos nunca entram no repositório. Autoria pelo e-mail noreply do GitHub; o e-mail exclusivo do Citadel foi **tirado de todo o histórico** antes de publicar (decisão do Chefe) e fica fora do repositório | Pedido do Chefe: ser visto como quem teve a ideia e iniciou o projeto, junto com as IAs (portfólio, como já previa a ADR-005). Auditoria do histórico antes de publicar (02/12): nenhuma senha, chave, token, IP real ou caminho pessoal; o único dado de conta era o e-mail exclusivo do Citadel. A segurança não depende de segredo do código: depende das chaves e do `.env`, que nascem no servidor |

## Versões fixadas (verificadas em 27/10/2026)

| Componente | Versão | Observação |
|---|---|---|
| Synapse | v1.164.0 | Requer Python 3.11+ (já na imagem) |
| Cinny | v4.12.8 | Interface principal; Element Call embutido |
| Element Web | v1.12.33 | Reserva em `element.` |
| LiveKit | v1.13.11 | UDP mux na 7882 |
| lk-jwt-service | 0.9.0 | Reescrito em Rust |
| PostgreSQL | 17.11-alpine | |
| Caddy | 2.11.7 + caddy-dns/desec v1.1.0 | Build próprio (xcaddy) |
| Debian (WSL) | 13 trixie, imagem WSL v1.26.0.0 | |
| Docker Engine / Compose | 29.9.2 / v5.6.1 | Repositório oficial |
| Go | 1.25 no `go.mod`; ferramenta 1.27.4 (15/11) | `GOTOOLCHAIN=local` |
| Git for Windows (portátil) | 2.56.1 (15/11) | |
| chromedp / Chromium (só testes) | v0.21.0 / 156 (Debian trixie) | Nunca em produção |
| Electron (app para PC) | 44.10.1 | Linha estável mais madura em 31/10 (a 45 acabara de sair); `@electron/packager` 20.3.0, `@electron/fuses` 2.1.3; versões exatas no `desktop/package-lock.json` |

Digests: ver `deploy/compose.yaml`.
