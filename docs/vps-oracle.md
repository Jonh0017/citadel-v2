# VPS grátis na Oracle — passo a passo

> Para o Chefe. A VPS é a **porta de entrada** da VPN: os membros conectam nela e ela repassa o tráfego, já cifrado, para o servidor. Não guarda nem lê nada. Contexto: [rede/VPN](rede-vpn.md).
> Tempo: ~40 min, mais a espera da Oracle liberar a conta. Os dados pessoais ficam **entre você e a Oracle**; para cá volta só o **IP da máquina**.

## 0. Antes de começar

| Item | Por quê |
|---|---|
| Usar o **perfil de navegador do Citadel** (o mesmo do Gmail do projeto) | não misturar com a sua conta pessoal |
| **Desligar o NordVPN** (e qualquer VPN/proxy) durante o cadastro | a Oracle recusa cadastro vindo de VPN |
| **Cartão de crédito** em seu nome (débito que funcione como crédito também serve) | só verificação: o grátis não é cobrado. Pré-pago, virtual e de uso único são recusados |
| **CPF** e o **endereço da fatura** do cartão | exigência no Brasil; endereço diferente da fatura é a causa nº 1 de recusa |
| **App autenticador** (ex.: Aegis, 2FAS) ou chave de segurança | a Oracle exige 2FA |
| Gerenciador de senhas | a senha da Oracle é forte, única e nunca vai para IA nenhuma |

## 1. Criar a conta (≈15 min)

| # | Tela | O que fazer |
|---|---|---|
| 1 | `https://signup.oraclecloud.com` | **Country** Brazil · **Name** seu nome real (tem de bater com o cartão) · **Email** `<e-mail do Citadel>` → *Verify my email* (o link vale 30 min) |
| 2 | Account information | **Password** forte e única · **Company name** em branco · **Cloud account name** neutro, sem nome, apelido ou cidade (ex.: `torre` + 4 números) |
| 3 | **Home Region** | **Brazil East (Sao Paulo)** — **não muda nunca mais**. Conferir antes de avançar |
| 4 | Address | endereço da fatura, **CPF** (formato `xxxxxxxxx-xx`) e celular |
| 5 | Payment verification | *Add payment verification method* → *Credit Card*. Pode aparecer uma retenção pequena e temporária, estornada sozinha |
| 6 | Agreement | aceitar → **Start my free trial** |
| 7 | E-mail | esperar o aviso de conta pronta (minutos; às vezes horas) |

## 2. Proteger a conta (≈5 min)

| # | O que fazer |
|---|---|
| 8 | Primeiro login em `https://cloud.oracle.com` (Cloud account name → e-mail e senha). A Oracle pede o 2FA: escolher **app autenticador** (*Use another authenticator app*) ou **chave de segurança / passkey**. Evitar SMS |
| 9 | Gerar os **bypass codes** (códigos de recuperação) e guardar **em papel** |

## 3. Criar a máquina (≈10 min)

Menu ☰ → **Compute** → **Instances** → **Create instance** (em português: *Computação → Instâncias → Criar instância*).

| Campo | Valor |
|---|---|
| **Name** | `relay` |
| **Shape** (*Change shape*) | **Ampere → VM.Standard.A1.Flex**, **1 OCPU** e **1 GB** de memória (*Always Free-eligible*). Escolher o shape **antes** da imagem |
| **Image** (*Change image*) | **Canonical Ubuntu 24.04** (a versão ARM aparece sozinha; se houver 26.04, também serve) |
| **Networking** | *Create new virtual cloud network* + *Create new public subnet* (nomes padrão) · **public IPv4 address**: sim |
| **SSH keys** | **Paste public keys** → colar **a linha inteira** da chave (`ssh-ed25519 AAAA… citadel-relay`; sai de `citadel relay-key`). Sem ela ninguém entra |
| **Boot volume** | padrão (≈47 GB; o grátis cobre 200 GB) |

→ **Create**. Quando ficar **Running**, copiar o **Public IPv4 address**.

