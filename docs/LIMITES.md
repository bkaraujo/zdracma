# Limites de negócio

Cada limite é declarado uma vez no domínio (`domain/shared/limit.zig`, `Limit.of`), e o código valida com essa declaração.
O build (`build/rules/limits.zig`) falha se esta tabela e o código divergirem. `-` é sem limite daquele lado.

| Limite | Mínimo | Máximo |
|---|---|---|
| `access.ledger.name` | - | 60 |
| `access.name` | - | 80 |
| `access.password` | 8 | - |
| `account.depth` | - | 2 |
| `account.name` | 2 | 60 |
| `budget.year` | 1900 | 9999 |
| `project.item.description` | 2 | 80 |
| `project.name` | - | 60 |
| `rule.prefix` | 3 | 80 |
| `session.reload_pause` | 1 | 60 |
| `transaction.description` | - | 80 |
| `transaction.installments` | 2 | 999 |
| `transaction.legs` | 2 | 10000 |
| `transaction.memo` | 2 | 80 |
| `transaction.note` | - | 500 |
