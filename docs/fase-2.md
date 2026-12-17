# Fase 2 — Renderizador (CPU, sem janela)

Detalhamento das etapas E2.1 a E2.6 de `docs/PLANO.md`. O plano continua sendo a fonte: este documento só desce ao nível de arquivos, tipos, regras e testes.

Marcação:

- **[Plano]**: decisão já registrada no `PLANO.md` (ou nos `AGENTS.md`/`build.conf`); não se discute aqui.
- **[Proposta]**: sugestão deste documento; vale até alguém decidir diferente. Ao virar decisão, sobe para o `PLANO.md`.
- **Ax**: ponto decidido pelo usuário em 2026-12-14; tabela no fim.

## Situação (2026-12-15)

E2.1 a E2.6 e E2.4b implementadas; `zig build test` (coverage 100%) e `zig build cross` passam; `zig build bench`: 4,7 ms por quadro 1920×1080 (sem hinting; medir de novo com ele).

| Etapa | Situação |
|---|---|
| E2.1–E2.4, E2.5, E2.6 | ✅ |
| E2.4b | ✅ |

Onde o código ficou diferente do que está abaixo:

- E2.3: `merge` funde retângulos que se sobrepõem, se tocam ou estão a até `merge_gap` px, em vez do critério de desperdício pelo perímetro.
- E2.4: o acumulador limita os pontos à área do bitmap (erro de arredondamento do `f32` não sai dela).
- E2.5: o LRU é um relógio (contador por uso) em vez de `std.DoublyLinkedList`: despeja o de menor contagem fora do quadro atual. Glifo maior que o atlas vem do rasterizador sem passar por ele.
- E2.6: sem espaços no começo de linha depois de quebra automática por construção (espaço nunca passa do limite); `measure` devolve `fonts.Error!i32`; os `bounds` vêm da caixa do glifo (`Font.box`), escalada e arredondada para fora, e um teste confere que nada é pintado fora deles. `max_lines` atingido por uma linha vazia depois de `\n` também leva reticências.
- E2.4b: conferido contra o FreeType 2.13.2 (interpretador v40, compatibilidade retroativa) glifo a glifo, nas duas faces, de 6 a 64 px: contornos idênticos; três glifos ficam anotados em `hint_liberation_test.zig`. Diferenças do detalhamento:
  - Escala exata do tamanho em 26.6 (`size / unitsPerEm`), e um tamanho por vez em cache: o `prep` roda de novo quando o tamanho muda, duas vezes como no FreeType (sem e com subpixel).
  - `IDEF` não é suportado; índice ou ponto fora da faixa é erro (o FreeType às vezes ignora): o glifo sai sem hinting.
  - Quando o `prep` desliga o hinting (`INSTCTRL`, a Liberation abaixo de 7 px), sai o contorno sem hinting, igual ao do FreeType.
  - A zona crepuscular volta à do `prep` a cada glifo.
  - Composto com pontos casados (sem `ARGS_ARE_XY_VALUES`) ou deslocamento escalado pela matriz sai sem hinting.
  - O cache desenha com hinting; `support/direct.zig` continua sem, e o teste do cache tem referências próprias (`text_acao_*_hinted`).

---|---|
| E2.1–E2.4, E2.4b, E2.5, E2.6 | ⬜ |

---

## Estado atual do repositório (2026-12-14)

O que existe e serve à Fase 2:

- `module/dracma/src/main/infrastructure/ui/`: `store/` implementado (E1.6, E1.13; hoje `infrastructure/persistence/`); `app/`, `ui/`, `gfx/cpu/` só com `.gitkeep`; `main.zig` escolhe `platform/<so>/main.zig`, todos com `main` vazio.
- **O client já tem testes e coverage**: `module/dracma/src/test/all.zig` e `store_test.zig`. Vale `coverage = 100`; a Fase 2 só acrescenta linhas ao `all.zig`.
- Regras de `layer` do cliente no `build.conf` raiz: `client/gfx/` não importa `client/ui/`, `client/app/`, `client/platform/`; `client/ui/` não importa `client/platform/` nem `client/gfx/cpu/`.
- Checks de código (`build/module/build.*.zig`): função ≤ 30 linhas, ≤ 5 parâmetros, ciclomática ≤ 15, cognitiva ≤ 10, aninhamento ≤ 3, arquivo ≤ 500 linhas, linha ≤ 150, ≤ 10 imports, struct ≤ 20 campos e ≤ 20 funções públicas, `unwraps = 0` (nada de `.?` nem `unreachable` fora de teste), `errdefer = 0`, imports absolutos a partir de `src/main`. No `errdefer`, alocador chamado `a` ou `scratch` (ou com `arena` no nome) conta como arena e não é verificado (`arenas` do `build.conf`).
- Coverage por projeto (`build/module/coverage*.zig`): o instrumentador copia também os arquivos que não são `.zig`, então `@embedFile` de uma fonte funciona na cópia instrumentada. Limite de 65.536 ramos por projeto (`coverage_probe.capacity`).
- `commons`: `text.zig` (`compose` = NFC do latim, `strip`, `length`, `upper`, `normalize`), `latin.zig` (tabelas), `money.zig`. O `commons/pdf` tem `cmap.zig` e `font.zig`, mas são do PDF (ToUnicode): não servem ao TrueType.
- `zig build cross` compila o client para x86_64-linux, x86_64-windows e aarch64-linux-android **sem libc** (`link_libc = false` no cross).
- CI (`.github/workflows/ci.yml`) roda `zig build test` e `zig build cross` em `ubuntu-latest` (x86_64), com o Zig 0.17.1 baixado e em cache.
- `std` do Zig 0.17.1 tem o que a fase precisa: `std.unicode.Utf8View`/`utf8Decode`, `std.mem.readInt(.., .big)`, `std.hash.XxHash64`, `std.hash.Crc32`, `std.DoublyLinkedList` (intrusiva), `std.AutoHashMapUnmanaged`, `std.ArrayList`, `std.testing.environ`.

O que falta (e a fase cria):

- **Nenhum código de `gfx/` ou texto.** Tudo é novo.
- Nenhuma fonte no repositório (`git ls-files` não tem `.ttf`). As Liberation desta máquina estão em `/usr/share/fonts/truetype/liberation/`.
- Nenhum formato de imagem de referência nem utilitário de hash de buffer.
- O client ainda era `gtk = true` no `build.zig` (saiu na E3.8): nada da Fase 2 usa GTK.

## Decisões do plano que valem para a fase [Plano]

- Só `std`; nenhuma biblioteca do sistema no renderizador (é Zig puro, testável sem janela).
- Desenho só na CPU, num buffer `0xAARRGGBB`, redesenhando só a área suja; quadro só quando há evento.
- A UI gera uma lista de primitivas próprias; o backend `gfx/cpu/` a rasteriza.
- Testes de desenho rodam no backend CPU em memória e comparam o hash do buffer com uma imagem de referência.
- Cobertura 100%: lógica em funções puras; `// coverage: off` só no arquivo fino de FFI (não há FFI nesta fase).
- Fontes Liberation Sans (regular e negrito) embutidas com `@embedFile`; tabelas `cmap`, `glyf`, `loca`, `hmtx`, `kern`; antialiasing por cobertura; sem shaping complexo (só alfabeto latino, ponto em aberto do plano).
- Atlas: glifos por (fonte, tamanho, escala, posição em quartos de pixel), textura de um canal, despejo LRU por glifo.
- Texto: medir, quebrar linhas, reticências, alinhamento; UTF-8 com acentos.
- Pixel `0xAARRGGBB`, mistura com correção de gama, escala em 1/120, referências PAM, imagem com redimensionamento, um comando por glifo, texto em `gfx/text/`, quadro 1920×1080 em menos de 16 ms (as decisões A2–A8 e A15 já estão no `PLANO.md`).
- Uma etapa por branch/PR (a Fase 1 saiu num branch só; aqui vale o plano), `zig build test` verde e `AGENTS.md` do que mudou atualizado; regras de `layer` novas entram antes do código que protegem; texto visível novo entra nos dois idiomas (a Fase 2 não tem texto visível).

