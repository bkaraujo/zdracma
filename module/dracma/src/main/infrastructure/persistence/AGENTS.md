# infrastructure/persistence

Adaptadores de saída que guardam dados. Três mundos:

- Diário local de eventos do app (`journal`, `record`, `snapshot`, `codec`, `settings_file`).
- Banco PostgreSQL do dracma Java (Plano de contas e lançamentos hoje), sobre o repositório genérico de `commons/persistence/repository/` (ver o `AGENTS.md` de `commons/persistence`).
- Banco próprio do `dracma`, multiusuário, nos esquemas `app` (usuários e personalização) e `finance` (livros e dados financeiros, isolados por livro com RLS), com migrações próprias e a trava de uso: `schema/` (ver o `AGENTS.md` de lá). Os repositórios das telas passam para ele nas próximas etapas.

## Acesso no banco próprio (`app`, `finance`)

| Arquivo | Papel |
|---|---|
| `access_rows.zig` | SQL do contexto de acesso (as funções de `finance` e `V003__access.sql`), linhas em texto → tipos de `domain/access`, e SQLSTATE → erro da porta (`P0002` NotFound, `23505`/`42710` AlreadyExists, `42501` Denied). |
| `postgres_access_directory.zig` | Adaptador de `ports/access_directory.zig`. A sessão é uma conexão aberta com o login e a senha do próprio usuário (o RLS vê quem é); senha recusada (`28P01`) ou papel sem linha em `app.app_user` = entrar recusado. Criar usuário é a única coisa feita como dono, numa conexão aberta e fechada para isso (`schema/provisioning.zig`). Renomear: dono ou editor. Precisa de servidor: `// coverage: off`; testado em `src/test/database.zig`. |

Os dados das telas (plano, lançamentos) ainda leem o `public` do Java pelo pool do dono; passam para o livro escolhido na etapa 3.

## Plano de contas no banco (`public.account`)

| Arquivo | Papel |
|---|---|
| `ledger_table.zig`, `account_table.zig` | Constantes de tabela e colunas (o SQL nunca escreve um nome). `account_table.uses` lista o que aponta para uma conta (`transaction_split`, `budget_item`, `category_rule`, `project_item`). `ledger_table.current` é o ledger único do Java (`0000…0000`). |
| `account_row_mapper.zig` | `Mapping` do repositório genérico: `table` (imutáveis no update: ledger, sequência, `flg_opening_equity`, criação), `map` (linha → `Account`, `numeric` como `5` ou `5.0`), `values` (todas as colunas em texto; os tempos são o `now` do servidor). |
| `chart_assembler.zig` | Contas → `Chart`: as 5 sem pai são as raízes, uma de cada tipo. |
| `account_usage.zig` | Quantas linhas das outras tabelas apontam para a conta. |
| `postgres_chart_repository.zig` | Adaptador da porta `application/ports/chart_repository.zig` (`load`, `save`, `remove`, `uses`) sobre o pool. Cada operação pega uma conexão do pool; sem transação. Precisa de servidor: `// coverage: off`. |

Regras: o repositório lê só o ledger corrente, ordenado por `num_sequence`; a senha vem de `DRACMA_DB_PASSWORD`, nunca de arquivo; logs só com contagens (os dados são reais). Esta camada pode importar `commons/persistence`; `application` e `domain` não.

## Lançamentos no banco (`public.transaction`, `public.transaction_split`)

| Arquivo | Papel |
|---|---|
| `transaction_table.zig` | Constantes das duas tabelas (`Split` para as pernas); `ledger_table.closed` é `dat_closed_until`. |
| `cell_text.zig` | Texto do servidor ↔ domínio: `date` (`2026-12-17`), `numeric(12, 2)` em centavos (`-12.30`), inteiro de `numeric`. |
| `transaction_row_mapper.zig` | `Mapping` do cabeçalho: linha → `Transaction` sem pernas (imutável no update: criação). |
| `split_row_mapper.zig` | `Mapping` da perna (`Split = { transaction, position, leg }`): `dec_amount` com sinal (positivo entra) ↔ `direction` + valor positivo; `flg_reversal` 0/1/2 ↔ `LegKind`; `cod_item` ↔ `item`. |
| `transaction_assembler.zig` | Cabeçalhos + pernas → `Transactions` (ordem de escrita = ordem de criação); realizado quando todas as pernas são. Perna sem cabeçalho é `BadRow`. `splitsOf` faz o caminho de volta. |
| `postgres_transaction_repository.zig` | Adaptador da porta `application/ports/transaction_repository.zig` (`load`, `closed`, `save`, `remove`). Lê os lançamentos com alguma perna em conta do ledger corrente. `save` é uma transação do banco (`begin`; upsert do cabeçalho; apaga e reinsere as pernas; `commit`, ou `rollback` no erro): a criação das pernas vira `now`. `remove` apaga o cabeçalho (pernas em cascata). `// coverage: off`. |
