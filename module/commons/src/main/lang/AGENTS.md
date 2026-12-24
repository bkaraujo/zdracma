# commons::lang

"lang" = languages the library reads/writes. Each language is one file (YAML has helpers) that reads
with an emitter (text → events), writes with a printer (events → text), and has `parse`/`write` shortcuts.

| Arquivo | Linguagem |
|---|---|
| `lang/json.zig` | `Emitter`, `Printer(a, pretty)`, `parse`, `write` |
| `lang/yaml.zig` (+ `yaml_flow`, `yaml_lines`, `yaml_scalar`, `yaml_printer`) | subconjunto de configuração: blocos, flow numa linha, `\|`/`>`, comentários, `---`; recusa âncoras, tags, `?`, multilinha, chaves duplicadas |
| `lang/xml.zig` | `Emitter`, `Printer(a, root, pretty)`, `parse` (irmãos repetidos viram lista), `write`; DTD recusado |
| `lang/html.zig` | DSL: `Builder` (elementos/`text`/`each`/`when`/`raw`), atributos, `Dialect`; escapa tudo, nomes validados |
| `lang/htmx.zig` | atributos `hx-*`, `HxSwap`/`SwapSpec`/`HxSync`, `Request` e `Response` dos headers `HX-*` |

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
- Formatos não se enxergam; só usam `serializer/`.
- Erros do `Builder` são guardados (o primeiro) e saem em `render`/`document`: `error.InvalidName` (tag/atributo/`script` com `</script`).
- Fora desta versão (existem no Java): formulários e validação (`Field`, `Validation`), `HtmxScript`, binding para tipos.
