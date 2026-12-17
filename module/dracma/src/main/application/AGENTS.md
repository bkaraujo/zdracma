# application

Camada de aplicação (hexagonal), entre as telas e o `domain`. Só pode importar `commons` e `domain`; não conhece `infrastructure`, HTTP nem persistência concreta (regra `layer` do `build.conf`).

```
UI → Facade (composição) → UseCase (orquestração) → BusinessService (invariantes) → DomainObject
```

- **Facade** (porta de entrada, em `infrastructure/ui/screens/facade/`, fora desta camada; ver o `AGENTS.md` de lá): uma por tela, com todos os métodos que a tela usa. Só compõe casos de uso; regra de negócio não mora aqui. Em Zig é um struct `{ context, fn... }` (o `interface` do Java), como o `Channel` do logger. As implementações locais ficam em `facade/local/`.
- **UseCase** (`usecases/`): um arquivo por bounded context do `domain` (`ledger_use_case.zig`, `projects_use_case.zig`, ...). Cada caso é uma transação e fala com as portas de saída.
- **Porta de saída** (`ports/`, `*_store.zig`...): interface do que o caso precisa de fora (arquivo, banco, serviço). O adaptador vive em `infrastructure/`.
- **BusinessService** e **DomainObject**: o `domain/`.

## Modos

A tela só enxerga a facade; quem monta a aplicação escolhe a implementação:

- `standalone`: `Local*Facade`, que chama os casos de uso direto (raiz de composição em `src/main/standalone.zig`: abre o pool, monta repositório → caso de uso → facade e a entrega a `ui/run.zig: runWith`).
- `client`: facade que fala HTTP com a API externa (futuro `infrastructure/http/client/`, ainda inexistente; hoje o `client` roda a interface sobre o livro local).
- `server`: o endpoint HTTP (`infrastructure/http/server/`) chama os casos de uso (não importa `ui`, onde ficam as `Local*Facade`).

## Estrutura

```
application/
├── usecases/          <contexto>_use_case.zig
└── ports/             <coisa>_store.zig
```

Testes com adaptador em memória em `src/test/application/`.

Hoje:

- Configuração: `settings_facade`, `preferences_use_case`, `settings_store`.
- Plano de contas: `chart_facade`, `ledger_use_case.zig` (`loadChart`, `chart`, `create`, `change`, `freeze`, `remove`), porta `ports/chart_repository.zig` (`load`, `save`, `remove`, `uses`). O caso de uso aplica as regras do domínio (`chart_edit`, `removal`) sobre o plano carregado e só então grava; devolve `?Refusal` para recusa e deixa o erro de armazenamento subir. Adaptador: `infrastructure/persistence/postgres_chart_repository.zig`. Detalhes e pendências (HTTP, saldos, transação) em `infrastructure/ui/screens/facade/AGENTS.md`.
