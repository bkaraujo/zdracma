# commons::serializer — eventos e árvore

Todo formato (`commons::lang`) liga-se a uma API de eventos no estilo SAX; qualquer emitter alimenta qualquer processor.

`serializer.zig`, ao lado desta pasta, é a API pública: quem usa escreve `serializer.Document`, `serializer.build`... O resto é
privado (regra `layer` do `build.conf`). Cada pasta tem seus tipos em `types.zig`; os outros arquivos só têm funções.

| Pasta | Papel |
|---|---|
| `event/` | `Processor` (vtable: `startMap`, `key`, `endMap`, `startList`, `endList`, `scalar`), `Scalar`, `Error`, `Depth` e `max_depth` |
| `tree/` | `Value` (null, bool, int, float, string, list, map em ordem), `TreeProcessor` (`Repeated.replace` JSON/YAML, `.collect` XML) |
| `emission/` | `build(a, emitter, repeated)` → `?Value`; `emitTree`; `emitValue` (qualquer valor Zig: struct→mapa, tupla/slice→lista, enum→nome); `valueOf` |
| `output/` | `Output`: buffer de texto dos printers |
| `document/document.zig` | `Document.of(?Value, Policy)`: consulta por caminho pontuado (`server.ports.0.number`; chave com ponto vale como escrita), `find`/`contains`/`subtree`/`keys`/`list`, `asString`/`asInt`/`asFloat`/`asBool`/`asEnum` com default, `as(T, a)`/`asAt(T, a, path)` |
| `document/scalars.zig` | `Policy` (`wire` texto cru, `config` com trim) e coerção de escalares; `DocumentError` (`InvalidNumber`, `InvalidValue`, `MissingField`, `TypeMismatch`) |
| `document/binding.zig` | `bind(T, a, value, policy)`: struct por campo (default ou `?T` null se faltar), slice de lista, `?T`, enum por nome, texto, números, `Value` |

Emitter = qualquer tipo com `emit(self, Processor) Error!void`. Printer = processor com `text()`.
Eventos fora de ordem (chave fora de mapa, valor sem chave, segundo documento) → `error.OutOfOrder` (falha do emitter).
Conversão sem árvore: `try emitter.emit(printer.processor())`.
```zig
const doc = serializer.Document.of(try yaml.parse(arena, text), .config);
const port = try doc.asInt(u16, "server.port", 8080);
const server = try doc.asAt(Server, arena, "server");   // ?Server
```
`Document` empresta a árvore (arena do `parse`); `asString`/`as` alocam no arena dado.
Fora desta versão (existem no Java): cache por fonte, `Overlay`, `DocumentBuilder`, `asTuples`/`asInts`, UUID.