## Convenções da fase [Proposta]

Valem para as seis etapas; fixá-las na E2.1 evita retrabalho.

**Coordenadas.** Origem no canto superior esquerdo, y para baixo, em **pixels físicos** (a UI multiplica pela escala antes de emitir). Retângulos em `i32` inteiros. Onde há subpixel (linha, contorno de glifo, avanço de texto), ponto fixo 26.6 (`i32`, 1/64 px), como no FreeType: determinístico e com hash estável.

**Escala.** `u16` em 1/120 (120 = 1,0; 150 = 1,25; 240 = 2,0), a mesma unidade do `wp_fractional_scale_v1` do Wayland (E3.1). Ver A6.

**Cor.** Nos comandos, `Color` RGBA de 8 bits **não** premultiplicada (o que a UI e o tema escrevem); o backend premultiplica ao desenhar. No buffer, premultiplicada [Plano].

**Pixel do buffer.** `u32` na ordem nativa como `0xAARRGGBB` (em little-endian, bytes B, G, R, A). É exatamente `WL_SHM_FORMAT_ARGB8888` (premultiplicado) e o DIB de 32 bits do Win32, sem conversão na apresentação; o Android (`WINDOW_FORMAT_RGBA_8888`) troca R e B ao copiar a área suja (E9.3). Decidido (A3).

**Mistura.** `src-over` com correção de gama (A4), em inteiros: as cores passam de sRGB para linear por tabela (256 entradas, 16 bits), a mistura com o alfa e a cobertura é feita em linear e volta a sRGB por tabela. Tabelas geradas em `comptime`. O buffer continua em sRGB premultiplicado; destino translúcido é desmultiplicado antes de converter [Proposta]. `div255(x) = (x + 128 + ((x + 128) >> 8)) >> 8` continua valendo para alfa e cobertura.

**Determinismo.** Rasterização com inteiros ou `f32` em modo estrito (padrão do Zig, sem `@setFloatMode(.optimized)`), sem SIMD dependente de CPU no caminho que muda o resultado. O hash tem de bater em Debug e ReleaseSafe e em x86_64 e aarch64.

**Hash e referências** [Plano: PAM]. Hash = `std.hash.XxHash64.hash(0, std.mem.sliceAsBytes(pixels))` sobre as linhas visíveis (sem o excedente do `stride`). Imagens de referência em `module/dracma/src/test/infrastructure/ui/reference/<nome>.pam` (PAM `P7`, RGB_ALPHA, sem compressão: abre no GIMP/ImageMagick e o leitor/escritor cabe em ~60 linhas de teste). O teste lê a referência com `@embedFile` (os testes ficam em cache: lida em execução, uma referência editada não refaria o teste; referência nova começa como arquivo vazio) e compara o hash do buffer com o dos pixels dela. Se divergir e `DRACMA_REFERENCE_UPDATE=1` (`std.testing.environ`), grava o buffer como nova referência; sem a variável, grava `zig-out/reference/<nome>.actual.pam` e falha. Para os caminhos relativos, `addTests` do `build.zig` passa a fixar o diretório na raiz (`setCwd`, como já faz o `addSamples`). Decidido (A2).

**Alocação** (`AGENTS.md` raiz, "Alocação de memória"). Duas arenas por quadro, alternadas, mais buffers fixos no `gpa`; desenhar sem nada novo não aloca.

| Dado | Alocador | Vida |
|---|---|---|
| Lista de comandos, temporários de layout e do diff, retângulos sujos | arena do quadro (`scratch`) | um quadro (a lista, dois) |
| Framebuffer | da plataforma (`wl_shm`, DIB) | até redimensionar |
| Atlas, fontes | `gpa` | o processo |
| Acumulador, `Outline`, bitmap de rascunho | `gpa`, reaproveitados | o processo; só crescem |

- Duas arenas porque a E2.3 compara com a lista anterior: no quadro novo, limpa-se a mais velha e escreve-se nela. O `app` (Fase 3) é o dono das duas.
- Limpeza com `reset(.{ .retain_with_limit = n })`: reaproveita a memória sem voltar ao sistema e não retém para sempre o pico de um quadro. A `List` volta a `.empty` junto.
- Os comandos não têm ponteiros (glifo é chave, imagem é id): a lista anterior não referencia memória do outro quadro.
- Caminho quente: `render` não aloca, acerto no atlas não aloca, e o atlas tem tamanho fixo (despeja em vez de crescer).

Todo tipo que aloca recebe `std.mem.Allocator` explícito. O nome diz o tempo de vida, porque o check `errdefer` confia nele: `scratch` ou `arena` para arena, `gpa` para memória com dono; `a` não se usa (o check o trata como arena). Falta de memória testada com `std.testing.checkAllAllocationFailures` ou `failing_allocator`; como na Fase 1, decidir sem alocar e aplicar depois de reservar capacidade reduz esses ramos.

**Erros.** Conjuntos de erro próprios por arquivo (`error{InvalidFont}`, `error{UnbalancedClip}`, `error{AtlasFull}`…); nada de `@panic` com entrada externa (fonte malformada é erro, não pânico).

**Arquivos.** Um conceito por arquivo, dentro dos limites dos checks (500 linhas, 20 funções públicas). Imports absolutos a partir de `src/main` (`@import("gfx/commands.zig")`).

**Testes.** Em `module/dracma/src/test/infrastructure/ui/`, um `<assunto>_test.zig` por arquivo testado, reunidos no `module/dracma/src/test/all.zig` que já existe. Apoio só de teste (PAM, hash, fontes falsas) em `module/dracma/src/test/infrastructure/ui/support/`, fora da medição de coverage. Superfícies de teste pequenas (até 256×256) para o CI em Debug não ficar lento.

**Camadas (novas linhas no `build.conf` raiz, antes do código)** [Proposta]:

```
layer = client/gfx/commands.zig client/gfx/raster.zig client/gfx/font/ client/gfx/atlas.zig client/gfx/glyphs.zig: client/gfx/cpu/
layer = client/gfx/: client/ui/ client/app/ client/platform/ client/store/ domain/
```

A primeira garante que só o backend depende das primitivas, nunca o contrário (o `gfx/cpu/` é trocável). A segunda substitui a linha atual de `client/gfx/` acrescentando `client/store/` e `domain/`: o renderizador não conhece o negócio. Atenção: um `layer` no `build.conf` **do projeto** substitui todas as linhas do raiz; por isso as linhas vão no raiz.

## Mapa de arquivos [Proposta]

```
module/dracma/src/main/infrastructure/ui/gfx/
  commands.zig        E2.1  Rect, Color, Point, Command, List, bounds()
  raster.zig          E2.2  acumulador de cobertura (área assinada), usado por linha e glifo
  cpu/surface.zig     E2.2  Surface (pixels, largura, altura, stride), clear, blend
  cpu/render.zig      E2.2  render(surface, comandos, retângulos sujos, fontes de glifo/imagem)
  cpu/shapes.zig      E2.2  retângulo arredondado, borda, linha
  damage.zig          E2.3  diff entre listas → retângulos sujos fundidos
  font/font.zig       E2.4  Font.parse, diretório de tabelas, head/maxp/hhea/hmtx
  font/cmap.zig       E2.4  formatos 4 e 12
  font/glyf.zig       E2.4  loca/glyf: contornos simples e compostos → Outline
  font/kern.zig       E2.4  kern formato 0
  font/outline.zig    E2.4  Outline e rasterização em Bitmap (usa gfx/raster.zig)
  font/embedded.zig   E2.4  @embedFile das fontes OFL
  font/LiberationSans-{Regular,Bold}.ttf, font/OFL.txt
  font/hint/          E2.4b interpretador TrueType
  atlas.zig           E2.5  empacotamento e despejo LRU por glifo
  glyphs.zig          E2.5  cache: chave → cobertura (atlas ou rasterização), GlyphSource do backend
module/dracma/src/main/infrastructure/ui/gfx/text/
  measure.zig         E2.6  avanço, kerning, métricas de linha
  layout.zig          E2.6  quebra, reticências, alinhamento → glifos posicionados → comandos
module/dracma/src/test/infrastructure/ui/
  support/{pam,hash,fake_glyphs}.zig, reference/*.pam, <assunto>_test.zig (reunidos em src/test/all.zig, que já existe)
```

