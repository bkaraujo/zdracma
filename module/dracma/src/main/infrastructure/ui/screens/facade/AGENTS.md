# infrastructure/ui/screens/facade

Facades das telas (porta de entrada da `application`) e o espelho que a tela lê. A tela só enxerga estes tipos; quem monta a aplicação (`standalone.zig`, depois o `client`) escolhe a implementação.

| Arquivo | Papel |
|---|---|
| `chart_facade.zig` | Porta do Plano de contas: `list`, `create`, `change`, `freeze`, `remove`. Struct `{ context, fn... }`. Escrita devolve `?Refusal` (regra do domínio recusou) ou erro (armazenamento). `Entry = ChartEntry` do caso de uso; `Spec = chart_edit.CreateSpec`. |
| `local/local_chart_facade.zig` | Implementação sem HTTP: **a cada chamada recarrega o plano** (`loadChart`) e chama o `LedgerUseCase`. Usada em `standalone`; o `server` não a usa (não importa `ui`, regra `layer`): chama o caso de uso direto. |
| `mirror.zig` | `Mirror`: cópia do plano da facade num `domain/ledger/chart.zig` `Chart` que a tela lê. Só viajam id, pai, nome, tipo e inativo. Escritas passam pela facade e marcam `stale`; o próximo frame lista de novo. Erro de armazenamento vira `Refusal.rule("storage.unavailable")`. |
| `settings_facade.zig`, `local/local_settings_facade.zig` | Configuração (mesmo padrão). |

## Regras (aprendidas)

- A cópia só é trocada no início de `Chart.build` (`source.sync`). **Nunca sincronize em `overlays`**: os textos do frame apontam para os nomes da cópia; trocar no meio do quadro desenha memória liberada (crash).
- `Context.chart()` devolve `shown` (a cópia) só dentro da tela do Plano de contas (`chart.zig: through`); as demais telas continuam no `Book`. Ids da facade e do `Book` são diferentes: nunca misture.
- Com cópia, a tela não mostra saldos (`—`) nem totais: os lançamentos do banco ainda não chegam ao domínio.
- Ao mudar uma conta, `LedgerUseCase.change` mantém `closing_day`/`due_day` que o formulário não envia.

## Estado e o que falta (Plano de contas)

Feito: leitura e escrita (criar, editar, congelar, excluir) em `standalone` sobre `public.account` (`application/usecases/ledger_use_case.zig` → porta `ports/chart_repository.zig` → `infrastructure/persistence/postgres_chart_repository.zig`). Excluir recusa (`account.in_use`) se algo aponta para a conta ou subcontas (lançamentos, orçamento, regras, itens); mover lançamentos (`rebase`) não existe no modo banco.

Falta:
1. **HTTP `server`**: rotas (`GET /api/chart`, `POST` criar/alterar/congelar, `DELETE`) em `infrastructure/http/server/` chamando o **caso de uso** (o `server` não importa `ui`), com JSON de `commons/lang/json`.
2. **HTTP `client`**: `HttpChartFacade` em `infrastructure/http/client/` (mesma porta `ChartFacade`) e `run.zig: runWith` recebendo-a, como `standalone.zig` faz com a local.
3. Transação: `remove` apaga as contas uma a uma, da mais funda para cima (um erro no meio deixa a árvore consistente, mas parcial). A porta ainda não tem transação.
4. Saldos e totais no modo banco (ler `transaction_split`).
5. Facades das demais telas (hoje só Plano de contas e Configuração).

## Testes

- `src/test/application/chart_facade_test.zig` (escritas e recusas), `memory_charts.zig` (repositório em memória com `fail`, `used`, contadores `saved`/`removed`), `src/test/infrastructure/ui/chart_mirror_test.zig` (a tela sobre a facade) e `src/test/infrastructure/persistence/chart_rows_test.zig` (mapeamento e SQL). A parte que precisa de servidor (`PostgresChartRepository`) é `// coverage: off`.
- Execução real: exportar `DRACMA_DB_PASSWORD` e `dracma standalone` (config em `application.yaml`, banco `dracma` em localhost). Os dados são reais: não imprimir nomes nem valores nos logs.
