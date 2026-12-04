# Revisão de segurança pelo Gemini Argon (fim de cada fase)

Protocolo do time de IAs (CLAUDE.md §8): Claude Code implementa; **Argon audita**; ChatGPT dá 2ª opinião. Achados voltam como tarefas aqui.

## O que enviar

Só o conteúdo versionado — ele não tem segredo por construção:

```powershell
git -C "<pasta do repo>" archive --format=zip -o "$env:USERPROFILE\Desktop\citadel-fase0.zip" HEAD
```

## NUNCA enviar (para nenhuma IA)

`/srv/citadel/.env`, qualquer coisa de `/srv/citadel/config`, `/srv/citadel/data` ou `/srv/citadel/relay`, chaves WireGuard e SSH, token da deSEC, tokens de convite, tokens de admin, `dev-credentials.txt`, backups, logs com IPs, mensagens ou dados de membros, **o domínio real, o IP da VPS/de casa e qualquer dado pessoal do Chefe** (ADR-024). Se precisar mostrar um config renderizado, use o **template** do repo.

Envie o zip a partir de uma conta de IA que você aceite ver ligada ao projeto — ou remova antes o que identificar o projeto.

## Prompt sugerido

> Você é auditor de segurança (red team) de uma plataforma Matrix auto-hospedada para ~20 pessoas: Synapse com federação desligada, Element Web, Element Call embutido + LiveKit + lk-jwt-service, PostgreSQL e Caddy, em Docker Compose dentro de WSL2/Debian 13 num Windows 11, atrás de CGNAT. Membros entram sem VPN, pela internet: uma VPS é a fachada pública e repassa só 443/tcp, 7881/tcp e 7882/udp, sem SNAT, por um túnel WireGuard que a casa abre até ela; a casa devolve as respostas pelo túnel com roteamento por marca. Cadastro só por link de convite de uso único. Modelo de ameaça: intermediários (big techs, provedores, a própria VPS), apreensão do servidor, varredura da internet (força bruta, exploração do Synapse/Caddy/LiveKit) e membro mal-intencionado; ordem judicial contra o administrador não é eliminável. Leia o repositório anexo inteiro (configs, scripts, docs/decisoes.md, docs/arquitetura.md e docs/rede.md). Entregue uma lista de achados com: severidade (crítica/alta/média/baixa), arquivo e linha, cenário concreto de ataque, correção sugerida. Conteste as decisões dos ADRs 013, 014, 046 e 047 se tiver argumento novo; em especial, procure jeito de a VPS alcançar algo da casa além das três portas, ou de uma resposta sair fora do túnel e revelar o IP de casa. Não invente versões: se suspeitar de algo dependente de versão, diga como verificar.

## Como os achados voltam

1. Colar a resposta do Argon numa sessão do Claude Code.
2. Cada achado vira uma linha em `docs/achados-fase-N.md` (status: aceito/recusado + motivo) e, se aceito, um commit que referencia o achado.
3. A fase só fecha quando todo achado crítico/alto estiver resolvido ou com risco aceito por escrito pelo Chefe.
