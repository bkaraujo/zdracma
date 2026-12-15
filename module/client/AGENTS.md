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

Hoje: `store/`, o renderizador `gfx/` (Fase 2), a janela Wayland em `platform/linux/` (E3.1) e um `main` vazio em Windows e Android. `run` recebe o `std.process.Init` (ambiente: `XDG_RUNTIME_DIR`, `WAYLAND_DISPLAY`).

## `store/`

Um diretório por livro. `record.zig`: quadro `tamanho u32 | CRC-32 u32 | carga`; a leitura para no primeiro registro cortado ou corrompido. `journal.zig`: `journal.bin` (cabeçalho `DRJ1`, versão, livro, geração), só anexa, um `sync` por comando; abrir trunca a cauda inválida. `snapshot.zig`: `load` (snapshot + diário) e `compact` (escreve `snapshot.bin` por arquivo temporário e `rename`, diário novo com geração + 1; diário mais antigo que o snapshot é descartado).

`compact` só vale para eventos que nada atrasado pode anteceder (hoje: um dispositivo só). Erros `Corrupt` e `Version` correspondem às chaves `store.corrupt` e `store.version`.

## `gfx/`

Pixels físicos, origem no topo à esquerda, y para baixo; inteiros `i32`, subpixel em 26.6 (`commands.Fixed`, 64 = 1 px); escala da tela em 1/120; cor RGBA 8 bits não premultiplicada (o backend premultiplica).

- `commands.zig`: a lista de primitivas (retângulo cheio, borda, linha, glifo, imagem, recorte push/pop) e a caixa de cada comando.
- `sources.zig`: de onde o backend tira cobertura de glifos e pixels de imagens (`GlyphSource`, `ImageSource`).
- `cpu/`: `surface.zig` (buffer `0xAARRGGBB` premultiplicado, gama), `shapes.zig`, `render.zig` (desenha a lista só nos retângulos sujos).
- `damage.zig`: compara a lista com a do quadro anterior e devolve os retângulos alterados, fundidos.
- `raster.zig`: acumulador de área com sinal (antialiasing por cobertura).
- `font/`: TrueType (`cmap`, `glyf`, `loca`, `hmtx`, `kern`), contornos e rasterização (`outline.zig`); Liberation Sans regular e negrito embutidas (`embedded.zig`, `OFL.txt`). Fonte malformada é `InvalidFont`, nunca leitura fora dela.
- `font/hint/`: interpretador das instruções TrueType (`fpgm`, `prep`, `cvt `) como o FreeType v40 em compatibilidade retroativa: os pontos só se movem em y. `hinter.zig` (programa da fonte, `prep` por tamanho), `load.zig` (glifo simples e composto), `interpreter.zig` (laço e despacho) e `ops_*.zig` por grupo. Qualquer erro deixa o glifo sem hinting.
- `atlas.zig`: cobertura dos glifos em prateleiras numa textura de um canal; descarta o menos usado de quadros anteriores.
- `glyphs.zig`: o cache de glifos, `GlyphSource` do backend: do atlas, ou rasterizado (com hinting quando a fonte tem) e posto nele.
- `text/`: `measure.zig` (UTF-8, avanço e kerning, métricas de linha) e `layout.zig` (quebra, reticências, alinhamento, glifos em quartos de pixel, `emit` dos comandos).

`zig build bench` mede um quadro 1920×1080 em ReleaseSafe (fora do `test` e do CI).

## `platform/linux/` (E3.1)

Wayland direto no socket (`std.os.linux`, sem libwayland), protocolos declarados à mão. Tudo é função pura sobre bytes, menos `system.zig` e `main.zig` (`// coverage: off`).

- `wire.zig`: formato dos fios. `Outbox.send(objeto, opcode, tupla)` escreve o pedido (`u32`, `i32`, `[]const u8` = string, `Array`, `Fd`); `Inbox` corta os bytes em mensagens; `Args` lê os argumentos.
- `protocol.zig`: interfaces e opcodes usados (wl_display/registry/compositor/shm/seat/pointer, xdg-shell, xdg-decoration, wp-viewporter, wp-fractional-scale). `objects.zig`: ids criados e o que cada um é.
- `session.zig`: a conversa, sem socket: `feed(bytes)` entra, `out` sai, `pop()` dá `platform/event.zig`. Faz o registro, a janela, responde ao ping, segue tamanho, estado e escala (fractional-scale em 1/120; sem ele, `preferred_buffer_scale` inteiro; sem os dois, 1), e trata o clique na decoração (mover, redimensionar, maximizar, minimizar, fechar). Ponteiro só para isso: a entrada completa é a E3.2.
- `decoration.zig`: barra de título desenhada pelo cliente (GNOME não desenha); pede `server_side` ao compositor e só desenha se ele responder `client_side` ou não tiver o protocolo. Layout e acerto em px lógicos, desenho em físicos.
- `buffers.zig`: dois buffers num pool; `release` os libera; copia o quadro na tela para o buffer novo para valer só a área suja. `window.zig`: monta decoração + comandos do app, `damage.diff`, `cpu.render`, `commit` com `damage_buffer`; nada é mostrado se nada mudou.
- `system.zig`: socket (`sendmsg`/`recvmsg` com `SCM_RIGHTS`), `poll`, `memfd_create` + `mmap`. `main.zig`: laço que só desenha após evento (hoje uma amostra).

Limites: sem `wl_output` (escala só por fractional-scale ou `preferred_buffer_scale`), sem cursor próprio, sem teclado nem área de transferência (E3.2).

## Testes

`src/test/all.zig` reúne os testes; coverage em 100% como nos demais projetos. Em `support/`: `compositor.zig` (compositor de mentira para a sessão e a janela), `fake.zig` (superfície, glifos e imagens de mentira), `sfnt.zig` (monta fontes sintéticas, com ou sem tabelas de hinting), `hint.zig` (máquina para rodar programas de bytes), `direct.zig` (glifos rasterizados sem atlas), `pam.zig` e `reference.zig`.

Referências de imagem em `src/test/reference/<nome>.pam`, comparadas pelo hash dos pixels. Referência nova começa como arquivo vazio; para gerar ou atualizar, `DRACMA_REFERENCE_UPDATE=1 zig build test` (confira a imagem antes de commitar). Numa diferença sem a variável, a imagem desenhada vai para `zig-out/reference/<nome>.actual.pam` e o teste falha. Os testes rodam a partir da raiz do repositório.
