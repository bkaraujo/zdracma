# infrastructure

**Papel.** Adaptadores da arquitetura hexagonal: entrada (`ui/`, `http/server/`) e saída (`persistence/`, `importing/`, `http/client/`), mais `config/` e `health/`.

**Modo client (`http/client/`).** `remote.zig` (o servidor por um `Transport`: o cliente HTTP do `commons`, HTTP/2 com fallback para 1.1; nos testes, as próprias rotas), `remote_access_facade.zig` (a `AccessFacade` das telas de acesso pelas rotas de acesso: o caso de uso roda no servidor, a tela mostra a recusa dele; servidor inalcançável → `server.unreachable`, que Entrar mostra como "Servidor fora do ar") e `remote_ledger_store.zig` (a `LedgerStore` pelas rotas do livro, com a versão: 409 → `error.Changed`, o livro é lido de novo e a tela diz; 401 → `error.Expired`, a janela volta a Entrar; 423 → `error.Unclaimed`, o servidor está sem a trava do banco) e `remote_report_facade.zig` (a `ReportFacade`: os relatórios das telas pedidos às rotas de telas, já calculados). Montado por `src/main/client_mode.zig` a partir de `dracma.client.api` (`http://host:porta`; o TLS é do proxy reverso). Sem `api`, o client segue com o livro do dispositivo.

**Saúde (`health/`, `persistence/health_queries.zig`, `persistence/standalone_probe.zig`, `http/server/server_probe.zig`).** `process.zig` mede o processo (versão do `git describe` no build, início, tempo no ar, memória residente e os avisos recentes do log); a sonda do servidor junta pool, threads, conexões HTTP, minutos do medidor e sessões, e mede o banco numa conexão livre do pool sem esperar (nenhuma livre = "Não medido: pool cheio"); a do standalone, a conexão da sessão e a trava. `remote_admin_facade.zig` (`http/client/`) é a Administração do modo client pelas rotas `/admin`.

**Restrições.** Importa `application`, `domain` e `commons`. `ui` e `http/server` não se importam; `persistence` não importa `ui`; `gfx` isola `toolkit`/`widgets`/`platform`. Regras exatas: `layer` em `build.conf`.

**Encaixe na arquitetura.** Implementa as portas de `application/ports` e chama os casos de uso. `application` e `domain` nunca importam esta camada: a ligação é feita na raiz de composição (`main.zig`, `standalone.zig`).
