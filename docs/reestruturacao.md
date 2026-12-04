# Reestruturação — "Citadel 2" (15/11/2026)

> **Citadel v2 (03/12):** este plano é do Citadel original e fica como referência. O pacote A do v2 (ADR-046) trocou a porta de entrada: o membro entra pelo navegador, pela fachada pública na VPS, com um link de convite de uso único — sem VPN e sem túnel no app. Por isso §3 (porta pela chave, R2) e §4 (convite com chave de aparelho) estão **em revisão**; instalador, atalhos e funções liberadas (§5 a §7) seguem como ideias.
>
> **Estado: aprovada pelo Chefe em 15/11. R1 concluída.** Decisões: ADR-039 a 044 em [decisoes.md](decisoes.md).
> Pedido do Chefe: mesmo propósito (Discord privado, ADM Master único, dados privados), com mais funções liberadas, **fácil de instalar em outra máquina e de entrar de outra rede**, criar conta fácil **e segura**, atalhos para o dia a dia. Sem VPS por enquanto. Só PC por enquanto.

## 1. Princípio

O **núcleo validado na Fase 0 fica**: Matrix (Synapse) com E2EE + LiveKit (voz/tela) + Cinny (interface). É a parte auditável e a que protege os dados.
**Muda a casca**: como o membro entra, como o servidor é instalado e como o Chefe opera.
Nada do que foi validado é movido ou reescrito enquanto os testes (`doctor`, `smoke`, e2e) não puderem rodar de novo.

## 2. O que muda

| Área | Hoje | Proposta |
|---|---|---|
| Entrar (membro) | 6 passos: instalar o WireGuard, importar a config, VPN sempre ligada, abrir o site, usar o convite, instalar o app | **3 passos**: instalar o app Citadel → colar o convite → criar usuário e senha |
| Porta de entrada | VPS + domínio + certificado, todos obrigatórios | **Túnel embutido no app**, que acha o servidor pela chave pública: sem VPN separada, sem domínio, sem certificado, atravessa o CGNAT. A VPS vira melhoria, não requisito |
| Convite | 2 peças por canais diferentes (token Matrix + config da VPN) | **1 código de uso único**, com validade curta. A dupla chave continua: convite + chave do aparelho autorizada no servidor |
| Instalar o servidor | ~10 comandos em 3 lugares (Windows, WSL, Debian) | **1 instalador**: escolhe o disco e faz tudo. Mudar de máquina = copiar 1 pasta + rodar o instalador |
| Operar | comandos no terminal | **Atalhos** no menu Iniciar e teclas no app (§6) |
| Funções | padrão | **Liberadas** (§7) |
| Código próprio | `citadel.sh` (32 KB de bash) + 8 PowerShell + CLI em Go + app em JS | 1 programa `citadel` em Go absorve o bash e a CLI aos poucos; PowerShell só para os atalhos; app em Electron com a porta embutida |
| Celular | PWA + WireGuard + domínio | Fase seguinte (decisão do Chefe em 15/11: só PC por enquanto) |

## 3. Porta de entrada pela chave

| Item | Como |
|---|---|
| Tecnologia | **iroh 1.0** (estável desde jun/2026; protocolo congelado na versão 1; bibliotecas oficiais para Node.js, Swift e Kotlin). O app "disca" a chave pública do servidor |
| Caminho | Conexão **direta** entre os aparelhos sempre que a rede deixa; **relé público** só apresenta os dois lados e serve de reserva |
| O que o relé vê | IPs e volume de tráfego. **Não lê conteúdo**: a conexão é cifrada de ponta a ponta entre as duas chaves |
| Quem entra | Só chaves de aparelho que estão na lista do servidor. Fora da lista, a conexão é recusada antes de chegar ao Citadel |
| Sem domínio | No aparelho, o servidor aparece como `localhost`: o navegador embutido já trata como seguro, e quem autentica é a chave |
| Voz | Primeiro pelo caminho TCP do LiveKit dentro do túnel (o mesmo que já funciona no modo dev, ADR-037); UDP por datagramas como melhoria, **a medir** |

Limites conhecidos (pesquisa + opinião do Gemini):

| Limite | Efeito | Saída |
|---|---|---|
| O relé público tem limite de banda, que pode mudar sem aviso | voz pior quando a conexão não fecha direta (comum no 4G) | relé próprio na VPS, quando houver: mesmo app, mesmos convites |
| Em conexão direta os aparelhos veem o IP público um do outro | os membros veem o IP **compartilhado** da operadora (CGNAT), não um IP fixo da casa | relé próprio na VPS esconde |
| Regra "zero SaaS no runtime" | o relé público é um terceiro, embora cego | exceção **temporária**; desligar a porta volta ao modo "só em casa" |

