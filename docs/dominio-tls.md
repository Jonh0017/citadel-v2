# Domínio e TLS (ADR-009)

Celulares Android e o Element X não confiam em CA instalada pelo usuário. Por isso: **domínio próprio + Let's Encrypt via DNS-01**, com os registros apontando para o IP **da VPN** (10.73.0.1). Nada fica exposto: o Let's Encrypt valida um TXT no DNS, não uma conexão ao servidor.

> ⚠️ O domínio vira o `server_name` do Matrix (`@voce:dominio`). **É definitivo** depois de criar contas reais. O `citadel` recusa subir se o domínio mudar.

> 🔒 **Anonimato (ADR-024):** o domínio **não pode ter relação com você** — nada de nome, apelido, cidade, data ou palavra que você use em outro lugar. Toda conta abaixo usa o **e-mail exclusivo do Citadel** (`<e-mail do Citadel>`), nunca o pessoal.
>
> O Let's Encrypt **não recebe e-mail nenhum**: a conta ACME do Caddy é criada sem e-mail (o LE parou de mandar avisos de expiração em 2025 e o Caddy renova sozinho).

## Caminho mais curto: domínio grátis da própria deSEC

A deSEC dá de graça um nome `<algo>.dedyn.io`: **sem registrador, sem pagamento e sem WHOIS** — o mais anônimo e o mais rápido (minutos). Serve igual para o Let's Encrypt (DNS-01, certificado wildcard).

| # | Ação | Detalhe |
|---|---|---|
| 1 | Conta na **deSEC** (desec.io) com o e-mail do Citadel | só e-mail + captcha; conta nova pode ter **um** domínio |
| 2 | Criar o domínio `<nome-neutro>.dedyn.io` | sem nome, apelido, cidade ou data (ex.: duas palavras soltas + números) |
| 3 | Seguir do passo 5 abaixo | registros, token de escopo mínimo, `citadel init prod <nome>.dedyn.io` |

Contrapartidas: o nome é da deSEC (ela pode retomá-lo, como um registrador que registra em nome próprio), e o domínio vira o `server_name` **para sempre** — trocar depois por um domínio comprado = servidor novo, com contas e salas recriadas. Para começar a testar com amigos, compensa.

## Passo a passo com domínio comprado (Chefe)

| # | Ação | Detalhe |
|---|---|---|
| 1 | Registrar um domínio **neutro** | Registrador que não exponha o dono. Evite `.br` (o Registro.br exige CPF e publica o titular). Opção de máxima privacidade: um registrador que registra **em nome próprio** e só pede e-mail (ex.: Njalla, ~US$15/ano; contrapartida: ele é o dono legal). Opção comum: registrador com WHOIS privado grátis (o registrador sabe quem pagou) |
| 2 | Conta na **deSEC** (desec.io) | ONG alemã, grátis, API, DNSSEC automático. Pede só e-mail + captcha |
| 3 | Adicionar o domínio na deSEC e trocar os **nameservers** no registrador | `ns1.desec.io`, `ns2.desec.org` |
| 4 | Publicar o **DS (DNSSEC)** no registrador | A deSEC mostra os registros DS |
| 5 | Criar os registros | tabela abaixo |
| 6 | Criar um **token de API com escopo mínimo** | Política: só o domínio, só `TXT` em `_acme-challenge` (o Caddy cria/apaga o desafio) |
| 7 | No servidor: `citadel reset-dev` (apaga o modo de teste) → `citadel init prod <dominio>` | O comando pede o token sem mostrá-lo na tela. Nunca colar o token em IA nenhuma |
| 8 | `citadel up` → `citadel doctor` | O Caddy emite o certificado wildcard sozinho |

### Registros DNS

| Nome | Tipo | Valor |
|---|---|---|
| `@` | A | `10.73.0.1` |
| `*` | A | `10.73.0.1` |
| `@` | CAA | `0 issue "letsencrypt.org"` |

O CAA proíbe qualquer outra CA de emitir certificado para o domínio. Na Fase 1, prender ao ID da conta ACME do Caddy (`accounturi=`).

## O que fica público

| Fica público | Não fica |
|---|---|
| O domínio existe; aponta para um IP privado | IP de casa, IP da VPS |
| Logs de CT: só `dominio` e `*.dominio` (wildcard) | Nomes dos subdomínios (`chat`, `matrix`, `rtc`) |
| Que o dono usa deSEC e Let's Encrypt | Quem são os membros |

## Modo dev

`CITADEL_MODE=dev` usa `*.citadel.localhost` com a CA interna do Caddy (`local_certs`). Para o navegador do Windows aceitar sem aviso, ver `operacao.md` → "Acessar o modo dev pelo navegador".
