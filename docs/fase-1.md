# Fase 1 — Domínio e armazenamento local: o que fazer em cada etapa

Detalha as etapas E1.1 a E1.13 do `docs/PLANO.md`. Vale tudo de "Decisões que valem para tudo" e "Regras de cada etapa" do plano;
as regras de negócio resumidas estão em `module/domain/AGENTS.md`.

Fonte da verdade: o dracma Java (clone lido no commit `4c38ba0`, 2026-12-08), pacotes `br.comunidade.dracma._0_context`,
`_1_application`, a persistência (`_2_infrastructure/persistence`, `db/migration/V1__account.sql`) e os testes. Onde o plano,
o `AGENTS.md` ou o `data-model.md` divergem do código, vale o código; as divergências estão no fim.

Marcas usadas:

- **[J: Classe.método]** — fato lido no código Java.
- **[T: ClasseTest.método]** — caso de teste Java de onde o caso Zig foi portado.
- **[P]** — proposta deste documento: não existe no Java e precisa do aval do dono do projeto.
- **[D]** — decidido pelo dono do projeto em 2026-12-14 (tabela no fim). Vale sobre o comportamento do Java.

Regra geral **[D]**: o domínio endurece o que o Java deixava passar ou só barrava no banco.

Os exemplos de dados (nomes de contas, valores, datas) são inventados ou vêm dos testes Java, que já usam dados inventados.
Nenhum valor das fixtures de bancos (`src/test/resources/import/*.txt`) foi lido nem copiado.

## Situação (2026-12-15)

E1.1 a E1.13 concluídas e integradas na `master` (local) pelo branch `fase-1`, num só, não um PR por etapa.
`zig build test` e `zig build cross` passam. Cada etapa abaixo abre com **Feito** (o que existe); os blocos "Arquivos",
"Tipos", "Passos" e "Riscos" são a proposta original e, onde divergirem do código, vale o código.

| Etapa | Situação | Pendência |
|---|---|---|
| E1.1–E1.13 | ✅ | — |

Fora da fase: tela da fila de conflitos e dos parcelamentos (E3.7); chave `event.newer` (Fase 7).

---

## 0. Convenções da fase inteira

### 0.1 Limites do build que moldam o código

Do `build.conf` raiz:

| Limite | Valor | Consequência prática |
|---|---|---|
| `line_length` | 150 | — |
| `function_length` | 30 linhas de código | regras de validação viram funções pequenas encadeadas |
| `parameters` | 5 | casos de uso recebem um `spec` (struct) em vez de muitos parâmetros |
| `file_length` | 500 | `TransactionUseCaseImpl` (499 linhas Java) vira 4–5 arquivos Zig |
| `nesting` | 3 / `cognitive` 10 / `complexity` 15 | sem `for` dentro de `if` dentro de `for` dentro de `switch` |
| `imports` | 10 por arquivo | agregadores (`ledger.zig`) não podem importar tudo; usar arquivos-fachada por área |
| `fields` / `public_functions` | 20 por struct | `Ledger` não pode ser um "deus"; cada área tem seu struct |
| `errdefer` | 0 | toda alocação seguida de outra precisa de `errdefer` entre elas |
| `unwraps` | 0 | proibido `.?` e `unreachable` fora dos testes: usar `orelse return …`, `if (x) |v|` |
| `coverage` | 100 % de ramos | todo `orelse`/`catch`/prong testado, inclusive `error.OutOfMemory` |
| `layer` `domain/` | não importa `client/`, `server/`, `commons/web/`, `commons/protocol/`, `commons/persistence/`, `commons/gtk*` | pode importar `commons/i18n.zig`, `commons/uuid.zig`, `commons/lang/*`, `commons/serializer/*` |
| `layer` `client/store/` | não importa `client/ui/`, `client/gfx/`, `client/platform/` | pode importar `domain/*` |

Ramos de `error.OutOfMemory`: cobrir com `std.testing.checkAllAllocationFailures` ou `std.testing.failing_allocator`. Para
reduzir esses ramos [P]: cada caso de uso **decide** sem alocar (só lê o estado) e **aplica** depois de reservar capacidade
(`ensureUnusedCapacity`), de modo que a aplicação não falhe no meio. Isso também dá a atomicidade que o Java tinha com a
transação do banco ("recusa não grava nada").

Imports: sempre pelo caminho a partir de `src/main` (`@import("accounting/chart.zig")`), `commons/<caminho>` para a
biblioteca; nos testes, pelo nome do módulo (`@import("accounting/chart.zig")`). Cada teste novo entra em
`module/domain/src/test/all.zig`.

Texto: o Java mede `String.length()` (unidades UTF-16; para o alfabeto latino, = pontos de código). Em Zig, medir em pontos de
código (`std.unicode.utf8CountCodepoints`), nunca em bytes. `strip`/`isBlank` do Java tiram espaço Unicode (inclui NBSP);
portar como "espaço ASCII + U+00A0 + U+2000..U+200A + U+202F + U+3000" [P].

### 0.2 Tipos base comuns [P]

Criados na E1.1 e usados por todas as etapas.

```zig
// domain/id.zig — identificador de 16 bytes; o texto (36 caracteres) só para mensagens e logs.
pub const Id = [16]u8;
pub fn random(io: std.Io) Id;                     // bits de versão 4, como commons/uuid.zig
pub fn text(id: Id, out: *[36]u8) []const u8;
pub fn parse(text: []const u8) ?Id;               // "não é um id" → null (o Java devolve Optional.empty)

// domain/refusal.zig — erro de negócio como valor: chave + parâmetros, nunca texto pronto.
pub const Kind = enum { validation, rule, not_found };   // BusinessError.Validation / BusinessRule / NotFound
pub const Param = union(enum) { text: []const u8, plain: u32, code: u32, money: i64, id: Id };
pub const Refusal = struct {
    kind: Kind,
    key: []const u8,
    names: [2][]const u8 = .{ "", "" },
    params: [2]Param = undefined,
    count: u2 = 0,
    leg: ?u16 = null,          // posição da perna/linha recusada (o Java passa como 1º parâmetro posicional)
    pub fn render(self: Refusal, w: *std.Io.Writer, catalog: i18n.Catalog, locale: i18n.Locale) !void;
};
pub fn Outcome(comptime T: type) type { return union(enum) { done: T, refused: Refusal }; }
```

`Param.text` empresta memória do estado ou do `spec`: vale até a próxima mudança do livro. `render` converte `id` em texto
num buffer local e chama `Catalog.write`. Funções de caso de uso devolvem `std.mem.Allocator.Error!Outcome(T)`.

"Agora" nunca é lido dentro do domínio: quem precisa (mês padrão, `elapsed` da evolução, relógio híbrido) recebe `today: Date`
ou `now_ms: u64` por parâmetro. Ids novos também vêm de fora (no `spec`), o que deixa os testes determinísticos e os eventos
(E1.5) reproduzíveis.

### 0.3 Mensagens

As chaves de negócio do Java já estão em `module/domain/src/main/messages/{pt_BR,en_US}.properties` (conferido: nenhuma
chave de `messages_pt_BR.properties` do Java falta, fora as `config.*`, que não são do domínio). Chave nova entra nos dois
arquivos na mesma etapa (o `i18n.check` em `messages.zig` quebra o build se faltar). Parâmetros são nomeados (`{max}`); onde o
Java passava um parâmetro posicional que a mensagem não usa (o índice da perna), ele vai em `Refusal.leg`.

---

## E1.1 Dinheiro, datas e tipos base

**Feito** ✅. Como abaixo; além disso `commons/latin.zig` (normalização) e `commons/text.zig` (inclui `compose`, NFC) ficam em `commons`, com os testes de `Money` e texto em `commons/src/test/`.

**Objetivo.** Dinheiro em centavos com aritmética verificada, rateio de parcelas, leitura do texto digitado; data civil com
soma de meses; os tipos base da seção 0.2.

**Depende de.** Nada (só `commons/i18n.zig`).

**Arquivos.**

| Arquivo | Conteúdo |
|---|---|
| `module/commons/src/main/money.zig` | `Money`: aritmética, `split`, `halfUp`, `parse`, `write` |
| `module/domain/src/main/money.zig` | `max_leg`, recusa de `parse` |
| `module/domain/src/main/date.zig` | `Date`, `YearMonth`, `Year`, `addMonths`, `serial`, `fromSerial`, `endOfMonth`, `order` |
| `module/domain/src/main/id.zig` | 0.2 |
| `module/domain/src/main/refusal.zig` | 0.2 |
| `module/commons/src/main/text.zig` | `strip`, `isBlank`, `length` (pontos de código) |
| `module/domain/src/test/money_test.zig`, `date_test.zig`, `id_test.zig`, `refusal_test.zig`, `text_test.zig` | testes |

**Tipos e assinaturas propostos.**

```zig
// money.zig
pub const Money = @import("commons/money.zig").Money;    // struct { cents: i64 }: aritmética, rateio, leitura e escrita
pub const max_leg: Money = .of(999_999_999_999);        // 9.999.999.999,99 [J: TransactionSplit.AMOUNT_MAX]
pub fn parse(text: []const u8, file: []const u8) Outcome(Money);   // recusa de Money.parse

// date.zig
pub const Date = struct { year: u16, month: u8, day: u8 };      // mesmos campos de i18n.format.Date
pub const YearMonth = struct { year: u16, month: u8 };
pub fn valid(d: Date) bool;                         // 1 ≤ ano ≤ 9999
pub fn serial(d: Date) i32;                         // dias desde 1970-01-01 (algoritmo civil de Hinnant)
pub fn fromSerial(days: i32) Date;
pub fn addMonths(d: Date, months: i32) Date;        // dia limitado ao último do mês: LocalDate.plusMonths
pub fn order(a: Date, b: Date) std.math.Order;
pub fn monthOf(d: Date) YearMonth;
pub fn first(m: YearMonth) Date;  pub fn last(m: YearMonth) Date;
pub fn plus(m: YearMonth, months: i32) YearMonth;  pub fn until(a: YearMonth, b: YearMonth) i32;
pub fn toI18n(d: Date) i18n.format.Date;
```

**Regras.**

1. Dinheiro é inteiro em centavos; soma estoura → `error.Overflow` (o Java usava `BigDecimal`, sem limite). [Plano: Decisões]
2. Rateio: base = `amount / count` truncado no centavo; a primeira parte leva `amount − base·(count−1)`.
   [J: Installments.amounts]
3. Soma de meses limita o dia ao último dia do mês de destino (31/01 + 1 mês = 28/02 ou 29/02); subtrair meses idem.
   [J: Installments.due/postedOn → LocalDate.plusMonths/minusMonths]
4. Média de evolução: soma dos `elapsed` primeiros meses ÷ `elapsed`, arredondada HALF_UP no centavo (meio centavo vai para
   longe do zero); `elapsed = 0` → 0. [J: EvolutionRow.average]
5. Leitura do texto digitado (pt-BR `1.234,56`, en-US `1,234.56`), símbolo de moeda opcional: com separador decimal, a parte
   inteira é só dígitos ou grupos de 3 bem formados; sem separador decimal, o separador de milhar só marca milhar se forma
   grupos de 3 depois de um dígito diferente de zero, senão é decimal (`1234.5`, `0.500`); até 15 dígitos inteiros; mais de 2
   casas decimais significativas é recusado. [J: MonetaryParser.parse/plain, MonetaryAmount.of]
6. Data do domínio é civil, sem fuso. O Java guarda `postedOn` em milissegundos e converte com o fuso do sistema
   [J: Transaction.date]; aqui isso some (ver divergências).

**Erros.**

| Chave | pt-BR | en-US | Situação |
|---|---|---|---|
| `money.invalid` | `Valor inválido: {text}` | `Invalid amount: {text}` | **nova** (vem de `errors_*.properties` do commons Java, `moneyInvalid`) |
| `money.decimals` | `Use no máximo {digits} casas decimais.` | `Use at most {digits} decimal places.` | **nova** (`moneyTooManyDecimals`) |
| `money.overflow` | `O valor passa do limite aceito.` | `The amount is past the accepted limit.` | **nova** [P] (sem equivalente no Java) |

**Testes.**

- `split(10000, 3)` → `{3334, 3333, 3333}`; `split(30000, 3)` → `{10000, 10000, 10000}`; `split(96000, 8)` → oito de `12000`;
  `split(2, 3)` → `{2, 0, 0}` (quem chama recusa antes; E1.3). [T: InstallmentTransactionsTest.theCentsLeftOverGoInTheFirstInstallment]
- `add(maxInt(i64), 1)` → `error.Overflow`; `negate(minInt(i64))` → `error.Overflow`; `sum(&.{max_leg, max_leg})` = `1_999_999_999_998`.
- `halfUp(101, 3)` = 34 (0,3366… → 0,34); `halfUp(1, 2)` = 1 (0,005 → 0,01); `halfUp(-1, 2)` = −1; `halfUp(x, 0)` = 0.
- `parse` pt-BR aceita: `1.234,56`→123456, `1234,56`→123456, `1234.5`→123450, `1.234`→123400, `-10,00`→−1000, `R$ 2,50`→250,
  `0.500`→50, `1.234.567,89`→123456789. Recusa (`money.invalid`): ``, `abc`, `1.23.4`, `1.2.3,00`, `1.234,5.6`, `0.500,00`,
  `12.34,56`; recusa (`money.decimals`): `1,234`. en-US: `1,000.00`→100000; `1.234,56` recusado. [T: MonetaryParserTest]
- `addMonths(2026-01-31, 1)` = 2026-02-28; `addMonths(2024-01-31, 1)` = 2024-02-29; `addMonths(2026-03-31, −1)` = 2026-02-28;
  `addMonths(2026-11-10, 2)` = 2027-01-10; `addMonths(2026-11-08, −2)` = 2026-09-08.
  [T: InstallmentTransactionsTest.seenFirstAtInstallmentK…]
- `serial(1970-01-01)` = 0; ida e volta `fromSerial(serial(d)) == d` para 0001-01-01, 1900-02-28, 2000-02-29, 9999-12-31.
- `until(2026-11, 2027-01)` = 2; `last(2026-02)` = 2026-02-28; `last(2024-02)` = 2024-02-29.
- `Refusal.render` com `ledger.closed` (`year` plain 2026, `month` code 9) → `Posição fechada até 2026/09` (já é o teste de `messages_test.zig`).
- `text.length("ação")` = 4; `strip("\u{00A0} a ")` = `a`; `isBlank("  ")`.

**Passos.** (1) `text.zig`, `id.zig`, `refusal.zig` com testes; (2) `date.zig`; (3) `money.zig` (aritmética, `split`,
`halfUp`); (4) `parse` com as chaves `format.number.*` via `i18n.term`; (5) chaves novas nos dois `.properties`; (6) `all.zig`;
(7) `zig build test` com 100 %; (8) `module/domain/AGENTS.md` (seção Geral).

**Pronto.** R$ 100,00 em 3 = 33,34 + 33,33 + 33,33; 31/01 + 1 mês = 28/02 ou 29/02; os casos acima verdes; cobertura 100 %.

**Riscos e decisões.** `Money` é struct em `commons` (segurança de tipo; `i18n.Value.money` a recebe), junto de `text.zig`. `parse` no domínio ou no `commons/i18n` (é regra de leitura por idioma, não de negócio) — sugestão: no
domínio agora, mover se o client precisar sem o domínio.

---

## E1.2 Plano de contas (`accounting`)

**Feito** ✅. Em `accounting/`: `kind`, `chart`, `chart_edit`, `store`, `queries`, `marks` (sem `account.zig`); normalização de nome em `commons`. Testes em `accounting_chart_test.zig`.

**Objetivo.** Tipos e naturezas com as mesmas flags; conta em árvore sob 5 raízes; criar, editar (inclui mover de pai),
inativar; consultas da árvore. A exclusão com rebase fica na E1.4 (precisa de transações e do fechamento).

**Depende de.** E1.1.

**Arquivos.**

