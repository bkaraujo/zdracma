# infrastructure/ui/gfx/cpu

**Papel.** Backend CPU: desenha a lista de comandos numa superfície `0xAARRGGBB` pré-multiplicada, só dentro dos retângulos sujos (`render`, `shapes`, `surface`).

**Restrições.** Os módulos de `gfx/` e `text/`, `font/` não importam este diretório; só `platform`, os testes e `src/bench/` o usam. Sem GPU.

**Encaixe na arquitetura.** Implementação de desenho do contrato de `gfx/commands.zig`.
