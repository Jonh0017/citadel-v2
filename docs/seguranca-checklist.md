# Checklist de segurança por fase

Cada fase só termina com este checklist completo **e** a revisão do Argon (`revisao-argon.md`).

## Fase 0 — stack de pé (27/10/2026)

| ✔ | Item | Evidência |
|---|---|---|
| ✅ | Federação desligada em 3 camadas: listener sem `federation`, `federation_domain_whitelist: []`, proxy devolve 404 | `citadel doctor` |
| ✅ | Admin API invisível pela rede (404); só em `127.0.0.1:8008` | `citadel doctor` |
| ✅ | Cadastro só com convite de uso único; sem convite é recusado; convite usado fica inválido | teste do `citadel-cli` |
| ✅ | Toda sala nova nasce com E2EE (`encryption_enabled_by_default_for_room_type: all`) | `citadel smoke` |
| ✅ | Synapse, Postgres, Element Web e lk-jwt sem saída para a internet (rede `internal`) | `citadel doctor` |
| ✅ | lk-jwt só emite token de chamada para usuários deste servidor; LiveKit não cria sala sozinho | `citadel smoke`, `auto_create: false` |
| ✅ | Sem token de appservice com poder de personificação (ADR-013) | `compose.yaml` |
| ✅ | Imagens com tag fixa + digest SHA-256 | `compose.yaml` |
| ✅ | Segredos gerados no servidor, `.env` 600, nunca no repo/OneDrive | `.gitignore`, `citadel init` |
| ✅ | Element Web sem Scalar, analytics, rageshake, previews, localização; permalinks internos | `config.json.tmpl` |
| ✅ | Clientes de chamada não consultam o STUN do Google | `livekit.yaml.tmpl` |
| ✅ | Logs rotativos (3×10 MB), log de acesso do Synapse desligado; IPs guardados só 7 dias | `daemon.json`, `log.config` |
| ✅ | WSL: interop Linux→Windows desligado; Docker com `no-new-privileges` | `bootstrap.sh` |
| ✅ | Debian e chave do repo da Docker conferidos por hash/fingerprint | `bootstrap.sh` |
| ✅ | Scripts sem avisos no `shellcheck`; firewall nftables com sintaxe validada | validação de 27/10 |
| ⬜ | Domínio neutro + deSEC + Let's Encrypt (wildcard) | aguarda o Chefe — `dominio-tls.md` |
| ✅ | `wg0` + firewall dos túneis prontos e testados: só 443/7881/7882, membro malicioso barrado pelo servidor | `tests/vpn/membro-simulado.sh` |
| ✅ | Interface Cinny com CSP rígida (0 violações) e voz ponta a ponta: 2 navegadores reais no LiveKit **com mídia conectada**, de dentro do servidor e do Windows | `tests/e2e/run.sh`, `tests\e2e\run-windows.ps1 -Hold 6m` |
| ✅ | Firewall do Hyper-V do WSL segue bloqueando toda entrada vinda do Windows/LAN (a chamada no PC usa o localhost por TCP, sem abrir nada) | ADR-037 |
| ✅ | LiveKit em produção só registra avisos: no nível info ele grava os endereços de rede de cada participante | `livekit.yaml.tmpl` (31/10) |
| ✅ | App para PC endurecido: sandbox e isolamento de contexto; só navega no Citadel (links de fora no navegador do sistema); só permissões de chamada/notificação para a origem do Citadel; fuses (sem `RunAsNode`/`NODE_OPTIONS`/`--inspect`, só `.asar`, `file://` sem privilégios); nada de telemetria nem atualização automática | `dist\desktop-check.exe` (31/10), ADR-038 |
| ⬜ | App para PC sem assinatura digital: entregar o `.zip` com o SHA-256 por canal confiável; o membro confere antes de abrir | `desktop\build.ps1` |
| ⬜ | Porta de entrada da VPN no ar: VPS Oracle em SP (`citadel relay-provision <IP> ubuntu` + `rele-simulado.sh --real <IP>`) | aguarda o Chefe criar a VM — `vps-oracle.md` |
| ✅ | Relé cego pronto para a imagem da Oracle: só os 2 REJECT do iptables dela removidos (proteção do disco mantida), SSH só com chave e com limite, journal na memória, sem rsyslog, logins zerados, atualização automática com reinício; VPS não alcança a casa além do UDP do WireGuard | ensaio `tests/vpn/rele-simulado.sh` (31/10), inclusive após reiniciar a VPS |
| ✅ | Troca de caminho A↔B ajusta MTU, endpoint e túnel do relé; endpoint inválido é recusado | teste de 28/10 e ensaio de 31/10 |
| ⬜ | Conta Oracle: e-mail do Citadel, 2FA por app ou chave (sem SMS), bypass codes em papel; Cloud account name neutro | Chefe — `vps-oracle.md` §1–2 |
| ✅ | WSL com teto (4 GB, 4 processadores), sem WSLg e com a telemetria do WSL desligada | `Optimize-CitadelHost.ps1` (31/10) |
| ✅ | CA de teste só é confiada com o "Sim" do Chefe (e a confirmação do Windows); `-UntrustDevCA` remove | `Start-Citadel.ps1` |
| ✅ | Ícone do Citadel no PC abre em perfil próprio do Edge (fora da sincronização da conta pessoal); atalho fora do OneDrive | ADR-030 |
| ✅ | Marca Citadel completa (ícones do app, logo, aba, notificações); logo servido (era 403) e aviso AGPL acessível em `/assets/citadel-source.txt` | ADR-031, e2e de 28/10 |
| ⬜ | Tarefa de boot `Citadel-WSL` (Administrador) | `Register-CitadelBoot.ps1` |
| ⬜ | Auditoria do Windows: conta local, BitLocker com chave **offline**, RDP/SMB desligados, telemetria mínima | `Test-CitadelHost.ps1` |
| ⬜ | Conferir em account.microsoft.com/devices/recoverykey que **não** há chave do BitLocker lá | Chefe |
| ⬜ | Senha do usuário Linux `operador` | `wsl -d Debian -u root passwd operador` |
| ⬜ | IPv6 quebrado: corrigir no roteador ou desativar no adaptador | `rede-vpn.md` |
| ✅ | **Anonimato**: git com identidade neutra e data UTC; hostname `citadel`; usuário `operador`; logs com o nome antigo do PC apagados; docs sem caminhos/nomes pessoais | ADR-024 |
| ✅ | Repo fora de nuvem pessoal (`E:\citadel`) | ADR-023/024 |
| ⬜ | Esvaziar a lixeira online do OneDrive (a 1ª versão do repo foi sincronizada) | Chefe |
| ✅ | E-mail exclusivo do Citadel para domínio, DNS e VPS (nunca o pessoal) | criado em 28/10 (Gmail) — ADR-024 |
| ⬜ | E-mail do Citadel: 2FA por app ou chave física, sem telefone pessoal de recuperação, perfil de navegador separado | Chefe |
| ✅ | Caminho da VPN decidido: VPS Oracle em SP (relé cego) — os membros não veem o IP de casa | ADR-033 (31/10) |
| ⬜ | Teste real com 2–3 amigos (voz, tela, celular) | após VPN + domínio |
| ⬜ | Revisão do Argon da Fase 0 | `revisao-argon.md` |