| Arquivo | Conteúdo |
|---|---|
| `domain/src/main/accounting/kind.zig` | `Nature`, `Type` e a tabela de flags |
| `domain/src/main/accounting/account.zig` | `Account` e consultas puras (`accounting`, `group`, `within`, `frozen`) |
| `domain/src/main/accounting/chart.zig` | `Chart`: armazenamento, ordem, `children`, `subtree`, `ordered`, `expenses` |
| `domain/src/main/accounting/chart_edit.zig` | `create`, `update`, `inactivate` (decidir e aplicar) |
| `domain/src/main/text.zig` (amplia) | `normalize` (sem acento, maiúsculas, espaços colapsados), `upper` latino |
| `domain/src/test/accounting_kind_test.zig`, `accounting_chart_test.zig`, `accounting_chart_edit_test.zig` | testes |

**Tipos e assinaturas.**

```zig
pub const Nature = enum { finance, accounting };     // FINANCE (financial=1), ACCOUNTING [J: V1__account.sql]
pub const Type = enum { bank, cash, credit, broker, asset, liability, equity, expense, income };   // ordem = num_order
pub const Flags = struct { nature: Nature, statement: bool, reversed: bool, balance_sheet: bool,
                           default_statement: bool, evolution: bool, revenue: bool };
pub fn flags(t: Type) Flags;                          // tabela comptime
pub fn code(t: Type) []const u8;                      // "BANK"…; chave do rótulo forms.account_type.<code> é da UI

pub const Account = struct { id: Id, sequence: u32, parent: ?Id, name: []const u8, type: Type, inactive: bool };

pub const Chart = struct {
    // contas por id + lista na ordem de escrita; o nome é dono da memória do Chart
    pub fn init(a: Allocator, roots: [5]Id) Allocator.Error!Chart;   // ASSET, LIABILITY, EQUITY, INCOME, EXPENSE
    pub fn deinit(self: *Chart, a: Allocator) void;
    pub fn find(self: *const Chart, id: Id) ?*const Account;
    pub fn accounting(self: *const Chart, account: *const Account) Type;
    pub fn group(self: *const Chart, account: *const Account) ?*const Account;
    pub fn within(self: *const Chart, account: Id, scope: Id) bool;
    pub fn frozen(self: *const Chart, account: Id) bool;
    pub fn children(self: *const Chart, a: Allocator, parent: Id) Allocator.Error![]const Id;   // ordem de nome
    pub fn subtree(self: *const Chart, a: Allocator, root: Id) Allocator.Error![]const Id;
    pub fn ordered(self: *const Chart, a: Allocator, roots: []const Id) Allocator.Error![]const Id;  // profundidade
    pub fn expenses(self: *const Chart, a: Allocator) Allocator.Error![]const Id;
};

pub const CreateSpec = struct { id: Id, name: []const u8, type: Type, parent: ?Id };
pub const UpdateSpec = struct { id: Id, parent: ?Id, name: []const u8, type: Type };
pub fn create(chart: *Chart, a: Allocator, spec: CreateSpec) Allocator.Error!Outcome(Id);
pub fn update(chart: *Chart, a: Allocator, spec: UpdateSpec) Allocator.Error!Outcome(Id);
pub fn inactivate(chart: *Chart, id: Id, inactive: bool) Outcome(Id);
```

**Regras.**

Tipos:

1. Tabela (flags `statement`, `reversed`, `balance_sheet`, `default_statement`, `evolution`, `revenue`):
   BANK FINANCE 1 0 0 **1** 0 0 · CASH/CREDIT/BROKER FINANCE 1 0 0 0 0 0 · ASSET, LIABILITY ACCOUNTING 0 0 1 0 0 0 ·
   EQUITY ACCOUNTING 0 1 0 0 0 0 · EXPENSE ACCOUNTING 0 0 0 0 1 0 · INCOME ACCOUNTING 0 1 0 0 1 1. [J: V1__account.sql]
2. Naturezas na ordem dos tipos, sem repetir: FINANCE, ACCOUNTING. [J: AccountUseCaseImpl.natures]

Árvore:

3. Livro nasce com 5 raízes, nome = código do tipo, sequência 1..5: ASSET, LIABILITY, EQUITY, INCOME, EXPENSE. [J: V1__account.sql]
4. Sequência por livro: `max + 1` na criação; nunca muda. [J: AccountJDBCRepository.nextSequence]
5. Tipo contábil (`accounting`): o próprio se não for FINANCE; senão o do pai, recursivamente (sem pai: o próprio).
   [J: Account.accounting]
6. Grupo: a conta de 1º nível (filha de raiz) que ela é ou da qual pende; raiz não tem grupo. [J: Account.group]
7. `within(a, s)`: `a == s` ou `s` é ancestral de `a`. [J: Account.within]
8. Congelada: inativa ou com ancestral inativo. [J: Account.frozen]
9. Filhas por nome normalizado (sem acento, maiúsculas, espaços colapsados, `strip`), empate pela sequência; raízes pela
   sequência. [J: AccountJDBCRepository.BY_NAME/select, TextNormalizer.normalize]
10. Ordem do plano: cada raiz seguida dos descendentes em profundidade, irmãs na ordem da regra 9. [J: DepthFirst.of, AccountRepository.chart]
11. `expenses`: contas abaixo (não a raiz) das raízes com `evolution && !revenue` (EXPENSE), na ordem do plano.
    [J: AccountRepository.expenses]

Criar [J: AccountUseCaseImpl.create], nesta ordem:

12. `name = strip(name)`; menos de 2 caracteres → validação `account.name.min_length {min=2}`.
13. Mais de 60 caracteres → validação `account.name.too_long {max=60}` **[P: o Java não valida; só a coluna `varchar(60)` recusaria]**.
14. Sem pai → regra `account.parent.required`.
15. Pai de natureza FINANCE → regra `account.parent.not_accounting`.
16. Pai inexistente → não encontrado `account.not_found {id}` [P: o Java confia no objeto recebido; aqui o pai vem por id].
17. Já há filha do pai com o mesmo nome normalizado → regra `account.name.duplicate {name}` (nome já sem espaços nas pontas).
18. O tipo é livre: o Java não confere se o tipo combina com a raiz. **[D]** No Zig o tipo da conta segue o da raiz.

Editar [J: AccountUseCaseImpl.update], nesta ordem:

19. Regras 12 e 13 sobre o nome novo.
20. Pai informado de natureza FINANCE → `account.parent.not_accounting`.
21. Conta inexistente → `account.not_found {id}`.
22. Tipo novo FINANCE e a conta tem filhas → `account.group.not_accounting`.
23. Pai `null`: se a conta tem pai → `account.parent.required`; se é raiz, grava nome e tipo (o Java deixa trocar o tipo da raiz; **[D]** no Zig o tipo da raiz não muda).
24. Pai inexistente → `account.not_found {id do pai}`.
25. Pai novo dentro da própria conta (ela ou descendente) → `account.parent.cycle`.
26. Se mudou de pai **ou** o nome normalizado mudou, e outra filha do pai novo tem o mesmo nome normalizado → `account.name.duplicate {name}`.
    Manter pai e nome aceita mesmo que já haja repetido.
27. Grava nome, tipo e pai; `inactive` e sequência ficam.

Inativar [J: LedgerUseCaseImpl.inactivate]:

28. Conta inexistente → `account.not_found {id}`; raiz → `account.root.not_inactivable`; senão grava só o `inactive` dela.

**Erros.**

| Chave | Situação |
|---|---|
| `account.name.min_length`, `account.name.duplicate`, `account.parent.required`, `account.parent.not_accounting`, `account.not_found`, `account.parent.cycle`, `account.group.not_accounting`, `account.root.not_inactivable` | existem |
| `account.name.too_long` — pt `O nome da conta deve ter no máximo {max} caracteres` / en `The name of an account must have at most {max} characters` | **nova** |

**Testes** (plano de testes montado como `AbstractBookTest.accounts`: grupos e subcontas inventados).

- Criar sem pai → `account.parent.required`. [T: AccountUseCaseTest.createWithoutParentShouldFail]
- Editar a raiz ASSET com pai nulo mantém raiz e nome; criar "Contas Bancárias" sob ASSET e editá-la com pai nulo → `account.parent.required`.
  [T: AccountUseCaseTest.updateWithoutParentKeepsARoot…]
- Sob "Contas Bancárias" com "Banco A" e "Banco B": renomear "Banco A" → "Banco Z" aceita. [T: …anAccountRenamedInPlaceClashes…]
- Naturezas: `[finance, accounting]`. [T: …theNaturesComeOnceEach…]
- Nomes `"a"`, `" a "`, `"a  "` → `min_length`; com "Banco" já no grupo: `"Banco"`, `"  banco "`, `"BANCÓ"` → `duplicate` com
  `name` = texto sem espaços das pontas; "Banco" sob a raiz ASSET (outro pai) aceita. [T: ChartRulesApiTest.aNameIsOfTwoLetters…]
- Editar "Banco B" para `" bancó "` → `duplicate`; editar "Banco" para "BANCO" (mesmo nome normalizado) aceita. [idem]
- Criar "Sub" sob uma conta BANK → `account.parent.not_accounting`; editar o grupo com pai = ele mesmo → `account.parent.cycle`;
  editar o grupo (com filhas) para CASH → `account.group.not_accounting`. [T: ChartRulesApiTest.aGroupIsNeither…]
- Inativar raiz EXPENSE → `account.root.not_inactivable`; id inexistente → `account.not_found '<id>'`. [T: AccountInactiveTest.aRootOrAnAccountThatIsGone…]
- Inativar "Jogos", editar o nome para "Games": continua inativa; "Mercado" não congelada. [T: …theFreezeIsKeptByTheEdition…]
- Congelamento herdado: inativar "Bancos" congela "Banco A" (filha); `frozen` verdadeiro para a filha, falso depois de reativar.
- Ordem: raízes ASSET, LIABILITY, EQUITY, INCOME, EXPENSE; toda conta depois do pai; o grupo imediatamente seguido da sua
  primeira filha; irmãs "Água", "aluguél", "Condomínio" em ordem normalizada (AGUA, ALUGUEL, CONDOMINIO). [T: ChartRulesApiTest.theRootsComeInOrder…]
- `accounting`: BANK sob grupo ASSET → `asset`; CREDIT sob grupo LIABILITY → `liability`; `group` de uma subconta de "Moradia" = "Moradia".
- `expenses` não contém a raiz EXPENSE nem contas de outras raízes.
- 61 caracteres → `account.name.too_long`; 60 aceita.

**Passos.** (1) `kind.zig` + teste da tabela; (2) `text.normalize` e `text.upper` com tabela de dobra latina (U+00C0–U+017F)
[P: a `std` não tem NFKD]; (3) `Chart` com armazenamento e consultas; (4) `create`/`update`/`inactivate` no padrão decidir→aplicar;
(5) chave nova; (6) testes; (7) `AGENTS.md` do domínio.

**Pronto.** Regras 1–28 com os casos acima; cobertura 100 %.

**Decidido [D].** Nome de conta ≤ 60 no domínio; o tipo da conta segue o da raiz; o tipo das raízes não muda; dado antigo
fora dessas regras precisa de tratamento na migração. `Account` ganha `closing_day` e `due_day` opcionais (contas de cartão),
levados também em `account_created`/`account_changed`. Ordenação por nome (contas, projetos, grupos, regras) usa
`text.normalize`. `text.compose` (NFC latino) é aplicado a todo texto digitado ou importado.

**Riscos e decisões.** Dobra de acentos limitada ao latino (o plano já tira shaping complexo de escopo). Ids das 5 raízes:
precisam ser os mesmos em todos os dispositivos do livro (E1.5): [P] vêm no evento de criação do livro. Os campos
`num_closing_day` e `num_due_day` da tabela `account` não existem no domínio Java, mas entram **[D]**; `flg_opening_equity`
não é portado.

---

## E1.3 Transações em partidas dobradas (`accounting`)

**Feito** ✅. `transaction`, `create`, `update`, `check`, `revision`, `installments`, `reversal` (sem `leg.zig` nem `transactions.zig`). Testes em `accounting_{transactions,installments,reversal}_test.zig`.

**Decidido [D].** Dois PRs (criação/plano/remoção; edição/estorno), cada um com 100 % de cobertura. Memo ≤ 80, reembolso
> 0 e esperado do item ≤ máximo validados no domínio, com chaves novas nos dois idiomas.

**Objetivo.** Transação e pernas, à vista e parcelada, criar, editar, reenviar parcela, estornar/reembolsar, remover, com
todas as regras de `TransactionUseCaseImpl`, `Installments`, `Transaction` e `TransactionSplit`; inclui a regra de conta
congelada de `LedgerTransactionRules.active` [P: o fechamento fica na E1.4].

**Depende de.** E1.1, E1.2.

**Arquivos.**

| Arquivo | Conteúdo |
|---|---|
| `accounting/leg.zig` | `Leg`, `Direction`, `LegKind`, `mirror`, `refundOf`, chave de movimento |
| `accounting/transaction.zig` | `Transaction` e derivados: `effective`, `purchased`, `reversals`, `refunds`, `reversedInstallments`, `reversal`, `amount`, `installed`, `onCredit` |
| `accounting/installments.zig` | `legs(plan)`, `due`, `postedOn`, `max = 999` |
| `accounting/check.zig` | `texts`, `legs` (validação de pernas), `planned`, `numbered`, `uneven` |
| `accounting/revision.zig` | edição de compra parcelada: `revised`, `follows`, `billed`, `rewritten` |
| `accounting/reversal.zig` | `reverse` (estornos de parcela e reembolsos de item) |
| `accounting/transactions.zig` | `Transactions` (armazenamento por id + ordem de escrita) e casos de uso `create`, `update`, `updateInstallment`, `delete`, `installed`, `defaultMonth` |
| testes `accounting_leg_test.zig`, `accounting_transaction_test.zig`, `accounting_installments_test.zig`, `accounting_check_test.zig`, `accounting_revision_test.zig`, `accounting_reversal_test.zig`, `accounting_transactions_test.zig` | |

**Tipos e assinaturas.**

```zig
pub const Direction = enum { incoming, outgoing };
pub const LegKind = enum { purchase, reversal, refund };     // flg_reversal 0/1/2 [J: TransactionJDBCRepository.reversal]
pub const Leg = struct {
    id: Id, account: Id, direction: Direction, amount: Money,   // amount > 0
    installment: ?u16 = null, due: ?Date = null, realized: ?bool = null,
    kind: LegKind = .purchase, memo: ?[]const u8 = null,
};
pub const Transaction = struct {
    id: Id, written: u64,                   // ordem da primeira escrita (desempate do extrato) [J: tms_created_at]
    name: ?[]const u8, description: ?[]const u8, note: ?[]const u8,
    date: Date, installments: u16 = 1, realized: bool = true, legs: []Leg,
};
pub const Plan = struct { total: u16, first: u16 = 1 };
pub const Refund = struct { item: []const u8, amount: Money, day: Date };
pub const CreateSpec = struct { id: Id, name: ?[]const u8, description: []const u8, date: Date, note: ?[]const u8,
                                realized: bool = true, plan: ?Plan = null, legs: []const Leg };
pub const UpdateSpec = struct { id: Id, description: ?[]const u8, note: ?[]const u8, realized: bool, legs: []const Leg };
pub const InstallmentSpec = struct { id: Id, installment: u16, amount: Money };
pub const ReverseSpec = struct { id: Id, days: []const struct { installment: u16, day: Date }, refunds: []const Refund };

pub fn create(book: *Book, a: Allocator, spec: CreateSpec) Allocator.Error!Outcome(Id);
pub fn update(book: *Book, a: Allocator, spec: UpdateSpec) Allocator.Error!Outcome(Id);
pub fn updateInstallment(book: *Book, a: Allocator, spec: InstallmentSpec) Allocator.Error!Outcome(Id);
pub fn reverse(book: *Book, a: Allocator, spec: ReverseSpec) Allocator.Error!Outcome(Id);
pub fn delete(book: *Book, id: Id) Outcome(void);
pub fn defaultMonth(book: *const Book, account: Id, today: Date) YearMonth;
```

`Book` [P] = o par `{ chart: *Chart, transactions: *Transactions }` passado aos casos de uso; na E1.4 vira `Ledger`, que
também traz o mês fechado. Ids de pernas novas (rateio do plano, espelhos de estorno) vêm de um gerador injetado
(`ids: *IdSource`) para os testes serem determinísticos.

**Regras.**

Modelo:

