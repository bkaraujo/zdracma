# infrastructure/persistence

Adaptadores de saída que guardam dados. Dois mundos:

- Diário local de eventos do app (`journal`, `record`, `snapshot`, `codec`, `settings_file`).
- Banco PostgreSQL do dracma Java (somente o Plano de contas hoje), sobre o repositório genérico de `commons/persistence/repository/` (ver o `AGENTS.md` de `commons/persistence`).

## Plano de contas no banco (`public.account`)

| Arquivo | Papel |
|---|---|
| `ledger_table.zig`, `account_table.zig` | Constantes de tabela e colunas (o SQL nunca escreve um nome). `account_table.uses` lista o que aponta para uma conta (`transaction_split`, `budget_item`, `category_rule`, `project_item`). `ledger_table.current` é o ledger único do Java (`0000…0000`). |
| `account_row_mapper.zig` | `Mapping` do repositório genérico: `table` (imutáveis no update: ledger, sequência, `flg_opening_equity`, criação), `map` (linha → `Account`, `numeric` como `5` ou `5.0`), `values` (todas as colunas em texto; os tempos são o `now` do servidor). |
| `chart_assembler.zig` | Contas → `Chart`: as 5 sem pai são as raízes, uma de cada tipo. |
| `account_usage.zig` | Quantas linhas das outras tabelas apontam para a conta. |
| `postgres_chart_repository.zig` | Adaptador da porta `application/ports/chart_repository.zig` (`load`, `save`, `remove`, `uses`) sobre o pool. Cada operação pega uma conexão do pool; sem transação. Precisa de servidor: `// coverage: off`. |

Regras: o repositório lê só o ledger corrente, ordenado por `num_sequence`; a senha vem de `DRACMA_DB_PASSWORD`, nunca de arquivo; logs só com contagens (os dados são reais). Esta camada pode importar `commons/persistence`; `application` e `domain` não.
