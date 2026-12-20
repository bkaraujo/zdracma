# infrastructure

**Papel.** Adaptadores da arquitetura hexagonal: entrada (`ui/`, `http/server/`) e saída (`persistence/`, `importing/`, `http/client/`), mais `config/`.

**Modo client (`http/client/`).** `remote.zig` (o servidor por um `Transport`: o cliente HTTP do `commons`, HTTP/2 com fallback para 1.1; nos testes, as próprias rotas), `remote_access_facade.zig` (a `AccessFacade` das telas de acesso pelas rotas de acesso: o caso de uso roda no servidor, a tela mostra a recusa dele; servidor inalcançável → `server.unreachable`, que Entrar mostra como "Servidor fora do ar") e `remote_ledger_store.zig` (a `LedgerStore` pelas rotas do livro, com a versão: 409 → `error.Changed`, o livro é lido de novo e o aviso diz). Montado por `src/main/client_mode.zig` a partir de `dracma.client.api` (`http://host:porta`; o TLS é do proxy reverso). Sem `api`, o client segue com o livro do dispositivo.

**Restrições.** Importa `application`, `domain` e `commons`. `ui` e `http/server` não se importam; `persistence` não importa `ui`; `gfx` isola `toolkit`/`widgets`/`platform`. Regras exatas: `layer` em `build.conf`.

**Encaixe na arquitetura.** Implementa as portas de `application/ports` e chama os casos de uso. `application` e `domain` nunca importam esta camada: a ligação é feita na raiz de composição (`main.zig`, `standalone.zig`).