1. Perna: `due` é descartado se não há parcela e não é estorno; memo com `strip`, em branco vira `null`. [J: TransactionSplit(…) construtor]
2. Data efetiva da perna = `due` se houver; senão, com parcela n, `date + (n−1) meses`; senão `date`. [J: Transaction.effective]
3. Valor da transação = soma das pernas de compra que entram (estornos não diminuem). [J: Transaction.amount]
4. Situação de estorno: sem estorno de parcela → NONE, ou PARTIAL se houver reembolso; com estornos → WHOLE se toda parcela
   comprada (0 = à vista) está estornada, senão PARTIAL. [J: Transaction.reversal; TransactionRowMapper.reversal conta parcelas distintas]
5. Compra no cartão: alguma perna que sai é de conta do tipo CREDIT (tipo da própria conta). [J: Installments.onCredit]
6. Marca de realizada: a transação lida é realizada se todas as pernas são; ao gravar, cada perna usa a própria marca, senão a
   da perna que substitui, senão a da transação; numa edição em que a marca da transação mudou (todas realizadas ≠ nova
   marca), todas as pernas tomam a marca nova. [J: TransactionRowMapper.mapAll, TransactionJDBCRepository.update/write/realized]
7. Pernas de mesma conta e parcela com memos diferentes ficam separadas. [J: TransactionSplit javadoc; T: EntryRulesApiTest.theItemsOfTheSameAccounts…]

Textos [J: TransactionUseCaseImpl.text/create/update]:

8. Criar: `description = strip`; vazia → validação `transaction.description.required`.
9. Criar: `name` informado e em branco → validação `transaction.name.blank`; `name` nunca muda depois.
10. `description` > 80 → `transaction.description.too_long {max=80}`; `name` > 80 → `transaction.name.too_long {max=80}`;
    nota (`strip`, branco → nula) > 500 → `transaction.annotation.too_long {max=500}`.
11. Editar: descrição e nota em branco viram nulas; sem descrição e sem nome guardado → regra `transaction.name_or_description`.

Pernas [J: TransactionUseCaseImpl.splits/opposed/balance], nesta ordem:

12. Alguma com valor ≤ 0 → `transaction.split.not_positive`.
13. Alguma > 999.999.999.999 centavos → `transaction.split.too_large {max=money}`.
14. Memo com menos de 2 caracteres → `transaction.split.memo_too_short {min=2}`, `leg` = posição.
15. Memo com mais de 80 → **nova** `transaction.split.memo_too_long {max=80}` [P: o Java não valida; só a coluna].
16. Menos de 2 pernas → `transaction.splits.min`.
17. Mesma conta entrando e saindo → `transaction.account.repeated`.
18. Nenhuma perna em conta cujo tipo contábil é de balanço (ASSET/LIABILITY) → `transaction.balance.involve`.
19. Entradas ≠ saídas → `transaction.balance.sum`.

Plano de parcelas na criação [J: TransactionUseCaseImpl.planned/bought, Installments.legs]:

20. `total` fora de 2..999 → validação `transaction.installments.range {max=999}`.
21. `first` fora de 1..total → validação `transaction.installments.first {max=total}`.
22. Pernas não formam uma compra (exatamente 2, sem parcela, direções opostas) → `transaction.installments.splits`.
23. Regras 12–19 nas duas pernas.
24. Valor < `total − first + 1` centavos → `transaction.installments.too_small {count}`.
25. Gera, para cada parcela k = first..total, um par SAI da origem / ENTRA no destino com o valor do rateio (E1.1 regra 2);
    `installments = total`. Vista a partir da parcela k, a data da compra informada já é a provável (`postedOn = vista − (k−1) meses`).

Pernas numeradas digitadas (sem plano) [J: TransactionUseCaseImpl.numbered/uneven]:

26. Sem números, ou maior número = 1 → à vista (as pernas guardam a parcela 1, `installments = 1`).
27. Maior > 999 → `transaction.installments.range`.
28. Buraco na sequência (último − primeiro ≥ quantidade de números) ou alguma perna sem número → `transaction.installments.splits`.
29. `installments = último`; cada parcela precisa envolver ASSET/LIABILITY e somar zero (regras 18–19) e ter um só `due`,
    senão `transaction.installments.splits`; no cartão, parcelas com conjuntos diferentes de (direção, conta) → `transaction.installments.accounts`.

Conta congelada [J: LedgerTransactionRules.active]:

30. Criar com perna em conta congelada → regra `transaction.account.inactive {name}` (a primeira em ordem de nome).
31. Editar só recusa contas **trazidas** (que nenhuma perna guardada move); as que já estavam continuam editáveis,
    estornáveis e removíveis.

Editar [J: TransactionUseCaseImpl.update/rewritten/revised/billed/total]:

32. Pernas de estorno do spec são ignoradas; regras 11, 10, 12–19 sobre as pernas.
33. Transação inexistente → não encontrado `transaction.not_found {id}`.
34. Compra parcelada guardada: parcelas guardadas = números distintos; nenhuma → `transaction.installments.splits`.
35. Com as 2 pernas da compra: valor < nº de parcelas guardadas em centavos → `too_small`; recria pelo rateio a partir da
    primeira guardada; **mesmo valor** que o guardado → cada parcela mantém o seu valor guardado; valor novo redistribui.
36. Perna a perna: perna sem número → `installments.splits`; as enviadas têm de conter as guardadas; parcelas novas só depois
    da última, em sequência, até 999 e nunca no cartão → senão `installments.splits`; regra 29 por parcela.
37. Vencimento guardado (`due`) por parcela é reaplicado às pernas novas que vêm sem `due`. [J: billed]
38. Parcelas estornadas: as pernas novas dessas parcelas precisam mover (por parcela, direção, conta, somadas) o mesmo que o
    espelho dos estornos guardados → senão `transaction.reversal.changed`. Estornos e reembolsos guardados são mantidos.
39. `installments = max(guardado, maior número enviado)` se parcelada; nome, data e parcelas da guardada ficam; `realized` vem do spec.

Reenviar parcela [J: TransactionUseCaseImpl.update(InstallmentUpdateSpec)]:

40. Valor ≤ 0 → `transaction.split.not_positive`; > máximo → `transaction.split.too_large`.
41. Inexistente → `transaction.not_found`; parcela sem pernas de compra → não encontrado `transaction.installment.not_found {number}`.
42. Parcela estornada → `transaction.reversal.changed`. Só as pernas dessa parcela recebem o valor novo.

Estorno e reembolso [J: TransactionUseCaseImpl.reverse/refunded, TransactionSplit.reversedOn/refundOf]:

43. O spec diz **todos** os estornos e reembolsos depois da mudança; vazio desfaz.
44. Número de parcela sem pernas de compra (0 = à vista) → `transaction.installment.not_found {number}`.
45. Cada perna de compra da parcela vira um espelho (direção oposta, mesmo valor, conta, parcela, marca e memo, `due` = dia do
    crédito, `kind = reversal`). Espelho igual a um guardado (parcela, direção, conta, valor, `due`) mantém o guardado (e o id).
46. Soma dos reembolsos > valor da compra → `transaction.refund.over`.
47. Item (memo) sem perna de compra que entra com esse memo → `transaction.refund.item {item}`.
48. Cada reembolso gera 2 pernas sem parcela, `due` = dia, `kind = refund`: sai da conta do item (mesmo memo) e volta para a
    perna que pagou com o mesmo memo, senão a primeira que saiu. Igual a um guardado (direção, conta, valor, `due`, memo) mantém o guardado.
49. Valor do reembolso ≤ 0: o Java não recusa [P: recusar com `transaction.split.not_positive`].

Outros:

50. Remover inexistente → `transaction.not_found`. [J: delete]
51. Compras parceladas listadas por data da compra decrescente, depois ordem de escrita decrescente. [J: TransactionJDBCRepository.installed]
52. Mês padrão de uma conta: mês da maior data efetiva ≤ último dia do mês de `today` entre as pernas da subárvore; sem nenhuma,
    o mês de `today`. [J: TransactionUseCaseImpl.defaultMonth, TransactionJDBCRepository.latest]

**Erros.** Todas as chaves `transaction.*` citadas existem, menos:

| Chave nova | pt-BR | en-US |
|---|---|---|
| `transaction.split.memo_too_long` | `O nome do item deve ter no máximo {max} caracteres` | `The name of an item must have at most {max} characters` |

**Testes** (cartão "BTG" sob "Cartões de Crédito", mercado = "Moradia/Supermercado", compra em 2026-11-10).

- Remover duas vezes → `Transação não encontrada <id>`. [T: TransactionUseCaseTest.aTransactionThatIsGoneIsNotFound]
- Despesa → despesa → `transaction.balance.involve`. [T: …WithoutAnAssetOrALiability…]
- Pernas (−10, 10), (10, −10), (0, 10) → `transaction.split.not_positive`. [T: …splitShouldBeGraterThanZero]
- Nome de 80 aceita, 81 → `name.too_long {max=80}`; nome `"   "` → `name.blank`; descrição `"   "` → `description.required`.
- Criada sem nome: editar sem descrição → `name_or_description`; criada com nome "T1": editar sem descrição aceita, descrição e
  nota nulas, valor 20,00. [T: …transactionMustHaveEitherNameOrDescription]
- Sem perna de destino → `splits.min`; mesma conta dos dois lados → `account.repeated`; descrição 81 → `description.too_long`;
  nota 501 → `annotation.too_long`; 10.000.000.000,00 → `split.too_large` (`max` = R$ 9.999.999.999,99); 80/500 e o máximo aceitam.
  [T: EntryRulesApiTest.eachRuleOfTheEntry…, …whatFitsTheColumns…]
- Planejada de 10 em 2026-03-10: editar sem a marca mantém planejada; editar com `realized=true` realiza. [T: PlannedTransactionsTest]
- Plano 3 de 300: pernas `1 −100 2026-11-10`, `1 100`, `2 −100 2026-12-10`, `2 100`, `3 −100 2027-01-10`, `3 100`. Plano 3 de 100:
  33,34 / 33,33 / 33,33. [T: InstallmentTransactionsTest.eachInstallmentIsAPair…, …theCentsLeftOver…]
- Vista na parcela 3 de 10, 960, visto em 2026-11-08: data 2026-09-08, 16 pernas, primeira `3 −120 2026-11-08`, última `10 120 2027-06-08`. [T: …seenFirstAtInstallmentK…]
- Plano 1 e 1000 → `installments.range {max=999}`; (3, first 4) e (3, first 0) → `installments.first {max=3}`; 3 pernas → `installments.splits`;
  0,02 em 3 → `installments.too_small {count=3}`; reenviar parcela 4 de 3 → `installment.not_found {number=4}`. [T: …aPlanThatDoesNotFitIsRefused]
- Plano com (saída, saída), parcela numerada, valores negativos, (100, 50) → recusa; (entra 300, sai 300) em qualquer ordem aceita. [T: InstallmentRulesTest.aPlanTakesOnlyTheTwoLegs…]
- Reenviar parcela com 0 e com máximo + 1 → recusa. [T: …anInstallmentTakesOnlyAnAmountThatFits]
- Editar com (2, 2), com 4 pernas sem número, com só a parcela 1, com parcelas desequilibradas → recusa. [T: …theLegsOfAPurchaseMustCover…]
- `due` da parcela 2 para 2026-11-25 e depois 2026-11-28: efetiva da parcela 2 = 2026-11-28. [T: …aDueDaySentReplaces…]
- Compra parcelada gravada sem pernas numeradas não é reescrita; gravada com uma perna à vista: reescrever com as 2 pernas do
  total gera 4 pernas. [T: …aStoredPurchaseWithout…, …WithALegPaidAtOnce…]
- Reenviar parcela 2 com 90,00, depois editar com o mesmo total (290,00) mantém 100/90/100; editar com 100,00 redistribui 33,34/33,33/33,33;
  editar sem pernas novas mantém. [T: …anUpdateWithTheSameAmountKeeps…]
- `due` da parcela 2 = 2026-11-25 sobrevive a reescrita com mesmo valor e com 303,00 (`2 −101,00 2026-11-25`). [T: …theDueDayOfAnInstallment…]
- `due` só na perna que sai da parcela 2 → `installments.splits`. [T: …theTwoLegsOfAnInstallmentMustShareTheDueDay]
- Cartão: trocar o destino só da parcela 2 → `installments.accounts`; trocar de todas aceita. [T: …theAccountsAreOfTheWholePurchase…]
- Banco: trocar a origem só da parcela 2 aceita (origens [Santander, Outro]). [T: …paidFromABankEachInstallment…]
- Banco: acrescentar parcela 5 (pula a 4) ou 1000 → `installments.splits`; acrescentar 4 e 5 → 5 parcelas, 10 pernas; no cartão,
  acrescentar a 4 → recusa. [T: …newInstallmentsComeAfterTheLast…]
- Editar com `realized=false` mantendo as marcas das pernas → transação planejada. [T: …aChangeOfTheWholeTransactionPrevails…]
- Pernas digitadas 1..3 → 3 parcelas; só 1 → à vista; (1, 3), parcela em branco, dois `due` na parcela 2, conta diferente na
  parcela 2 do cartão → recusa; parcela 1000 → `installments.range`. [T: EntryRulesApiTest.thePurchaseTypedLineByLine…, …installmentsThatDoNotHoldTogether…]
- Cartão em 2 parcelas com itens "Shorts" e "Meias" de 25,00 em cada parcela: memos preservados na ordem. [T: …aCardPurchaseInInstallmentsKeepsTwoItems…]
- Estorno (plano 2, 200,00, compra 2027-02-05, crédito 2027-03-10): parcela 1 → PARTIAL, 2 pernas de estorno com efetiva 2027-03-10;
  1 e 2 → WHOLE e os ids do primeiro estorno mantidos; parcela 1 movida para 2027-02-05 → um estorno nessa data; spec vazio → NONE.
  [T: ReversalTransactionsTest.aReversalMirrors…]
- À vista estornada com parcela 0 → WHOLE, pernas de estorno sem parcela com efetiva 2027-03-10, compra com efetiva 2027-02-05. [T: …aTransactionPaidAtOnce…]
- Estornar parcela 3 de 2 → recusa e nada muda. [T: …anInstallmentThatIsNotThere…]
- Reembolso do item "Fone" numa compra sem esse memo → `transaction.refund.item {item=Fone}`. [T: ItemRefundTest]
- Compra parcelada com parcela 2 estornada: renomear aceita e mantém PARTIAL e valor 300; reescrever com total 600 → recusa;
  reenviar parcela 2 → `reversal.changed`. [T: StatementRulesApiTest.theEditionOfAReversedPurchase…]
- Congelada: criar com conta sob grupo inativo → `A conta "Banco A" está inativa…`; reativar e criar aceita; transação que já
  move "Mercado" congelado é editada e removida; editar trazendo "Jogos" congelado → recusa. [T: AccountInactiveTest]
- Mês padrão: sem transações → mês de `today`; com uma em `today − 3 meses` e outra em `today + 2 meses` → `today − 3 meses`,
  tanto para a raiz ASSET quanto para "Mercado". [T: StatementUseCaseTest.theDefaultMonth…]

**Passos.** (1) `leg.zig` e `transaction.zig` (derivados puros); (2) `installments.zig`; (3) `check.zig` com as regras 8–29;
(4) `transactions.zig` com `create`/`delete`; (5) `revision.zig` e `update`; (6) `updateInstallment`; (7) `reversal.zig`;
(8) regra de congelada; (9) chave nova; (10) testes na ordem acima; (11) `AGENTS.md`.

**Pronto.** Regras 1–52 com os casos do Java portados; 100 %.

**Riscos e decisões.** É a maior etapa: dividir em dois PRs se passar do razoável (criar/remover/plano; edição/estorno). O
"casamento" de pernas guardadas por id/posição/conta (`TransactionJDBCRepository.replaced`) só servia para preservar
`created_at` e o item de projeto; aqui o vínculo com projeto é por id de perna (E1.9) e a regra 6 precisa da perna substituída
— [P] casar por id, depois por (posição, conta), depois por posição se parcelada, como o Java.

---

## E1.4 Livro e fechamento (`accounting`)

**Feito** ✅. `ledger`, `closing`, `removal`; os testes de exclusão estão em `accounting_closing_test.zig`.

