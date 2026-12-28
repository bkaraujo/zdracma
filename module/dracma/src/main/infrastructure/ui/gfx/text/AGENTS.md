# infrastructure/ui/gfx/text

**Papel.** Texto em linhas sem shaping: `measure.zig` (UTF-8, um glifo por ponto de código, kerning) e `layout.zig` (quebra após espaços, reticências, alinhamento).

**Restrições.** Sem shaping complexo (não há bidi nem ligaduras). Não importa `cpu/`.

**Caixa do glifo.** `bounds` vem do contorno sem hinting, e o backend corta o que passa dela. O hinting arredonda alturas e afasta acentos, só em y: a caixa tem `hinting_room` (2 px) de folga acima e abaixo. `glyphs_test.zig` confere letras, acentos do português, dígitos e pontuação dentro da caixa em cada tamanho da Configuração (10 a 24), em escala 1 e 2.

**Encaixe na arquitetura.** Usado por `toolkit/ui.zig` para medir e dispor rótulos.
