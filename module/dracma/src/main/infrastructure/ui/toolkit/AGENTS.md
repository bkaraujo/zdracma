# infrastructure/ui/toolkit

**API pública.** `ui/toolkit.zig`, com os namespaces `ui`, `input` e `theme`. Os arquivos da pasta são privados (regra `layer`; o build também não os mostra a quem é de fora).

**Papel.** Núcleo da UI em modo imediato: `ui.zig` (descreve a tela inteira a cada quadro), `layout.zig` (caixas em linhas/colunas), `id.zig` (identidades estáveis), `input.zig` (tipos de entrada próprios) e `theme.zig` (cores claro/escuro, espaços, tamanhos).

**Restrições.** Não importa `platform` nem `gfx/cpu`. Emite comandos, não pixels.

**Entrada em ordem.** Um quadro pode trazer vários eventos (digitação rápida, quadro lento). `input.Queue` os guarda na ordem em que vieram e entrega a cada passagem só um trecho em que a ordem não importa: o que se digita, ou uma tecla que faz algo (Tab, Enter, seta, Backspace, atalho), ou um clique. Assim o que vem depois de uma tecla que move o foco cai onde ela o deixou. O `Frame` não guarda ordem entre tecla e texto: não alimente a `Ui` com eventos da plataforma sem passar pela fila.

**Movimento do mouse.** `stirs` (`ui.zig`) diz se mover o ponteiro muda o que se vê: botão segurado (arrasto) ou outra parte sob ele. A `Queue` junta movimentos seguidos num só (vale o último). Por isso um widget só pode mostrar a posição do ponteiro pelo `interact` (`hovered`) ou com o botão segurado.

**O que não cabe.** Nada encolhe abaixo do que precisa, salvo a caixa com `shrinks` (uma coluna dentro de outra): ela cede altura aos irmãos (numa linha, à altura do pai) e rola os filhos. Uma caixa que cresce só pede o `min`; com `whole`, pede também o que os filhos precisam. Uma parte aberta com a chave `.within` não entra no nome dos filhos: pôr conteúdo dentro dela não muda os ids (nem as imagens de referência e os testes que dependem deles).

**O que está por cima fica com a entrada (observado).** A roda do mouse só rola a parte que está à vista sob o ponteiro (`takeScroll`): o que um diálogo, a gaveta ou uma lista aberta cobre não rola. O que abre por cima da tela segura o teclado (`Ui.holding.now`; `trapFocus` já o faz) e os atalhos do shell (Alt+setas), que vêm antes, esperam (`holding.before`).

**Largura do texto.** `Ui.measure` é a do leiaute e não conta os espaços do fim; `penAfter` conta, e é a que diz onde fica o cursor de um campo (com a outra ele não anda ao digitar espaço).

**Encaixe na arquitetura.** Base de `widgets/` e `screens/`; a saída (`gfx/commands`) é desenhada pelo backend.