**Objetivo.** `Ledger` como raiz de tudo de um dono; fechamento mensal; exclusão de conta com rebase (que precisa das
transações e do fechamento).

**Depende de.** E1.2, E1.3.

**Arquivos.** `accounting/ledger.zig` (`Ledger`, `close`, `closed`), `accounting/closing.zig` (regras do mês fechado),
`accounting/removal.zig` (excluir conta), testes `accounting_closing_test.zig`, `accounting_removal_test.zig`.

```zig
pub const Ledger = struct {
    id: Id, chart: Chart, transactions: Transactions, closed: ?YearMonth = null,
    // E1.8+: budgets, projects, rules, settings — cada área em seu struct, para respeitar fields ≤ 20
    pub fn close(self: *Ledger, period: ?YearMonth) void;
};
pub fn openDay(ledger: *const Ledger, day: Date) Outcome(void);                  // ledger.closed {year, month}
pub fn allowCreate(ledger: *const Ledger, tx: *const Transaction) Outcome(void);
pub fn allowUpdate(ledger: *const Ledger, stored: *const Transaction, updated: *const Transaction) Outcome(void);
pub fn allowInstallment(ledger: *const Ledger, updated: *const Transaction, installment: u16) Outcome(void);
pub fn allowReverse(ledger: *const Ledger, stored: *const Transaction, reversed: *const Transaction) Outcome(void);
pub const DeleteSpec = struct { account: Id, rebase: ?Id };
pub fn deleteAccount(ledger: *Ledger, a: Allocator, spec: DeleteSpec) Allocator.Error!Outcome(void);
```

**Regras.**

1. Fechar um mês substitui o anterior; fechar `null` reabre; qualquer mês é aceito. [J: LedgerUseCaseImpl.close, LedgerRepository]
2. Dia fechado = dia ≤ último dia do mês fechado. [J: LedgerTransactionRules.closed]
3. Criar: a menor data efetiva das pernas (sem pernas: a data) fechada → regra `ledger.closed {year, month}`; depois a regra de
   congelada (E1.3 regra 30). [J: LedgerTransactionRules.create/open]
4. Editar: primeiro congelada (E1.3 regra 31); depois, se alguma perna guardada ou nova tem efetiva (calculada com a data da
   guardada) fechada, só passa se: a guardada é parcelada; `descrição ?? nome`, nota e `realized` iguais; o que as pernas
   fechadas movem (por parcela, direção, conta e dia, somado) é igual antes e depois; e toda marca explícita de perna fechada
   enviada é igual à de antes (`perna.realized ?? transação.realized`, combinadas com E por parcela). [J: LedgerTransactionRules.update/unclosed/sameHeader/unchanged/moved]
5. Reenviar parcela: recusado se a efetiva da primeira perna de compra dessa parcela está fechada. [J: …update(Transaction, int)]
6. Estornar: recusado se algum estorno/reembolso acrescentado ou retirado (chave: tipo, parcela, direção, conta, valor, dia, memo)
   tem efetiva fechada. [J: …reverse/movement]
7. Remover: menor efetiva fechada → recusa. [J: …delete]
8. Recusa por fechamento leva `year` (plain) e `month` (code, dois dígitos): "Posição fechada até 2026/10". [J: …refusal]

Excluir conta [J: AccountUseCaseImpl.delete/rebase/remove, LedgerAccountRules.rebase, BudgetAccountRebased]:

9. Inexistente → `account.not_found`; raiz → `account.root.not_deletable`.
10. Subárvore = a conta e as descendentes; `n` = transações distintas com perna na subárvore.
11. `n > 0` e sem destino → `account.rebase.required {count=n}`; destino inexistente → `account.not_found`; destino na
    subárvore → `account.rebase.within`; destino FINANCE ou com filhas → `account.rebase.not_ledger`; destino congelado →
    `account.rebase.inactive`; mês fechado e alguma perna da subárvore com efetiva fechada → `ledger.closed`.
12. Move as pernas da subárvore para o destino, no lugar (só a conta muda). Depois, se o destino é orçável (raiz com
    `evolution`), os orçamentos seguem (E1.8 regra 7). Apaga das mais fundas para cima.
13. Cascata das tabelas: itens de projeto das contas apagadas somem e as pernas neles saem do projeto (E1.9), regras de
    categoria delas somem (E1.11), itens de orçamento delas somem. [J: V1__account.sql `on delete cascade`, V2__category_rule.sql]
14. Contar transações de uma conta (para a tela de exclusão) = `n` da regra 10. [J: LedgerUseCaseImpl.transactions]

**Erros.** `ledger.closed`, `account.root.not_deletable`, `account.rebase.required`, `account.rebase.within`,
`account.rebase.not_ledger`, `account.rebase.inactive` — todas existem.

**Testes.**

- Fechado 2026-10: criar em 2026-01-05, 2026-10-01 e 2026-10-31 → `Posição fechada até 2026/10`; em 2026-11-01 aceita.
  [T: EntryRulesApiTest.anEntryUpToTheLastDayOfTheMonthClosed…]
- Uma de 2026-10-15 e outra de 2026-11-02, fechar 2026-10: renomear a primeira → recusa e nada muda; a segunda renomeia e remove. [T: …anEntryUpToTheMonthClosedIsNotRewritten…]
- Compra 3× de 300 em 2026-11-10, fechar 2026-11: renomear, remover, reenviar parcela 1, criar outra igual → recusa; reenviar
  parcela 2 com 90,00 aceita. [T: InstallmentTransactionsTest.aMonthClosedLocksTheWholePurchase…]
- Mesma compra, fechado 2026-11: mudar valor da parcela 1, `due` da 1 para 2026-12-01, `due` da 2 para 2026-11-25, total 600,
  ou marcar a transação planejada → recusa; mudar a parcela 2 para 90,00 com as pernas aceita. [T: …aMonthClosedStillLetsTheInstallmentsAfter…]
- Mesma compra, fechado 2026-10: `due` da parcela 1 para 2026-10-31 → `…2026/10`; regravar igual aceita. Fechado 2026-11: nota
  nova, ou marcar a parcela 1 como não realizada → recusa; regravar igual aceita. [T: …withAMonthClosedTheHeader… (parte sem projeto)]
- Excluir "Lazer" (com "Restaurantes" usado em 1 transação): sem destino → `A conta tem 1 lançamentos…`; destino "Restaurantes" ou
  "Lazer" → `rebase.within`; destino "Alimentação" (grupo) ou o banco → `rebase.not_ledger`; fechado 2026-10 com destino
  "Alimentação/Restaurante" → `…2026/10`; fechado 2026-09 → aceita, a transação vai para o destino e "Lazer" some. [T: ChartRulesApiTest.theTransactionsOfADeletedGroup…]
- Destino congelado → `account.rebase.inactive`. [T: AccountInactiveTest.theTransactionsOfADeletedAccount…]
- Destino inexistente → `account.not_found`, nada muda. [T: AccountDeleteRebaseTest.anAccountThatIsGone…]
- Excluir conta ASSET com transação para outra ASSET (não orçável) → a outra passa a ter 1 transação. [T: …anAccountNoBudgetPlans…]
- Excluir a raiz → `account.root.not_deletable`. [T: ChartRulesApiTest.aGroupIsNeither…]

**Passos.** (1) `Ledger` agregando `Chart` e `Transactions`; (2) `closing.zig` e ligação nos casos de uso da E1.3 (cada um
passa a receber `*Ledger`); (3) `removal.zig`; (4) testes; (5) `AGENTS.md`.

**Pronto.** Mexer em período fechado é recusado com `ledger.closed`; os casos acima verdes.

**Riscos.** A cascata da regra 13 depende de E1.8/E1.9/E1.11: [P] cada uma dessas etapas acrescenta seu passo a
`deleteAccount` e um teste.

---

## E1.5 Eventos — **toda a etapa é proposta [P]; não existe no Java**

**Feito** ✅. `event/{hlc,event,codec,reduce,replica,snapshot,apply_accounts,apply_transactions,apply_projects}.zig`, testes em `event_test.zig` (formato travado, permutações, convergência). Sem `decide.zig`: os casos de uso só decidem e quem aplica são `chart.put`, `transactions.put`/`remove` e `removal.apply`. Sem `conflict.zig`: a fila é `replica.held`.

**Objetivo.** Toda mudança das etapas anteriores (e das seguintes) vira um evento; o estado do livro é a redução dos eventos.
Base do diário local (E1.6) e da sincronização (Fase 7).

**Depende de.** E1.1–E1.4. As etapas E1.8, E1.9, E1.11 e E1.13 acrescentam seus tipos de evento ao chegarem.

**Arquivos.**

| Arquivo | Conteúdo |
|---|---|
| `domain/src/main/event/hlc.zig` | relógio lógico híbrido |
| `domain/src/main/event/event.zig` | `Event`, `Header`, `Payload` (união) |
| `domain/src/main/event/codec.zig` | binário canônico: `encode`, `decode` |
| `domain/src/main/event/reduce.zig` | `apply`, `reduce` |
| `domain/src/main/event/decide.zig` | casos de uso → evento (`decide(ledger, command) → Outcome(Payload)`) |
| testes `event_hlc_test.zig`, `event_codec_test.zig`, `event_reduce_test.zig` | |

**Desenho.**

Relógio lógico híbrido (Kulkarni et al., 2014):

```zig
pub const Hlc = packed struct(u64) { counter: u16, wall_ms: u48 };   // comparar como u64 = (wall_ms, counter)
pub const Clock = struct {
    last: Hlc = .{ .counter = 0, .wall_ms = 0 },
    pub fn tick(self: *Clock, now_ms: u64) error{ClockOverflow}!Hlc;            // evento local
    pub fn witness(self: *Clock, remote: Hlc, now_ms: u64) error{ClockOverflow}!Hlc;   // evento recebido
};
```

- `tick`: `l = max(last.wall, now)`; se `l == last.wall`, `counter + 1`, senão `counter = 0`.
- `witness`: `l = max(last.wall, remote.wall, now)`; counter = `max(last.c, remote.c) + 1` se os três empatam em `l`,
  `last.c + 1` se só `last`, `remote.c + 1` se só `remote`, 0 se `now` venceu.
- Contador estoura 65535 → `error.ClockOverflow` (testável); relógio físico muito adiantado no remoto (> 1 h) [P] é aceito
  mesmo assim (o HLC absorve), mas registrado em log.

Evento:

```zig
pub const Header = struct { id: Id, ledger: Id, device: Id, hlc: Hlc };
pub const Event = struct { header: Header, payload: Payload };
pub const Payload = union(enum(u8)) {
    ledger_created: struct { roots: [5]Id } = 1,
    account_created: struct { id: Id, parent: Id, name: []const u8, type: Type } = 2,
    account_changed: struct { id: Id, parent: ?Id, name: []const u8, type: Type } = 3,
    account_frozen: struct { id: Id, inactive: bool } = 4,
    account_deleted: struct { id: Id, rebase: ?Id } = 5,
    transaction_written: Transaction = 6,          // a transação inteira, já validada (create/update/parcela/estorno)
    transaction_deleted: struct { id: Id } = 7,
    ledger_closed: struct { period: ?YearMonth } = 8,
    // E1.8: budget_saved = 9; E1.9: project_* 10–15, item_linked 16; E1.11: rule_* 17–19, rule_used 20; E1.13: setting_changed 21
};
```

Princípios:

1. **Decidir e aplicar separados.** Os casos de uso das etapas anteriores passam a ter duas metades: `decide` (lê o estado,
   aplica as regras, devolve `Outcome(Payload)`) e `apply` (muda o estado, só falha por memória). Validar só em `decide`:
   evento é fato.
2. **Eventos de estado inteiro por entidade** (a transação inteira, a conta inteira): a última escrita vence por HLC; não há
   "diff" a reordenar.
3. **Ordem total** = `(hlc, device, id)`. `reduce(eventos)` ordena, descarta ids repetidos e aplica um a um. Por isso
   repetidos ou fora de ordem dão o mesmo estado (o "Pronto" do plano).
4. **Aplicação sem recusa, com regras de convergência** (não há com quem discutir depois que dois dispositivos divergem):
   - escrita de entidade cujo id foi apagado por evento anterior na ordem: ignorada (apagar vence) **[D]**;
   - `account_changed` que criaria ciclo: o pai não muda (nome e tipo mudam);
   - `account_deleted`: move as pernas da subárvore para `rebase` naquele ponto da ordem e grava um redirecionamento
     `apagada → rebase`; `transaction_written` posterior na ordem que use conta apagada usa o redirecionamento; sem
     redirecionamento (apagada sem transações), a transação vai para a fila de conflitos **[D]**;
   - sequência da conta = ordem de aplicação (`max + 1`), igual em todos os dispositivos porque a ordem é total;
   - nomes repetidos depois de mesclar são aceitos (o Java já aceita nome repetido que exista).
5. **Incremental.** O livro guarda a chave do último evento aplicado. Evento novo com chave maior: aplica direto. Menor
   (chegou atrasado pela sincronização): refaz a redução a partir do último snapshot anterior a ele (E1.6), ou do zero.

Formato binário canônico (mesmo evento → mesmos bytes):

| Campo | Codificação |
|---|---|
| versão do formato | `u8` = 1 |
| tipo | `u8` = tag de `Payload` |
| `id`, `ledger`, `device` | 16 bytes cada |
| `hlc` | `u64` little-endian |
| inteiros | little-endian de largura fixa (`u16`, `u32`, `i64` para centavos) |
| `Date` | `i32` = `serial` (dias desde 1970-01-01); `YearMonth` = `u16` ano + `u8` mês |
| texto | `u16` tamanho em bytes + UTF-8 (≤ 2000 bytes: 500 caracteres × 4) |
| opcional | `u8` 0/1 + valor |
| lista | `u16` quantidade + itens |
| `bool`/enum | `u8` |

`decode` recusa: versão desconhecida (`error.UnknownVersion`), tipo desconhecido (`error.UnknownEvent`), fim antes da hora
(`error.Truncated`), sobra no fim (`error.Trailing`), UTF-8 inválido, enum fora da faixa, data inválida (`error.Invalid`).
O texto decodificado aponta para o buffer de entrada; `apply` copia para a memória do livro.

**Fila de conflitos [D].** Evento é fato, mas dois casos não entram no estado: lançamento offline em mês que outro
dispositivo fechou, e perna em conta apagada sem destino. A transação fica retida, fora dos saldos, até o usuário reabrir o
mês, mudar a data ou escolher outra conta; a resolução é um evento, e todos os dispositivos convergem. Arquivo:
`event/conflict.zig`; tela na E3.7.

A definir na implementação **[P]**: pela ordem `(hlc, device, id)`, um lançamento com HLC menor que o do fechamento é
aplicado antes dele e não seria retido. Para reter, `ledger_closed` precisa levar o vetor de versões que o dispositivo
conhecia ao fechar; fica retido o lançamento no período que não está nesse vetor.

**Regras de negócio.** Nenhuma nova: as das etapas E1.2–E1.4 ficam em `decide`.

**Erros.** Erros de decodificação são falha técnica, não mensagem de negócio (nenhuma chave). [P] Se um evento de versão mais
nova chega, o client pede atualização (chave `event.newer` — pt `Este livro foi gravado por uma versão mais nova do Dracma;
atualize o aplicativo.` / en `This ledger was written by a newer version of Dracma; update the app.`), criada só quando a
Fase 7 a usar.

**Testes.**

- HLC: `tick(1000)` duas vezes → (1000,0), (1000,1); relógio voltando (`tick(900)`) → (1000,2); `witness((2000,5), 1500)` → (2000,6);
  `witness((500,9), 3000)` → (3000,0); contador 65535 + `tick` no mesmo ms → `error.ClockOverflow`.
- Codec: ida e volta de cada `Payload` (com texto acentuado, opcionais presentes e ausentes, lista vazia e cheia); bytes
  esperados fixos de um `account_created` (teste de ouro, trava o formato); cada erro de `decode` com um buffer montado à mão.
- Reduce: lista de ~20 eventos cobrindo criar contas, criar/editar/estornar/remover transação, fechar mês; o estado de
  `reduce(lista)` = `reduce(permutação)` = `reduce(lista ++ lista)` para 50 permutações com semente fixa; comparação pelo
  hash do snapshot canônico (E1.6).
