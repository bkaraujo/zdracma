# infrastructure/ui/shell

**API pública.** `ui/shell.zig`: `Application`, `Background`, `Shell` e o que ele tem de cada tela, e os namespaces `actions`, `book`, `copy`, `home` e `runner`. Os arquivos da pasta são privados (regra `layer`; o build também não os mostra a quem é de fora).

**Papel.** Liga tudo: `app.zig` (a `Application`: UI, livro, estado das telas, espelho da facade, eventos → quadro), `book.zig` (o livro: local em disco, snapshot + diário; ou o escolhido, sobre `application/ledger/store.zig` no banco ou no servidor), `actions.zig` (mudanças que as telas pedem, entregues ao `ledger.ChangeUseCase` de `application/`, que decide e grava pelo `Book.port()`; a tela só mostra a recusa), `shell.zig` (menu lateral e moldura), `home.zig`, `input.zig`, `notices.zig`, `sample.zig`, `runner.zig`, `background.zig`, `copy.zig`.

Numa janela baixa, as telas do menu rolam (`nav.begin`/`end`) entre a marca e o tema, que ficam à vista.

**Fontes e scroll** (pedido do dono, 28/12/2026). A fonte vira escala da `Ui` (`themes.scaled`): `Application.pass` abre o quadro na escala das telas (diálogos e avisos também) e `Shell.side` descreve a barra lateral na dela (`side_scale`). Ctrl + roda não entra na fila: `Application.resize` muda a fonte do que está sob o ponteiro, e `Preferences.settle` a grava 500 ms depois da última mudança (`onWake`), ou ao fechar. O fator do scroll multiplica a roda em `input.zig` (`Carry.factor`).

**Preferências na conta** (pedido do dono, 30/12/2026). `account.zig` (`Account.follow`, no começo de cada passagem): ao entrar lê as da conta pela fila de leitura e as põe em uso (`Preferences.take`), menos as que o usuário mudou enquanto elas vinham (`chosen`); depois manda só o que mudou (`unsent`), uma gravação por vez, na fila `write`. Ao sair, nada passa para quem entrar depois.

**Restrições.** Da `platform` só importa o contrato (`platform/app.zig`, `platform/event.zig`), nunca `platform/<so>/`; não importa `http/server`. Tela burra: `actions` entrega ao caso de uso e a tela só mostra a recusa.

**Textos.** Nenhum texto visível no código (regra do dono, 25/12/2026): vem de `resources/*.properties` por `domain/shared/messages.zig`, chaves `shell.*`. O cliente web usa as mesmas. Também o livro de exemplo (`shell.sample.*`).

**Gravação recusada pelo banco ou pelo servidor.** `Book.write` devolve a recusa; a tela a mostra (linha do formulário, ou aviso fora dele) e não fecha nem diz que gravou. Os textos do quadro apontam para a réplica: a que foi relida espera em `Book.pending` e só entra no início do quadro seguinte (`renew`, chamado por `Application.describe`). Nunca troque a réplica no meio do quadro. `Book.stamp` diz qual leitura do livro é e a sua `version`: é a chave do que a tela guarda calculado, nunca o endereço do livro. `Book.said` conta os avisos: `say` só avisa, sem mudar a `version`, para um aviso não refazer nem pedir de novo os relatórios.

**Quadro só quando muda.** Movimento do ponteiro que não muda nada (`uis.stirs`) fica na fila e não pede quadro (`Application.onEvent`): descrever a tela custa milissegundos e o mouse manda mais de 100 movimentos por segundo. Depois de um quadro com ação ou resposta (`settled` falso), o primeiro movimento ainda desenha. O que muda sem evento pede o quadro por `onWake` ou `woken`, nunca conta com o mouse.

**Hoje.** `Application.today` segue o `time.calendar` de `commons` a cada quadro, e `onWake` pede um quadro na virada do dia (a espera das plataformas é de no máximo 1 minuto, para acertar também depois de o aparelho dormir). O período da barra não muda sozinho. Windows e Android ainda não têm janela; lá, sem `TZ`, o fuso seria UTC (observado).

**Encaixe na arquitetura.** Cola do adaptador de entrada: `ui/run.zig` cria a `Application` e a entrega à plataforma.

