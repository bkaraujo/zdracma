# commons::protobuf — Protocol Buffers (proto3, binário)

API pública: `protobuf.zig`, com tudo o que um cliente precisa (`encode`, `encodedSize`, `decode`, `Limits`, `Encoding`,
erros e, para descrever a mensagem em outra linguagem, `check`, `field`, `kindOf`, `order`, `signed`, `Field`, `Kind`). Os
arquivos de `protobuf/` são privados: o `dracma` não os importa (`layer` do `build.conf`). Os tipos ficam em `types.zig`; os
demais arquivos têm só funções (pedido do dono, 30/12/2026). Só a `std`, sem gerador de código: a mensagem é uma
struct Zig com `pub const protobuf = .{ campo = número, ... }` (exemplo e tipos aceitos no comentário de `protobuf.zig`).

| Arquivo | Papel |
|---|---|
| `protobuf/types.zig` | todos os tipos (`Reader`, `Tag`, `Wire`, `Encoding`, `Field`, `Kind`, `Limits`, erros, estado da leitura) e as constantes do fio |
| `protobuf/wire.zig` | varint, zigzag, tag e a leitura deles de um `Reader` (cursor que empresta os bytes) |
| `protobuf/schema.zig` | leitura da declaração em compile time: número, `Encoding` (`.sint`, `.fixed`, `.string`), ordem dos campos, `check` que recusa declaração errada no build; fora do coverage (só roda em compile time) |
| `protobuf/scalar.zig` | escalar ↔ bits do fio, com checagem de faixa e de enum |
| `protobuf/encode.zig` | escrita sem alocar: campos na ordem dos números, padrão (0, false, vazio) omitido, mesmo valor → mesmos bytes |
| `protobuf/decode.zig` | leitura em duas passadas (conta, depois preenche): listas alocadas uma vez na arena, texto emprestado da entrada |

Regras:
- Sem presença (proto3): escalar, texto e lista vazia não são escritos; `?T` é escrito sempre que não é `null`; `[N]u8`,
  mensagem aninhada e oneof sempre.
- Leitura: campo desconhecido é descartado; campo repetido de escalar aceita packed e não packed; mensagem aninhada que
  vem mais de uma vez é mesclada (partes lidas como uma); no oneof vale o último membro; o último valor de um escalar vence.
- Entrada hostil dá erro, nunca pânico: `Truncated`, `Malformed` (varint > 10 bytes, campo 0, grupo, tipo de fio
  desconhecido, `[N]u8` de outro tamanho), `WrongType`, `OutOfRange`, `InvalidEnum`, `InvalidUtf8`, `MissingField`
  (oneof obrigatório ausente), `TooDeep` e `TooLarge` (`Limits`). A memória da leitura cresce com o tamanho da entrada:
  as listas e as partes juntadas tomam no máximo `memory_base` (16 MiB) mais `memory_per_byte` (10) vezes os bytes dela, senão
  `TooLarge`, porque uma mensagem vazia numa lista são 2 bytes no fio e o tamanho inteiro da struct na memória.
- Enum precisa de valor 0 (o padrão do proto3) e vai como `int32`.
- Fora desta versão: `map<>`, grupos, extensões, mapeamento JSON, `.proto` → código.

Testes: `protobuf_wire_test.zig` e `protobuf_test.zig` (vetores da página de encoding do protobuf escritos à mão, ida e
volta de todo tipo, cortes em cada byte e bytes aleatórios com semente fixa).