- Convergência: dois dispositivos editam a mesma transação; o de HLC maior vence nos dois lados. Um apaga a conta com rebase,
  o outro lança nela "antes" (HLC menor) e "depois" (HLC maior): nos dois casos as pernas terminam no destino.
- Movimentos cruzados que formariam ciclo (A sob B num dispositivo, B sob A no outro): o segundo na ordem não muda o pai.
- `decide` devolve exatamente as recusas das etapas anteriores (os testes delas passam a chamar `decide` + `apply`).

**Passos.** (1) `hlc.zig`; (2) `event.zig` e `codec.zig` com teste de ouro; (3) refatorar os casos de uso de E1.2–E1.4 em
`decide`/`apply` sem mudar comportamento (os testes antigos são a rede); (4) `reduce.zig`; (5) testes de permutação e
convergência; (6) `AGENTS.md` do domínio com o formato.

**Pronto.** Eventos repetidos ou fora de ordem dão o mesmo estado; formato travado por teste de ouro.

**Riscos.** Regras de negócio que deixam de valer depois de mesclar (mês fechado num dispositivo e
lançamento antigo no outro vai para a fila de conflitos; dois nomes iguais e total de reembolsos passando da compra são
aceitos como fato). Eventos de estado inteiro custam mais bytes por edição pequena (aceitável no volume de finanças pessoais).

---

## E1.6 Diário local (`client/store`) — **proposta [P]; não existe no Java**

**Feito** ✅. `client/src/main/store/{record,journal,snapshot,settings}.zig` e `client/src/test/{all,store_test}.zig`; chaves `store.corrupt` e `store.version` criadas. `compact` só vale com um dispositivo.

**Objetivo.** Guardar os eventos do livro num arquivo só de acréscimo, resistente a escrita cortada, com compactação.

**Depende de.** E1.5.

**Arquivos.**

| Arquivo | Conteúdo |
|---|---|
| `client/src/main/store/record.zig` | moldura de registro: `frame`, `scan` (puros, sobre bytes) |
| `client/src/main/store/journal.zig` | arquivo: `open` (recupera), `append`, `close` |
| `client/src/main/store/snapshot.zig` | snapshot canônico do estado, `compact` |
| `client/src/test/all.zig` (novo), `store_record_test.zig`, `store_journal_test.zig`, `store_snapshot_test.zig` | |

**Formato.**

```
journal.bin = cabeçalho + registro*
cabeçalho   = "DRJ1" (4) | versão u16 = 1 | reservado u16 = 0 | livro Id (16) | geração u64           (32 bytes)
registro    = tamanho u32 LE | crc32 u32 LE (do evento) | evento (codec da E1.5)
snapshot.bin = "DRS1" (4) | versão u16 | reservado u16 | livro Id | geração u64 | crc32 u32 | tamanho u32 | corpo
```

- CRC-32 = `std.hash.Crc32` (CRC-32/ISO-HDLC). Tamanho 0 ou > 1 MiB é inválido (protege de lixo).
- `scan(bytes)` devolve o fim do último registro íntegro e a lista de fatias de eventos; para no primeiro registro com
  cabeçalho curto, corpo curto, tamanho inválido ou CRC errado.
- `open`: lê o cabeçalho (magia ou versão desconhecida → erro), faz `scan`, **trunca** o arquivo no fim íntegro
  (`File.setLength`) e `File.sync`; devolve quantos bytes descartou (para log).
- `append(eventos)`: monta os registros num buffer, `writePositionalAll` no fim, `sync` uma vez por comando **[D]** (um caso de uso
  pode gerar mais de um evento: entrada = transação + vínculos de projeto).
- Snapshot: corpo = sequência canônica de eventos "de estado" (um por entidade viva, na ordem que reproduz sequências) +
  vetor de versões (`device → maior HLC`) + chave do último evento. Reaproveita o codec da E1.5, sem um segundo formato **[D]**.
- `compact`: grava `snapshot.tmp`, `sync`, `rename` para `snapshot.bin`, `sync` do diretório; cria `journal.tmp` com geração
  + 1, `rename` para `journal.bin`. Na abertura, diário com geração < snapshot é descartado (já está no snapshot).
- Só compacta eventos "estáveis" (antes da Fase 7: todos; depois: até o cursor confirmado pelo servidor), senão um evento
  remoto atrasado não teria onde ser reordenado (E1.5, princípio 5).

**Erros.** Arquivo de outra versão ou de outro livro: [P] chaves novas `store.version` (pt `O diário local foi gravado por
uma versão mais nova do Dracma.` / en `The local journal was written by a newer version of Dracma.`) e `store.corrupt`
(pt `O diário local está danificado e não pôde ser lido.` / en `The local journal is damaged and could not be read.`).
Truncamento de cauda é silencioso para o usuário (só log).

**Testes.**

- `scan` de 3 registros íntegros → 3; cortar o último em cada posição possível (do 1º byte do tamanho ao último do corpo) →
  2 registros e fim = início do 3º; trocar um byte do corpo do 2º → 1 registro; tamanho 0 e tamanho 2 MiB → para ali.
- `open` num diário cortado ao meio (escrito com `std.testing.tmpDir`) recupera tudo até o último íntegro, trunca o arquivo
  e um `append` seguinte fica legível. (O "Pronto" do plano.)
- Cabeçalho com magia errada → `store.corrupt`; versão 2 → `store.version`; livro diferente → recusa.
- `compact` e reabrir dão o mesmo estado (hash do snapshot canônico) que reduzir o diário inteiro; queda simulada entre os
  passos (arquivos `.tmp` deixados para trás, diário de geração antiga) reabre no estado certo.
- Falta de memória e falha de E/S: `failing_allocator`; E/S por arquivo somente-leitura no `tmpDir`.

**Passos.** (1) `record.zig` puro com testes; (2) `client/src/test/all.zig`; (3) `journal.zig`; (4) `snapshot.zig` e
`compact`; (5) testes de queda; (6) `module/dracma/src/main/infrastructure/ui/AGENTS.md` (seção `store/`, hoje `persistence/`).

**Pronto.** Escrita cortada no meio recupera tudo até o último registro íntegro; compactar não muda o estado.

**Riscos.** `sync` por comando pode ser lento em Android (Fase 9): medir lá. Cifra (E8.2) muda a moldura (nonce + tag por
registro): deixar o campo `reservado` do cabeçalho para a flag de cifra.

---

## E1.7 Extrato e saldos (`accounting`, `StatementUseCase`)

**Feito** ✅. `accounting/{statement,period,installment_plan}.zig`, testes em `accounting_statement_test.zig`. Fixture do Java: ver "Fixture do Java" abaixo.

**Objetivo.** Extrato de conta com extrato (e subcontas) por mês ou ano: saldo inicial, pendente, linhas, aumentos,
reduções e saldo final, com o sinal do tipo.

**Depende de.** E1.4 (efetiva, realizadas, árvore).

**Decidido [D].** Entra aqui o cálculo de parcelamentos (a pagar por mês, `InstallmentsApi` do Java), com teste; a tela é da
E3.7. A fixture de comparação é gravada por um teste novo no projeto Java, sobre um livro sintético.

**Arquivos.** `accounting/statement.zig`, `accounting/period.zig` (pernas de um período, saldos de abertura), testes
`accounting_statement_test.zig`.

```zig
pub const Line = struct { tx: *const Transaction, legs: []const Leg };   // só as pernas do período
pub const Statement = struct {
    account: Id, first: Date, last: Date, opening: Money, pending: Money, lines: []const Line,
    pub fn value(self: *const Statement, ledger: *const Ledger, line: Line) Money;
    pub fn valueOf(self: *const Statement, ledger: *const Ledger, line: Line, reversal: bool) Money;
    pub fn increases(self: *const Statement, ledger: *const Ledger) Money;
    pub fn decreases(self: *const Statement, ledger: *const Ledger) Money;
    pub fn closing(self: *const Statement, ledger: *const Ledger) Money;
    pub fn counterparts(self: *const Statement, ledger: *const Ledger, a: Allocator, line: Line) ![]const Id;
};
pub fn month(ledger: *const Ledger, a: Allocator, account: Id, m: YearMonth) Allocator.Error!Outcome(Statement);
pub fn year(ledger: *const Ledger, a: Allocator, account: Id, y: u16) Allocator.Error!Outcome(Statement);
pub fn effect(ledger: *const Ledger, account: Id, net: Money) Money;     // inverte em INCOME/EQUITY (tipo contábil)
```

**Regras.**

1. Só conta cujo **próprio** tipo tem extrato (FINANCE); inexistente ou sem extrato → regra `statement.not_allowed`.
   [J: StatementUseCaseImpl.statement]
2. Período: mês (1º ao último dia) ou ano (01/01 a 31/12). [idem]
3. Escopo = a conta e as subcontas. [idem]
4. Efeito de uma perna no saldo da sua conta: entra = +, sai = −; invertido se o tipo contábil da conta é `reversed`
   (INCOME, EQUITY). [J: Statement.effect]
5. Saldo inicial = soma dos efeitos das pernas **realizadas** (marca da perna) do escopo com efetiva < primeiro dia; pendente
   = idem das planejadas. [J: StatementUseCaseImpl.statement, TransactionJDBCRepository.opening]
6. Linhas: transações com alguma perna no escopo (em qualquer data) e com pernas (de qualquer conta) de efetiva no período;
   cada linha traz **só as pernas do período**; a marca da linha é "todas essas pernas realizadas".
   [J: TransactionJDBCRepository.touching, TransactionRowMapper]
7. Ordem: data da compra decrescente, depois ordem de primeira escrita decrescente. [idem]
8. Valor de uma linha = soma dos efeitos das suas pernas no escopo; `valueOf(reversal)` separa estornos/reembolsos da compra.
   [J: Statement.value]
9. Aumentos/reduções: só linhas realizadas; compra e estorno de cada linha contam separados (positivo → aumento, negativo →
   redução); final = inicial + aumentos + reduções. [J: Statement.sum/closing]
10. Contrapartes: contas das pernas fora do escopo, sem repetir. [J: Statement.counterparts]
11. [P] Saldo projetado (que a tela do Java soma na camada web): inicial + pendente + todas as linhas, realizadas ou não.

**Erros.** `statement.not_allowed` (existe).

**Testes.**

- Conta BANK aceita; despesa e o grupo "Contas Bancárias" (ASSET) → `A conta não gera extrato`; ano do grupo → recusa. [T: StatementUseCaseTest.allowStatement, …theYearIsRefused…]
- Ano 2026 do banco: 100,00 entra em 2025-12-31; saem 10,00 em 2026-01-01, 20,00 em 2026-12-31, 40,00 em 2027-01-01 → primeiro
  2026-01-01, último 2026-12-31, inicial 100,00, linhas [dezembro, janeiro], final 70,00. [T: …theYearRunsFromJanuary…]
- Cartão, compra 3× de 300 em 2026-11-10: em 2026-11, 2026-12 e 2027-01 a linha é a compra, data 2026-11-10, valor −100,00;
  inicial de dezembro −100,00; final de janeiro −300,00. [T: InstallmentTransactionsTest.eachInstallmentIsAPair…]
- Compras "Amazon" 3× 300 (2026-11-10), "Farmácia" 50 (2026-12-05), "Loja" 2× 400 (2026-12-20): dezembro lista Loja, Farmácia,
  Amazon e fecha em −450,00. [T: …theStatementListsByPurchaseDate…]
- Vista na parcela 3 de 10 (960) em 2026-11-08: final de 2026-11 = −120,00. [T: …seenFirstAtInstallmentK…]
- `due` da parcela 2 antecipado para 2026-11-25: final de novembro −200,00 e dezembro sem linhas. [T: …theDueDayOfAnInstallment…]
- Banco: salário 1000 realizado em 2027-01-05; "Luz" 40 planejada em 2027-02-20; "Mercado" 300 realizado em 2027-03-01;
  "Aluguel" 30 planejado em 2027-03-31; 50 em 2027-04-01. Março realizado: (1000, 0, −300, 700); projetado: (960, 0, −330, 630);
  linhas [Aluguel, Mercado]. [T: StatementRulesApiTest.theOpeningSums…]
- Compra 3× 300 no cartão (2027-02-05), parcela 2 estornada: em 2027-02 situação PARTIAL e valor −100,00; em 2027-03, 0,00.
  Todas estornadas: WHOLE e 0,00 em fevereiro e março. [T: …aPurchaseReversedWholeOrInPart…]
- As três estornadas com crédito em 2027-03-10: fevereiro −100,00; março 200,00; abril final 0,00. [T: …theReversalCountsOnTheDay…]
- Compra de 100 com item "Shorts", reembolso de 25 em 2027-02-20: fevereiro PARTIAL, −75,00. [T: …aRefundOfAnItemCreditsTheCard…]

**Passos.** (1) pernas por período e abertura em `period.zig`; (2) `statement.zig`; (3) testes; (4) fixture (abaixo);
(5) `AGENTS.md`.

**Pronto.** Os casos acima e a fixture de referência batem.

**Riscos e decisões.** "Mesmos números do dracma para uma fixture exportada dele": o Java não tem exportador. [P] Escrever no
Java um teste que monta um livro sintético (sem dado real, repositório público), roda extrato, evolução e patrimônio e grava os
números num arquivo de texto; o mesmo livro é montado no Zig por eventos e comparado. Regra 6 tem uma esquisitice do Java:
uma transação com perna do escopo fora do período e perna de outra conta no período aparece com valor 0 — portar igual e
registrar em teste.

---

## E1.8 Orçamento (`budget`)

**Feito** ✅. `budget/budget.zig`, evento e rebase na exclusão; testes em `budget_test.zig`.

**Objetivo.** Um orçamento por ano e livro; itens por conta folha de receita/despesa e mês; salvar substitui; segue a conta
na exclusão.

**Depende de.** E1.4 (e E1.5 para o evento `budget_saved`). O "realizado" do previsto × realizado vem da E1.10.

**Arquivos.** `budget/budget.zig` (`Budget`, `Item`, `Budgets`, `save`, `get`, `rebase`), testes `budget_test.zig`.

```zig
pub const Item = struct { account: Id, month: u8, amount: Money };
pub const Budget = struct { year: u16, items: []const Item };
pub fn get(budgets: *const Budgets, year: u16) Budget;                        // vazio se não houver
pub fn save(ledger: *Ledger, a: Allocator, budget: Budget) Allocator.Error!Outcome(void);
pub fn plans(chart: *const Chart, account: Id) bool;                          // raiz com evolution
pub fn rebase(budgets: *Budgets, a: Allocator, accounts: []const Id, into: Id) Allocator.Error!void;
```

**Regras.**

1. Ano fora de 1900..9999 → validação `budget.year.range {min=1900, max=9999}`. [J: BudgetUseCaseImpl.year, Budget.YEAR_MIN/MAX]
2. Algum valor ≤ 0 → `budget.item.not_positive`. [J: …items]
3. Algum valor > 999.999.999.999 → `budget.item.too_large {max=money}`.
4. Par (conta, mês) repetido → `budget.item.repeated`.
5. Conta inexistente, cuja raiz não tem `evolution` (não é INCOME/EXPENSE) ou que tem filhas → `budget.item.account {account=id}`
   (a primeira na ordem dos itens). Congelada não é checada; a raiz sem filhas passaria. [J: …plannable, Budget.plans]
6. Salvar substitui todos os itens do ano; ano sem orçamento lê vazio. [J: …save/budget, BudgetJDBCRepository.write]
7. Exclusão de conta: se o destino é orçável (`plans`, que só olha a raiz), soma por orçamento e mês os valores das contas
   apagadas aos do destino, limitado ao máximo; depois os itens das apagadas somem. Destino não orçável: somem. [J: BudgetAccountRebased, BudgetJDBCRepository.rebase]
8. Item continua quando a conta muda de pai ou ganha filhas (é por id); nada o revalida. [J: ausência de regra]

**Erros.** Todas existem.

**Testes.**