O texto (E2.6) fica em `gfx/text/` (A7).

## Ordem de execução recomendada

1. **E2.1 Primitivas**: define os tipos que todas as outras usam. Entram antes as linhas de `layer` acima.
2. **E2.2 Backend CPU**: desenha glifos por uma interface (`GlyphSource`) com uma fonte falsa nos testes; não espera a E2.4/E2.5. Cria `gfx/raster.zig`, reaproveitado depois pelos glifos.
3. **E2.3 Área suja**: só depende da E2.1 para o diff; a prova forte (renderização parcial = renderização total) usa a E2.2.
4. **E2.4 Fonte TrueType**: o teste "Ação R$ 1.234,56" usa o backend da E2.2 com uma `GlyphSource` direta (sem atlas) e um posicionamento mínimo (avanço + kerning) no apoio de teste.
5. **E2.5 Atlas**: vira a `GlyphSource` real.
6. **E2.6 Texto**: usa métricas da E2.4 e emite comandos de glifo da E2.1.

A Fase 2 não depende da Fase 1 (A1) nem importa `domain`; o texto recebe bytes UTF-8 prontos.

A **E2.4b** (hinting) vem depois da E2.4 e não bloqueia a E2.5 nem a E2.6, que funcionam com o contorno sem hinting.

Grafo de dependências: E2.1 → E2.2 → {E2.3, E2.4}; E2.4 → E2.5 → E2.6; E2.3 é independente de E2.4..E2.6.

---

## E2.1 Primitivas (`gfx/commands.zig`)

**Objetivo** [Plano]: a lista de primitivas que a UI emite e o backend desenha: retângulo cheio com cantos arredondados, borda, linha, glifo do atlas, imagem, recorte (push/pop); caixa delimitadora de cada comando.

**Dependências.** Nenhuma etapa da fase. Pré-requisito de build: linhas de `layer` novas no `build.conf` raiz.

**Arquivos.**
- Criar `module/dracma/src/main/infrastructure/ui/gfx/commands.zig`.
- Criar `module/dracma/src/test/infrastructure/ui/commands_test.zig` e acrescentá-lo ao `all.zig`.
- Alterar `build.conf` (camadas), `module/dracma/src/main/infrastructure/ui/AGENTS.md` (`gfx/`), `build/AGENTS.md` (a frase "hoje `commons` e `domain`" sobre quem tem `all.zig`: o `client` já tem).
- Remover `module/dracma/src/test/.gitkeep`, que sobrou.

**Tipos e assinaturas** [Proposta]:

```zig
pub const Fixed = i32; // 26.6: 64 = 1 px

pub const Point = struct { x: Fixed, y: Fixed };

pub const Rect = struct {
    x: i32, y: i32, w: i32, h: i32, // w, h ≥ 0; vazio se w == 0 ou h == 0
    pub fn isEmpty(r: Rect) bool;
    pub fn intersect(a: Rect, b: Rect) Rect;     // vazio se não se tocam
    pub fn unite(a: Rect, b: Rect) Rect;         // vazio é elemento neutro
    pub fn contains(a: Rect, b: Rect) bool;
    pub fn area(r: Rect) i64;
    pub fn outset(r: Rect, n: i32) Rect;
};

pub const Color = struct { r: u8, g: u8, b: u8, a: u8 }; // não premultiplicada

pub const FontId = enum(u8) { _ };   // índice na tabela de fontes do client
pub const ImageId = enum(u32) { _ };

pub const GlyphKey = struct {
    font: FontId,
    glyph: u16,      // índice do glifo na fonte, não o code point
    size: u16,       // tamanho lógico em 1/64 px
    scale: u16,      // 1/120
    subpixel: u2,    // posição horizontal em quartos de pixel (A12)
};

pub const Fill = struct { rect: Rect, radius: u16, color: Color };
pub const Border = struct { rect: Rect, radius: u16, width: u16, color: Color };
pub const Line = struct { from: Point, to: Point, width: Fixed, color: Color };
pub const Glyph = struct { key: GlyphKey, origin: [2]i32, bounds: Rect, color: Color };
pub const Image = struct { id: ImageId, generation: u32, dest: Rect };

pub const Command = union(enum) {
    fill: Fill,
    border: Border,
    line: Line,
    glyph: Glyph,
    image: Image,
    push_clip: Rect,
    pop_clip,
};

/// Caixa de pixels que o comando pode tocar (com a franja do antialiasing); null para push/pop.
pub fn bounds(command: Command) ?Rect;

pub const List = struct {
    commands: std.ArrayList(Command),
    depth: u8,                       // profundidade de recorte aberta
    pub const empty: List;
    // `scratch`: a arena do quadro; a lista não tem `deinit`.
    pub fn fill(self: *List, scratch: Allocator, value: Fill) !void;
    pub fn border(self: *List, scratch: Allocator, value: Border) !void;
    pub fn line(self: *List, scratch: Allocator, value: Line) !void;
    pub fn glyph(self: *List, scratch: Allocator, value: Glyph) !void;
    pub fn image(self: *List, scratch: Allocator, value: Image) !void;
    pub fn pushClip(self: *List, scratch: Allocator, rect: Rect) !void;
    pub fn popClip(self: *List, scratch: Allocator) !void;   // error.UnbalancedClip sem push aberto
    pub fn finish(self: *const List) ![]const Command; // error.UnbalancedClip com push aberto
};
```

**Passos.**
1. Linhas de `layer` no `build.conf`; `zig build` verde (ainda sem código).
2. `Rect` e operações; `Color`; `Point`/`Fixed` com conversões (`fromPixels`, `floor`, `ceil`).
3. Structs de cada comando e o `Command`.
4. `bounds()` por tipo (regras abaixo).
5. `List` com normalização na entrada (regras abaixo) e equilíbrio de recortes.
6. `commands_test.zig` no `all.zig`; `zig build test` mede o client.
7. `AGENTS.md` do client: seção `gfx/` com as convenções (coordenadas, cor, 26.6).

**Regras e casos de borda.**
- `fill`: `radius` limitado a `min(w, h) / 2`; `bounds` = o próprio retângulo (antialiasing só por dentro).
- `border`: traço inteiro **para dentro** do retângulo; `width ≥ min(w, h) / 2` vira `fill`; `width == 0` não desenha.
- `line`: extremidades retas (butt), largura em 26.6; `bounds` = caixa dos quatro cantos do quadrilátero arredondada para fora, +1 px de franja; comprimento zero não desenha.
- `glyph`: `bounds` vem pronto de quem gera o comando (E2.6, a partir da caixa do glifo na fonte já escalada, arredondada para fora); o backend nunca desenha fora dele. O glifo é identificado pela chave, **não** pela posição no atlas: o despejo do atlas não invalida a lista nem o diff.
- `image`: redimensionada para preencher `dest` (A5), com interpolação bilinear [Proposta]; `generation` muda quando os pixels mudam, para o diff enxergar.
- Recorte: retangular, intersecta com o anterior; `push_clip` vazio é válido (tudo dentro some). Profundidade máxima fixa (32) para o backend usar pilha sem alocação; passar dela é `error.ClipTooDeep`.
- Normalização [Proposta]: comando sem efeito (retângulo vazio, `a == 0`, largura zero) **não** entra na lista. Isso deixa a lista e o diff menores, mas a UI não pode contar com o índice do comando.
- Overflow: coordenadas `i32` somadas a largura/altura com `std.math.add` (`error.Overflow`), já que a UI pode gerar valores absurdos ao rolar.

