# infrastructure/ui/toolkit

**Papel.** Núcleo da UI em modo imediato: `ui.zig` (descreve a tela inteira a cada evento), `layout.zig` (caixas em linhas/colunas), `id.zig` (identidades estáveis), `input.zig` (tipos de entrada próprios) e `theme.zig` (cores claro/escuro, espaços, tamanhos).

**Restrições.** Não importa `platform` nem `gfx/cpu`. Emite comandos, não pixels.

**Entrada em ordem.** Um quadro pode trazer vários eventos (digitação rápida, quadro lento). `input.Queue` os guarda na ordem em que vieram e entrega a cada passagem só um trecho em que a ordem não importa: o que se digita, ou uma tecla que faz algo (Tab, Enter, seta, Backspace, atalho), ou um clique. Assim o que vem depois de uma tecla que move o foco cai onde ela o deixou. O `Frame` não guarda ordem entre tecla e texto: não alimente a `Ui` com eventos da plataforma sem passar pela fila.

**Encaixe na arquitetura.** Base de `widgets/` e `screens/`; a saída (`gfx/commands`) é desenhada pelo backend.
