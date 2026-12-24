# commons::persistence::pooling — pool de conexões do PostgreSQL

`pg_driver.zig`: `Pool = ObjectPool(pg.Connection)` (ver `concurrency/AGENTS.md`) e a `Factory` que abre, fecha e valida
conexões (`valid` = ociosa e responde o `ping`, um `select 1` que espera no máximo o prazo de conexão, `connect_ms`).

`sound`, conferido a cada `release` sem falar com o servidor: conexão quebrada ou ainda em transação é fechada, nunca
devolvida, mesmo com `validate_on_acquire` desligado. Banco fora: um `warn` com o erro na primeira conexão que não abre e um
`info` quando volta a abrir (`Source.failing`), não um por tentativa.

Servidor sem vaga para mais uma conexão (SQLSTATE `53300`: do servidor, do banco ou do papel): `Source.crowded` diz isso ao
pool, e quem pediu espera uma das conexões do próprio pool voltar (tentando abrir de novo a cada 250 ms), até
`acquire_timeout_ms`, em vez de falhar. Sem nenhuma aberta no pool, falha na hora.

```zig
var source = pg_driver.Source{ .gpa = gpa, .io = io, .options = .{ .database = "d", .user = "u", .password = "p" } };
var pool = try pg_driver.Pool.init(gpa, io, "main", pg_driver.factory(&source), Settings.fromEnvironment("main"));
defer pool.deinit();
const lease = try pool.acquire();
defer pool.release(lease);
const conn = lease.object;
```

Nenhuma conexão espera o servidor para sempre (prazos em `../AGENTS.md`): um banco que some sem fechar a conexão não prende
as do pool, e o desligamento, que espera as emprestadas voltarem, termina.

`pg_driver.create`/`valid` são `// coverage: off`: precisam de um servidor vivo. O servidor cuida do pool com um
`Periodic` no seu reator (`module/dracma/src/main/infrastructure/http/server/run.zig`); o modo `standalone` não usa pool
(observado: a sessão é a conexão do próprio usuário).

## Teste de stress (regra do dono)

"O uso do pool de conexão com teste de stress é de absoluta importância." Toda mudança no pool (aqui ou em
`concurrency/object_pool.zig`) roda o teste de stress do pool em `module/dracma/src/test/database.zig` (muitos usuários,
poucas conexões, nenhum vendo o que é de outro, nenhuma conexão esquecida emprestada; `zig build test-database`, job
`database` do CI) além dos de `commons` (`pool_pg_test.zig`, `concurrency_object_pool_test.zig`, que também tem uma corrida
de stress). Prioridade: estabilidade, depois desempenho, por fim memória; atômicos otimistas no lugar de locks.