**Testes** (`commands_test.zig`).
- `Rect`: interseção disjunta, contida, de borda (encostar não intersecta), vazio neutro na união, `outset` negativo até vazio.
- `bounds` de cada tipo, incluindo linha diagonal, linha de 0,5 px, glifo e push/pop (`null`).
- Normalização: cada caso sem efeito não gera comando; raio e borda grandes são limitados.
- Recortes: pop sem push, push sem pop no `finish`, profundidade 33.
- Falta de memória com `std.testing.failing_allocator` em cada `append`.

**Pronto** [Plano]: testes de construção e de caixas; [Proposta] coverage do client continua em 100%.

**Riscos e pontos em aberto.**
- Um comando por glifo (A8) pesa (um texto de 40 letras = 40 comandos); se a medição mostrar custo, troca-se por `glyph_run`, que é interno.
- Cor e unidades decididas aqui contaminam todas as fases seguintes (A3, A6).

---

## E2.2 Backend CPU (`gfx/cpu/`)

**Objetivo** [Plano]: rasterizar a lista num buffer `0xAARRGGBB` premultiplicado, com recorte e mistura alfa, só nos retângulos sujos.

**Dependências.** E2.1. Os glifos vêm por interface (a E2.4/E2.5 ainda não existem); imagens também.

**Arquivos.**
- `gfx/raster.zig`: acumulador de cobertura por área assinada (o mesmo algoritmo do font-rs/stb_truetype 2): recebe segmentos de reta em 26.6 e produz cobertura 0..255 por pixel. Fica fora de `cpu/` porque a E2.4 o reutiliza para rasterizar contornos.
- `gfx/cpu/surface.zig`, `gfx/cpu/shapes.zig`, `gfx/cpu/render.zig`.
- Testes: `raster_test.zig`, `surface_test.zig`, `shapes_test.zig`, `render_test.zig`; apoio `support/pam.zig`, `support/hash.zig`, `support/fake_glyphs.zig`; referências em `reference/`.

**Tipos e assinaturas** [Proposta]:

```zig
// gfx/raster.zig
pub const Accumulator = struct {
    cells: []f32, width: u32, height: u32,
    pub fn init(gpa: Allocator, width: u32, height: u32) !Accumulator;
    pub fn deinit(self: *Accumulator, gpa: Allocator) void;
    pub fn reset(self: *Accumulator, width: u32, height: u32) void; // reaproveita a memória
    pub fn segment(self: *Accumulator, from: Point, to: Point) void;
    pub fn coverage(self: *const Accumulator, out: []u8) void;     // soma acumulada, min(1, |a|)·255
};

// gfx/cpu/surface.zig
pub const Surface = struct {
    pixels: []u32, width: u32, height: u32, stride: u32, // stride em pixels
    pub fn rect(self: Surface) Rect;
    pub fn clear(self: Surface, area: Rect, color: Color) void;
    pub fn blendSpan(self: Surface, x: i32, y: i32, coverage: []const u8, color: Premultiplied) void;
};
pub const Premultiplied = u32; // 0xAARRGGBB
pub fn premultiply(color: Color) Premultiplied;

// gfx/cpu/render.zig
pub const Coverage = struct { pixels: []const u8, width: u16, height: u16, stride: u16, left: i16, top: i16 };
pub const GlyphSource = struct {
    context: *anyopaque,
    coverageFn: *const fn (context: *anyopaque, key: GlyphKey) ?Coverage,
};
pub const ImageSource = struct {
    context: *anyopaque,
    pixelsFn: *const fn (context: *anyopaque, id: ImageId) ?ImagePixels, // premultiplicados
};
pub const Sources = struct { glyphs: GlyphSource, images: ImageSource, background: Color };

/// `accumulator`: trabalho da linha, do tamanho do maior `bounds`; `render` não aloca.
pub fn render(surface: Surface, commands: []const Command, dirty: []const Rect, sources: Sources, accumulator: *Accumulator) void;
```

`GlyphSource`/`ImageSource` seguem o padrão de extensão do projeto (`{ context, fn }`, como o `Channel` do logger).

**Passos.**
1. `surface.zig`: `premultiply`, `div255`, `clear`, `blendSpan` (cobertura × cor sobre o destino). Testes de valor exato por pixel.
2. `raster.zig`: acumulador; testes com quadrado alinhado, meio pixel, triângulo, contorno em sentido inverso (mesma cobertura), dois contornos sobrepostos no mesmo sentido (cobertura não passa de 255).
3. `shapes.zig`:
   - retângulo sem raio: caminho rápido por linha (`@memset` se opaco e cobertura total);
   - cantos arredondados: cobertura analítica por pixel nos quatro quadrados de canto, `clamp(r + 0,5 − d, 0, 1)` com `d` = distância do centro do pixel ao centro do arco (`@sqrt` em `f32` é exato pelo IEEE, logo determinístico); meio do retângulo como no caminho rápido;
   - borda: cobertura do externo menos a do interno (raio interno = `max(0, r − width)`);
   - linha: quadrilátero (perpendicular × largura/2) passado ao `Accumulator`; largura < 1 px vira cobertura proporcional (hairline).
4. `render.zig`: para cada retângulo sujo (já recortado à superfície): `clear` com `background`; percorre os comandos mantendo a pilha de recortes (array fixo de 32); desenha os que intersectam `sujo ∩ recorte`; glifo via `GlyphSource` (null = não desenha) com a cor do comando; imagem via `ImageSource`, redimensionada para `dest` e misturada.
5. Apoio de teste: escritor/leitor PAM, hash, fonte de glifos falsa (bitmaps sintéticos), utilitário "renderiza e compara com referência".
6. Referências geradas, conferidas a olho e versionadas.
7. Medição do A15: passo próprio no `build.zig` (ex.: `zig build bench`, sempre em ReleaseSafe), fora do `test` [Proposta].

**Regras e casos de borda.**
- Nada é escrito fora de `sujo ∩ recorte ∩ superfície`, mesmo que o comando ou o `bounds` digam outra coisa (teste com sentinela em volta).
- Retângulos sujos sobrepostos só custam tempo: cada um limpa e redesenha tudo o que o toca, então o resultado é o mesmo.
- `stride > width`: o excedente nunca é tocado (Wayland e Windows podem impor `stride`).
- Coordenadas negativas e comandos parcialmente fora da superfície.
- Alfa: cor com `a = 255` e cobertura 255 substitui o pixel; com `a = 0` nunca chega (normalizada na E2.1); `src-over` sobre fundo transparente dá a própria cor premultiplicada.
- Sem alocação em `render`: o `Accumulator` da linha é recebido pronto; linha cujo `bounds` (recortado) não cabe nele é desenhada em faixas [Proposta].
- Imagem: `generation` não é usada no desenho, só no diff.

**Testes.**
- Exatos por pixel (sem hash) para `div255`, `premultiply`, `blendSpan`, `clear` e o caminho rápido do retângulo.
- Por hash contra referência [Plano]: retângulo com raio 0, 4 e máximo; borda fina e grossa; linhas horizontal, vertical, 45°, quase horizontal e hairline; glifo falso com cores; imagem com alfa; recorte aninhado cortando cada tipo; cena mista.
- Propriedade: renderizar com um retângulo sujo = superfície inteira e com uma grade de 4×4 retângulos sujos dá o mesmo hash.
- Sentinela: superfície maior que a área desenhada, conferir que fora dela tudo continua com o padrão inicial.

**Pronto** [Plano]: testes por hash contra imagens de referência. [Proposta] Mais a propriedade "grade de sujos = quadro inteiro" e coverage 100%.

