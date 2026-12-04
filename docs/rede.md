# Rede — fachada pública na VPS (ADR-046 e 047)

> Citadel v2: o membro **não instala nada de rede**. Abre `https://chat.<domínio>` (navegador, app instalável ou app para PC) e entra.
> A VPS é a **fachada pública**: tem o único IP que aparece para a internet e repassa só três portas, pelo túnel que a casa abre até ela.

## Diagnóstico da conexão de casa (27/10/2026)

| Teste | Resultado |
|---|---|
| IP público visto de fora × rota até ele | O IP público fica **2 saltos depois** do roteador — está na operadora, não no roteador |
| Saltos seguintes do traceroute | faixa `100.64.0.0/10` (espaço de CGNAT) |
| UPnP do roteador | desligado |
| IPv6 | o PC recebe endereço global, mas **não há rota** (ping e HTTPS por IPv6 falham) |

**Conclusão: CGNAT.** Ninguém de fora abre conexão até a casa; por isso a casa abre um túnel de **saída** até a VPS. Efeito colateral do IPv6 quebrado: programas que tentam IPv6 primeiro travam até o timeout — corrigir no roteador ou desativar IPv6 no adaptador.

## Como o membro chega

```
 membro (qualquer rede)          VPS em SP (fachada pública)                 casa (CGNAT, WSL2/Debian 13)
 navegador / app      ──443/tcp───► DNAT ┐                                   ┌─► 10.74.0.2:443  Caddy
                      ──7881/tcp──► DNAT ├─► túnel wg-relay (UDP 51821) ───►├─► 10.74.0.2:7881 LiveKit (ICE/TCP)
                      ──7882/udp──► DNAT ┘   aberto PELA CASA, de saída      └─► 10.74.0.2:7882 LiveKit (UDP)
                                    22/tcp: SSH só com chave (o Chefe)
                                    o resto: descartado
```

| Propriedade | Como |
|---|---|
| IP que a internet vê | **só o da VPS**: DNS, certificado e mídia apontam para ela. O IP de casa nunca aparece |
| O que a VPS abre | 443/tcp, 7881/tcp e 7882/udp (repassados à casa), 51821/udp (túnel da casa) e 22/tcp (SSH só com chave, com limite de tentativas). Nada mais |
| O que a VPS **não** consegue | ler conteúdo: o TLS termina **em casa** (Caddy) e a voz é cifrada de ponta a ponta. Pelo firewall da casa, ela só entrega conexões àquelas três portas: nem LAN, nem Windows, nem internet da casa |
| A casa | não abre porta no roteador nem mexe no Windows: só faz conexão de saída até a VPS (UDP 51821) |
| Entrar | só com conta: cadastro só com **link de convite de uso único** (ADR-046); login com limite de tentativas por IP e por conta |
| Admin API | nunca pela internet: só em `127.0.0.1:8008` dentro do servidor (o proxy devolve 404) |

### IP de origem: a casa vê o IP real de quem conecta (ADR-047)

Os limites de tentativa do Synapse contam **por IP**. Se a VPS trocasse o IP de origem pelo dela (SNAT), todo mundo viria do mesmo endereço: um atacante errando senha bloquearia o login do grupo inteiro. Duas saídas foram comparadas:

| | **Roteamento por marca, sem SNAT** (escolhido) | PROXY protocol no 443 |
|---|---|---|
| Como | a VPS só faz DNAT; a casa marca a conexão que chegou pelo túnel e manda as respostas de volta por ele | um proxy de camada 4 na VPS (HAProxy/nginx) avisa o Caddy do IP real |
| Voz (7881/7882) | IP real também | não cobre: UDP e o TCP do LiveKit chegariam com o IP da VPS |
| Software na VPS | só o kernel (nftables) | mais um serviço exposto na VPS |
| Custo | roteamento por marca na casa (feito pelo `wg-relay.conf` e pelo `citadel-relay.nft`) | configurar o Caddy para confiar só na VPS |

Como funciona na casa:

| Peça | O quê |
|---|---|
| `citadel-relay.nft` (prerouting) | conexão nova vinda do `wg-relay` ganha a marca `0x51821` no conntrack; as respostas dela herdam a marca no pacote |
| `wg-relay.conf` | `Table = off` (o túnel não vira rota padrão da casa); regra `fwmark 0x51821 → tabela 51821`, que tem só `default dev wg-relay` |
| Falha fechada | se a rota faltar, a resposta é **descartada** ("resposta fora do túnel"), nunca sai pela internet da casa — que mostraria o IP de casa a quem conectou. O mesmo para qualquer pacote que saia das portas de mídia por fora do túnel ("mídia fora do túnel") |
| ICE-lite (produção) | o LiveKit só responde, nunca abre fluxo: anuncia o IP da VPS (`node_ip`) e as portas 7881/7882 |
| MTU | túnel com 1420; o TCP ajusta o MSS nos dois lados (sem depender de ICMP) |

Contrapartida: o servidor passa a ver o IP real dos membros (antes via o IP da VPN). O Synapse guarda os IPs por **1 dia** (`user_ips_max_age`), sem log de acesso no Synapse nem no Caddy; o LiveKit em produção só registra avisos.

## Endereçamento

| Rede | Uso | MTU |
|---|---|---|
| `10.74.0.0/30` | `wg-relay` — VPS (.1) ↔ casa (.2). Caddy e LiveKit escutam em `10.74.0.2` | 1420 |

A rede `10.73.0.0/24` (`wg0`, VPN dos membros) **não existe mais** (ADR-046).

## Comandos