Por que A1 com 1 GB: são **1 Gbps** de rede (a Micro tem 50 Mbps) e, com pouca memória, o uso fica acima de 20% — a máquina não conta como "ociosa" (§5).

**"Out of capacity"** na A1? Tentar mais tarde (de madrugada costuma ter vaga) ou ir de plano B: **VM.Standard.E2.1.Micro** (*Specialty and previous generation*), que quase sempre tem vaga. Voz tranquila; muitas telas compartilhadas ao mesmo tempo ficam no limite. Com a Micro, fazer também o §5.

## 4. Liberar a VPN no firewall da Oracle (≈3 min)

A Oracle tem um firewall **fora** da máquina. Só a VPN precisa passar:

| # | O que fazer |
|---|---|
| 10 | ☰ → **Networking** → **Virtual cloud networks** → `vcn-…` → **Security Lists** (ou aba *Security*) → **Default Security List for vcn-…** → **Add Ingress Rules** |
| 11 | **Source CIDR** `0.0.0.0/0` · **IP Protocol** **UDP** · **Destination Port Range** `51820-51821` · Description `citadel` → **Add Ingress Rules** |

Não abrir mais nada. A regra do SSH (22) já vem; por dentro, a máquina passa a aceitar só a VPN e SSH com chave.

## 5. Só com a E2.1.Micro (ou se a Oracle avisar que vai recolher a máquina)

A Oracle recolhe máquina grátis **ociosa**: CPU, rede e (só na A1) memória abaixo de 20% durante 7 dias. Na Micro, o relé conta como ocioso. A saída é o **Pay As You Go**, que continua grátis dentro dos limites:

| # | O que fazer |
|---|---|
| 12 | ☰ → **Billing & Cost Management** → **Budgets** → **Create Budget**: **US$ 1**, alerta em 1%, para `<e-mail do Citadel>` (se algo pago for criado por engano, o aviso chega na hora) |
| 13 | ☰ → **Billing & Cost Management** → **Upgrade and Manage Payment** → **Pay As You Go**. Pode haver pré-autorização no cartão (há relatos de valores perto de US$ 100) |

## 6. Passar o IP

Mandar **só o IP público** (ex.: `129.x.x.x`). Nada de senha, e-mail, CPF ou print com dados pessoais.
Daí: `citadel relay-provision <IP> ubuntu` entra por SSH com a chave, transforma a máquina em **relé cego**, liga o túnel até o servidor e confere o handshake; `bash tests/vpn/rele-simulado.sh --real <IP>` testa um membro de ponta a ponta pela VPS.

## Problemas comuns

| Sintoma | Causa provável → saída |
|---|---|
| "Error processing transaction" no cartão | VPN ligada, endereço diferente da fatura ou cartão recusado → desligar a VPN, conferir o endereço, outro cartão de crédito |
| Home Region errada | não tem volta: só com outra conta (outro e-mail) |
| "Out of capacity" na A1 | tentar mais tarde ou usar a E2.1.Micro (+ §5) |
| SSH recusado na hora do provisionamento | chave colada pela metade ou sem IP público → recriar a instância |
| Túnel sem handshake | faltou a regra UDP `51820-51821` do §4 |
| A máquina parou sozinha depois de dias | recolhida por ociosidade → §5 e recriar; o reprovisionamento leva minutos, mas o IP muda e cada aparelho recebe a config de novo |

## O que a Oracle sabe e vê

| | |
|---|---|
| Sabe | quem é o dono: nome, CPF, cartão e o e-mail do Citadel |
| Vê | IPs dos membros, horários e volume do tráfego, tudo cifrado. **Não** vê mensagens, voz, nem quem é quem dentro do Citadel |
| Pode | encerrar a conta. Plano B: outra VPS (Hostinger) e configs reemitidas |

A VPS guarda logs só na memória (somem a cada reinício) e se atualiza sozinha, reiniciando às 05:00 quando o kernel muda.
