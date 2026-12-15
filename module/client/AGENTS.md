# client

Biblioteca do modo `client` de `dracma`: interface nativa (Linux, Windows, Android), desenhada só na CPU. O web (HTML5/jQuery) é à parte, sobre a API do `server`. Usa `domain` e `commons`; não importa `server`.

`src/main/run.zig` escolhe o `main` de `platform/<so>/` por `builtin.os.tag` (Android pela ABI). `zig build cross` compila todas as plataformas.

| Diretório | Papel | Não importa (`layer`) |
|---|---|---|
| `app/` | liga tudo: telas, estado, laço de eventos | |
| `store/` | diário local de eventos | `ui`, `gfx`, `platform` |
| `ui/` | layout, widgets, texto → lista de primitivas | `platform`, `gfx/cpu` |
| `gfx/` | primitivas, atlas de glifos, backend `cpu/` | `ui`, `app`, `platform` |
| `platform/` | janela, entrada, relógio, área de transferência, apresentação | `ui`, `app` |

Hoje: `store/` e um `main` vazio por plataforma.

## `store/`

Um diretório por livro. `record.zig`: quadro `tamanho u32 | CRC-32 u32 | carga`; a leitura para no primeiro registro cortado ou corrompido. `journal.zig`: `journal.bin` (cabeçalho `DRJ1`, versão, livro, geração), só anexa, um `sync` por comando; abrir trunca a cauda inválida. `snapshot.zig`: `load` (snapshot + diário) e `compact` (escreve `snapshot.bin` por arquivo temporário e `rename`, diário novo com geração + 1; diário mais antigo que o snapshot é descartado).

`compact` só vale para eventos que nada atrasado pode anteceder (hoje: um dispositivo só). Erros `Corrupt` e `Version` correspondem às chaves `store.corrupt` e `store.version`.