**Riscos e pontos em aberto.**
- Gama (A4) e redimensionamento (A5) custam por pixel; o caminho rápido do retângulo opaco não mistura e não paga.
- Meta (A15): quadro cheio 1920×1080 (~2.000 comandos) em menos de 16 ms em ReleaseSafe na máquina de desenvolvimento, medido por comando à parte, fora do CI.
- `f32` no acumulador: estável no mesmo binário; entre x86_64 e aarch64 só se não houver fusão (FMA). O modo estrito do Zig não funde; não usar `@mulAdd` nem modo otimizado no rasterizador.

---

## E2.3 Área suja (`gfx/damage.zig`)

**Objetivo** [Plano]: comparar a lista do quadro com a anterior e devolver os retângulos alterados, fundindo os próximos.

**Dependências.** E2.1 (comandos e `bounds`). E2.2 para o teste de equivalência.

**Arquivos.** `gfx/damage.zig`; `damage_test.zig`.

**Tipos e assinaturas** [Proposta]:

```zig
pub const Options = struct {
    max_rects: u8 = 8,   // acima disso, um só retângulo (a união)
    merge_gap: i32 = 8,  // funde se a união desperdiçar até merge_gap·perímetro px
};

/// Retângulos (recortados a `surface`, não vazios) onde `current` desenha diferente de `previous`.
pub fn diff(
    scratch: Allocator,
    previous: []const Command,
    current: []const Command,
    surface: Rect,
    options: Options,
    out: *std.ArrayList(Rect),
) !void;

/// Funde retângulos que se tocam ou estão a `merge_gap`; usado por `diff` e pela plataforma (exposição da janela).
pub fn merge(rects: *std.ArrayList(Rect), options: Options) void;
```

**Algoritmo** [Proposta].
1. Para cada lista, percorrer os comandos mantendo o recorte efetivo e produzir, por comando que pinta, `(hash, área)`: `hash` = XxHash64 do comando **e** do recorte efetivo (um recorte que muda altera todos os comandos de dentro); `área = bounds ∩ recorte`. Comandos com área vazia saem.
2. Cortar o prefixo e o sufixo comuns (mesmo hash na mesma ordem): o caso comum de "uma coisa mudou" acaba aqui.
3. No miolo, emparelhar em ordem: um mapa `hash → fila de índices` da lista antiga; para cada comando novo, procurar na fila um índice maior que o último emparelhado (emparelhamento monotônico, O(n)). Emparelhado = inalterado. Os não emparelhados das duas listas sujam suas áreas.
4. O emparelhamento monotônico preserva a ordem relativa: se dois comandos inalterados trocam de ordem e se sobrepõem, um deles fica sem par e suja a área (correto). A ordem de um inalterado em relação a um alterado não importa: a área do alterado já está suja e é redesenhada inteira, em ordem.
5. `merge`, depois recorte à superfície.
6. Quadro inteiro quando `previous` está vazio (primeiro quadro). Mudança de tamanho ou escala da superfície e troca de tema são decididas por quem chama (passa uma lista anterior vazia).

**Regras e casos de borda.**
- Imagem com mesmo `id` e `generation` nova muda o hash.
- Glifo: a chave entra no hash, a posição no atlas não (despejo não suja nada).
- Comando que só muda de posição suja a área antiga e a nova.
- Listas iguais → nenhum retângulo.
- Comandos duplicados idênticos (dois fundos iguais) → a fila do mapa resolve.
- `merge` até ponto fixo (uma fusão pode criar nova interseção); acima de `max_rects`, união de todos.

**Testes.**
- [Plano] "mudar um botão suja só a área dele": cena com fundo e três botões (fill + border + glifos); mudar a cor do botão do meio → exatamente o `bounds` dele; mudar o texto (outro número de glifos) → idem.
- Dois botões distantes mudam → dois retângulos; próximos → um.
- Recorte que muda de tamanho suja os comandos de dentro.
- Troca de ordem de dois inalterados sobrepostos → suja; não sobrepostos → [Proposta] também suja (o emparelhamento não sabe), aceitável.
- Mais de `max_rects` mudanças espalhadas → um retângulo.
- Equivalência com a E2.2: renderizar o quadro A inteiro, depois o quadro B só nos retângulos de `diff(A, B)`, dá o mesmo hash que renderizar B inteiro. Rodar para uma dezena de pares de cenas.
- Falta de memória no mapa.

**Pronto** [Plano]: mudar um botão suja só a área dele. [Proposta] Mais a equivalência parcial = total.

**Riscos e pontos em aberto.**
- Custo: dois hashes por comando por quadro; com listas de poucos milhares, irrelevante.
- Colisão de hash de 64 bits trataria comandos diferentes como iguais; probabilidade desprezível, mas o teste de equivalência cobre o resto.
- `merge_gap` e `max_rects` são chutes; calibrar na E3.1 com o Wayland (`wl_surface.damage_buffer`).

---

## E2.4 Fonte TrueType (`gfx/font/`)

**Objetivo** [Plano]: ler `cmap`, `glyf`, `loca`, `hmtx`, `kern`; rasterizador de contornos com antialiasing por cobertura; fonte OFL embutida com `@embedFile`.

**Dependências.** E2.2 (`gfx/raster.zig` e backend para o teste de referência).

**Fonte** (A9): **Liberation Sans 2.1.5, regular e negrito** (SIL OFL 1.1). Conferido no arquivo instalado: contornos TrueType (`glyf`), tabela `kern` versão 0 com uma subtabela formato 0 (908 pares), `unitsPerEm = 2048`, `loca` longo, 401 KiB. Noto Sans e Carlito, também OFL, **não** têm `kern` (só `GPOS`): com elas o requisito do plano não se cumpre. A Bold também tem `kern`, `fpgm`, `prep` e `cvt ` (conferido); itálico fica de fora.

**Arquivos.**
- `gfx/font/LiberationSans-Regular.ttf`, `LiberationSans-Bold.ttf` e `gfx/font/OFL.txt` (a licença vai junto; A10).
- `gfx/font/embedded.zig`: `pub const regular = @embedFile("LiberationSans-Regular.ttf");` e `bold`. O `@embedFile` é relativo ao arquivo e o módulo de cada arquivo tem raiz no próprio diretório, então a fonte fica **no mesmo diretório** de `embedded.zig`.
- `font.zig`, `cmap.zig`, `glyf.zig`, `kern.zig`, `outline.zig`; testes `font_test.zig`, `cmap_test.zig`, `glyf_test.zig`, `kern_test.zig`, `outline_test.zig`, `text_reference_test.zig`.

**Tabelas** [Proposta, além das do plano]: `head` (`unitsPerEm`, `indexToLocFormat`, caixa geral), `maxp` (`numGlyphs`), `hhea` (`ascender`, `descender`, `lineGap`, `numberOfHMetrics`) são obrigatórias para ler as outras; o plano não as cita. Ignoradas: `GPOS`, `GSUB`, `fpgm`/`prep`/`cvt ` (entram na E2.4b), `OS/2`, `post`, `name`.

**Tipos e assinaturas** [Proposta]:

