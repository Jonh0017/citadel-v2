# Guia de uso — ligar o Citadel e entrar de outra máquina

> Para o Chefe. Detalhes técnicos: [operação](operacao.md) · [rede/VPN](rede-vpn.md) · [VPS Oracle](vps-oracle.md) · [domínio/TLS](dominio-tls.md).

**Como funciona:** este PC é o servidor. Qualquer aparelho entra por uma **VPN WireGuard** (porta de entrada: a VPS grátis da Oracle), inclusive este PC quando estiver em produção, e abre o Citadel pelo ícone (app instalado) ou no navegador (`https://chat.<domínio>`). Sem a VPN, o Citadel não existe para a internet.

## 1. O ícone e o liga/desliga (este PC é o servidor)

| Quero | Como |
|---|---|
| **Ícone "Citadel"** no menu Iniciar (e na área de trabalho, se ela não estiver no OneDrive) | Uma vez: `scripts\windows\Install-CitadelShortcut.ps1` (neste PC já está criado). No menu Iniciar, botão direito no Citadel → **Mais** → **Fixar na barra de tarefas** |
| Abrir o Citadel | Clicar no ícone: se o servidor já está no ar, abre na hora; se não, liga primeiro (~1 min na primeira vez) |
| Servidor sem disputar com jogos | Uma vez: `scripts\windows\Optimize-CitadelHost.ps1 -Apply` (neste PC já está feito — §5) |
| Que o servidor ligue sozinho com o Windows (até sem login) | Uma vez, **como Administrador**: `scripts\windows\Register-CitadelBoot.ps1` |
| Conferir se está tudo bem | `Start-Citadel.ps1 -Status` |
| Desligar (os dados ficam) | `Start-Citadel.ps1 -Stop` |

O ícone abre o **app Citadel para PC** (§7), como o Discord: janela e bandeja próprias, nada misturado com o seu navegador nem com a sua conta Microsoft. Fechar a janela não desliga o servidor (sem o app instalado, o ícone abre uma janela do Edge num perfil separado).

Para rodar um `.ps1`, clique com o botão direito → **Executar com o PowerShell**, ou use o terminal:

```powershell
powershell -ExecutionPolicy Bypass -File E:\citadel\scripts\windows\Install-CitadelShortcut.ps1
```

Para os membros usarem, o PC fica **ligado e sem suspender**: Configurações → Sistema → Energia → suspender **Nunca**.

## 2. Entrar agora como ADM Master (modo de teste)

O modo de teste usa `*.citadel.localhost`: funciona **só neste PC** e com um certificado de teste. As contas daqui somem quando a produção começar.

| # | Passo |
|---|---|
| 1 | Clicar no ícone **Citadel**. Na primeira vez ele pergunta **"Confiar no certificado de teste?"** → **Sim** → o Windows confirma de novo → **Sim** |
| 2 | Entrar com o usuário **`chefe`** (o ADM Master de teste). A senha aparece com o comando abaixo |
| 3 | Se o Citadel oferecer criar a **chave de recuperação**: no teste pode pular; na produção é obrigatória (guardar em papel) |
| 4 | Servidor **Citadel**: `#geral`, `#jogos`, `#avisos` (só ADM escreve), **Voz geral** e **Jogando** (canais de voz: **Join**; compartilhar tela: botão da seta para cima, 1080p a 30 quadros) |
| 5 | Testar com outra pessoa: janela InPrivate do Edge (Ctrl+Shift+N) em `https://chat.citadel.localhost` com `teste1` (ADM) ou `teste2` (usuário comum) |

```powershell
wsl -d Debian -u root -- cat /srv/citadel/dev-credentials.txt
```

Terminados os testes, tire o certificado (uma CA confiável pode assinar qualquer site): `Start-Citadel.ps1 -UntrustDevCA`.

Abra sempre **pelo ícone**: no modo de teste a voz só conecta na janela que ele abre (ela liga uma opção do Edge para falar com o servidor pelo próprio PC). Pelo navegador comum a chamada entra e cai com "Something went wrong".

**A barra "chat... está compartilhando sua tela"** é do próprio navegador (proteção do Edge/Chrome: nenhum site consegue escondê-la). No **app Citadel para PC** (§7) ela não existe. No navegador: clique **Ocultar** e prefira compartilhar a **janela do jogo** em vez da tela inteira — assim a barra não aparece para quem assiste.

## 3. Temas: claro e escuro

| Quero | Como |
|---|---|
| Seguir o tema do aparelho (padrão) | Windows/celular em modo escuro → Citadel escuro; em modo claro → Citadel claro |
| Fixar um tema | Avatar (canto inferior esquerdo) → **Settings** → **Appearance** → desligar **System Theme** → escolher **Light** (claro) ou **Dark** (escuro) |

A escolha fica salva em cada aparelho. Hora em 24 h e data em dd/mm/aaaa já vêm como padrão.

## 4. Usar em outra máquina e no celular

Outra máquina precisa de duas peças que o modo de teste não tem:

