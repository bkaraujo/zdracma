# infrastructure/ui/toolkit

**Papel.** Núcleo da UI em modo imediato: `ui.zig` (descreve a tela inteira a cada evento), `layout.zig` (caixas em linhas/colunas), `id.zig` (identidades estáveis), `input.zig` (tipos de entrada próprios) e `theme.zig` (cores claro/escuro, espaços, tamanhos).

**Restrições.** Não importa `platform` nem `gfx/cpu`. Emite comandos, não pixels.

**Encaixe na arquitetura.** Base de `widgets/` e `screens/`; a saída (`gfx/commands`) é desenhada pelo backend.
