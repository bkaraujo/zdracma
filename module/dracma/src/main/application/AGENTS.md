# application

Camada de aplicação (hexagonal), entre as telas e o `domain`. Só pode importar `commons` e `domain`; não conhece `infrastructure`, HTTP nem persistência concreta (regra `layer` do `build.conf`).

```
UI → Facade (composição) → UseCase (orquestração) → BusinessService (invariantes) → DomainObject
```

- **Facade** (porta de entrada, em `infrastructure/ui/screens/facade/`, ver o `AGENTS.md` de lá; as que o cliente HTTP também implementa, `AccessFacade`, `AdminFacade`, `AccountFacade` e `ReportFacade`, são portas daqui): uma por tela, com todos os métodos que a tela usa. Só compõe casos de uso; regra de negócio não mora aqui. Em Zig é um struct `{ context, fn... }` (o `interface` do Java), como o `Channel` do logger. As implementações locais ficam em `facade/local/`.
- **UseCase**: cada caso é uma transação: carrega pela porta, aplica a regra do `domain` e grava pela porta. Sem regra de negócio própria; recusa de regra volta como `?Refusal`/`Outcome`, e erro de armazenamento sobe como erro.
- **Porta de saída**: interface do que o caso precisa de fora (arquivo, banco, serviço): struct `{ context: *anyopaque, fn... }` com métodos que delegam, só com tipos de `domain` e `commons`; nada de SQL, arquivo, HTTP ou socket. O adaptador vive em `infrastructure/` e é entregue pela raiz de composição.
- **BusinessService** e **DomainObject**: o `domain/`.

## Modos

A tela só enxerga a facade; quem monta a aplicação escolhe a implementação:

- `standalone`: `Local*Facade` e adaptadores locais, que chamam os casos de uso direto (raiz de composição em `src/main/standalone.zig`: pega a trava do banco, monta o diretório de acesso e o livro do banco (`FinanceLedger`) e os entrega a `ui/run.zig: runWith`).
- `client`: as mesmas portas por HTTP (`infrastructure/http/client/`: `RemoteAccessFacade`, `RemoteLedgerStore`, `RemoteAdminFacade`, `RemoteReportFacade`), montadas em `src/main/client_mode.zig`; o caso de uso roda no servidor.
- `server`: o endpoint HTTP (`infrastructure/http/server/`) chama os casos de uso (não importa `ui`, onde ficam as `Local*Facade`).

## Estrutura

O mesmo padrão do `domain` (pedido do dono, 01/01/2027): `<contexto>.zig` é a API pública do contexto, com os casos de uso e as portas dele; `<contexto>/` é privada, também para os outros contextos (regra `layer`; o build também não a mostra a eles). Dentro, uma interface por assunto (`<assunto>.zig`) e a pasta dela: tipos em `types.zig`, que apontam para os seus métodos, e só funções nos demais. Assunto pequeno (até umas 60 linhas) fica num arquivo só, com os próprios tipos. O tipo principal sai direto (`access.AccessUseCase`); o que tem muitos nomes, num namespace (`reporting.overview`).

| Contexto | O que tem |
|---|---|
| `access` | quem usa o app: papéis, CPF, formulários, código de cadastro, pausa entre recargas; `AccessUseCase`; portas `access.directory` e `AccessFacade` |
| `admin` | modo administrador, saúde do processo e recálculo dos totais; `AdminUseCase`, `Recounts`; portas `HealthProbe`, `TotalsKeeper` e `AdminFacade` |
| `preferences` | `PreferencesUseCase` (aparelho) e `AccountPreferencesUseCase` (conta do usuário); portas `SettingsStore`, `AccountStore` e `AccountFacade` |
| `ledger` | `ChangeUseCase`, as mudanças que as telas pedem; portas de onde o livro mora: `LedgerBook`, `LedgerStore`, `LedgerParts` e `SharedLedger` |
| `replication` | `change`, a mudança que um client manda ao servidor |
| `entries` | `EntriesUseCase` (Extrato, Parcelamentos, Lançar) e `entries.drawer` (a gaveta do lançamento) |
| `records` | `RecordsUseCase` (Plano de contas e Projetos) |
| `reporting` | `reporting.overview` (Início e Evolução), `reporting.worth` (Patrimônio) e `ReportingUseCase` |
| `budget` | `budget.planning` (Orçamento) e `BudgetUseCase` |
| `importing` | `ImportingUseCase` (os prefixos) e `importing.review` (a revisão e a fila de conflitos) |
| `screens` | o que uma tela do desktop pede (`Request`) e a resposta (`Report`), `ScreenReadingUseCase` e a porta `ReportFacade` |

Observado: os contextos não têm ciclo entre si: `screens` usa os das telas; `reporting`, `budget` e `importing` usam `entries` e `records`; estes, `ledger`; `admin` usa `access`, e `access`, `preferences`.

Testes com adaptador em memória em `src/test/application/`.

Regras do dono que moram aqui: a validação de negócio fica no caso de uso ("Tela deve ser burra"); no modo `server` os cálculos são feitos aqui e o cliente recebe pronto; o caso de uso garante que os recursos estão ancorados em um usuário só (`actor`).