```bash
citadel relay-key                          # chave SSH para colar na criação da VPS
citadel relay-provision <IP-VPS> ubuntu    # configura a VPS por SSH, liga o túnel da casa e confere o handshake
citadel relay-setup <chave-pub-VPS> <IP>   # o mesmo, quando a VPS foi configurada à mão (setup-relay.sh)
citadel relay-off                          # desliga a fachada: ninguém de fora alcança o Citadel
bash tests/rede/fachada-simulada.sh        # ensaio (dev): "VPS" em contêiner com o firewall da Oracle
bash tests/rede/fachada-simulada.sh --real <IP-VPS>   # VPS de verdade (produção)
```

O `relay-provision` roda `deploy/relay/vps/setup-relay.sh` na VPS e, com a chave pública que ela devolve, o `relay-setup` na casa: túnel (`wg-quick@wg-relay`), firewall (`citadel-relay-firewall.service`, carregado antes do túnel) e o Docker só sobe depois do túnel (em produção Caddy e LiveKit escutam no IP dele).

O que o `setup-relay.sh` deixa na VPS: DNAT de 443/tcp, 7881/tcp e 7882/udp para a casa **sem SNAT**; entrada só 51821/udp, SSH com chave e limite, ICMP; repasse só das três portas; tira só os dois `REJECT` finais do iptables da Oracle (mantém as regras que protegem o disco); journal só na memória, sem rsyslog e histórico de logins zerado; atualizações automáticas com reinício às 05:00 (UTC) quando o kernel muda.

**Ensaio de 03/12** (`fachada-simulada.sh`, VPS em contêiner com o firewall da Oracle, 34 verificações): provisionamento por SSH; membro sem VPN chega a 443, 7881 e 7882 pela VPS **com o IP real**; download e upload grandes pelo túnel; portas 80, 7880, 8008, 8443 e 8448 fechadas; a VPS não pinga a casa nem alcança serviço do host ou porta publicada fora da lista; VPS maliciosa barrada pelo firewall da casa; tudo de volta depois de reiniciar a VPS; **zero** pacote da fachada fora do túnel.

## Onde contratar a VPS (pesquisa de 27–28/10)

| Provedor | Local | Pagamento e cadastro | Atraso extra na voz (estimativa) |
|---|---|---|---|
| **Oracle Cloud Always Free** (grátis, escolhida — ADR-033) | **São Paulo** (região "home" escolhida no cadastro: é definitiva) | grátis, mas exige **cartão** e dados reais; cadastro às vezes recusado | mínimo |
| **Hostinger KVM 1** (pago, mais estável) | **São Paulo** | cripto (CoinGate) ou cartão; o checkout pode pedir dados de cobrança | mínimo |
| BitLaunch | EUA/México (sem SP) | cripto, só e-mail | + ~0,2 s |
| Njalla e afins | Europa | cripto (BTC/XMR), só e-mail | + ~0,4 s |
| Vultr | São Paulo | exige cartão ou PayPal antes de criar | mínimo |

**Oracle grátis, os poréns:** (1) a Oracle sabe quem é o dono (cartão, CPF), mas a internet só vê o IP dela; (2) é big tech — vê IPs dos membros, horários e volume (o conteúdo vai cifrado em TLS e E2EE) e pode desligar a conta; (3) VM **ociosa por 7 dias** (CPU, rede **e**, só na A1, memória abaixo de 20%) pode ser recolhida — a A1 com 1 GB fica acima de 20% de memória e escapa; (4) a E2.1.Micro tem 50 Mbps (sobra para voz; várias telas ao mesmo tempo apertam), a A1 tem 1 Gbps por OCPU. A Oracle não oferece Debian: imagem **Ubuntu**, usuário `ubuntu`. Se a Oracle cair: outra VPS + `citadel relay-provision <IP-novo>` + trocar o IP no DNS. Os membros não reinstalam nada.

**Não servem como fachada:** NordVPN (não encaminha portas), Tailscale/Cloudflare Tunnel/ngrok (SaaS no meio do tráfego; a Cloudflare termina o TLS e leria tudo — proibido pelo briefing).

Ao criar: São Paulo, Ubuntu 24.04 (Oracle) ou Debian 13 (Hostinger), plano mais barato, **só a chave SSH** do `citadel relay-key`, rótulo neutro (`relay`), conta com o e-mail do Citadel. O pagamento é onde o vínculo aparece: cartão = nome do titular no provedor; cripto comprada em corretora brasileira = vínculo indireto.

## O que saiu (ADR-046)

| Saiu | Por quê |
|---|---|
| VPN WireGuard dos membros (`wg0`, `10.73.0.0/24`), `citadel vpn-direct`, `vpn-peer`, `vpn-revoke`, `citadel-cli vpn` | o membro entra só com o navegador; a proteção contra varredura passa a ser a fachada com 3 portas + cadastro só por convite |
| Caminho A (IP fixo da operadora, port-forward, `Enable-CitadelDirect.ps1`) | mostraria o IP de casa a todos; a fachada na VPS cobre o mesmo caso sem isso |
| Dupla chave (convite + peer da VPN) | o convite vira um link de uso único; a proteção de conta fica com o Synapse (limites, E2EE, verificação de sessões) |

## Pendências desta área

- [ ] Chefe: criar a conta e a VM da Oracle ([vps-oracle.md](vps-oracle.md)) com as **4 regras** de entrada e passar o IP.
- [x] Ensaio da fachada com VPS em contêiner (03/12).
- [ ] Teste real na VPS da Oracle (`fachada-simulada.sh --real <IP>`), com a stack de produção no ar.
- [ ] Corrigir/desativar o IPv6 quebrado.
- [ ] Fase 1: bloquear saída da rede `rtc` (LiveKit) via `DOCKER-USER`.
