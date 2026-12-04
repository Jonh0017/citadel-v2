# Arquitetura

## Visão geral (produção — caminho A, ADR-025)

```
 Celular / PC do membro            Roteador de casa               PC servidor (Windows 11, WSL em modo "mirrored")
 ┌──────────────────────┐ UDP 51820 ┌────────────────────┐ UDP 51820 ┌───────────────────────────────────────────┐
 │ WireGuard (split:    │ ────────► │ IP fixo (operadora)│ ────────► │ WSL2 / Debian 13            wg0 10.73.0.1 │
 │  só 10.73.0.0/24)    │           │ port-forward só    │           │                                           │
 │ Cinny no navegador / │           │ UDP 51820 -> PC    │           │  10.73.0.1:443  Caddy (TLS wildcard)      │
 │ Element X no celular │           └────────────────────┘           │    chat.    -> Cinny (estilo Discord)     │
 └──────────────────────┘                                            │    element. -> Element Web (reserva)      │
                                                                     │    matrix.  -> Synapse (client + openid)  │
  O túnel wg0 é fim-a-fim: membro <-> servidor.                      │    rtc.     -> lk-jwt / LiveKit (sinal)   │
  Firewall do Hyper-V: só UDP 51820 entra no WSL.                    │  10.73.0.1:7881-7882  LiveKit (mídia)     │
  Firewall do servidor: o membro só alcança 443, 7881 e 7882.        │  127.0.0.1:8008  Admin API (só local)     │
                                                                     │  Postgres, mídia, chaves: /srv/citadel    │
                                                                     └───────────────────────────────────────────┘
```

Reserva (caminho B): uma VPS relé cego entre membro e casa — scripts prontos (`citadel relay-provision`, `docs/rede-vpn.md`).
No **modo dev** não há VPN: tudo atende em `*.citadel.localhost` (127.0.0.1) com a CA interna do Caddy.

## Componentes

| Serviço | Imagem | Redes | Exposto |
|---|---|---|---|
| caddy | build próprio (2.11.7 + deSEC) | edge, backend (aliases dos nomes públicos) | `BIND_IP:443`, `127.0.0.1:8008` |
| cinny | build próprio (Cinny v4.12.8 + marca Citadel) | backend | — (interface principal em `chat.`) |
| synapse | matrixdotorg/synapse v1.164.0 | backend | — |
| postgres | postgres 17.11-alpine | backend | — |
| element-web | vectorim/element-web v1.12.33 | backend | — |
| lk-jwt | element-hq/lk-jwt-service 0.9.0 | backend | — |
| livekit | livekit-server v1.13.11 | rtc, backend | `LIVEKIT_BIND_IP:7881/tcp`, `:7882/udp` |

## Redes Docker

| Rede | Saída p/ internet | Quem |
|---|---|---|
| `backend` | **não** (`internal: true`) | todos; Synapse/Postgres/Element/lk-jwt vivem só aqui |
| `edge` | sim (ACME + API deSEC) | Caddy |
| `rtc` | sim (necessária para publicar portas) | LiveKit — egress a bloquear na Fase 1 (DOCKER-USER) |

## Rotas do proxy

| Host | Caminho | Destino |
|---|---|---|
| `<domínio>` | `/.well-known/matrix/client` e `/server` | JSON estático (inclui `rtc_foci`) |
| `<domínio>` | resto | redireciona para `chat.` |
| `chat.` | `/` | **Cinny** (interface estilo Discord) com CSP rígida |
| `element.` | `/` | Element Web (reserva: criptografia/sessões avançadas) |
| `matrix.` | `/_matrix/*`, `/_synapse/client/*` | Synapse |
| `matrix.` | `/_matrix/federation/v1/openid/userinfo` | Synapse (único pedaço de federação, para o lk-jwt) |
| `matrix.` | `/_synapse/admin/*`, `/_matrix/federation/*`, `/_matrix/key/*` | **404** |
| `rtc.` | `/livekit/jwt/*` | lk-jwt-service |
| `rtc.` | `/livekit/sfu/*` | LiveKit (WebSocket de sinalização) |

## Fluxos

**Mensagem**: cliente cifra (Megolm) → Synapse guarda texto cifrado → outros clientes decifram. O servidor nunca tem as chaves.

**Chamada**: cliente pede token OpenID ao Synapse → envia ao lk-jwt → lk-jwt valida no Synapse (`openid/userinfo`) → devolve JWT do LiveKit → cliente conecta no LiveKit pela VPN. A mídia vai cifrada por E2EE do Element Call (chaves trocadas via Matrix só entre os participantes); o LiveKit encaminha sem conseguir ouvir.

## Quem vê o quê

| Quem | Conteúdo das mensagens/chamadas | Metadados |
|---|---|---|
| Operadora (casa e membros) | não (WireGuard) | que há tráfego para a VPS |
| VPS / provedor da VPS | não (WireGuard fim-a-fim) | IPs dos membros, horários, volume |
| Disco do servidor (apreensão) | não (E2EE; BitLocker/LUKS por baixo) | quem está em qual sala, horários, contas |
| ADM Master | só salas em que está (política A: todos os canais do Space, não as DMs) | o que o servidor guarda |
| Outros membros | só salas em que estão | — |

## Dados em repouso (`/srv/citadel`)

| Caminho | Conteúdo | Sensível |
|---|---|---|
| `.env` | segredos (600) | **sim** |
| `config/` | configs renderizadas (contêm segredos) | **sim** |
| `data/postgres` | banco (mensagens cifradas + metadados) | sim |
| `data/synapse/media_store` | anexos (cifrados pelos clientes em salas E2EE) | sim |
| `data/synapse/keys` | chave de assinatura do servidor | **sim** |
| `data/caddy` | certificados (e a CA interna no modo dev) | sim |
| `vpn/` | chaves WireGuard do servidor | **sim** |
| `backups/` | pg_dump + arquivos (cifrar com `age`) | **sim** |
