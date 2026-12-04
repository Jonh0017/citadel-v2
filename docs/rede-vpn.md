# Rede e VPN

## Diagnóstico da conexão (27/10/2026)

| Teste | Resultado |
|---|---|
| IP público visto de fora × rota até ele | O IP público fica **2 saltos depois** do roteador — está na operadora, não no roteador |
| Saltos seguintes do traceroute | faixa `100.64.0.0/10` (espaço de CGNAT) |
| UPnP do roteador | desligado |
| IPv6 | o PC recebe endereço global, mas **não há rota** (ping e HTTPS por IPv6 falham) |

**Conclusão: CGNAT.** Efeito colateral do IPv6 quebrado: programas que tentam IPv6 primeiro travam até o timeout — corrigir no roteador ou desativar IPv6 no adaptador.

## Decisão atual (31/10): caminho B na Oracle grátis (ADR-033)

O Chefe escolheu a **VPS grátis da Oracle em São Paulo** como relé cego: os membros veem só o IP da Oracle; a casa não abre porta nem mexe no roteador. **Passo a passo da criação: [vps-oracle.md](vps-oracle.md).** Máquina recomendada: Ampere A1 com 1 OCPU e **1 GB** (1 Gbps; com pouca memória o uso passa de 20% e ela não conta como ociosa). Plano B: E2.1.Micro (50 Mbps) + Pay As You Go.

O caminho A abaixo continua no código (troca A↔B testada) e documentado como alternativa.

## Caminho A — IP fixo da operadora, sem VPS (ADR-025, substituída pela ADR-033)

> O IP fixo fica no contrato com a operadora (CPF do titular) e aparece na config de todo membro: por isso o Chefe ficou com a VPS.

| Propriedade | Como |
|---|---|
| Nenhum terceiro novo | só a operadora, que já conhece a conexão de casa |
| Voz | a melhor possível: membro → casa direto, sem desvio |
| Invisível a varreduras | WireGuard não responde a quem não tem chave; só a porta UDP 51820 é encaminhada |
| Só o Citadel pela VPN | split tunnel (`AllowedIPs = 10.73.0.0/24`) + firewall do servidor: 443, 7881/tcp, 7882/udp |
| Membro não fala com membro | bloqueado no firewall do servidor |
| Dupla chave | conta Matrix exige convite **e** o dispositivo precisa de peer aprovado no `wg0` |
| Resistência futura | cada peer tem PresharedKey (camada simétrica extra) |
| Custo aceito | os membros conhecem o IP de casa (que está no contrato com a operadora e indica bairro/cidade) |

### Passo a passo (quando a operadora entregar o IP)

| # | Quem | O quê |
|---|---|---|
| 1 | Chefe | Pedir à operadora **IPv4 público fixo** (fixo: a config dos membros usa o IP direto e nenhum DNS público liga o domínio à casa) |
| 2 | Chefe (Administrador) | `scripts\windows\Enable-CitadelDirect.ps1` — WSL em modo *mirrored*, firewall do Hyper-V bloqueando tudo menos UDP 51820; mostra o IP do PC e o gateway |
| 3 | Chefe | No roteador: reservar no DHCP o IP do PC e encaminhar **só UDP 51820** para ele. Sem DMZ, UPnP desligado |
| 4 | Debian (root) | `citadel vpn-direct <IP-fixo>` (o `wg0` já está no ar desde 27/10 com um IP de documentação; o comando só troca o endpoint) |
| 5 | Debian (root) | `citadel vpn-peer <nome-neutro> <10.73.0.X>` para cada dispositivo — gera a config, aplica e mostra o QR |
| 6 | Qualquer um | Teste do servidor: `bash tests/vpn/membro-simulado.sh` (membro simulado, inclusive malicioso) |

Desfazer o passo 2: `Enable-CitadelDirect.ps1 -Undo`.

### Endereçamento

| Rede | Uso | MTU |
|---|---|---|
| `10.73.0.0/24` | `wg0` — membros (servidor = .1, .250 reservado ao teste) | 1420 (A) · 1340 (B) |
| `10.74.0.0/30` | `wg-relay` — casa (.2) ↔ VPS (.1), só no caminho B | 1420 |

### Membros

```bash
citadel vpn-peer dispositivo-01 10.73.0.10   # config em /srv/citadel/vpn/peers + QR no terminal
citadel vpn-revoke dispositivo-01            # tira o dispositivo da VPN na hora
citadel vpn-peer notebook-01 10.73.0.11 192.168.0.50:51820   # caminho A, aparelho dentro de casa: IP local do PC
```

Nomes de peer neutros, nunca o nome do membro. Entregue o QR **em mãos** e o convite Matrix por **outro** canal.

## Caminho B — VPS como relé cego (reavaliado em 28/10)

Uma VPS é um **IP alugado que não é o de casa**: os membros só veem o IP dela.

| | A — IP fixo da operadora | B — VPS em São Paulo |
|---|---|---|
| IP que os membros veem | o de casa (contrato no CPF do titular; indica bairro/cidade) | o da VPS |
| Quem sabe quem paga | a operadora | o provedor da VPS (com cripto: só o rastro da corretora) |
| Quem vê o IP de casa | membros e operadora | só a VPS (recebe o túnel da casa) |
| Voz | direta | + poucos ms (VPS em SP) |
| Windows e roteador | script de Administrador + port-forward | nada: a casa só faz conexão de saída |
| Custo | taxa do IP fixo | ~US$ 6–12/mês |
| Só o Chefe pode fazer | pedir o IP, rodar o script, configurar o roteador | criar a conta, pagar, colar a chave SSH |

