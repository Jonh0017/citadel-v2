# Citadel v2

Plataforma de comunicação **privada estilo Discord** — texto, voz, tela — **auto-hospedada** para um grupo fechado de ~20 pessoas.
Matrix (Synapse) + Cinny + Element Call/LiveKit, com **E2EE obrigatório** e **zero serviço de terceiros no runtime**.
O membro entra **pelo navegador, sem VPN**, com um link de convite de uso único. O servidor fica em casa, atrás de uma VPS que só repassa três portas: o IP de casa nunca aparece.

> **Projeto próprio**, que reaproveita o núcleo validado do Citadel original (Matrix + LiveKit + Cinny, out–nov/2026) e muda a entrada.
> **Estado (03/12/2026):** pacote A — saem a VPN dos membros e a dupla chave; entram a fachada pública na VPS e o convite por link ([ADR-046 e 047](docs/decisoes.md)). Ensaio da fachada passando; a produção aguarda a VPS ([passo a passo](docs/vps-oracle.md)) e o domínio ([deSEC](docs/dominio-tls.md)).

## Em 30 segundos

```
membro (navegador/app, qualquer rede)
   │  443/tcp · 7881/tcp · 7882/udp
   ▼
VPS em SP — fachada pública (o único IP visível; SSH só com chave; o resto descartado)
   │  túnel wg-relay, aberto PELA CASA (de saída: atravessa o CGNAT)
   ▼
PC servidor (WSL2/Debian 13)  10.74.0.2
   ├─ Caddy 443 (TLS wildcard; termina aqui, não na VPS)
   ├─ Cinny (interface estilo Discord) · Element Web (reserva)
   ├─ Synapse · lk-jwt · LiveKit (voz/vídeo/tela, ICE-lite)
   └─ Postgres · mídia · chaves  (/srv/citadel)
```

Detalhes: [guia de uso](docs/guia-de-uso.md) · [rede](docs/rede.md) · [VPS Oracle](docs/vps-oracle.md) · [arquitetura](docs/arquitetura.md) · [decisões](docs/decisoes.md) · [domínio/TLS](docs/dominio-tls.md) · [operação](docs/operacao.md) · [checklist de segurança](docs/seguranca-checklist.md) · [política para membros](docs/politica-membros.md) · [revisão do Argon](docs/revisao-argon.md)

## Estrutura

| Caminho | O quê |
|---|---|
| `deploy/compose.yaml` | Stack (imagens com tag + digest) |
| `deploy/caddy/` | Proxy: Dockerfile (Caddy + plugin deSEC), Caddyfile (CSP, token do convite fora da URL), snippets dev/prod |
| `deploy/cinny/` | Interface estilo Discord: Cinny com a marca Citadel (patch no build, sem fork), ícones do app instalável e temas Claro/Escuro |
| `deploy/templates/` | Synapse, Element Web e LiveKit — renderizados com o `.env` do servidor |
| `deploy/relay/` | Fachada pública: túnel `wg-relay` da casa, firewall da casa (`citadel-relay.nft`) e script da VPS (`vps/setup-relay.sh`) |
| `scripts/citadel.sh` | Operação no servidor: install, init, up, doctor, smoke, admin, demo, backup e fachada (`relay-*`) |
| `scripts/wsl/bootstrap.sh` | Prepara o Debian: Docker Engine, WireGuard (só o túnel da casa), systemd, usuário |
| `scripts/windows/` | Ícone "Citadel" (`Install-CitadelShortcut.ps1`), ligar/conferir/desligar (`Start-Citadel.ps1`), teto do WSL para jogar (`Optimize-CitadelHost.ps1`), tarefa de boot e auditoria (só leitura) do Windows |
| `desktop/` | App Citadel para PC (Electron): janela e bandeja próprias, seletor de tela sem a barra do navegador (`build.ps1` monta em `dist\desktop`) |
| `cmd/citadel-cli/`, `internal/` | CLI em Go do ADM Master: convites (link de uso único) e usuários |
| `tests/` | `rede/`: ensaio da fachada com "VPS" em contêiner (e teste da VPS real); `e2e/`: 2 navegadores reais + LiveKit (módulo Go separado) |
| `docs/` | Decisões, arquitetura, runbooks, políticas |

## Começo rápido (modo dev, no próprio PC)

```bash
# dentro do Debian (WSL2), como root
bash scripts/wsl/bootstrap.sh operador   # uma vez
bash scripts/citadel.sh install
citadel init dev && citadel up
citadel doctor && citadel smoke
```

Abrir `https://chat.citadel.localhost` no navegador (CA interna do Caddy — ver [operação §8](docs/operacao.md)).
Testes: `bash tests/rede/fachada-simulada.sh` e `bash tests/e2e/run.sh` ([operação §7](docs/operacao.md)).

## Regras de ouro

1. **Nada da operação se associa ao dono** — nem e-mail, domínio, IP, fuso, hostname ou conta pessoal ([CLAUDE.md §1](CLAUDE.md)).
2. **Segredo nunca entra no repo, em nuvem pessoal nem em IA nenhuma.** O `.env` real nasce no servidor (`citadel init`).
3. **Tudo vive em `/srv/citadel` dentro do WSL2.** Migrar = copiar a pasta e `citadel up`.
4. **Imagem sem tag fixa + digest não sobe.** Proibido `latest`. Com a tela de login na internet, atualizar versões é urgente.
5. **O IP de casa nunca aparece**: a casa só faz conexão de saída, e o que entra pela fachada só volta pelo túnel.
6. Cada fase fecha com o [checklist](docs/seguranca-checklist.md) + revisão do Argon.

## Testes

```bash
go vet ./... && go test ./...
shellcheck $(git ls-files '*.sh')
```

## Autoria

| Quem | Papel |
|---|---|
| **[Jonh0017](https://github.com/Jonh0017)** | Ideia, direção e decisões do projeto: iniciou o Citadel em outubro de 2026 e o Citadel v2 em dezembro |
| **Claude Code** (Anthropic) | Engenharia e implementação |
| **Gemini** (Google) | Auxílio e auditoria de segurança |
| **ChatGPT** (OpenAI) | Auxílio na criação e no refinamento |

O Citadel v2 é auto-hospedado: o código está aqui, mas nenhum servidor, domínio, IP ou dado de membro faz parte deste repositório.