- Valor zero em maio → `budget.item.not_positive`; anos 1899 e 10000 → `O ano do orçamento deve ser de 1900 a 9999`; nada salvo. [T: ProjectUseCaseTest.aBudgetPlansOnlyPositiveValues…]
- Mesmo (aluguel, maio) duas vezes → `repeated`; conta inexistente, conta BANK e o grupo "Moradia" → `…sem subcontas: <id>`; nada salvo. [T: …aBudgetPlansOnceAMonth…]
- Salvar (aluguel jan 5,00) e de novo (aluguel mar 7,00): o ano lê só março. [T: ChartRulesApiTest.aBudgetSavedAgainReplaces…]
- 2027: Mercado mai 100, Alimentação mai 50, Mercado jun máx, Alimentação jun máx, Restaurantes mai 10; excluir Mercado com destino
  Alimentação → {Alimentação mai 150, Alimentação jun máx, Restaurantes mai 10}. [T: AccountDeleteRebaseTest.whatTheBudgetsPlan…]

**Passos.** (1) `budget.zig`; (2) evento `budget_saved` no codec e em `reduce`; (3) passo de rebase em `deleteAccount`; (4) testes.

**Pronto.** Casos de `BudgetUseCaseImpl` portados; exclusão de conta move os valores.

**Riscos.** O `AGENTS.md` diz "vazio ou zero não planeja": no Java isso é a tela que descarta antes; o domínio recusa zero (ver divergências).

---

## E1.9 Projetos (`project`)

**Feito** ✅. `project/{project,item,link,entry,report,store}.zig`, testes em `project_test.zig`. O vínculo fica na perna (`Leg.item`).

**Objetivo.** Projetos, grupos de projetos, itens; vínculo por perna; entrada = transação + vínculos, atômica; relatório do
projeto (previsto e usado por item e por grupo de despesa).

**Depende de.** E1.4 (contas, transações, fechamento). [P] O gasto por grupo (`ReportUseCase.spending`) entra aqui, não na
E1.10, para respeitar a ordem do plano.

**Arquivos.** `project/project.zig` (projetos e grupos), `project/item.zig`, `project/link.zig` (vínculos e "novo item"),
`project/entry.zig` (transação + vínculos), `project/report.zig`, testes `project_*_test.zig`.

```zig
pub const Project = struct { id: Id, name: []const u8 };
pub const Group = struct { id: Id, name: []const u8 };
pub const Item = struct { id: Id, project: Id, account: Id, description: []const u8, expected: Money, written: u64 };
pub const Link = union(enum) { on: struct { project: Id, item: ?Id }, fresh: struct { project: Id, id: Id } };
pub const LegLink = struct { leg: Id, link: Link };
pub fn createProject(projects: *Projects, a: Allocator, id: Id, name: []const u8) Allocator.Error!Outcome(Id);
pub fn link(ledger: *Ledger, a: Allocator, tx: Id, links: []const LegLink) Allocator.Error!Outcome(void);
pub fn writeEntry(ledger: *Ledger, a: Allocator, spec: EntrySpec) Allocator.Error!Outcome(Id);   // create/update + link
pub fn report(ledger: *const Ledger, a: Allocator, project: Id) Allocator.Error!Report;
pub fn spending(ledger: *const Ledger, a: Allocator, project: Id, month: ?YearMonth) Allocator.Error![]const GroupSpent;
```

**Regras.**

Projeto e grupo [J: ProjectUseCaseImpl.check, ProjectGroupUseCaseImpl.check]:

1. Nome com `strip`; vazio → validação `project.name.required` / `project.group.name.required`.
2. > 60 → validação `project.name.too_long {max=60}` / `project.group.name.too_long {max=60}`.
3. Outro com o mesmo nome ignorando caixa (não acento) → regra `project.name.repeated {name}` / `project.group.name.repeated {name}`.
4. Inexistente → `project.not_found {id}` / `project.group.not_found {id}`.
5. Listas por nome. [J: ProjectJDBCRepository, ProjectGroupJDBCRepository `order by txt_name`]
6. Projeto em no máximo um grupo; `assign(projeto, grupo|null)`: projeto inexistente → `project.not_found`, grupo inexistente →
   `project.group.not_found`. Excluir o grupo deixa os projetos sem grupo; excluir o projeto tira a filiação. [J: ProjectGroupUseCaseImpl.assign/delete]
7. Excluir projeto: itens somem e as pernas neles ficam sem projeto. [J: ProjectUseCaseImpl.delete]

Item [J: ProjectUseCaseImpl.check(description, account, expected), create/update/delete]:

8. Descrição `strip`; vazia → `project.item.description.required`; < 2 → `project.item.description.too_short {min=2}`;
   > 80 → `transaction.description.too_long {max=80}` (sic: o Java reusa a chave da transação).
9. Esperado ≤ 0 → `project.item.expected.invalid`.
10. Conta fora de `expenses()` (raiz EXPENSE excluída; contas de outras raízes) → regra `project.item.account.invalid`.
11. Validação dos campos antes da busca: projeto inexistente → `project.not_found`; item inexistente (editar/excluir/desvincular) →
    `project.item.not_found {id}`. Itens listados na ordem de criação. Projeto do item nunca muda.
12. Excluir item: as pernas nele saem do projeto; a transação fica. Desvincular (item, id da transação): id inválido ou sem perna no
    item → nada muda, aceita.

Vínculo [J: ProjectUseCaseImpl.link/followed/onItems, EntryItems.of, EntryUseCaseImpl]:

13. Cada perna em no máximo um item; uma transação pode tocar vários projetos.
14. Para cada perna com vínculo, na ordem: projeto inexistente → `project.not_found {id}`; "novo item" agrupa por (projeto, memo);
    item ausente → regra `transaction.item.required` (`leg`); item inexistente ou de outro projeto → `transaction.item.project` (`leg`).
15. Novo item por grupo (projeto, memo): texto = memo, senão descrição, senão nome; gasto por conta de `expenses()`: entra +, sai −;
    esperado = soma; conta = a de maior gasto (empate: a primeira na ordem das pernas); sem conta ou esperado ≤ 0 →
    `project.item.no_expense` (`leg` = primeira perna da linha); descrição cortada em 80 caracteres.
16. Pernas sem vínculo ficam sem projeto. Estornos e reembolsos vão para o item da perna de compra de mesma conta e memo (e mesma
    parcela, se o estorno tem parcela).
17. Entrada (criar/editar transação + vínculos) é atômica: recusa de um desfaz o outro. Estornar mantém só os vínculos das
    pernas de compra e recalcula os dos estornos (`follow`).
18. Mês fechado: numa edição, o que as pernas com efetiva fechada movem por item (chave parcela, direção, conta, dia, item)
    precisa ficar igual → senão `ledger.closed`.

Relatório [J: ProjectReportUseCaseImpl.report, ProjectUsageJDBCRepository, ReportUseCaseImpl.spending]:

19. Linha de item: entradas = transações distintas com perna no item (realizadas ou não); usado = soma assinada (entra +, sai −)
    das pernas **realizadas** no item em contas cujo próprio tipo é `evolution && !revenue` (EXPENSE).
20. Grupos de despesa = contas de 1º nível sob raízes EXPENSE, na ordem do plano; esperado do grupo = soma dos itens cujo
    `group()` é ele; gasto = soma, por grupo da conta, dos líquidos das pernas realizadas nos itens do projeto (de qualquer
    conta abaixo de raiz de despesa), com o efeito do tipo do grupo; mês opcional pela efetiva; grupos com esperado e gasto
    zero são omitidos na tela do projeto.
21. Lançamentos de um item: por data da compra, depois descrição (ou nome), depois id; valor = soma das pernas em despesa.
22. Contagem de transações do projeto; esperado somado por projeto; filiações (projeto → grupo). [J: ProjectReportUseCaseImpl]

**Erros.** Todas as chaves existem. [P] Esperado > máximo não é checado no Java (só a coluna): propor `project.item.expected.too_large`
— pt `O valor esperado do item deve ser no máximo {max}` / en `The expected value of the item must be at most {max}`.

**Testes.**

- Projeto `"  "` → `O projeto deve ter um nome`; inexistente em editar/excluir → `Projeto não encontrado <id>`. [T: ProjectUseCaseTest]
- Grupo `" Eventos "` → "Eventos"; `" "` → required; 61 `g` → too_long; "EVENTOS" → `Já existe um grupo com o nome "EVENTOS"`;
  renomear "Obras" para "eventos" → repeated; lista [Eventos, Obras]. [T: ProjectGroupUseCaseTest.aGroupHasANameOfItsOwn]
- Grupo inexistente em editar/excluir/assign → `Grupo não encontrado <id>`, filiação intacta; projeto apagado em assign →
  `Projeto não encontrado`, filiações vazias. [T: …whatIsGoneIsNotFound]
- Item: descrição `"  "`, `"d"`, 81 `d`, esperado 0, conta do banco, raiz EXPENSE → as seis recusas na ordem; `" Tinta "` → "Tinta". [T: ProjectItemUseCaseTest.anItemNeedsADescription…]
- Item de projeto inexistente → `project.not_found`; item inexistente em editar/excluir/desvincular → `Item do projeto não encontrado <id>`;
  editar com descrição vazia não muda; desvincular id inválido aceita. [T: …aProjectOrAnItemThatIsGone…]
- Vínculo com item de outro projeto ou inexistente → `transaction.item.project`; item ausente → `transaction.item.required`; vínculo
  certo: toda perna no item e 1 lançamento no item. [T: …aTransactionOnlyTakesAnItemOfItsProject]
- Estorno da compra de 10,00 no item "Tinta": as 2 pernas de estorno no mesmo item. [T: …aReversalGoesOnTheItemOfTheLeg…]
- Entrada com "novo item" de projeto inexistente → `project.not_found`, sem gravar; idem na edição. [T: ProjectUseCaseTest.aTransactionDoesNotJoinAProjectGone]
- Mês fechado 2026-11, compra 3× no item "Piso": regravar com vínculo nenhum, outro item ("Rodapé") ou novo item → `…2026/11`;
  regravar no mesmo item aceita. [T: InstallmentTransactionsTest.withAMonthClosedTheHeaderTheProject…]
- Novo item de linha que só move banco → `project.item.no_expense`; linha com 60 em "Supermercado" e 40 em "Feira" → conta Supermercado, esperado 100.
- Relatório: grupo sem itens com gasto aparece; grupo zerado some. [T: ProjectRulesApiTest.whatIsUsedOfAGroupWithoutItemsStillShows]

**Passos.** (1) projetos e grupos; (2) itens; (3) vínculos e novo item; (4) entrada atômica (substitui o `EntryUseCaseImpl`);
(5) regra do mês fechado; (6) relatório e `spending`; (7) eventos `project_*`, `item_*`, `group_*`, `entry_links`; (8) cascata na
exclusão de conta (itens das contas apagadas somem); (9) testes; (10) `AGENTS.md`.

**Pronto.** Casos de `ProjectUseCaseImpl`, `ProjectGroupUseCaseImpl` e `ProjectReportUseCaseImpl` portados.

**Riscos.** Ordem "por nome" do Java depende da colação do PostgreSQL; [P] usar `text.normalize` com desempate por ordem de criação.
Comparação "ignorando caixa" precisa de dobra de caixa latina (`Ç`/`ç`), não só ASCII.

---

## E1.10 Relatórios (`report`)

**Feito** ✅. `report/{sums,evolution,net_worth}.zig` (`net_worth.lines`: regra 15, que faltava), testes em `report_test.zig`. Comparado com a fixture do Java (E1.7).

**Objetivo.** Evolução de receitas e despesas, patrimônio líquido mês a mês, os lançamentos que formam um valor, os anos com dados.

**Depende de.** E1.7 (efeito, pernas por período). Gasto por projeto já na E1.9.

**Arquivos.** `report/sums.zig` (líquidos por conta e mês, fluxos), `report/evolution.zig`, `report/net_worth.zig`, testes `report_*_test.zig`.

```zig
pub fn evolution(ledger: *const Ledger, a: Allocator, spec: EvolutionSpec) Allocator.Error!Outcome(Evolution);
//   EvolutionSpec = { first: YearMonth, span: u16, planned: bool, today: Date }
pub fn entries(ledger: *const Ledger, a: Allocator, spec: EntriesSpec) Allocator.Error![]const Entry;
pub fn years(ledger: *const Ledger, a: Allocator, planned: bool) Allocator.Error![]const u16;
pub fn netWorth(ledger: *const Ledger, a: Allocator, first: YearMonth, span: u16) Allocator.Error!Outcome(NetWorth);
pub fn netWorthLines(ledger: *const Ledger, a: Allocator, spec: LinesSpec) Allocator.Error![]const NetWorthLine;
```

**Regras.**

Evolução [J: ReportUseCaseImpl.evolution/values, ReportJDBCRepository.monthly, EvolutionReport/EvolutionRow]:

1. `span < 1` → validação `report.span.positive`.
2. Meses = `first .. first + span − 1`; linhas = raízes com `evolution` (INCOME, EXPENSE) e descendentes, em profundidade.
3. Líquido por conta e mês pela **data efetiva**, só de contas não FINANCE; só pernas realizadas, salvo `planned`.
4. Valor da conta no mês = efeito do tipo contábil sobre o líquido (receita positiva, despesa positiva) + valores das filhas
   (soma de baixo para cima). Líquido de conta fora das linhas é ignorado.
5. Receita do mês = valor da raiz INCOME; total; `elapsed` = meses ≤ mês de `today`; média = `halfUp(soma dos elapsed, elapsed)`.
6. Lançamentos de um valor: transações com perna na subárvore no período (pernas do período), só realizadas salvo `planned`;
   valor = efeito no escopo (E1.7 regra 8). [J: ReportUseCaseImpl.entries]
7. Anos: anos distintos das efetivas das pernas em contas cujo próprio tipo tem `evolution`, realizadas salvo `planned`, crescentes. [J: ReportJDBCRepository.years]

Patrimônio [J: NetWorthUseCaseImpl, NetWorthJDBCRepository.flows, NetWorth* models]:

8. `span < 1` → `report.span.positive`.
9. Linhas = raízes `balance_sheet` (ASSET, LIABILITY) e descendentes, em profundidade; passivo = dentro da raiz LIABILITY.
10. Fluxos por conta e mês (efetiva), só pernas realizadas, de todas as contas: entradas = soma dos valores que entram; saídas = soma dos que saem.
11. Antes de `first`: acumula `entradas − saídas` no saldo anterior; meses do relatório: entradas e saídas do mês; depois do último: ignorados. Soma das filhas no pai.
12. Mês de ativo: (anterior, captado = entradas, amortizado = saídas, saldo = anterior + entradas − saídas). Mês de passivo:
    (−anterior, captado = saídas, amortizado = entradas, −saldo) — lido como dívida.
13. PL do mês = Σ raízes (ativo: saldo; passivo: −saldo devido). PL anterior idem com o saldo anterior do 1º mês. Variação da linha = saldo do último − saldo do primeiro.
14. Anos: anos distintos dos fluxos de contas do relatório (sem limite de período), crescentes.
15. Linhas de uma conta no período: transações com perna na subárvore no período; só pernas do escopo realizadas
    (`perna.realized ?? transação.realized`); sem nenhuma → fora; valor = soma dos efeitos; contrapartes. [J: NetWorthUseCaseImpl.lines/line]

**Erros.** `report.span.positive` (existe).

**Testes.**

- Evolução com `span` 0 → `O relatório deve ter ao menos 1 mês`; 1 aceita; líquido de conta desconhecida → linha com 0. [T: ReportUseCaseTest]
- Compra 3× de 300 em 2026-11-10: líquidos do mercado 2026-11 100, 2026-12 100, 2027-01 100. [T: InstallmentTransactionsTest.theReportsCountEachInstallment…]
- 25,00 realizado e 10,00 planejado no mesmo mês: lançamentos do valor = 1; com `planned` = 2. [T: ReportRulesApiTest.aValueOfTheEvolution…]
- Média: valores [1,00; 0,00; 0,01] com `elapsed` 3 → 0,34; `elapsed` 0 → 0; mês sem receita: participação indefinida (a tela mostra "—").
- Patrimônio `span` 0 → recusa. Banco (sob "Bancos"), cartão (sob "Cartões"), mercado, salário: salário 1000 em 2025-11-05; cartão→mercado
  300 em 3× em 2026-01-10; salário 500 **planejado** em 2026-01-15; banco→cartão 100 em 2026-02-05; salário 900 em 2027-05-05.
  Relatório 2026-01 por 2 meses: saldos do banco [1000, 900], do cartão [100, 100], PL [900, 800]; fevereiro de "Cartões" =
  (100, 100, 100); anos [2025, 2026, 2027]; "Mercado" fora das linhas; linhas de "Cartões" em 2026-01..02 = 2. [T: NetWorthUseCaseTest.balancesAddUpTheHistory…]
