# infrastructure/ui/gfx/text

**Papel.** Texto em linhas sem shaping: `measure.zig` (UTF-8, um glifo por ponto de código, kerning) e `layout.zig` (quebra após espaços, reticências, alinhamento).

**Restrições.** Sem shaping complexo (não há bidi nem ligaduras). Não importa `cpu/`.

**Encaixe na arquitetura.** Usado por `toolkit/ui.zig` para medir e dispor rótulos.
