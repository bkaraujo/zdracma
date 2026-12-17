# application

Camada de aplicação (hexagonal), entre as telas e o `domain`. Só pode importar `commons` e `domain`; não conhece `infrastructure`, HTTP nem persistência concreta (regra `layer` do `build.conf`).

```
UI → Facade (composição) → UseCase (orquestração) → BusinessService (invariantes) → DomainObject
```

- **Facade** (porta de entrada, `facade/`): uma por tela, com todos os métodos que a tela usa. Só compõe casos de uso; regra de negócio não mora aqui. Em Zig é um struct `{ context, fn... }` (o `interface` do Java), como o `Channel` do logger. As implementações locais ficam em `facade/local/`.
- **UseCase** (`usecases/`): um arquivo por bounded context do `domain` (`ledger_use_case.zig`, `projects_use_case.zig`, ...). Cada caso é uma transação e fala com as portas de saída.
- **Porta de saída** (`ports/`, `*_store.zig`...): interface do que o caso precisa de fora (arquivo, banco, serviço). O adaptador vive em `infrastructure/`.
- **BusinessService** e **DomainObject**: o `domain/`.

## Modos

A tela só enxerga a facade; quem monta a aplicação escolhe a implementação:

- `standalone`: `Local*Facade`, que chama os casos de uso direto.
- `client`: facade que fala HTTP com a API externa (fica em `infrastructure/http/client/`, que conhece o protocolo).
- `server`: o endpoint HTTP (`infrastructure/http/server/`) chama a `Local*Facade`.

## Estrutura

```
application/
├── facade/            <tela>_facade.zig (porta) e local/local_<tela>_facade.zig
├── usecases/          <contexto>_use_case.zig
└── ports/             <coisa>_store.zig
```

Testes com adaptador em memória em `src/test/application/`.

Hoje: Configuração (`settings_facade`, `preferences_use_case`, `settings_store`).