| Peça | Para quê | Estado |
|---|---|---|
| **Porta de entrada da VPN** | a outra máquina alcançar este PC (a operadora usa CGNAT) | VPS grátis da Oracle em SP: falta criar ([passo a passo](vps-oracle.md)); o relé já foi ensaiado |
| **Domínio + certificado real** (deSEC + Let's Encrypt) | qualquer aparelho confia sem instalar nada; o celular exige | falta registrar ([domínio/TLS](dominio-tls.md)) |

Com as duas prontas, o passo a passo **no aparelho** é o mesmo em qualquer rede:

| # | No outro aparelho |
|---|---|
| 1 | Instalar o **WireGuard** (`wireguard.com/install`: Windows, Mac, Linux, Android, iPhone) e importar a config gerada com `citadel vpn-peer` (arquivo `.conf` no PC, QR no celular) |
| 2 | Deixar a VPN **sempre ligada** (só o tráfego do Citadel passa por ela): Android → Configurações → VPN → WireGuard → **VPN sempre ativa** (sem marcar "bloquear conexões sem VPN"); iPhone → WireGuard → túnel → **Ativar sob demanda**; PC → deixar o túnel ativado |
| 3 | Abrir `https://chat.<domínio>`, criar a conta com o convite (`/register`) e **instalar o app**: PC → Edge/Chrome, ícone **Instalar** na barra de endereço; Android → Chrome → ⋮ → **Instalar app**; iPhone → Safari → Compartilhar → **Adicionar à Tela de Início** |

Pronto: o ícone **Citadel** fica na tela inicial/área de trabalho e abre direto, como um app. No celular, o **Element X** (loja de apps) é a alternativa para atender chamada com a tela bloqueada; o visual é outro e lá só se entra (a conta é criada pelo navegador).

Com a VPS, dentro de casa ou fora (casa de amigo, 4G, trabalho) funciona igual: o aparelho vai até a VPS em SP e volta (poucos ms).

## 5. Leve para jogar

O Citadel foi ajustado para rodar junto com o jogo, inclusive em PC fraco (medido em 31/10 neste PC):

| Onde | O que foi feito | Resultado |
|---|---|---|
| Servidor (este PC) | teto para o WSL: **4 GB e 4 processadores**, sem WSLg e sem telemetria (`Optimize-CitadelHost.ps1`) | antes podia pegar metade da RAM e todos os núcleos; parado usa ~0,6 GB |
| Servidor | cada serviço com teto de memória; **a voz tem prioridade** de processador; 1 processo nginx em vez de um por núcleo | serviços somando ~0,2 GB parados |
| App (todo aparelho) | arquivos **comprimidos** e guardados no navegador | 1ª abertura: **3,6 MB** (era 12 MB); depois, quase nada |
| Canal de voz | entra **sem câmera**, como no Discord; silêncio não gasta banda | só quem fala usa rede |
| App Citadel para PC | ~0,35 GB aberto (como o Discord); fechar deixa na bandeja | sem a barra de compartilhamento do navegador |

Dicas para PC fraco: compartilhar tela codifica vídeo no processador — em PC fraco, prefira compartilhar só a janela do jogo, e por pouco tempo. Para a IA local (Fase 3) o teto de memória do WSL vai precisar subir.

## 6. Do zero ao primeiro amigo

| # | Quem | Passo |
|---|---|---|
| 1 | Chefe | ✅ E-mail exclusivo do Citadel |
| 2 | Chefe | Criar a conta e a VM grátis da **Oracle** ([passo a passo](vps-oracle.md)) e passar **só o IP** |
| 3 | Claude | `citadel relay-provision <IP> ubuntu` + `rele-simulado.sh --real <IP>`: relé cego configurado e testado |
| 4 | Chefe | Domínio: o caminho mais curto é o **grátis da deSEC** (`<nome>.dedyn.io`, sem registrador nem WHOIS) — [domínio/TLS](dominio-tls.md) |
| 5 | Chefe | Trocar o teste pela produção: `citadel reset-dev` → `citadel init prod <domínio>` (pede o token da deSEC sem mostrá-lo) → `citadel up` |
| 6 | Chefe | `citadel admin chefe` (na produção a senha é digitada só no seu terminal) |
| 7 | Claude + Chefe | Para cada aparelho, `citadel vpn-peer`; para cada pessoa, um convite ([operação §4](operacao.md)) |
| 8 | Todos | Teste com 2–3 amigos: voz, tela, celular |

Tokens, senhas e chaves dos passos 5–6 **nunca** vão para IA nenhuma.

Se algo falhar: `Start-Citadel.ps1 -Status` e a tabela de diagnóstico em [operação §9](operacao.md).

## 7. App Citadel para PC

O Citadel como programa do Windows (feito com Electron, a mesma base do Discord):

| O que tem | Como funciona |
|---|---|
| Janela própria e ícone na bandeja | fechar a janela deixa o Citadel perto do relógio e a chamada continua; para sair: botão direito no ícone → **Sair** |
| Seletor de tela do Citadel | no canal de voz, compartilhar → abas **Telas** / **Janelas** com miniaturas → **Compartilhar**. Sem a barra do navegador |
| "Transmitir o som do PC" | leva junto o som da chamada: use fone para ninguém ouvir eco |
| Só abre o Citadel | links de fora abrem no seu navegador; o app nega localização, USB e afins sem perguntar |
| Sem conexão | mostra o motivo (VPN desligada, servidor desligado, certificado) e **Tentar de novo** |

**Neste PC** (já instalado): o ícone Citadel do menu Iniciar liga o servidor se preciso e abre o app. Na primeira vez, entre de novo com `chefe` — o app tem a própria sessão, separada da janela do Edge.

**Para um amigo** (depois da produção): monte o app com o endereço real e entregue o `.zip` com o SHA-256 ao lado:

```powershell
powershell -ExecutionPolicy Bypass -File E:\citadel\desktop\build.ps1 -Url https://chat.<domínio>
```

Ele extrai a pasta, abre `Citadel.exe` e segue o `LEIA-ME.txt` que vai dentro. Na primeira vez o Windows avisa "O Windows protegeu o computador" (o app não tem assinatura digital paga, que exigiria identificar o dono) → **Mais informações** → **Executar assim mesmo**. Tamanho: ~140 MB o `.zip`, ~320 MB instalado.

Atualizar o app neste PC: `desktop\build.ps1` → feche o Citadel (bandeja → Sair) → `scripts\windows\Install-CitadelApp.ps1`.
