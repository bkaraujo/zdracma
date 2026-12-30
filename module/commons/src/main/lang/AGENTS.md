# commons::lang

"lang" = languages the library reads/writes. JSON, XML and YAML read with an emitter (text → events), write with a
printer (events → text), and have `parse`/`write` shortcuts.

Cada linguagem tem `lang/<nome>.zig`, a API pública com tudo que um cliente usa, e a pasta `lang/<nome>/`, privada (regra
`layer` do `build.conf`: nem `dracma`, nem `commons/web`, nem outra linguagem a importa). Na pasta, `types.zig` tem os tipos
e os outros arquivos só funções; o tipo nomeia as que são métodos dele (`pub const emit = emitters.emit;`).

| Arquivo público | Pasta privada, além de `types.zig` | Linguagem |
|---|---|---|
| `lang/json.zig` | `emitter`, `printer` | `Emitter`, `Printer(a, pretty)`, `parse`, `write` |
| `lang/yaml.zig` | `emitter`, `lines`, `flow`, `scalar`, `printer` | subconjunto de configuração: blocos, flow numa linha, `\|`/`>`, comentários, `---`; recusa âncoras, tags, `?`, multilinha, chaves duplicadas |
| `lang/xml.zig` | `emitter`, `printer`, `names` | `Emitter`, `Printer(a, root, pretty)`, `parse` (irmãos repetidos viram lista), `write`; DTD recusado |
| `lang/html.zig` | `builder`, `attributes`, `names`, `markup` (escreve o `Node`), `dialect` | DSL: `Builder` (elementos/`text`/`each`/`when`/`raw`), atributos, `Dialect`; escapa tudo, nomes validados |
| `lang/htmx.zig` | `attributes`, `tokens`, `request`, `response` | atributos `hx-*`, `HxSwap`/`SwapSpec`/`HxSync`, `Request` e `Response` dos headers `HX-*` |
| `lang/css.zig` | `rules`, `values`, `properties` | só leitura, sem alocar: `rule` (regra pelo seletor), `Declarations`, `property`, `color`, `pixels`; `properties` preenche uma struct na compilação com as variáveis `--nome` (faltou ou não se lê: erro de compilação). Sem `var()`, `calc()` nem regra dentro de `@media` |
| `lang/scss.zig` | `sheets`, `text`, `parser`, `value`, `functions`, `expression`, `evaluator`, `sass` | SCSS e Sass como camada sobre o CSS: `compile` devolve CSS; `Sheets` decora uma `Source` de folhas: pedido `app.css`, responde o arquivo ou, sem ele, o CSS de `app.scss`/`app.sass` |

```zig
const doc = try json.parse(arena, text);                // ?tree.Value
const out = try json.write(arena, .{ .a = 1 }, true);   // qualquer valor Zig
const yml = try yaml.write(arena, doc.?);               // converter: parse → write
var b = html.Builder.init(arena);
const page = try b.document(.html5, b.html(.{ b.body(.{ b.p(.{ b.text(user_data) }) }) }));
```

- `parse`/`write` recebem um arena (o texto e a árvore vivem nele). `error.Syntax` com `position` no emitter.
- Profundidade: `processor.max_depth` (64) mapas, listas ou elementos um dentro do outro; além disso, `error.Syntax` (a leitura
  é recursiva, e um documento de fora não pode esgotar a pilha).
- Aspas do YAML: `\"` e `''` são texto e não fecham as aspas; ` #` dentro delas não é comentário.
- Formatos não se enxergam; só usam `serializer.zig`.
  Exceções: `scss` (com o Sass, que é outra sintaxe dele) é uma camada sobre o CSS e usa `css.zig`; `htmx` usa `html.zig` e
  `json.zig`. O contrário não.
- SCSS por padrão GoF: Decorator (`Sheets`), Composite (a árvore de `scss/parser.zig`), Interpreter (`scss/expression.zig`, `scss/evaluator.zig`)
  e Adapter (`scss/sass.zig`: a sintaxe indentada vira SCSS, com as mesmas linhas). O que há e o que é recusado (`error.Unsupported`)
  está no topo de `scss.zig`; erro sai com arquivo e linha (`Position`). `fixtures/scss/features.css` foi conferido com o
  Sass oficial 2.3.0: ao mudar a folha de teste, compare de novo.
- Erros do `Builder` são guardados (o primeiro) e saem em `render`/`document`: `error.InvalidName` (tag/atributo/`script` com `</script`).
- Fora desta versão (existem no Java): formulários e validação (`Field`, `Validation`), `HtmxScript`, binding para tipos.
