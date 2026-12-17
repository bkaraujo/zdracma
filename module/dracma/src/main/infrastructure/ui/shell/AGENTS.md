# infrastructure/ui/shell

**Papel.** Liga tudo: `app.zig` (a `Application`: UI, livro, estado das telas, espelho da facade, eventos → quadro), `book.zig` (o livro local em disco: snapshot + diário), `actions.zig` (mudanças que as telas pedem, decididas pelo domínio e gravadas no livro), `shell.zig` (menu lateral e moldura), `home.zig`, `input.zig`, `notices.zig`, `sample.zig`.

**Restrições.** Da `platform` só importa o contrato (`platform/app.zig`, `platform/event.zig`), nunca `platform/<so>/`; não importa `http/server`. `Book` e `actions` são do mundo local; o Plano de contas via banco passa pelo `Mirror`, nunca pelo `Book`.

**Encaixe na arquitetura.** Cola do adaptador de entrada: `ui/run.zig` cria a `Application` e a entrega à plataforma.
