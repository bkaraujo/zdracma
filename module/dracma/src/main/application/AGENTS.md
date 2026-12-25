# application

Camada de aplicação (hexagonal), entre as telas e o `domain`. Só pode importar `commons` e `domain`; não conhece `infrastructure`, HTTP nem persistência concreta (regra `layer` do `build.conf`).

```
UI → Facade (composição) → UseCase (orquestração) → BusinessService (invariantes) → DomainObject
```

- **Facade** (porta de entrada, em `infrastructure/ui/screens/facade/`, ver o `AGENTS.md` de lá; as que o cliente HTTP também implementa, `access_facade.zig` e `admin_facade.zig`, são portas em `ports/`): uma por tela, com todos os métodos que a tela usa. Só compõe casos de uso; regra de negócio não mora aqui. Em Zig é um struct `{ context, fn... }` (o `interface` do Java), como o `Channel` do logger. As implementações locais ficam em `facade/local/`.
- **UseCase** (`usecases/`): um arquivo por bounded context do `domain` (`ledger_use_case.zig`, `projects_use_case.zig`, ...). Cada caso é uma transação e fala com as portas de saída.
- **Porta de saída** (`ports/`, `*_store.zig`...): interface do que o caso precisa de fora (arquivo, banco, serviço). O adaptador vive em `infrastructure/`.
- **BusinessService** e **DomainObject**: o `domain/`.

## Modos

A tela só enxerga a facade; quem monta a aplicação escolhe a implementação:

- `standalone`: `Local*Facade` e adaptadores locais, que chamam os casos de uso direto (raiz de composição em `src/main/standalone.zig`: pega a trava do banco, monta o diretório de acesso e o livro do banco (`FinanceLedger`) e os entrega a `ui/run.zig: runWith`).
- `client`: as mesmas portas por HTTP (`infrastructure/http/client/`: `RemoteAccessFacade`, `RemoteLedgerStore`, `RemoteAdminFacade`, `RemoteReportFacade`), montadas em `src/main/client_mode.zig`; o caso de uso roda no servidor.
- `server`: o endpoint HTTP (`infrastructure/http/server/`) chama os casos de uso (não importa `ui`, onde ficam as `Local*Facade`).

## Estrutura

```
application/
├── usecases/          <contexto>_use_case.zig
└── ports/             <coisa>_store.zig
```

Testes com adaptador em memória em `src/test/application/`.

Regras do dono que moram aqui: a validação de negócio fica no caso de uso ("Tela deve ser burra"); no modo `server` os cálculos são feitos aqui e o cliente recebe pronto (os `*_use_case` "no servidor" de `usecases/AGENTS.md`); o caso de uso garante que os recursos estão ancorados em um usuário só (`actor`).

Hoje (resumo; a lista completa está em `usecases/AGENTS.md` e `ports/AGENTS.md`):

- Configuração: `settings_facade`, `preferences_use_case`, `settings_store`.
- Plano de contas: `chart_facade`, `ledger_use_case.zig` (`loadChart`, `chart`, `create`, `change`, `freeze`, `remove`), porta `ports/chart_repository.zig` (`load`, `save`, `remove`, `uses`). O caso de uso aplica as regras do domínio (`chart_edit`, `removal`) sobre o plano carregado e só então grava; devolve `?Refusal` para recusa e deixa o erro de armazenamento subir. Adaptador: `infrastructure/persistence/postgres_chart_repository.zig`, sobre o `public` do Java (observado em 21/12/2026: nenhuma raiz de composição o monta; só os testes). Detalhes em `infrastructure/ui/screens/facade/AGENTS.md`.
- O livro escolhido (standalone e client): porta `ports/ledger_store.zig`; as mudanças das telas passam pelo `change_use_case` e as do servidor pelo `replication_use_case`.
