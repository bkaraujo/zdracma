# infrastructure/ui/gfx

**Papel.** Renderização 2D: primitivas (`commands.zig`), atlas e cache de glifos, ícones, imagens, rasterização por área com sinal (`raster.zig`), dano entre quadros (`damage.zig`) e as `sources` que o backend pede.

**Restrições.** Não importa `toolkit`, `widgets`, `shell`, `screens`, `platform`, `persistence` nem `domain` (regra `layer`). Só o backend `cpu/` desenha pixels.

**Encaixe na arquitetura.** Camada mais baixa da UI: `toolkit` emite comandos, `gfx/cpu` os desenha numa superfície que a `platform` apresenta.
