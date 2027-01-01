# infrastructure/ui/gfx

**API pública.** `ui/gfx.zig`, com os namespaces `commands`, `font`, `embedded`, `layout`, `measure`, `icons`, `images`, `glyphs`, `damage` e `cpu`. `gfx.cpu` (`gfx/cpu.zig`) é só da `platform`: a linha `ban` do `build.conf` o barra no resto da UI. Os arquivos da pasta são privados (regra `layer`; o build também não os mostra a quem é de fora).

**Papel.** Renderização 2D: primitivas (`commands.zig`), atlas e cache de glifos, ícones, imagens, rasterização por área com sinal (`raster.zig`), dano entre quadros (`damage.zig`) e as `sources` que o backend pede.

**Restrições.** Não importa `toolkit`, `widgets`, `shell`, `screens`, `platform`, `persistence` nem `domain` (regra `layer`). Só o backend `cpu/` desenha pixels.

**Encaixe na arquitetura.** Camada mais baixa da UI: `toolkit` emite comandos, `gfx/cpu` os desenha numa superfície que a `platform` apresenta.