O Chefe deixou a escolha da porta com o Claude (15/11). Alternativas descartadas agora: Tor (voz com atraso de até 1 s) e esperar a VPS (ninguém de fora entra).

## 4. Convite único e seguro

| Regra | Motivo |
|---|---|
| Código = chave pública do servidor + token de registro de **uso único** | uma coisa só para o membro colar |
| Validade curta (horas) e queima na primeira tentativa | convite vazado depois não serve |
| O primeiro uso **amarra a chave do aparelho** ao convite | quem copiar o código depois não entra |
| Aparelho extra do mesmo membro exige **aprovação do ADM Master** | conta roubada não ganha aparelho novo sozinha |
| O app mostra a impressão digital do servidor | o membro confere com o Chefe que está no servidor certo |
| Revogar = tirar a chave da lista | corta o aparelho na hora, sem reemitir nada para os outros |

## 5. Etapas

| # | Entrega | Precisa do servidor ligado? |
|---|---|---|
| R1 ✅ | Git e Go portáteis no disco do projeto; commit do estado atual; ADRs desta reestruturação | não |
| R2 | Porta pela chave: um módulo só, usado no app e no servidor. Teste entre dois processos no Windows com um servidor de mentira (latência, direto × relé) | não |
| R3 | Atalhos do menu Iniciar e teclas do app (§6) | não |
| R4 | Instalador único: escolhe o disco, instala o motor Linux sem o Chefe abrir o Debian, restaura o backup | sim (é ele que liga) |
| R5 | Entrar em 3 passos no app: colar convite → criar conta → chave de recuperação guiada | sim |
| R6 | Funções liberadas (§7) | sim |
| R7 | Programa único `citadel` em Go no lugar do `citadel.sh` e da CLI | sim (para testar) |
| R8 | VPS: relé próprio. Celular | depende do Chefe |

O motor do servidor continua sendo Linux (`/srv/citadel`): o alvo final é Debian nativo (Fase 2.5), e não existe servidor Matrix confiável nativo de Windows. O Chefe adiou o Debian em 15/11; R1 a R3 não dependem dele.

## 6. Atalhos

| Onde | Atalho |
|---|---|
| Menu Iniciar | **Citadel** (abrir) · **Ligar** · **Desligar** · **Estado** · **Convidar** (gera o código) · **Aprovar aparelho** · **Backup** |
| App (teclas globais, configuráveis) | mudo · surdo · apertar para falar |

## 7. Funções liberadas

Interpretação do pedido (o Chefe confirma ou corrige):

| Função | Proposta |
|---|---|
| Arquivos grandes | limite configurável; sugestão 1 GB por arquivo |
| Tela compartilhada | 1080p a 60 quadros, com som do PC |
| Emojis e figurinhas | pacotes próprios do servidor |
| Limites pagos | nenhum: tudo que o servidor aguenta está liberado para todos |

## 8. Time de IAs (pedido do Chefe em 15/11)

| IA | Papel | Como |
|---|---|---|
| Claude Code | único implementador | — |
| Gemini | auxiliar e complemento | consultado pela CLI instalada, de uma pasta vazia, só com descrição neutra |
| ChatGPT | ajuda temporária na criação e no refino | sem integração; nada no projeto depende dele. O Claude prepara o texto neutro e o Chefe cola |

Vale a regra de sempre: nenhuma IA recebe `.env`, senhas, tokens, chaves, domínio, IPs ou dados pessoais.

Opinião do Gemini sobre esta proposta (15/11):

| Ponto | Decisão |
|---|---|
| Convite com validade curta, uso único, impressão digital e aprovação de aparelho novo | aceito (§4) |
| Voz por relé público degrada; a saída definitiva é a VPS | aceito (§3, R8) |
| Túnel TCP atrapalha a voz; preferir UDP | aceito como melhoria a medir (§3) |
| Trocar o Synapse por Conduit ou Dendrite para ficar mais leve | recusado por agora: o núcleo está validado, e o Dendrite não atende o que as chamadas exigem |

## 9. O que não muda

E2EE obrigatório · federação desligada · anonimato do operador · imagens com tag + digest · ADM Master único e política (A) · tudo do servidor em `/srv/citadel`.
