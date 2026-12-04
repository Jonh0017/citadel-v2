# Citadel

Plataforma de comunicação **privada estilo Discord** — texto, voz, tela — **auto-hospedada** para um grupo fechado de ~20 pessoas.
Matrix (Synapse) + Element + Element Call/LiveKit, atrás de VPN, com **E2EE obrigatório** e **zero serviço de terceiros no runtime**.

> **Estado (31/10/2026): Fase 0 validada no modo dev** — stack completa sobe no WSL2 e passa no `doctor`, no `smoke`, no e2e com voz e no ensaio do relé; ajustada para rodar junto com jogos.
> Próximo: VPS grátis da Oracle ([passo a passo](docs/vps-oracle.md)) + domínio (deSEC) → modo prod → teste com 2–3 amigos.
> **Como ligar e entrar de outra máquina: [guia de uso](docs/guia-de-uso.md).**

## Em 30 segundos

```
membro ──WireGuard (UDP 51820)──► VPS Oracle em SP (relé cego) ──túnel de saída──► PC servidor (WSL2/Debian 13)
                                                       ├─ Caddy 443 (TLS wildcard, só no IP da VPN)
                                                       ├─ Cinny (interface estilo Discord) · Element Web (reserva)
                                                       ├─ Synapse · lk-jwt · LiveKit (voz/vídeo/tela)
                                                       └─ Postgres · mídia · chaves  (/srv/citadel)
```

Detalhes: [guia de uso](docs/guia-de-uso.md) · [VPS Oracle](docs/vps-oracle.md) · [arquitetura](docs/arquitetura.md) · [decisões](docs/decisoes.md) · [rede/VPN](docs/rede-vpn.md) · [domínio/TLS](docs/dominio-tls.md) · [operação](docs/operacao.md) · [checklist de segurança](docs/seguranca-checklist.md) · [política para membros](docs/politica-membros.md) · [revisão do Argon](docs/revisao-argon.md)

## Estrutura

| Caminho | O quê |
|---|---|
| `deploy/compose.yaml` | Stack da Fase 0 (imagens com tag + digest) |
| `deploy/caddy/` | Proxy: Dockerfile (Caddy + plugin deSEC), Caddyfile (CSP), snippets dev/prod |
| `deploy/cinny/` | Interface estilo Discord: Cinny com a marca Citadel (patch no build, sem fork), ícones do app instalável e temas Claro/Escuro |
| `deploy/templates/` | Synapse, Element Web e LiveKit — renderizados com o `.env` do servidor |
| `deploy/vpn/` | WireGuard (`wg0`, `wg-relay`), firewall dos túneis, script da VPS |
| `scripts/citadel.sh` | Operação no servidor: install, init, up, doctor, smoke, admin, demo, backup, VPN e relé |
| `scripts/wsl/bootstrap.sh` | Prepara o Debian: Docker Engine, WireGuard, systemd, usuário |
| `scripts/windows/` | Ícone "Citadel" (`Install-CitadelShortcut.ps1`), ligar/conferir/desligar (`Start-Citadel.ps1`), teto do WSL para jogar (`Optimize-CitadelHost.ps1`), tarefa de boot, modo direto da VPN e auditoria (só leitura) do Windows |
| `desktop/` | App Citadel para PC (Electron): janela e bandeja próprias, seletor de tela sem a barra do navegador (`build.ps1` monta em `dist\desktop`) |
| `cmd/citadel-cli/`, `internal/` | CLI em Go do ADM Master: convites, usuários, peers da VPN |
| `tests/` | VPN com membro simulado; ensaio do relé com "VPS" em contêiner (e teste da VPS real); e2e com 2 navegadores reais + LiveKit (módulo Go separado) |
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
Testes: `bash tests/vpn/membro-simulado.sh`, `bash tests/vpn/rele-simulado.sh` e `bash tests/e2e/run.sh` ([operação §7](docs/operacao.md)).

## Regras de ouro

1. **Nada na plataforma se associa ao dono** — nem nome, e-mail, fuso, hostname ou conta pessoal ([CLAUDE.md §1](CLAUDE.md)).
2. **Segredo nunca entra no repo, em nuvem pessoal nem em IA nenhuma.** O `.env` real nasce no servidor (`citadel init`).
3. **Tudo vive em `/srv/citadel` dentro do WSL2.** Migrar = copiar a pasta e `citadel up`.
4. **Imagem sem tag fixa + digest não sobe.** Proibido `latest`.
5. Cada fase fecha com o [checklist](docs/seguranca-checklist.md) + revisão do Argon.

## Testes

```powershell
go vet ./... ; go test ./...
```

## Autoria

| Quem | Papel |
|---|---|
| **[Jonh0017](https://github.com/Jonh0017)** | Ideia, direção e decisões do projeto: iniciou o Citadel em outubro de 2026 |
| **Claude Code** (Anthropic) | Engenharia e implementação |
| **Gemini** (Google) | Auxílio e auditoria de segurança |
| **ChatGPT** (OpenAI) | Auxílio na criação e no refinamento |

O Citadel é auto-hospedado: o código está aqui, mas nenhum servidor, domínio ou dado de membro faz parte deste repositório.