```zig
// font.zig
pub const Error = error{ InvalidFont, UnsupportedFont };
pub const Font = struct {
    data: []const u8,
    units_per_em: u16, ascender: i16, descender: i16, line_gap: i16,
    glyph_count: u16, long_metrics: u16, loca_long: bool,
    cmap: cmap.Subtable, glyf: []const u8, loca: []const u8, hmtx: []const u8, kern: ?kern.Table,

    pub fn parse(data: []const u8) Error!Font;
    pub fn glyphIndex(self: *const Font, code_point: u21) u16;        // 0 = .notdef
    pub fn metrics(self: *const Font, glyph: u16) Error!HMetrics;     // avanço e lsb em unidades da fonte
    pub fn kerning(self: *const Font, left: u16, right: u16) i16;     // 0 se não há par
    pub fn box(self: *const Font, glyph: u16) Error!?Box;             // null para glifo vazio (espaço)
    pub fn outline(self: *const Font, gpa: Allocator, glyph: u16, out: *Outline) !void;
};

// outline.zig
pub const Outline = struct {            // contornos com segmentos de reta e quadráticas, em unidades da fonte
    points: std.ArrayList(OutlinePoint), contour_ends: std.ArrayList(u16),
    pub fn deinit(...); pub fn clear(...);
};
pub const Bitmap = struct { pixels: []u8, width: u16, height: u16, left: i16, top: i16 };
pub const Spec = struct { units_per_em: u16, pixel_size: Fixed, subpixel: u2 };
/// Buffers reaproveitados entre glifos; o `Bitmap` devolvido aponta para `pixels` e vale até a próxima chamada.
pub const Rasterizer = struct {
    accumulator: Accumulator, pixels: std.ArrayList(u8),
    pub fn deinit(self: *Rasterizer, gpa: Allocator) void;
    /// Escala para `pixel_size` (26.6), achata as quadráticas e rasteriza com `gfx/raster.zig`. Só aloca ao crescer.
    pub fn rasterize(self: *Rasterizer, gpa: Allocator, outline: *const Outline, spec: Spec) !Bitmap;
};
```

**Passos.**
1. Diretório de tabelas: `sfntVersion` `0x00010000` ou `true` (OTF com CFF `OTTO` → `UnsupportedFont`); cada tabela com deslocamento e tamanho dentro do arquivo (senão `InvalidFont`). Leitura big-endian sempre por função que confere limites (`std.mem.readInt` sobre fatia verificada); nenhum índice sem verificação.
2. `head`, `maxp`, `hhea`.
3. `hmtx`: glifo ≥ `numberOfHMetrics` usa o último avanço e lê só o `lsb`.
4. `cmap`: escolher a subtabela por prioridade (3,10) formato 12 > (0,4) formato 12 > (3,1) formato 4 > (0,3) formato 4; outros formatos ignorados; nenhuma utilizável → `UnsupportedFont`. Formato 4: busca binária em `endCode`, `idDelta` módulo 65536, `idRangeOffset` relativo à própria posição, segmento final `0xFFFF`. Formato 12: busca binária nos grupos.
5. `loca`: curto (×2) ou longo; `loca[i] == loca[i+1]` = glifo vazio; deslocamento decrescente ou fora de `glyf` → `InvalidFont`.
6. `glyf` simples: `endPtsOfContours`, pula as instruções, flags com repetição, x/y curtos com sinal pelo bit de "positivo", "igual ao anterior"; pontos fora da curva consecutivos geram o ponto médio implícito; contorno que começa fora da curva começa no ponto médio (ou no último ponto, se estiver na curva).
7. `glyf` composto: componentes com `ARG_1_AND_2_ARE_WORDS`, `ARGS_ARE_XY_VALUES` (sem ele, casamento de pontos → `UnsupportedFont`), escala simples, `X_AND_Y_SCALE`, `TWO_BY_TWO` (F2Dot14), `MORE_COMPONENTS`; recursão com limite de profundidade (8) e de pontos totais (`maxp`); ciclo → `InvalidFont`. Acentuados como `ç` e `ã` costumam ser compostos: o caso é obrigatório, não opcional.
8. `kern` versão 0: somar as subtabelas formato 0 com cobertura horizontal; ignorar as de mínimo e cross-stream; busca binária pelo par `(left << 16) | right`. Versão 1 (Apple) → ignorada (`kern = null`).
9. Rasterização: escala `pixel_size / unitsPerEm` em 26.6, y invertido, quadráticas achatadas por subdivisão com número de passos pela distância do ponto de controle (tolerância ~1/4 px), segmentos para o `Accumulator`; caixa do bitmap = caixa do contorno escalada, arredondada para fora; `left`/`top` = deslocamento da origem do glifo.
10. `embedded.zig` + `OFL.txt`; conferir que `zig build cross` continua passando (o binário cresce ~800 KiB em cada alvo).
11. Teste de referência "Ação R$ 1.234,56".

**Regras e casos de borda.**
- Code point sem glifo → `.notdef` (índice 0), desenhado como a caixa da própria fonte. Sem fonte de substituição.
- Glifo vazio (espaço, U+00A0) tem avanço e nenhum contorno; `box` → null, `rasterize` → bitmap 0×0.
- Fonte truncada, deslocamento fora, `numGlyphs` menor que um índice pedido, contagem de pontos incoerente: sempre `InvalidFont`, nunca pânico nem leitura fora.
- Tamanho 0 ou absurdo (> 1024 px): `rasterize` recusa com erro; a E2.5 trata glifo maior que o atlas.
- A E2.4 rasteriza sem hinting; o ajuste é da E2.4b.
- Quatro posições horizontais por glifo (A12): `rasterize` recebe o deslocamento em quartos de pixel; glifo + posição dá sempre o mesmo bitmap.

**Testes.**
- Parser contra a fonte embutida: `unitsPerEm = 2048`, `numGlyphs`, `glyphIndex` de `A`, `ç`, `ã`, `R`, `$`, `,`, `.`, U+2026 e de um code point ausente (0); `metrics` de um glifo acima de `numberOfHMetrics` se houver; `kerning` de um par conhecido da fonte (ex.: `A`,`V`) ≠ 0 e de um par ausente = 0. Os valores esperados saem de uma leitura independente da fonte (fontTools ou o script usado neste levantamento), anotada no teste.
- Fontes sintéticas mínimas montadas no teste (bytes literais) para cada ramo: cmap formato 4 com `idRangeOffset` ≠ 0, formato 12, `loca` curto, glifo simples com flags repetidas e x/y curtos, contorno que começa fora da curva, composto com cada flag de transformação, composto recursivo, ciclo, OTF `OTTO`, `kern` versão 1, cada truncamento.
- `rasterize`: quadrado alinhado (cobertura 255 dentro, 0 fora), meio pixel (128), contorno invertido igual, glifo vazio.
- [Plano] "Ação R$ 1.234,56" a 16 px e 32 px, escala 1, preto sobre branco, posicionado com avanço + kerning e origem arredondada, desenhado pelo backend da E2.2 com uma `GlyphSource` que rasteriza direto; hash contra `reference/text_acao_16.pam` e `text_acao_32.pam`.

**Pronto** [Plano]: `Ação R$ 1.234,56` bate com a referência. [Proposta] Mais: nenhum caminho de fonte malformada entra em pânico (testes de truncamento) e coverage 100%.

**Riscos e pontos em aberto.**
- A referência é "aprovada a olho" na primeira vez: o teste só garante que não muda. [Proposta] conferir visualmente contra o FreeType sem hinting antes de versionar.
- Cada face tem ~400 KiB; um subconjunto (Latin-1 + pontuação) caberia em ~60 KiB, mas a `std` não subsetta (A10: aceito).
- Sem `GPOS`, o kerning fica só nos 908 pares da `kern`; fontes modernas perderiam kerning.

---

## E2.4b Hinting TrueType (`gfx/font/hint/`)

**Objetivo** (A11): interpretar as instruções TrueType da fonte, ajustando **só na vertical** (como o FreeType v40), para
alinhar linha de base, altura-x e hastes horizontais à grade. Larguras e avanços não mudam, então o layout é o mesmo com e
sem hinting.

**Dependências.** E2.4. Não bloqueia E2.5 nem E2.6.

**Arquivos** [Proposta]: `hint/interpreter.zig` (laço, pilha), `hint/state.zig` (estado gráfico, zonas, CVT, storage),
`hint/ops_*.zig` (instruções por grupo: pilha e aritmética, controle de fluxo, funções, medida, movimento, deltas); testes por
grupo. `glyf.zig` passa a guardar as instruções em vez de pulá-las.