**Sessão (standalone e client com servidor).** Com `Application.gate`, a janela é da `Gate` até um livro abrir (sem shell); aberto, o shell começa em Início, a marca mostra `Livro <nome> · <primeiro nome>` e leva a Escolher livro, e o pé do menu ganha Livro e membros depois de Conflitos, e a linha do tema ganha o ícone de Sair depois do de Configuração (`Shell.signed`, `Shell.asked`); Configuração e Sair são só ícones (decisão do dono, 29/12/2026). Sem `gate` o menu é o de sempre.

**Chamadas que esperam (rede e banco).** Decisão do dono (24/12/2026): no `client` e no `standalone` elas saem da thread
da janela, para ela não travar. `runner.zig` é uma fila em ordem sobre um `ThreadPool` de **uma** thread: um job faz a
chamada em `work` (outra thread) e entrega a resposta em `land` (thread da janela, no `drain` do início do quadro);
`background.zig` cria as threads e o `eventfd` que acorda o laço (`App.woken`).

Desde a fase 4 são três filas (`runner.Queues`), para o que espera em uma não segurar as outras:

| Fila | O que faz |
|---|---|
| `write` | o que muda: entrar e sair, membros, gravações do livro, diário local, Administração |
| `read` | as listas de Escolher livro e Livro e membros, a abertura de um livro, os relatórios das telas e, no `client`, a saúde da Administração |
| `local` | o que é só deste aparelho: a leitura do arquivo a importar |

A fila `read` só existe quando há quem leia por conexão própria (`run.Facades.reading`): no `client`, um segundo cliente
HTTP, com o token e as versões do primeiro (`Remote.of`, `RemoteLedgerStore.of`, com trava atômica); no `standalone`,
uma segunda sessão do mesmo papel (`PostgresAccessDirectory.twin`, aberta e fechada junto com a primeira, sob
`guard`). Sem ela, as leituras seguem na fila de `write`. A Administração do `standalone` fica em `write`: o modo que ela
guarda é lido e escrito pela mesma facade. Uma fila a mais precisa de conexão ou estado só dela.

Resposta velha é descartada: cada pergunta (`Ask`) tem um número que não se repete, e a leitura de um livro que já não
é o escolhido é fechada ao chegar. O livro só é aberto ou fechado sem gravação a caminho.

**F5** (pedido do dono, 30/12/2026). `Application.reload`, no fim da passagem, relê o que a janela mostra: `Gate.reload` (listas), `Administration.asked` ou `Book.reload`. Este vai na fila `write` como uma mudança sem conteúdo (`Change.reload`): enquanto não chega, gravar é recusado (`ledger.write.busy`), porque o armazenamento já teria a versão nova e a mudança seria decidida no livro velho. A troca da réplica muda o `stamp`, e os relatórios são pedidos de novo. No livro do aparelho não há o que reler: só o aviso. No client, `AccessFacade.reload_fn` pergunta antes ao servidor, na fila de leitura (`reloading`); recusado pela pausa, nada é relido e o aviso diz quanto falta.

Essas threads ficam paradas enquanto esperam (exceção aceita à regra de esperar IO no `Reactor`).

- Sem runner (testes antigos, plataforma sem `eventfd`) tudo é feito na hora, como antes.
- Desde a fase 3, vão pelo runner também: o diário do livro do aparelho (a mudança só aparece quando está no disco; recusada
  pelo disco, `ledger.write.disk`), a leitura do arquivo a importar (com a senha do PDF zerada) e a primeira `claim` do
  `Gate` (`Gate.unasked` + `probe`), para a janela abrir sem esperar o servidor.
- `Ask` (no `runner.zig`) é uma pergunta a uma facade e a sua resposta; o pedido é copiado (`copy.zig`) e a senha é
  zerada no fim. Nada do job aponta para a arena do quadro.
- `Book.write` com runner: a mudança é feita numa cópia da réplica, que só toma o lugar quando o armazenamento guarda; até
  lá a tela mostra o que está guardado, outra mudança é recusada (`ledger.write.busy`) e o aviso de feito só sai depois.
  Quem tem diálogo espera a resposta com `screens/wait.zig`; recusa que ninguém espera vira aviso.
- Muitas mudanças de uma vez (o exemplo) vão num rascunho (`Book.draft`) e seguem como uma só.
- O livro não é fechado com mudança a caminho; o livro escolhido é lido pelo runner e a janela fica em Escolher livro.
- Teste com runner sem pool: `step` faz o próximo job (`src/test/infrastructure/ui/deferred_test.zig`).
- Fora do runner ficam (observado): o `signOut` ao fechar; a trava do banco que o `standalone` pega e migra antes de abrir
  a interface; e a leitura do livro do aparelho ao abrir.