- Passivo com lançamento só planejado → linhas vazias. [T: …thePlannedDoNotMakeUp…]

**Passos.** (1) `sums.zig`; (2) evolução; (3) patrimônio; (4) testes; (5) fixture comparada com o Java (E1.7); (6) `AGENTS.md`.

**Pronto.** Mesmos números do dracma para a fixture da E1.7.

**Riscos.** O Java usa `YearMonth.now()` para `elapsed`: aqui `today` vem por parâmetro.

---

## E1.11 Importação: revisão e regras (`importing`)

**Feito** ✅. `importing/`: além dos propostos, `changes` (o que `confirm` devolve e `changes.apply` grava), `cycle` (fechamento e vencimento da fatura), `duplicates`, `given_back`, `new_line`, `pending`. `import.total.mismatch` criada; `accept_difference` libera.

**Objetivo.** Documento lido → linhas revisadas (situação, categoria proposta, histórico, alvos de estorno); regras de
categoria; confirmação tudo-ou-nada.

**Decidido [D].** `confirm` recusa soma das linhas diferente do total declarado (`import.total.mismatch`, chave nova), salvo
`accept_difference` no `spec`; sem total declarado não há o que conferir. Os nomes lidos passam por `text.compose`.

**Depende de.** E1.4, E1.7 (efeito/valor), E1.9 (vínculo de item na confirmação). Os leitores reais vêm na E1.12; aqui o
documento é montado à mão nos testes (o leitor Flash CSV, pequeno, pode vir aqui para portar os testes Java que o usam).

**Arquivos.** `importing/document.zig` (`Issuer`, `Kind`, `Document`, `ParsedLine`), `importing/name_key.zig`,
`importing/rule.zig`, `importing/history.zig`, `importing/targets.zig`, `importing/review.zig`, `importing/confirm.zig`,
`importing/batches.zig`, testes `importing_*_test.zig`.

```zig
pub const Issuer = enum { btg, sicoob, santander, flash };
pub const Kind = enum { statement, invoice };
pub const ParsedLine = struct { date: Date, name: []const u8, amount: Money };   // negativo = sai
pub const Document = struct { issuer: Issuer, kind: Kind, account: ?[4]u8, from: Date, to: Date, declared: ?Money, lines: []const ParsedLine };
pub const Status = enum { new, duplicate, closed };
pub const Source = enum { rule, history, none };
pub const Rule = struct { id: Id, prefix: []const u8, category: Id, uses: u32 };
pub fn nameKey(a: Allocator, name: []const u8) Allocator.Error![]const u8;
pub fn ruleOf(rules: *const Rules, name: []const u8) ?*const Rule;
pub fn review(ledger: *const Ledger, a: Allocator, spec: ReviewSpec) Allocator.Error!Outcome(Review);
pub fn confirm(ledger: *Ledger, a: Allocator, spec: ConfirmSpec) Allocator.Error!union(enum) { done: u32, refused: LineRefusal };
```

**Regras.**

Chave do nome [J: NameKey.of]:

1. NFD sem marcas, maiúsculas; palavras = sequências de A–Z; só palavras de 2+ letras; tira a 1ª se for IFD, PAG, PG, EC ou MP;
   juntadas por espaço; sem palavras → vazia.

Regras de categoria [J: CategoryRule, CategoryRuleUseCaseImpl]:

2. Prefixo `strip` e maiúsculas (mantém acento: `pão de açúcar` → `PÃO DE AÇÚCAR`); vazio → validação `rule.prefix.required`;
   < 3 → `rule.prefix.too_short {min=3}`; > 80 → `rule.prefix.too_long {max=80}`; outra regra com o mesmo prefixo (exato,
   já em maiúsculas) → regra `rule.prefix.repeated {prefix}`; categoria fora de "contas abaixo de raiz, não congeladas" →
   validação `rule.category.invalid`.
3. Editar mantém id e usos; regra inexistente → `rule.not_found {id}`; excluir não muda linhas já importadas.
4. Regra serve um nome se `upper(strip(nome))` começa pelo prefixo; das que servem, vence o maior prefixo. Lista por prefixo.
5. Uso: linha importada para a categoria que a regra do nome dá soma 1 uso; para outra categoria, não.

Contas e lote [J: ImportUseCaseImpl.read/review/accounts, ImportBatchRepository]:

6. Contas oferecidas: tipo com extrato e não congeladas, na ordem do plano; nenhuma → validação `import.account.invalid`.
7. Conta provável: a primeira cuja chave do nome contém o nome do emissor (ex.: "BTG"); senão a primeira.
8. Lote guardado por id (o Java guarda 30 min em memória); lote inexistente → não encontrado `import.batch.gone`; revisar para
   conta não oferecida → `import.account.invalid`.

Revisão de cada linha [J: ImportUseCaseImpl.keep/seen/given, ImportHistory, ImportTargets]:

9. **Fechada** se o mês da linha ≤ mês fechado.
10. **Duplicada** se ainda há, na conta, transação com efetiva no período do documento de mesma (data da compra, valor na conta, nome
    original) não consumida (cada linha consome uma); ou, senão, perna de estorno/reembolso na conta (das compras de até 12 meses
    antes) de mesmo (dia do crédito, valor na conta) não consumida.
11. Senão **nova**.
12. Categoria: regra do nome → `rule`; senão a categoria mais usada no histórico da chave (empate: a primeira vista) → `history`; senão `none`.
13. Histórico: todas as transações do livro; categoria de uma transação = a primeira conta fora da conta importada que não é
    FINANCE, senão a primeira fora dela; cada transação entra pela chave do nome e pela da descrição; mostrada pelo nome, senão
    pela descrição. Nomes usados: por (mostrado, categoria), mais usados primeiro, depois o mais recente. Descrições: mais usadas primeiro.
14. Alvos (só linhas novas que são crédito na conta, efeito > 0): compras com data entre a linha − 12 meses e a linha; por parcela
    não estornada com perna que sai da conta: se os itens (pernas que entram fora da conta) somam o crédito → parcela inteira
    (dia = efetiva da perna paga); senão cada item com memo e valor ≥ crédito → reembolso. Inteiras primeiro, depois dia mais recente.
    Chave do alvo = `compra:parcela[:item]`.

Confirmação [J: ImportConfirmUseCaseImpl]:

15. Lote inexistente → (todo, `import.batch.gone`); sem entradas → (todo, `import.lines.none`).
16. Para cada entrada, na ordem, a primeira recusa desfaz tudo e diz a linha: índice fora → `import.line.gone`; situação ≠ nova →
    `import.line.not_new`; com alvo: chave fora dos alvos da linha ou compra apagada → `import.reversal.gone`; o estorno é montado
    sobre a compra **como está agora** (estornos e reembolsos que ela já tem + o novo: parcela inteira no dia da linha, ou reembolso
    do item com o valor do crédito) e passa pela E1.3/E1.9; sem alvo: sem categoria → validação `import.category.required`.
17. Linha comum: transação de 2 pernas entre a conta e a categoria movendo na conta o valor da linha (efeito); nome = texto do
    banco; descrição = a dada ou, em branco, o texto do banco; data = da linha; item de projeto opcional na perna da categoria;
    todas as regras da E1.3/E1.4 valem.
18. Resultado: quantas linhas e o lote revisado de novo (as gravadas agora são duplicadas).
19. Total declarado ≠ soma das linhas: no Java só a tela avisa (`forms.import.error_total`) [P: recusar no domínio com a chave nova `import.total.mismatch`].

**Erros.** Todas as `rule.*` e `import.*` citadas existem, menos:

| Chave nova | pt-BR | en-US |
|---|---|---|
| `import.total.mismatch` | `A soma das linhas não confere com o total do documento.` | `The sum of the lines does not match the document total.` |

**Testes** (CSV Flash inventado dos testes Java, conta "Flash" sob "Contas Bancárias").

- Chaves: `IFD*ARCOS DOURADOS 03/10` e `Arcos Dourados` → `ARCOS DOURADOS`; `Pão da manhã` → `PAO DA MANHA`; `A B CAFE` → `CAFE`;
  `123 / 45` e `` → ``. [T: NameKeyTest]
- Regras: `"  "` required; `"ab"` too_short; 81 `x` too_long; "STEAM" aceita; "steam" para outra categoria → `Já existe uma regra para "STEAM".`;
  raiz EXPENSE ou conta congelada → `Escolha a categoria.`; editar "STEAM"→"steam" com outra categoria mantém id e "STEAM"; editar
  para "pag*ifood" já existente → repeated; `"  pão de açúcar "` → `PÃO DE AÇÚCAR` e serve "Pão de Açúcar Loja 12"; regra
  inexistente → `Regra não encontrada <id>`; "PAG*" e "PAG*IFOOD": `"  pag*ifood restaurante xyz"` → PAG*IFOOD, `PAG*STEAM` → PAG*,
  `NETFLIX.COM` → nenhuma; lista [PAG*, PAG*IFOOD]; excluir PAG*IFOOD → PAG*. [T: CategoryRuleUseCaseTest]
- Sem conta com extrato → `Escolha uma conta com extrato para o documento.` [T: ImportUseCaseTest.withoutAnAccount…]
- Histórico e regras (contas Flash, "Conta X", "Velha" congelada; regras MERCADO→Supermercado e MERCADO EX→Games; duas transações
  "LOJA SEM DESCRICAO" sem descrição; "Supermercado do mês" sem nome; "TRANSF CONTA X" Flash→Conta X): contas oferecidas [Conta X, Flash];
  conta provável Flash; linha 0 → Supermercado por histórico, sem descrições, 2 usos; linha 1 mostrada como "Supermercado do mês";
  linha 2 → Conta X; linha 3 → Games (maior prefixo); revisar para "Velha" → `import.account.invalid`. [T: ImportUseCaseTest.theHistoryKnows…]
- Confirmação: lote inexistente → (todo, `A leitura do arquivo expirou…`); vazio → (todo, `Marque ao menos uma linha…`); linhas 9 e −2 →
  `A linha não existe neste arquivo.`; linha 3 já lançada (duplicada) depois da 2 → `A linha já está no Dracma…` e a 2 desfeita;
  sem categoria → `Escolha a categoria.`; alvo inexistente → `A compra estornada não está mais disponível…`. [T: ImportConfirmUseCaseTest.whatCannotBeWritten…]
- Compra apagada depois da revisão → `import.reversal.gone`. [T: …aPurchaseGoneAfterTheReview…]
- Compra com itens "Fone" 30,00 e "Cabo" 20,00; créditos 10,00 e 5,00: alvos [Fone, Cabo]; os dois créditos no mesmo item → 3 linhas
  gravadas, 4 pernas de reembolso, as 4 linhas duplicadas na revisão nova, regra MERCADO com 0 usos (linha foi para Games). [T: …twoCreditsGiveBackTheSameItem…]
- Parcelada 3× de 15,00 em 2026-08-20 com parcela 1 estornada; compra de um ano antes; compra depois do crédito; entrada (salário)
  estornada; compra sem memo de 20,00: alvos do crédito de 5,00 = [parcela 3, parcela 2], o 1º com dia 2026-10-20; confirmar a parcela 2
  → PARTIAL, parcelas estornadas [1, 2]. [T: …aCreditGivesBackAnInstallmentNotReversed…]

**Passos.** (1) documento e chave do nome; (2) regras de categoria + eventos `rule_*`/`rule_used`; (3) histórico; (4) alvos;
(5) revisão; (6) lote; (7) confirmação atômica; (8) cascata: regras de contas apagadas somem; (9) testes; (10) `AGENTS.md`.

**Pronto.** Importar o mesmo documento duas vezes não duplica (2ª revisão: todas duplicadas; confirmar → `import.line.not_new`).

**Riscos.** No client nativo o lote pode ficar só em memória (sem expiração); no servidor, por sessão. Revisão lê o livro inteiro
(histórico): custo linear, aceitável no volume pessoal.

---

## E1.12 Importação: leitores dos bancos

**Feito** ✅. PDF em `commons/pdf/` (`file`, `xref`, `object`, `filter` no lugar de `stream`, `crypt`, `cmap`, `font`, `content`, `show`, `text`, `words`, `cells` etc.); cifras em `commons/cripto/` (antes `cypher/`; novos `aes`, `rc4`, `hash6`). No domínio, `importing/bank/{amount,invoice,texts}.zig`, `layout/` (extratos BTG, Sicoob, Santander, consolidado, Flash; faturas BTG e Santander) e `reader.zig` (máximo 10 MiB, senha zerada). Todo leitor exige total declarado. Testes com dados inventados. `domain/src/test/fixtures/`: 4 meses de extrato por emissor (Santander nos dois layouts) e 4 faturas de BTG e de Santander, com dados inventados e a geometria dos PDFs reais (posições, corpo da fonte, quebras), lidos do arquivo até as linhas por `importing_fixture_test.zig`. Faturas reais com senha não foram conferidas. `samples.zig` confere os reais na máquina que os tem (senhas em `DRACMA_PDF_PASSWORDS`). Comparadas com as do Java: ver "Fixture do Java".

**Objetivo.** Os leitores que o dracma tem, sem bibliotecas: CSV da Flash; PDFs de BTG, Sicoob, Santander (dois layouts).
Mais os leitores de fatura de cartão de BTG e Santander (PDF), novos **[D]**.

**Amostras [D].** Os arquivos reais estão em `docs/sensivel/{extratos,faturas}`, no `.gitignore`. Servem de molde para
arquivos fictícios de teste (mesma estrutura, nomes, números e valores inventados); nada deles entra no git, que é público.
O CSV da Flash é extrato de conta, não fatura. Fatura preenche e confere o fechamento e o vencimento da conta de cartão.

**Depende de.** E1.11 (`Document`).

**Fato do Java.** Leitores: `BtgStatement`, `SicoobStatement`, `SantanderStatement` ("EXTRATO DE CONTA", desde novembro de 2026),
`SantanderConsolidated` ("EXTRATO CONSOLIDADO INTELIGENTE", até outubro de 2026), `FlashCsv`. **Todos são extratos**:
`DocumentKind.INVOICE` existe e nenhum leitor o usa (o plano fala em "fatura"). O PDF é lido pelo Apache PDFBox
(`PdfText`: senha usada e apagada; `PdfCells`: texto ordenado por posição, palavras separadas por mais de 1,8 largura de espaço
viram células com `left`/`right` em pontos); cada layout decide por texto (`accepts`) e lê por colunas fixas em pontos
(ex.: BTG transação 170, descrição 295, valor 500). [J: FileDocumentReader, PdfText, PdfCells, *Statement, *Movement]

**Arquivos [P].**

| Arquivo | Conteúdo |
|---|---|
| `commons/src/main/pdf/object.zig` | objetos PDF, xref (tabela e stream), `trailer` |
| `commons/src/main/pdf/stream.zig` | filtros: FlateDecode (`std.compress.flate`), ASCIIHex, predictors PNG |
| `commons/src/main/pdf/crypt.zig` | Standard Security Handler: RC4 40/128 (R2–R4, RC4 próprio), AES-128 (R4), AES-256 (R6); MD5/SHA da `std` |
| `commons/src/main/pdf/font.zig` | `/Widths`, `/Encoding` (WinAnsi, Differences), `/ToUnicode` (bfchar/bfrange), Type0 Identity-H |
| `commons/src/main/pdf/text.zig` | operadores de texto (`BT ET Tf Td TD Tm T* Tj TJ ' "`, `cm`, `q Q`) → glifos posicionados |
| `commons/src/main/pdf/cells.zig` | linhas e células como o `PdfCells` (ordenar por y e x, regra do 1,8 espaço) |
| `domain/src/main/importing/bank_money.zig`, `days.zig`, `texts.zig` | `Money`, `Days`, `Texts` do Java |
| `domain/src/main/importing/layout/{btg,sicoob,santander,consolidated,flash}.zig` | os layouts |
| `domain/src/main/importing/reader.zig` | `read(bytes, password) → Outcome(Document)` (PDF se começa com `%PDF`, senão CSV) |