**Passos.** (1) limites de `maxp` 1.0 (pilha, storage, funções, zona crepuscular) e leitura de `fpgm`, `prep`, `cvt `;
(2) pilha, aritmética, fluxo e funções; (3) estado gráfico, zonas e pontos fantasmas; (4) movimentos (`MDAP`, `MIAP`, `MDRP`,
`MIRP`, `IUP`, `SHP`, `ALIGNRP`, `IP`, deltas), ignorando os de eixo x como no v40; (5) `prep` por (fonte, tamanho, escala),
em cache; (6) compostos; (7) regenerar as referências de texto.

**Regras e casos de borda.** Aritmética 26.6 e 2.14 inteira (determinística). Instrução desconhecida, índice fora da faixa,
pilha estourada, recursão demais ou limite de instruções executadas (contra laço infinito) → o glifo sai sem hinting, nunca
pânico. O despacho usa tabela de funções em `comptime`: um `switch` com mais de 100 casos estoura o limite de complexidade.

**Testes.** Programas de bytes montados no teste, um por instrução e por erro (100 % de ramos); glifos da Liberation a 12, 13 e
16 px comparados com as coordenadas do FreeType em modo v40, anotadas no teste; referências PAM.

**Pronto.** Texto com hinting bate com a referência; instruções malformadas caem no contorno sem hinting.

**Riscos.** É a peça mais trabalhosa da fase: mais de 100 instruções, semântica cheia de exceções, e 100 % de cobertura sobre
tudo isso. Fazer em PR próprio.

---

## E2.5 Atlas de glifos (`gfx/atlas.zig`, `gfx/glyphs.zig`)

**Objetivo** [Plano]: glifos por (fonte, tamanho, escala, posição em quartos de pixel) numa textura de um canal, despejo LRU por glifo.

**Dependências.** E2.1 (`GlyphKey`), E2.4 (rasterização), E2.2 (`GlyphSource`).

**Arquivos.** `gfx/atlas.zig` (empacotamento e LRU, sem saber de fonte); `gfx/glyphs.zig` (cache: fontes registradas + atlas; implementa `GlyphSource`); testes `atlas_test.zig`, `glyphs_test.zig`.

**Tipos e assinaturas** [Proposta]:

```zig
// atlas.zig
pub const Entry = struct { x: u16, y: u16, width: u16, height: u16, left: i16, top: i16 };
pub const Atlas = struct {
    pixels: []u8, width: u16, height: u16,           // um canal: cobertura 0..255
    shelves: std.ArrayList(Shelf),
    entries: std.AutoHashMapUnmanaged(GlyphKey, Slot),
    lru: std.DoublyLinkedList,                       // glifos, do mais antigo ao mais recente
    frame: u32,
    pub fn init(gpa: Allocator, width: u16, height: u16) !Atlas;
    pub fn deinit(self: *Atlas, gpa: Allocator) void;
    pub fn beginFrame(self: *Atlas) void;
    pub fn get(self: *Atlas, key: GlyphKey) ?Entry;                        // marca o uso no quadro
    pub fn put(self: *Atlas, gpa: Allocator, key: GlyphKey, bitmap: Bitmap) !Entry; // AtlasFull, GlyphTooLarge
    pub fn coverage(self: *const Atlas, entry: Entry) Coverage;            // visão dentro de `pixels`
};

// glyphs.zig
pub const Glyphs = struct {
    fonts: []const Font, atlas: Atlas, rasterizer: Rasterizer, outline: Outline,
    gpa: Allocator,                                                        // o backend pede cobertura sem alocador
    pub fn source(self: *Glyphs) GlyphSource;
    pub fn coverage(self: *Glyphs, key: GlyphKey) ?Coverage; // atlas.get orelse rasteriza e put
};
```

**Empacotamento e despejo** (A13): prateleiras (shelf packing) com altura arredondada para múltiplo de 4 px; um glifo entra na primeira prateleira de altura suficiente (e no máximo 4 px maior) com um intervalo livre que o comporte; senão abre prateleira nova se couber. O LRU é **por glifo**: sem espaço, despeja o glifo menos usado e devolve o intervalo à prateleira (fundindo vizinhos livres), repetindo até caber; prateleira vazia volta ao espaço livre do atlas [Proposta].

**Passos.**
1. `Atlas.init` com textura 1024×1024 (1 MiB) [Proposta]; tamanho configurável para os testes (64×64).
2. Inserção em prateleiras; `get` com `touch` (move o glifo para o fim da lista LRU, grava `frame`).
3. Despejo do glifo LRU, **nunca** de um usado no quadro atual (`frame` igual): a lista do quadro já referencia aquele glifo e o backend vai pedi-lo. Sem glifo despejável que abra espaço → `error.AtlasFull`.
4. Glifo maior que a textura → `error.GlyphTooLarge`.
5. `Glyphs.coverage`: `get` → acerto; erro → rasteriza (E2.4) e `put`; `AtlasFull`/`GlyphTooLarge` → devolve o próprio bitmap do `Rasterizer`, válido até a próxima chamada, sem cachear [Proposta]; falta de memória → null; chave com fonte inexistente ou fonte inválida → null (o backend não desenha). Tamanho em pixels = `size · scale / 120` (26.6).
6. `Glyphs.source()` liga ao backend.

**Regras e casos de borda.**
- Glifo vazio (espaço) não ocupa o atlas: `Entry` 0×0.
- A mesma chave nunca está duas vezes.
- `beginFrame` uma vez por quadro, chamado pelo `app` (Fase 3); nos testes, explícito.
- 1 px de margem entre glifos [Proposta], para uma futura amostragem com escala não vazar o vizinho (no CPU com cópia direta não é estritamente necessário).
- O backend copia a cobertura do atlas na hora de desenhar; despejo **depois** do quadro não afeta nada já desenhado.

**Testes.**
- Empacotamento: N bitmaps de tamanhos variados num atlas pequeno, todas as entradas dentro da textura e disjuntas (conferência par a par); conteúdo de cada entrada igual ao bitmap enviado.
- Altura de prateleira: glifo de 10 px vai para a de 12, não para a de 20.
- Despejo: encher; usar alguns; novo glifo despeja os não usados mais antigos; os usados continuam (`get` acha); os despejados não (`get` → null).
- Fragmentação: despejar glifos alternados e inserir um mais largo; intervalos vizinhos se fundem.
- Proteção do quadro: tudo usado no quadro atual → `AtlasFull`; após `beginFrame`, despeja.
- `GlyphTooLarge`; falta de memória no mapa, nas prateleiras e nos intervalos livres.
- `Glyphs` com a fonte embutida: segundo pedido da mesma chave não rasteriza de novo (contador de rasterizações no teste); o caminho de buffer temporário; chave inválida → null.
- Integração: a cena "Ação R$ 1.234,56" da E2.4 desenhada via `Glyphs` dá o mesmo hash que via rasterização direta.

**Pronto** [Plano]: testes de empacotamento e despejo.

**Riscos e pontos em aberto.**
- LRU por glifo (A13) deixa buracos; se a fragmentação aparecer na medição, compactar o atlas entre quadros.
- Quatro posições por glifo (A12) multiplicam as entradas por até 4.
- O plano chama de "textura" algo que, no CPU, é só um cache de bitmaps; a forma de textura única só importa se um dia voltar a GPU. [Proposta] manter, pois o custo é o mesmo.
- Tamanho do atlas para HiDPI 2× com vários tamanhos de texto: calibrar na Fase 3.

---

## E2.6 Texto

**Objetivo** [Plano]: medir, quebrar linhas, reticências, alinhamento; UTF-8 com acentos, sem shaping complexo.

**Dependências.** E2.4 (métricas, kerning, caixa do glifo), E2.1 (comandos de glifo). Não depende do atlas: só emite chaves; quem desenha é o backend pela `GlyphSource` da E2.5.

