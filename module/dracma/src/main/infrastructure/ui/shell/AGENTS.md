# infrastructure/ui/shell

**Papel.** Liga tudo: `app.zig` (a `Application`: UI, livro, estado das telas, espelho da facade, eventos → quadro), `book.zig` (o livro: local em disco, snapshot + diário; ou o escolhido, sobre `ports/ledger_store.zig` no banco ou no servidor), `actions.zig` (mudanças que as telas pedem, entregues ao `ChangeUseCase` de `application/usecases/`, que decide e grava pelo `Book.port()`; a tela só mostra a recusa), `shell.zig` (menu lateral e moldura), `calendar.zig` (o dia do aparelho, no seu fuso), `home.zig`, `input.zig`, `notices.zig`, `sample.zig`.

Numa janela baixa, as telas do menu rolam (`nav.begin`/`end`) entre a marca e o tema, que ficam à vista.

**Restrições.** Da `platform` só importa o contrato (`platform/app.zig`, `platform/event.zig`), nunca `platform/<so>/`; não importa `http/server`. Tela burra: `actions` entrega ao caso de uso e a tela só mostra a recusa. O Plano de contas via facade passa pelo `Mirror`, nunca pelo `Book`.

**Gravação recusada pelo banco ou pelo servidor.** `Book.write` devolve a recusa; a tela a mostra (linha do formulário, ou aviso fora dele) e não fecha nem diz que gravou. Os textos do quadro apontam para a réplica: a que foi relida espera em `Book.pending` e só entra no início do quadro seguinte (`renew`, chamado por `Application.describe`). Nunca troque a réplica no meio do quadro. `Book.stamp` diz qual leitura do livro é e a sua `version`: é a chave do que a tela guarda calculado, nunca o endereço do livro.

**Hoje.** `Application.today` segue o `Calendar` a cada quadro, e `onWake` pede um quadro na virada do dia (a espera das plataformas é de no máximo 1 minuto, para acertar também depois de o aparelho dormir). O período da barra não muda sozinho. Windows e Android ainda não têm janela; lá, sem `TZ`, o fuso seria UTC (observado).

**Encaixe na arquitetura.** Cola do adaptador de entrada: `ui/run.zig` cria a `Application` e a entrega à plataforma.

**Sessão (standalone e client com servidor).** Com `Application.gate`, a janela é da `Gate` até um livro abrir (sem shell); aberto, o shell começa em Início, a marca mostra `Livro <nome> · <primeiro nome>` e leva a Escolher livro, e o pé do menu ganha Livro e membros antes de Configuração e Sair depois dela (`Shell.signed`, `Shell.asked`). Sem `gate` o menu é o de sempre.
