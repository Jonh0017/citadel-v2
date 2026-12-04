# Arquitetura

## Visão geral (produção — fachada pública, ADR-046)

```
 Celular / PC do membro          VPS em SP (fachada pública)              PC servidor (Windows 11 + WSL2 / Debian 13)
 ┌──────────────────────┐        ┌────────────────────────────┐          ┌──────────────────────────────────────────┐
 │ navegador, app       │ 443/tcp│ IP público (o único)       │  túnel   │ wg-relay 10.74.0.2 (aberto pela casa,    │
 │ instalável (PWA),    │ ──────►│ DNAT de 443/tcp, 7881/tcp, │ wg-relay │  de saída: atravessa o CGNAT)            │
 │ app para PC          │7881/tcp│ 7882/udp → 10.74.0.2,      │ ───────► │                                          │
 │ ou Element X         │7882/udp│ sem SNAT (IP real do membro│ UDP 51821│  10.74.0.2:443  Caddy (TLS wildcard)     │
 └──────────────────────┘ ──────►│ chega à casa)              │          │    chat.    -> Cinny (estilo Discord)    │
                                 │ SSH 22 só com chave        │          │    element. -> Element Web (reserva)     │
  Sem VPN no aparelho:           │ o resto: descartado        │          │    matrix.  -> Synapse (client + openid) │
  só https://chat.<domínio>.     └────────────────────────────┘          │    rtc.     -> lk-jwt / LiveKit (sinal)  │
                                                                         │  10.74.0.2:7881-7882  LiveKit (mídia,    │
  Firewall da casa (citadel-relay.nft): pelo túnel, só 443/7881/7882;    │    ICE-lite, anuncia o IP da VPS)        │
  respostas voltam SEMPRE pelo túnel (falha fechada).                    │  127.0.0.1:8008  Admin API (só local)    │
                                                                         │  Postgres, mídia, chaves: /srv/citadel   │
                                                                         └──────────────────────────────────────────┘
```

Detalhes da rede, do IP de origem e do teste: [rede.md](rede.md).
No **modo dev** não há fachada: tudo atende em `*.citadel.localhost` (127.0.0.1) com a CA interna do Caddy.

## Componentes

| Serviço | Imagem | Redes | Exposto |
|---|---|---|---|
| caddy | build próprio (2.11.7 + deSEC) | edge, rtc, backend (aliases dos nomes públicos) | `BIND_IP:443`, `127.0.0.1:8008` |
| cinny | build próprio (Cinny v4.12.8 + marca Citadel) | backend | — (interface principal em `chat.`) |
| synapse | matrixdotorg/synapse v1.164.0 | backend | — |
| postgres | postgres 17.11-alpine | backend | — |
| element-web | vectorim/element-web v1.12.33 | backend | — |
| lk-jwt | element-hq/lk-jwt-service 0.9.0 | backend | — |
| livekit | livekit-server v1.13.11 | rtc (uma rede só, ADR-037) | `LIVEKIT_BIND_IP:7881/tcp`, `:7882/udp` |

## Redes Docker

| Rede | Saída p/ internet | Quem |
|---|---|---|
| `backend` | **não** (`internal: true`) | todos menos o LiveKit; Synapse/Postgres/Element/lk-jwt vivem só aqui |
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

**Chamada**: cliente pede token OpenID ao Synapse → envia ao lk-jwt → lk-jwt valida no Synapse (`openid/userinfo`) → devolve JWT do LiveKit → cliente conecta no LiveKit pela fachada (IP da VPS, UDP 7882 ou TCP 7881). A mídia vai cifrada por E2EE do Element Call (chaves trocadas via Matrix só entre os participantes); o LiveKit encaminha sem conseguir ouvir.

## Quem vê o quê

| Quem | Conteúdo das mensagens/chamadas | Metadados |
|---|---|---|
| Operadora do membro | não (TLS + E2EE) | que há tráfego para o IP da VPS |
| VPS / provedor da VPS | não (TLS termina em casa; mídia E2EE) | IPs dos membros, horários, volume, o nome pedido no TLS (`chat.<domínio>`); IP de casa (ponta do túnel) |
| Operadora de casa | não (túnel WireGuard) | que há tráfego para o IP da VPS |
| Internet (varredura) | não | o IP da VPS com 443, 7881 e 7882 abertos; a tela de login do Citadel |
| Servidor (casa) | não (E2EE) | IPs **reais** dos membros (1 dia no Synapse; LiveKit só registra avisos); quem está em qual sala, horários, contas |
| Disco do servidor (apreensão) | não (E2EE; BitLocker/LUKS por baixo) | o que o servidor guarda (acima) |
| deSEC / Let's Encrypt | não | que o domínio existe e aponta para a VPS; a deSEC e o LE veem o IP de casa quando o Caddy fala com eles (emissão e renovação) |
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
| `relay/` | chave do túnel `wg-relay`, chave SSH da VPS, IP da VPS | **sim** |
| `backups/` | pg_dump + arquivos (cifrar com `age`) | **sim** |