Como funciona: a casa abre um túnel de saída até a VPS (`wg-relay`, atravessa o CGNAT); os membros apontam para a VPS, que repassa o UDP **sem conseguir abrir** (não tem as chaves membro↔servidor) e, pelo firewall da casa, só consegue entregar pacotes ao WireGuard. A VPS mascara os IPs dos membros: a casa não os vê. MTU do `wg0` cai para 1340.

### Onde contratar (pesquisa de 27–28/10)

| Provedor | Local | Pagamento e cadastro | Atraso extra na voz (estimativa) |
|---|---|---|---|
| **Oracle Cloud Always Free** (grátis) | **São Paulo** (escolher como região "home" no cadastro: é definitiva) | grátis, mas exige **cartão** e dados reais; cadastro às vezes recusado | mínimo |
| **Hostinger KVM 1** (pago, mais estável) | **São Paulo** | cripto (CoinGate) ou cartão; cadastro com e-mail, o checkout pode pedir dados de cobrança | mínimo |
| BitLaunch | EUA/México (sem SP) | cripto, só e-mail | + ~0,2 s |
| Njalla e afins | Europa | cripto (BTC/XMR), só e-mail | + ~0,4 s |
| Vultr | São Paulo | exige cartão ou PayPal antes de criar | mínimo |

**Oracle grátis, os poréns:** (1) a Oracle sabe quem é o dono (cartão, CPF), mas os membros continuam vendo só o IP dela; (2) é big tech — só vê UDP cifrado e metadados, mas pode desligar a conta; (3) VM **ociosa por 7 dias** (CPU, rede **e**, só na A1, memória abaixo de 20%) pode ser recolhida — a A1 com 1 GB fica acima de 20% de memória e escapa; na E2.1.Micro o relé conta como ocioso, e o "Pay As You Go" evita isso (continua grátis dentro dos limites, mas deixa o cartão apto a ser cobrado); (4) a E2.1.Micro tem 50 Mbps de internet (sobra para voz; várias telas ao mesmo tempo apertam), a A1 tem 1 Gbps por OCPU. A Oracle não oferece Debian: imagem **Ubuntu**, usuário `ubuntu` → `citadel relay-provision <IP> ubuntu`. As imagens dela trazem um firewall iptables que barraria a VPN: o `setup-relay.sh` tira só os dois REJECT finais e mantém as regras que protegem o disco. Se a Oracle cair, trocar de VPS é um comando + reemitir as configs.

**Não servem como porta de entrada:** NordVPN (não encaminha portas; o Meshnet exige conta Nord em cada aparelho e roteia pela Nord), Tailscale/Cloudflare Tunnel/ngrok (SaaS no meio do tráfego e conta de terceiro por membro — proibido pelo briefing).

Ao criar: São Paulo, Debian 13 (Hostinger) ou Ubuntu 24.04 (Oracle), plano mais barato, **só a chave SSH** do `citadel relay-key`, rótulo neutro (`relay`), conta com o e-mail do Citadel. O pagamento é onde o vínculo aparece: cartão = nome do titular no provedor; cripto comprada em corretora brasileira = vínculo indireto (a corretora tem o CPF).

```bash
citadel relay-key                         # chave SSH para colar na criação da VPS
citadel relay-provision <IP-VPS> [ubuntu] # configura a VPS por SSH, liga wg0 + wg-relay e confere o handshake
bash tests/vpn/rele-simulado.sh           # ensaio (dev): "VPS" em contêiner com o firewall da Oracle
bash tests/vpn/rele-simulado.sh --real <IP-VPS>   # VPS de verdade: membro simulado entra pela internet
```

O que o `setup-relay.sh` deixa na VPS: só UDP 51820 (membros, repassado à casa), UDP 51821 (túnel da casa) e SSH com chave e limite de tentativas; journal só na memória, sem rsyslog e histórico de logins zerado; atualizações automáticas com reinício às 05:00 (UTC) quando o kernel muda. **Ensaio de 31/10** (contêiner Ubuntu com o firewall da Oracle): provisionamento por SSH, membro pela "VPS" até o 443, pacote de MTU cheio pelos dois túneis, VPS sem acesso à casa e tudo de volta depois de reiniciar a VPS.

Trocar de caminho muda o endpoint e o MTU. O `citadel` ajusta o servidor sozinho (troca A → B → A testada em 28/10 e no ensaio de 31/10), mas configs já entregues aos membros precisam ser reemitidas. Indo para B, desfaça o A: `Enable-CitadelDirect.ps1 -Undo` e remova o port-forward.

## Pendências desta área

- [x] Chefe: escolher a porta de entrada → Oracle grátis em SP (31/10).
- [ ] Chefe: criar a conta e a VM ([vps-oracle.md](vps-oracle.md)) e passar o IP.
- [x] Ensaio do caminho B com VPS em contêiner (31/10).
- [ ] Teste real do caminho B na VPS da Oracle (`rele-simulado.sh --real <IP>`).
- [ ] Corrigir/desativar o IPv6 quebrado.
- [ ] Fase 2: DNS interno na VPN (hoje os nomes resolvem no DNS público → o resolvedor do membro vê o domínio consultado).
- [ ] Fase 1: bloquear saída da rede `rtc` (LiveKit) via `DOCKER-USER`.
