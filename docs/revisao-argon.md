# Revisão de segurança pelo Gemini Argon (fim de cada fase)

Protocolo do time de IAs (CLAUDE.md §7): Claude Code implementa; **Argon audita**; ChatGPT dá 2ª opinião. Achados voltam como tarefas aqui.

## O que enviar

Só o conteúdo versionado — ele não tem segredo por construção:

```powershell
git -C "<pasta do repo>" archive --format=zip -o "$env:USERPROFILE\Desktop\citadel-fase0.zip" HEAD
```

## NUNCA enviar (para nenhuma IA)

`/srv/citadel/.env`, qualquer coisa de `/srv/citadel/config` ou `/srv/citadel/data`, chaves WireGuard, token da deSEC, tokens de convite, tokens de admin, `dev-credentials.txt`, backups, logs com IPs, mensagens ou dados de membros, **o domínio real, o IP da VPS/de casa e qualquer dado pessoal do Chefe** (ADR-024). Se precisar mostrar um config renderizado, use o **template** do repo.

Envie o zip a partir de uma conta de IA que você aceite ver ligada ao projeto — ou remova antes o que identificar o projeto.

## Prompt sugerido

> Você é auditor de segurança (red team) de uma plataforma Matrix auto-hospedada para ~20 pessoas: Synapse com federação desligada, Element Web, Element Call embutido + LiveKit + lk-jwt-service, PostgreSQL e Caddy, em Docker Compose dentro de WSL2/Debian 13 num Windows 11; acesso só por VPN WireGuard com uma VPS como relé cego (CGNAT). Modelo de ameaça: intermediários (big techs, provedores), apreensão do servidor, varredura da internet e membro mal-intencionado; ordem judicial contra o administrador não é eliminável. Leia o repositório anexo inteiro (configs, scripts, docs/decisoes.md e docs/arquitetura.md). Entregue uma lista de achados com: severidade (crítica/alta/média/baixa), arquivo e linha, cenário concreto de ataque, correção sugerida. Conteste as decisões dos ADRs 008, 013 e 014 se tiver argumento novo. Não invente versões: se suspeitar de algo dependente de versão, diga como verificar.

## Como os achados voltam

1. Colar a resposta do Argon numa sessão do Claude Code.
2. Cada achado vira uma linha em `docs/achados-fase-N.md` (status: aceito/recusado + motivo) e, se aceito, um commit que referencia o achado.
3. A fase só fecha quando todo achado crítico/alto estiver resolvido ou com risco aceito por escrito pelo Chefe.
