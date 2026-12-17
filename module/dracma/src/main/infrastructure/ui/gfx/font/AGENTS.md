# infrastructure/ui/gfx/font

**Papel.** Fontes TrueType sem biblioteca externa: `font.zig` (métricas, cmap, kern, glyf), `outline.zig` (contornos → raster) e a Liberation Sans embutida (`embedded.zig`). `hint/` roda o bytecode de hinting.

**Restrições.** Lê bytes com checagem de limites (fonte mentirosa é erro, nunca leitura fora do vetor). Não importa `cpu/`.

**Encaixe na arquitetura.** Alimenta o atlas de glifos e a medição de texto (`../text/`).
