# infrastructure/ui/shell

**Papel.** Liga tudo: `app.zig` (a `Application`: UI, livro, estado das telas, espelho da facade, eventos → quadro), `book.zig` (o livro: local em disco, snapshot + diário; ou o escolhido, sobre `ports/ledger_store.zig` no banco ou no servidor), `actions.zig` (mudanças que as telas pedem, entregues ao `ChangeUseCase` de `application/usecases/`, que decide e grava pelo `Book.port()`; a tela só mostra a recusa), `shell.zig` (menu lateral e moldura), `home.zig`, `input.zig`, `notices.zig`, `sample.zig`.

**Restrições.** Da `platform` só importa o contrato (`platform/app.zig`, `platform/event.zig`), nunca `platform/<so>/`; não importa `http/server`. Tela burra: `actions` entrega ao caso de uso e a tela só mostra a recusa. O Plano de contas via facade passa pelo `Mirror`, nunca pelo `Book`.

**Encaixe na arquitetura.** Cola do adaptador de entrada: `ui/run.zig` cria a `Application` e a entrega à plataforma.

**Sessão (standalone e client com servidor).** Com `Application.gate`, a janela é da `Gate` até um livro abrir (sem shell); aberto, o shell começa em Início, a marca mostra `Livro <nome> · <primeiro nome>` e leva a Escolher livro, e o pé do menu ganha Livro e membros antes de Configuração e Sair depois dela (`Shell.signed`, `Shell.asked`). Sem `gate` o menu é o de sempre.