O leitor de PDF é genérico (não é negócio): **[D]** em `commons/pdf/`, como `commons/lang/`. A layer `domain/` pode importá-lo.

**Regras.**

1. Começa com `%PDF` → PDF; senão texto UTF-8 sem BOM, aceito só se for o CSV da Flash. [J: FileDocumentReader.read]
2. Senha errada → validação `import.password`; PDF ilegível → `import.unreadable`; layout desconhecido (nenhum aceita, ou o que
   aceita não acha o que precisa) → `import.layout`. Nunca adivinhar. A senha é zerada depois do uso (`std.crypto.secureZero`).
3. Valor do banco: `-`? `R$`? `d{1,3}(.ddd)*,dd` sufixo `-`/`C`/`D`/`*`? — negativo com `-` antes ou depois ou `D`; espaços
   (inclusive NBSP) viram um espaço. [J: Money.of, Texts.plain]
4. Flash CSV: cabeçalho exato `Data,Hora,Movimentação,Valor,Meio de Pagamento,Saldo`; 6 campos por linha (aspas protegem vírgulas);
   valor e saldo legíveis; ao menos uma linha; saldo inicial = saldo da última linha − valor dela; declarado = saldo da primeira −
   inicial; período = menor e maior data; conta sem número. [J: FlashCsv.parse]
5. Conta = últimos 4 dígitos do número. [J: Texts.end]
6. BTG: período `Período do dd/mm/aaaa a dd/mm/aaaa`, conta `Conta: …`, saldo `Saldo final|atual`; rendimento que nenhuma linha mostra
   vira linha própria (saldo do dia − saldo anterior − movimentos do dia). Sicoob: `PERÍODO: … - …`, `CONTA: …`, "SALDO ANTERIOR" e o
   último "SALDO DO DIA"; valor e sinal podem vir em linhas próprias. Santander novo: `Período: … a …`, descrição de duas linhas em
   volta do dia. Consolidado: mês por extenso, só o movimento da conta corrente, primeiro "SALDO EM" = inicial, o próximo = final.
   [J: javadocs e padrões de cada layout]

**Erros.** `import.password`, `import.layout`, `import.unreadable`, `import.file.required`, `import.file.too_large` existem.

**Testes.**

- Camada de layout: os testes Java usam linhas de células em texto (`[left,right] texto` separadas por tab, `PdfLine.parse`) e
  `Fixtures`. Portar o formato e **escrever fixtures novas com dados inventados** (mesma estrutura de colunas, outros nomes e
  valores), nunca copiar os `.txt` do Java (repositório público). Para cada layout: documento completo (emissor, conta, período,
  declarado, linhas, soma = declarado) e um documento faltando uma peça (→ `import.layout`). [T: BtgStatementTest, SicoobStatementTest,
  SantanderStatementTest, SantanderConsolidatedTest, FlashCsvTest]
- Flash: o CSV de 4 linhas do `ImportUseCaseTest` → 4 linhas, período 17–20/10/2026, declarado −60,00; linha com 5 campos → layout.
- Valor do banco: `1.234,56` → 123456; `-1.234,56`, `1.234,56-`, `1.234,56 D` → negativos; `R$ 10,00 C` → 1000; `1234,56` → não é valor.
- PDF: montar PDFs mínimos no teste (o Java tem `PdfWriter` de teste): texto simples, Flate, fonte com ToUnicode, xref em stream,
  cifrado RC4-128 e AES-256 com senha certa e errada. [T: PdfTextTest]
- Leitor: bytes vazios / imagem → `import.unreadable` ou `import.layout`; senha zerada depois da chamada.

**Passos.** (1) `bank_money`, `days`, `texts` + Flash; (2) layouts sobre linhas de células (testáveis sem PDF); (3) objetos e
streams PDF; (4) fontes e operadores de texto; (5) células; (6) cifra; (7) `reader.zig`; (8) `AGENTS.md` de `commons/pdf` e do domínio.

**Pronto.** Os documentos de exemplo anonimizados dão as mesmas linhas que o Java.

**Riscos.** É a etapa mais incerta. Os layouts dependem das posições em pontos que o PDFBox calcula (largura de espaço, matriz de
texto, ordenação); pequenas diferenças mudam a separação de células. [P] Gerar, no Java, as linhas de células de PDFs **sintéticos**
e comparar com o leitor Zig. Quais cifras os bancos usam não foi verificado. Os leitores de fatura não têm referência no Java: o esperado sai das amostras.

---

## E1.13 Configurações

**Feito** ✅. `domain/settings.zig`; gravação em `client/store/settings.zig` (`settings.txt`), sem evento.

**Objetivo.** As configurações de `SettingsUseCase`: nome e valor.

**Depende de.** E1.1 (e E1.5 para o evento `setting_changed`).

**Decidido [D].** Configuração financeira é por livro e sincroniza; preferência de tela é local do dispositivo. As duas atuais
são de tela: ficam no dispositivo, sem o evento `setting_changed`, que só nasce com a primeira configuração de livro.

**Arquivos.** `domain/src/main/settings.zig`, teste `settings_test.zig`.

```zig
pub const Setting = enum { DURATION_TOAST, DURATION_HIGHLIGHT };      // padrões "3" e "5"
pub fn get(settings: *const Settings, name: []const u8) Outcome(u8);
pub fn set(settings: *Settings, name: []const u8, value: []const u8) Outcome(u8);
```

**Regras.** [J: SettingsUseCaseImpl, Settings]

1. Nome que não é configuração → não encontrado `settings.not_found {name}`.
2. Valor = inteiro (`strip`; aceita sinal `+`, como `Long.parseLong`) de 1 a 60; guardado normalizado (`" 1 "` → `"1"`).
3. Ler: ausente ou inválido → o padrão (3 e 5).
4. Gravar inválido → validação `settings.<NOME>.range {min=1, max=60}`; nada gravado.
5. No Java a tabela `configuration` é **global** (sem livro); aqui vale a decisão acima **[D]**.

**Erros.** `settings.not_found`, `settings.DURATION_TOAST.range`, `settings.DURATION_HIGHLIGHT.range` existem.

**Testes.** `"10"` → 10; `" 1 "` → 1; `"60"` → 60; aviso `"0"`, `"61"`, `"1.5"`, `"rápido"`, `""` → `O tempo de exibição do aviso deve ser
de 1 a 60 segundos inteiros`; destaque `"-1"`, `"120"` → mensagem do destaque; nada gravado; `DURATION_NOTHING` em ler e gravar →
`Configuração não encontrada DURATION_NOTHING`; guardado `"rápido"`/`"0"` lê 3/5; `" 7 "` lê 7; `"61"` lê 5. [T: SettingsUseCaseTest, ChartRulesApiTest.aStoredValue…]

**Passos.** (1) `settings.zig`; (2) gravação local; (3) testes. **Pronto.** Casos acima. **Riscos.** Nenhum relevante.

---

## Ordem de execução e dependências

```
E1.1 ─► E1.2 ─► E1.3 ─► E1.4 ─┬─► E1.5 ─► E1.6
                              ├─► E1.7 ─► E1.10
                              ├─► E1.8            (realizado do previsto × realizado usa E1.10)
                              ├─► E1.9            (inclui o gasto por grupo do projeto)
                              └─► E1.11 ─► E1.12  (E1.11 usa E1.7 e E1.9)
E1.1 ─► E1.13
```

Ordem sugerida (um PR por vez, como manda o plano): **E1.1, E1.2, E1.3, E1.4, E1.5, E1.6, E1.7, E1.8, E1.9, E1.10, E1.13,
E1.11, E1.12**. Igual à do plano, com E1.13 (pequena) antes da importação. Como a E1.5 vem antes de orçamento, projetos,
regras e configurações, cada uma dessas etapas acrescenta seus eventos (tipo, codec, `apply`, teste de ouro) — [P] regra a
registrar no `PLANO.md`. A E1.3 pode ser dividida em dois PRs (criação/plano/remoção; edição/estorno).

---

## Fixture do Java (2026-12-15)

Rodada no projeto Java (`mvn -o test`, H2 em memória) com dois testes novos, só adicionados (nada mais mudou lá), cópias em
`module/domain/src/test/fixtures/java/`: `ZigFixtureTest.java` (pacote `_1_application`) e `ZigReadersTest.java`
(`_2_infrastructure/importing`).

- **Números (E1.7, E1.10).** `ZigFixtureTest` monta um livro sintético (12 contas como as de `fixture.zig`, 18 transações: salário,
  aluguel, mercado, planejadas, parcelamentos 3× e 10× no cartão, fatura, transferência) e grava `ledger.txt`: as linhas `tx` são o
  livro; o resto são as respostas do Java (extratos de 3 contas em 7 meses e 2 anos com linhas, aumentos, reduções e contrapartes;
  recusas; parcelamentos de 12 meses; evolução com e sem planejadas, lançamentos e anos; patrimônio em 4 e 1 mês, linhas por
  conta). `java_fixture_test.zig` monta o mesmo livro e reescreve cada linha a partir do domínio, comparando texto a texto.
  **Nenhuma divergência.** Para regravar: `mvn -o test -Dtest=ZigFixtureTest` e copiar `target/zig-fixture/ledger.txt` para
  `fixtures/java/ledger.txt` (a linha `today` guarda o `YearMonth.now()` do Java, usado no `elapsed`).
- **Gap achado e fechado:** a regra 15 (linhas de uma conta no patrimônio) não existia no Zig; agora é `net_worth.lines`.
- **Linhas lidas (E1.12).** `ZigReadersTest` lê com o `FileDocumentReader` os 20 extratos fictícios de `fixtures/` (BTG, Sicoob, Flash,
  Santander nos dois layouts) e grava o texto no formato do `.expected` em `fixtures/java/readers/`. Os 20 são idênticos aos
  `.expected` do Zig (`java_fixture_test.zig`). Rodar: `mvn -o test -Dtest=ZigReadersTest -Dzig.statements=<fixtures> -Dzig.readers=<saída>`.
  Faturas não têm leitor no Java e ficam de fora. Só dados inventados; `docs/sensivel` não foi lido.
- **Não coberto pela fixture:** estornos e reembolsos, mês fechado, itens de projeto, a esquisitice da regra 6 do extrato
  (valor 0), PDFs cifrados, e o valor `declared` nulo do Java (extrato com rendimento que ele não lista; o Zig exige o total).

---

## Divergências encontradas

Entre plano, `module/domain/AGENTS.md`, `data-model.md` e o código Java (que vale).

1. **Configurações por livro** (plano E1.13) × tabela `configuration` global, sem `cod_ledger` (`V1__account.sql`; `data-model.md` também diz global).
2. **"Extrato e fatura"** (plano E1.12) × só leitores de extrato; `DocumentKind.INVOICE` não é usado. Santander tem dois layouts (novo e consolidado).
3. **Prefixo "mínimo 3 letras", "maiúsculo"** (plano E1.11) × mínimo 3 **caracteres**, maiúsculas mantendo acento (`Locale.ROOT`), unicidade exata.
4. **"Total declarado confere com a soma das linhas"** (`AGENTS.md`) × só a tela avisa (`ImportChoices`, `forms.import.error_total`); a confirmação não checa; `declared` pode ser nulo.
5. **Orçamento "vazio ou zero não planeja"** (`AGENTS.md`) × o caso de uso recusa zero (`budget.item.not_positive`); quem descarta zero é a API web.
6. **Limites de texto** (`AGENTS.md`: memo 80, conta 60) × o Java só valida projeto/grupo (60) e textos da transação; nome de conta e memo só têm o limite da coluna.
7. **Plano "itens seguem a conta quando ela muda de pai"** × não há regra: o item é por id e continua mesmo se a conta deixar de ser folha ou de receita/despesa.
8. **`DepthFirst` diz "irmãs na ordem da primeira escrita"** × o repositório ordena irmãs por nome normalizado (sequência só desempata e ordena raízes).
9. **`Project` diz "uma transação pertence a no máximo um projeto"** × o vínculo é por perna (`transaction_split.cod_item`) e uma transação toca vários projetos (o `AGENTS.md` está certo).
10. **`data-model.md` fala em `project_transaction`** × não existe; o vínculo é `cod_item` na perna.
11. **Colunas sem domínio:** `account.flg_opening_equity`, `num_closing_day`, `num_due_day` existem no esquema e não no modelo nem nas regras.
12. **Tabela de tipos do `AGENTS.md`** omite `default_statement` (só BANK) e a ordem dos tipos.
13. **Plano E1.3 "data efetiva = vencimento da parcela ou data da transação"** × também pernas de estorno/reembolso têm `due` (dia do crédito) e contam nele.
14. **Plano E1.4 "salvo a parcela ainda aberta"** × há duas exceções: reenviar parcela aberta **e** reescrever compra parcelada mantendo cabeçalho, marcas e o que as parcelas fechadas movem.
15. **Data da compra:** Java guarda milissegundos e converte com o fuso do sistema; o Zig usa data civil (sem fuso). Mudança intencional.
16. **Unicidade de nomes** com três critérios no Java: contas sem acento e sem caixa; projetos/grupos só sem caixa (`equalsIgnoreCase`); regras exato em maiúsculas.
17. **Mês padrão do extrato** (`AGENTS.md`: "o da última transação") × é pela maior **data efetiva** de perna, não pela data da compra.
18. **Mensagens com índice:** `transaction.split.memo_too_short`, `transaction.item.*`, `project.item.no_expense` recebem a posição da perna no Java; o texto não a usa (vai em `Refusal.leg`).
19. **Projeção do extrato** (saldo previsto com planejadas) é calculada na camada web do Java, não no `Statement`.
20. **Valor do reembolso** não é validado (pode ser 0 ou negativo); **esperado do item** não tem máximo; **tipo da raiz** pode ser trocado por `update`; **tipo da conta** não precisa combinar com a raiz (EXPENSE sob ASSET passa).
21. **Plano E1.7 "fixture exportada do dracma"**: não existe exportador no Java; resolvido com o `ZigFixtureTest` (acima).
22. **Lote de importação** expira em 30 min (`ImportBatchRepository.KEPT`), regra de servidor que não está no `AGENTS.md` nem no plano.

---

## Decisões do dono do projeto (2026-12-14)

| # | Questão | Decisão |
|---|---|---|
| 1 | Configurações | Financeiras por livro; preferência de tela local do dispositivo |
| 2 | Faturas | Entram na E1.12 (BTG, Santander); fictícias geradas a partir de `docs/sensivel`; Flash CSV é extrato |
| 3 | Limites que só o banco barrava | Validados no domínio |
| 4 | Total declarado ≠ soma | Recusa, com confirmação explícita |
| 5 | Tipo da conta e das raízes | Conta segue o tipo da raiz; tipo da raiz não muda |
| 6 | Colunas sem domínio | Portar fechamento e vencimento; descartar saldo de abertura |
| 7 | Sincronização | Entidade inteira, última escrita vence, apagar vence |
| 8 | Offline em mês fechado | Fila de conflitos |
| 9 | Offline em conta apagada | Mesma fila |
| 10 | Compactação | Snapshot de eventos de estado |
| 11 | `fsync` | Por comando (a importação grava o lote com um só) |
| 12 | Leitor de PDF | `commons/pdf` |
| 13 | Fixture de comparação | Teste novo no projeto Java, com livro sintético |
| 14 | Ordenação por nome | Mesma normalização das contas |
| 15 | Parcelamentos | Cálculo na E1.7, tela na E3.7 |
| 16 | E1.3 | Dois PRs |

Também da Fase 2: texto importado ou digitado é composto em NFC.

---

## O que não foi verificado

- As assinaturas propostas neste documento não foram revisadas contra o código implementado.
- Os testes Java citados nos casos foram lidos, não executados; os números da fixture (acima) foram executados no Java.
- As fixtures de bancos (`src/test/resources/import/*.txt`) não foram abertas (podem ter dados reais); os detalhes dos layouts vêm
  dos javadocs e padrões, não da leitura linha a linha dos leitores.
- A camada web do Java (`_2_infrastructure/web`) só foi lida nos testes de regras citados; pode haver regra de negócio escondida
  em outros `*Rules`/`*Api` (ex.: `EntryDetailsRules`, `InstallmentsApi`).
- `data-model.md` foi comparado só nos pontos citados.