**Arquivos** [Proposta]: `gfx/text/measure.zig`, `gfx/text/layout.zig` (A7); testes `text_measure_test.zig`, `text_layout_test.zig`.

**Tipos e assinaturas** [Proposta]:

```zig
pub const Style = struct { font: FontId, size: u16, scale: u16 };   // size em 1/64 px lógico, scale em 1/120
pub const Align = enum { left, center, right };
pub const Options = struct {
    max_width: ?i32 = null,     // px físicos; null = uma linha sem limite
    max_lines: u16 = 0,         // 0 = sem limite
    wrap: bool = true,
    ellipsis: bool = true,      // na última linha permitida, se o texto não couber
    alignment: Align = .left,
};
pub const LineMetrics = struct { ascent: i32, descent: i32, height: i32 }; // px físicos
pub const Placed = struct { glyph: u16, x: i32, y: i32, subpixel: u2, bounds: Rect };   // origem relativa ao topo-esquerdo do bloco
pub const Laid = struct { glyphs: []const Placed, width: i32, height: i32, lines: u16, truncated: bool };

pub fn lineMetrics(font: *const Font, style: Style) LineMetrics;
pub fn measure(font: *const Font, style: Style, text: []const u8) i32;   // largura de uma linha, sem quebra
pub fn layout(scratch: Allocator, font: *const Font, style: Style, text: []const u8, options: Options) !Laid;
pub fn emit(list: *List, scratch: Allocator, laid: Laid, style: Style, origin: [2]i32, color: Color) !void;
```

**Passos.**
1. Decodificação UTF-8 com `std.unicode`; byte inválido → U+FFFD, que vira `.notdef` se a fonte não o tiver; nunca erro (texto vem do usuário e de extratos importados).
2. Caneta em 26.6: `avanço(glifo) + kerning(anterior, glifo)`, escalados por `pixel_size / unitsPerEm`; origem de cada glifo = caneta arredondada para o quarto de pixel (`x` inteiro + `subpixel`, A12); `y` em pixel inteiro. `measure` usa exatamente a mesma soma que `layout` (teste de igualdade).
3. Métricas de linha: `ascent = ascender`, `descent = −descender`, `height = ascender − descender + lineGap`, escalados e arredondados para fora; baseline da linha n = `n · height + ascent`.
4. Quebra [Proposta]: oportunidades depois de U+0020 e em `\n` (forçada); `\r\n` e `\r` = `\n`; U+00A0 não quebra; `\t` = um espaço [Proposta]; palavra maior que `max_width` quebra entre caracteres; espaços no fim da linha não contam na largura nem no alinhamento; espaços no começo de linha depois de quebra automática são descartados, depois de `\n` são mantidos.
5. Reticências: com `max_lines` atingido ou `wrap = false` e texto maior que `max_width`, a última linha vai até o último glifo cuja caneta + largura de "…" (U+2026; sem ele na fonte, "...") cabe; espaços antes das reticências saem. Se nem "…" cabe, linha vazia e `truncated = true`.
6. Alinhamento por linha: deslocamento `0`, `(max_width − largura) / 2` (arredondado para baixo) ou `max_width − largura`; sem `max_width`, a referência é a linha mais larga.
7. `bounds` de cada glifo = `Font.box` escalada, arredondada para fora, transladada para a origem; espaço não gera `Placed` (nada a desenhar), mas avança a caneta.
8. `emit`: um comando `glyph` por `Placed`, com a `GlyphKey` montada do `Style`.

**Regras e casos de borda.**
- Texto vazio: largura 0, uma linha de altura (o campo de texto vazio precisa da altura), nenhum glifo.
- Só `\n`: duas linhas vazias.
- Kerning não atravessa quebra de linha; atravessa o último glifo e a reticência.
- Acentos: só pré-compostos (NFC). A composição é da entrada de dados (A14, `commons/text.compose`); marca combinante que chegue (NFD, ex.: `a` + U+0303) é desenhada como glifo próprio na caneta atual. Hoje o domínio compõe os textos da transação, o nome da conta e o nome vindo da revisão da importação; nomes de projeto e grupo, descrição de item, regras de categoria e linha digitada na importação só passam por `strip` (pendência da Fase 1).
- Valor em dinheiro: `format.money` em pt-BR é `{symbol} {amount}` com espaço comum, então a quebra pode separar `R$` do número. Ver riscos.
- Sem bidi, sem ligaduras, sem fonte de substituição (emoji vira `.notdef`).
- `max_width ≤ 0` com `wrap`: cada caractere numa linha? [Proposta]: tratar como "nada cabe" → uma linha só com reticências ou vazia, sem laço infinito.
- Números grandes (texto de 10.000 caracteres): sem recursão, alocação proporcional ao texto.

**Testes.**
- `measure`: vazio = 0; `"A"` = avanço escalado; `"AV"` = soma + kerning (com o valor da `kern`); igual à largura de `layout` sem quebra para uma dezena de textos; escala 1,0 × 2,0 (o dobro, a menos do arredondamento).
- Quebra: texto que cabe; quebra no espaço; `\n`; `\r\n`; espaços múltiplos; espaço no fim; NBSP não quebra; palavra maior que a linha; `max_width` 0.
- Reticências: corta na palavra certa; "…" ausente (fonte sintética) usa "..."; `max_lines = 2`; nada cabe.
- Alinhamento: esquerda, centro (ímpar e par), direita, multilinha com larguras diferentes.
- UTF-8: `"Ação"` dá 4 glifos com `ç` e `ã`; byte inválido e sequência truncada viram U+FFFD; NFD.
- `emit` gera os comandos esperados e os `bounds` contêm o desenho (renderizar e conferir que nada pinta fora da união dos `bounds`).
- Uma referência por hash de bloco quebrado e alinhado ao centro, para cobrir a integração texto → atlas → backend.

**Pronto** [Plano]: testes de quebra e medida.

**Riscos e pontos em aberto.**
- Marcas combinantes dependem da composição na entrada (A14), ainda parcial no domínio.
- Espaço de `format.money`: [Proposta] trocar por U+00A0 nos `.properties` (ajusta os testes que comparam o texto) ou emitir valores com `wrap = false`.

---

## Atualizações de documentação ao longo da fase

- `module/dracma/src/main/infrastructure/ui/AGENTS.md`: tirar "Hoje só a estrutura"; descrever `gfx/` (convenções, arquivos, `text/`, como gerar e atualizar referências) e os testes do client.
- `build/AGENTS.md`: o client já tem `all.zig` e coverage; registrar o passo de medição e o `setCwd` dos testes.
- `docs/PLANO.md`: marcar cada E2.x concluída com "Feito:" (como na Fase 0) e subir para "Decisões" o que aqui é proposta e for aceito (pixel, escala, fonte, local do texto).

## Decisões do usuário (2026-12-14)

| # | Questão | Decisão |
|---|---|---|
| A1 | Ordem das fases | Em paralelo com a Fase 1 |
| A2 | Referência dos testes | Imagem PAM + hash |
| A3 | Ordem dos bytes | `0xAARRGGBB` |
| A4 | Gama | Com correção |
| A5 | Imagens | Com redimensionamento |
| A6 | Unidade de escala | `u16` em 1/120 |
| A7 | Local do texto | `gfx/text/` |
| A8 | Comandos de glifo | Um por glifo |
| A9 | Fonte | Liberation Sans regular e negrito |
| A10 | Licença e tamanho | `OFL.txt` junto da fonte (e tela "sobre" na E3.7); ~800 KiB aceitos |
| A11 | Hinting | Interpretador TrueType, só vertical, atividade nova (E2.4b) |
| A12 | Posição dos glifos | Quatro posições por pixel |
| A13 | Despejo do atlas | LRU por glifo |
| A14 | Acentos decompostos | Compor em NFC na entrada de dados |
| A15 | Desempenho | Quadro 1920×1080 em menos de 16 ms (ReleaseSafe) |
