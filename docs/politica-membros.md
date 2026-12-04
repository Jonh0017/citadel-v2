# Citadel — política para membros

> Rascunho para o Chefe revisar e enviar a cada convidado **antes** do cadastro. Transparência é regra do projeto.

## O que é

Um espaço de conversa privado (texto, voz e tela), que roda num computador do próprio grupo. Não existe empresa no meio: ninguém de fora pode ler, vender, bloquear ou desligar.

## Como você entra

1. Recebe do ADM Master um **link de convite** só seu: vale para **um** cadastro e expira em poucos dias.
2. Abre o link no navegador: a tela de cadastro já vem com o convite. Escolhe um **apelido** e uma senha forte. Não precisa de VPN nem de instalar nada antes. (A interface é parecida com a do Discord: servidores à esquerda, canais de texto e de voz.)
3. Guarda a **chave de recuperação** num lugar seguro (sem ela, perder o celular = perder o histórico).
4. No **PC (Windows)**: o **app Citadel para PC** que o ADM Master entrega (um `.zip` com o código SHA-256 para conferir; siga o `LEIA-ME.txt` de dentro). No **celular**: instale pelo navegador (Android: ⋮ → Instalar app; iPhone: Compartilhar → Adicionar à Tela de Início) ou use o app Element X. Pelo navegador, use um perfil **sem sincronizar** com sua conta Google/Microsoft, para o histórico e a senha do Citadel não irem para lá.

## O que é protegido

- **Mensagens, arquivos e chamadas são cifrados de ponta a ponta.** O servidor guarda só texto embaralhado; nem quem administra o servidor consegue ler salas em que não está.
- A conexão até o servidor é cifrada (HTTPS) até dentro do próprio servidor. O intermediário que repassa o tráfego (um servidor alugado, que esconde o endereço de onde o Citadel roda) não consegue abri-la.
- Não há notificação por Google/Apple por enquanto (elas vazariam quando e com quem você conversa). No Android, notificações próprias virão numa próxima fase; no iPhone, só com o app aberto.

## O que o ADM Master vê (política A)

- O ADM Master é **membro de todos os canais** do grupo, então lê tudo que é escrito nos canais.
- **Mensagens diretas (DMs) entre membros continuam privadas**: ele não participa delas e não consegue lê-las.
- ADMs escolhidos pelo Chefe moderam (convidar, remover), mas não têm acesso administrativo ao servidor.

## O que o servidor sabe sobre você (metadados)

Mesmo com tudo cifrado, o servidor precisa saber: sua conta, em quais salas você está, quando você envia algo e o **IP da sua internet** (para listar suas sessões e frear quem tenta adivinhar senhas). Para reduzir isso: IPs são guardados no máximo **1 dia**, logs de acesso ficam desligados e o histórico terá retenção limitada (prazo a definir na Fase 1). O servidor alugado que repassa o tráfego também vê o seu IP e quando você está conectado, mas não o conteúdo.

## Limites honestos

- O servidor fica no Brasil e o ADM Master está sujeito à lei brasileira. Uma ordem judicial pode obrigá-lo a entregar o que o servidor guarda — que são, basicamente, os **metadados** acima, já que o conteúdo é cifrado.
- A segurança do seu lado depende de você: senha forte e só sua, bloqueio de tela no celular, verificar novos dispositivos.
- **Use um apelido.** Ninguém precisa do seu nome real aqui. Os **nomes das suas sessões** (ex.: "Element X no Samsung…") aparecem para os outros membros — renomeie para algo neutro em Configurações → Sessões.

## Regras

- Proibido conteúdo ilegal. O projeto protege contra intermediários, não coloca ninguém acima da lei.
- Não repasse o seu link de convite: ele é de uma pessoa só (quem usar primeiro fica com a conta).
- Perdeu um aparelho? Encerre a sessão dele de outro aparelho (Configurações → Sessões), troque a senha e avise o ADM Master.