## Fase 1 — endurecimento

- [ ] Política (A) do ADM Master implementada e testada (ADR-021) + aviso aos membros (`politica-membros.md`)
- [ ] Power levels padrão: ADM Master 100, ADMs 50, usuários 0 (`default_power_level_content_override`) + Space com canais fixos
- [ ] Retenção curta definida (`retention`, `media_retention`) e testada
- [ ] Backup automático (timer systemd) **cifrado com age** + teste de restauração
- [ ] Remover `registration_shared_secret` após criar o ADM Master (ou mover para arquivo)
- [ ] Bloquear egress da rede `rtc` (LiveKit) na chain `DOCKER-USER`
- [ ] CAA com `accounturi`; DNSSEC conferido
- [ ] ntfy (UnifiedPush) dentro da VPN para Android
- [ ] Reavaliar lk-jwt em modo appservice (ADR-013) com o Argon
- [ ] Rotacionar segredos de teste: produção nasce de `citadel init prod` limpo

## Fase 2 — PC secundário + VPN definitiva

- [ ] Migração: copiar `/srv/citadel` + `bootstrap.sh` + `citadel install && citadel up`
- [ ] PC secundário com conta local de nome neutro e nome de computador neutro
- [ ] Desligar automount do `C:` no WSL (`[automount] enabled=false`) e implantar sem `/mnt/c`
- [ ] DNS interno na VPN
