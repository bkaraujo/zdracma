# client

Executável: interface nativa do dracma (Linux, Windows, Android), desenhada só na CPU. O web (HTML5/jQuery) é à parte, sobre a API do `server`. Usa `domain` e `commons`; não importa `server`.

`src/main/main.zig` escolhe o `main` de `platform/<so>/` por `builtin.os.tag` (Android pela ABI). `zig build cross` compila todas as plataformas.

| Diretório | Papel | Não importa (`layer`) |
|---|---|---|
| `app/` | liga tudo: telas, estado, laço de eventos | |
| `store/` | diário local de eventos | `ui`, `gfx`, `platform` |
| `ui/` | layout, widgets, texto → lista de primitivas | `platform`, `gfx/cpu` |
| `gfx/` | primitivas, atlas de glifos, backend `cpu/` | `ui`, `app`, `platform` |
| `platform/` | janela, entrada, relógio, área de transferência, apresentação | `ui`, `app` |

Hoje só a estrutura e um `main` vazio por plataforma.
