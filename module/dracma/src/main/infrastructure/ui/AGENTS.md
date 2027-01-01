# infrastructure/ui

**API pública.** `infrastructure/ui.zig`: `run`, `runWith`, `Facades`, `Reading` e as `Local*Facade`. Dentro de `ui/`, cada pasta tem a sua: `gfx.zig`, `platform.zig`, `toolkit.zig`, `widgets.zig`, `shell.zig` e `screens.zig`. Os arquivos da pasta são privados (regra `layer`; o build também não os mostra a quem é de fora).

Adaptador de entrada do modo `client` e `standalone` de `dracma`: interface nativa (Linux, Windows, Android), desenhada só na CPU, por um renderizador de primitivas próprio, sem Vulkan. O web (HTML5/jQuery, `module/dracma/src/web`) é à parte, sobre a API do `server`, e segue o mesmo protótipo. Usa `application`, `domain` e `commons`; não importa `infrastructure/http/server`. A tela só enxerga a facade (`infrastructure/ui/screens/facade/`), que chama os casos de uso da `application`. No `client`, Início, Evolução, Patrimônio, Orçamento, Extrato, a gaveta do lançamento, Parcelamentos, Plano de contas e Projetos vêm calculados do servidor (`application/screens/facade.zig`).

`run.zig` escolhe o `main` de `platform/<so>/` por `builtin.os.tag` (Android pela ABI). `zig build cross` compila todas as plataformas.

| Diretório | Papel | Não importa (`layer`) |
|---|---|---|
| `shell/` (ex-`app/`) e `screens/` | liga tudo: estado, laço de eventos; uma tela por arquivo | |
| `../persistence/` (ex-`store/`) | diário local de eventos | `ui` |
| `toolkit/` e `widgets/` (ex-`ui/`) | layout, widgets, texto → lista de primitivas | `platform`, `gfx/cpu` |
| `gfx/` | primitivas, atlas de glifos, backend `cpu/` | `toolkit`, `widgets`, `shell`, `screens`, `platform`, `persistence`, `domain` |
| `platform/` | janela, entrada, relógio, área de transferência, apresentação | `toolkit`, `widgets`, `shell`, `screens` |

Hoje: `persistence/`, o renderizador `gfx/` (Fase 2), a janela Wayland com a entrada em `platform/linux/` (E3.1, E3.2), a janela X11 de reserva em `platform/x11/` (E3.9), o núcleo da UI em `toolkit/` e a app em `shell/` e `screens/` (E3.3), o tema claro e escuro em `toolkit/` e os widgets em `widgets/` (E3.4 a E3.6), as telas do MVP sobre o livro local em `shell/` e `screens/` (E3.7), as telas de acesso (`screens/access/`: Entrar, Escolher livro, Livro e membros) e a Administração (`screens/admin/`), e um `main` vazio em Windows e Android. No `standalone` as telas usam o livro de `finance` (`application/ledger/store.zig`); no `client`, as mesmas portas por HTTP (`infrastructure/http/client/`), montadas por `runWith`; sem portas, o livro do dispositivo (`shell/book.zig`). `run` recebe o `std.process.Init` (ambiente: `XDG_RUNTIME_DIR`, `WAYLAND_DISPLAY`, `DISPLAY`), cria a app e a entrega ao `main` da plataforma.

A plataforma não importa a app: recebe-a pela interface `platform/app.zig` (`App.event` diz se redesenha, `App.draw` devolve os comandos do quadro na arena do quadro; `App.wake` diz quando a app quer um quadro sem evento, como o fim de um aviso; `Host` dá copiar e colar; `Frame` traz a área, a escala, as fontes e o tempo `now`, em ms).

A interface segue o protótipo aprovado e as regras do `AGENTS.md` da raiz (2 casas, dropdown com filtro ao vivo, toast configurável em toda ação, tela burra, erro que não mexe no leiaute de `docs/LEIAUTE.md`): `src/test/infrastructure/ui/drivers_test.zig` guarda os condutores e `navigation_test.zig` (mesma pasta) a navegação, que não muda sem o protótipo mudar antes.

## `persistence/` (ex-`store/`; `../persistence/`)

Um diretório por livro. `record.zig`: quadro `tamanho u32 | CRC-32 u32 | carga`; a leitura para no primeiro registro cortado ou corrompido. `journal.zig`: `journal.bin` (cabeçalho `DRJ1`, versão, livro, geração), só anexa, um `sync` por comando; o que o disco recusou é cortado do arquivo na hora ou, se nem isso der, antes da próxima gravação (`torn`); abrir corta do primeiro registro cortado ou corrompido em diante, depois de guardar uma cópia inteira do arquivo (`journal.damaged.<n>.bin`, ao lado): o que vem depois do dano pode estar inteiro. O corte é logado e o livro avisa ao abrir (`books.damaged`); sem conseguir guardar a cópia, nada é cortado e o livro não abre. `journal.lock`: trava exclusiva do diretório (`claim`, sem esperar), pega antes de ler e solta ao fechar o livro; a segunda janela recebe `error.LedgerInUse` e a tela diz que o livro está aberto em outra (`Application.adopt`). `snapshot.zig`: `load` (snapshot + diário) e `compact` (escreve `snapshot.bin` por arquivo temporário e `rename`, diário novo com geração + 1; diário mais antigo que o snapshot é descartado).

`compact` só vale para eventos que nada atrasado pode anteceder (hoje: um dispositivo só). Erros `Corrupt` e `Version` correspondem às chaves `store.corrupt` e `store.version`.

## `gfx/`

Pixels físicos, origem no topo à esquerda, y para baixo; inteiros `i32`, subpixel em 26.6 (`commands.Fixed`, 64 = 1 px); escala da tela em 1/120; cor RGBA 8 bits não premultiplicada (o backend premultiplica).

- `commands.zig`: a lista de primitivas (retângulo cheio, borda, linha, glifo, imagem, recorte push/pop) e a caixa de cada comando.
- `sources.zig`: de onde o backend tira cobertura de glifos e pixels de imagens (`GlyphSource`, `ImageSource`).
- `cpu/`: `surface.zig` (buffer `0xAARRGGBB` premultiplicado, gama), `shapes.zig`, `render.zig` (desenha a lista só nos retângulos sujos).
- `damage.zig`: compara a lista com a do quadro anterior e devolve os retângulos alterados, fundidos.
- `raster.zig`: acumulador de área com sinal (antialiasing por cobertura).
- `font/`: TrueType (`cmap`, `glyf`, `loca`, `hmtx`, `kern`), contornos e rasterização (`outline.zig`); Liberation Sans regular e negrito embutidas (`embedded.zig`, `OFL.txt`). Fonte malformada é `InvalidFont`, nunca leitura fora dela.
- `font/hint/`: interpretador das instruções TrueType (`fpgm`, `prep`, `cvt `) como o FreeType v40 em compatibilidade retroativa: os pontos só se movem em y. `hinter.zig` (programa da fonte, `prep` por tamanho), `load.zig` (glifo simples e composto), `interpreter.zig` (laço e despacho) e `ops_*.zig` por grupo. Qualquer erro deixa o glifo sem hinting.
- `atlas.zig`: cobertura dos glifos em prateleiras numa textura de um canal; descarta o menos usado de quadros anteriores.
- `glyphs.zig`: o cache de glifos, `GlyphSource` do backend: do atlas, ou rasterizado (com hinting quando a fonte tem) e posto nele.
- `icons.zig` (os ícones do Font Awesome em `Icon`, de `commons/icons.zig`, rasterizados como glifos) e `images.zig` (o logo, `logo.rgba`; a `ImageSource` do backend).
- `text/`: `measure.zig` (UTF-8, avanço e kerning, métricas de linha) e `layout.zig` (quebra, reticências, alinhamento, glifos em quartos de pixel, `emit` dos comandos).

`zig build bench` mede um quadro 1920×1080 em ReleaseSafe (fora do `test` e do CI); `zig build bench-app` mede a troca de tela e de tema da app inteira. `damage.zig` funde os retângulos sujos de forma incremental (antes era O(n³)).

## `toolkit/` (ex-`ui/`, E3.3)

Modo imediato: a cada quadro a app descreve uma árvore de caixas; `Ui.end` faz o layout e emite os comandos.

- `id.zig`: `Id` estável = id do pai misturado com a chave (`child(nome)` ou `at(índice)`); repetir uma chave no mesmo pai é `DuplicateId`.
- `layout.zig`: `Box` em linha ou coluna; tamanho `fit` (conteúdo + filhos), `fixed` ou `grow` (peso na sobra), `min`/`max`, `padding`, `gap`, `justify` (só sem `grow`) e `cross`. Mede de baixo para cima, posiciona de cima para baixo; o último `grow` fica com o resto do arredondamento.
- `input.zig`: eventos da UI (`Event`) e o que chegou no quadro (`Frame`: ponteiro, botão, rolagem, teclas, texto, colagem); `take` consome uma tecla; `Queue` guarda os eventos em ordem e dá a cada passagem só os que cabem juntos. A colagem vai só para quem a pediu (`Frame.asker`, `takePaste`): se o teclado já é de outro campo, é descartada.
- `ui.zig`: `Ui` com `begin(arena, área, escala)`, `open`/`close`/`leaf`, `paint` (preenchimento, borda, texto, faixa `bar`, e `patch`/`segment` em frações da parte, para gráficos), `clip`, `interact` (hover, pressionado, segurado, clique, foco), `measure`, `px` (lógico → físico) e `end`. A interação usa as caixas visíveis (já recortadas) do quadro anterior; foco por clique num focável ou Tab/Shift+Tab na ordem da descrição; o foco some com a caixa. Também: `shape()` (caixa da última parte aberta), `bounds()` (área da raiz), `takeScroll(id)` (rolagem sob o ponteiro), `trapFocus()` (só os focáveis seguintes recebem Tab), `copy`/`paste` (pedidos à plataforma, lidos pela app em `clipboard`).
- `layout.zig` (E3.4): `Size.upto` cresce por peso até um máximo, para colunas e painéis que cedem em janela estreita; quem cresce para no `max` e o que sobra vai para os outros. `Box.scroll` desloca os filhos; `Box.layer` cobre o pai inteiro, fora do fluxo (diálogos).
- `theme.zig` (E3.4, E3.6): `Theme` com paleta, espaços, tamanhos de texto, raio, altura de linha e quadro da tela (`layout`); `light` e `dark` seguem o guia do protótipo e `of(scheme)` escolhe; `regular`/`bold` são as fontes 0 e 1 do quadro; `style` monta o estilo de texto na escala. Os valores estão em `src/web/theme.css`, o mesmo arquivo da web, lido na compilação por `commons/lang/css.zig`: cada campo é a propriedade do seu nome (`on_primary` é `--on-primary`) e a que falta não compila. Cor nova vai no `theme.css` (nos dois esquemas) e na `Palette`, nunca direto no widget.

## `widgets/` (ex-`ui/widgets/`, E3.4)

Cada widget recebe `(ui, theme, chave, …)`; o estado que precisa durar fica com a app.

- `text.zig`: `label` (corpo, apagado, legenda, título, cabeçalho; alinhamento e cor).
- `button.zig`: `button` (primário, secundário, discreto, perigo; ativa por clique ou Enter/Espaço com foco) e `checkbox`; `ring`, `shade` e `outline` servem aos outros widgets.
- `editor.zig`: texto editável em UTF-8 (cursor, âncora, limite em bytes, 4096 por padrão) sem UI.
- `field.zig`: campo de uma linha sobre um `Editor`: setas, Home/End, Shift para selecionar, arrastar com o mouse, Ctrl+A/C/X/V, Enter (`submitted`), placeholder e rolagem horizontal.
- `list.zig`: rolagem virtual de linhas de altura fixa; `begin` devolve só a faixa visível; `reveal` traz um índice para a vista; com `.bar = true`, barra de rolagem sempre visível à direita (clique ou arrasto move a lista; fecha com `endBar`).
- `table.zig`: colunas com largura e alinhamento, cabeçalho, linhas listradas com hover e seleção, sobre `list`, sempre com a barra de rolagem à vista; `tall` e `rowOf` servem a linhas de outra altura.
- `tabs.zig`: abas com setas esquerda/direita; `stack` as empilha (Extrato).
- `tree.zig`: o estado de uma tabela em árvore (grupos fechados, abrir e fechar), usado pelo Plano de contas. `search.zig`: a caixa de busca (Esc limpa). `scroller.zig`: parte que rola com a roda (ver `widgets/AGENTS.md`).
- `dialog.zig`: camada com fundo escurecido e cartão; prende o foco, fecha por clique fora ou Esc; `actions` abre a linha de botões.
- `field.zig` aceita `secret` (mostra um `*` por caractere e não copia nem recorta).
- `card.zig` (cartão e `stat`), `badge.zig` (selo com tom; `marked`, o selo com ícone; `choice`, a escolha entre situações), `nav.zig` (itens da barra lateral) e `grid.zig` (grade de meses com coluna fixa e arrasto) vieram com a E3.7. A grade e as tabelas crescem com a janela.
- A situação do lançamento (Realizado, Planejado) é sempre o selo com ícone de `screens/status.zig`, nunca uma caixa de marcar (`docs/LEIAUTE.md`, seção 5).
- `cell.zig`: o valor editado na própria célula da grade, como numa planilha (valor marcado: o primeiro dígito o substitui; depois digita como o campo `money`). Enter desce, Shift+Enter sobe, Tab/Shift+Tab e as setas andam, Control+Enter repete nos meses seguintes, Esc desfaz, clique fora confirma. A tela guarda o `Editing` e decide o que gravar.
- `dialog.zig`: `said` é a linha do erro, sempre reservada, para o diálogo não mudar de tamanho quando a recusa aparece.
- `icon.zig`: botões de um ícone desenhado em traços (`add` verde, `edit`, `lock`/`unlock`, `delete` vermelho, `link`, `reverse`, `close`), do Plano de contas, do Extrato, da gaveta e do toast.
- `toast.zig`: os avisos do que foi feito, numa camada sem clique descrita por último (por cima dos diálogos); `push`, `expire`, `due`, `wake` e `configure` (segundos, quantos ao mesmo tempo, posição 1 a 6). A linha no rodapé marca o tempo que falta; `wake` pede os quadros dela, um a cada 33 ms ou mais (no máximo 200 por aviso).
- `money.zig` (E3.5): `format`/`parse` de centavos no jeito brasileiro e o campo `money` (dígitos entram pela direita, `-` inverte, `+` tira o sinal, Backspace/Delete, Control+C/V). `parse` lê também o ponto sozinho como decimal quando não separa milhar (`1234.56`).
- `dropdown.zig`: lista suspensa com filtro ao vivo, sem diferenciar caixa nem acento (como a lista de contas). `field` é o campo fechado (opção escolhida ou placeholder; abre por clique, Enter, Espaço ou seta para baixo); `popup` é a lista flutuante sobre o campo, com o filtro por cima (setas, Enter ou clique escolhem; Esc, Tab ou clique fora fecham). Num diálogo, chamar `dismiss` antes de `dialogs.begin` (Esc fecha a lista, não o diálogo) e descrever `popup` entre `dialogs.above` e `dialogs.close`.
- `picker.zig` (E3.5): `field` mostra a data e abre o calendário; `calendar` é um diálogo (descrever por último, na raiz) com setas, Page Up/Down, Enter e Esc, só nos anos 1 a 9999 (como o período da `shell.zig`). Datas são as de `commons/time.zig` (`time.date`), sem tipo próprio da UI.
- `chart.zig` (E3.5): `bars` (escala com zero; cor por sinal ou única) e `lines` (escala ajustada aos valores, legenda).
- `budget.zig` (E3.5): nome, `R$ gasto de R$ limite` e barra verde, âmbar (80%) ou vermelha (passou).

## `shell/` e `screens/` (ex-`app/`, E3.3)

- `input.zig`: eventos da plataforma → eventos da UI (só o botão principal, só teclas pressionadas e não um modificador sozinho, rolagem em px inteiros; a fração que sobra fica no `Carry` para a próxima).
- `runner.zig` e `background.zig`: o que espera rede ou banco roda fora da thread que desenha, em filas separadas para gravar, ler e o que é do aparelho (ver `shell/AGENTS.md`).
- `app.zig`: `Application` guarda a `Ui`, o tema e o estado, e repassa à plataforma os pedidos de copiar e colar. A tela é descrita uma vez para cada trecho da entrada (`toolkit/input.zig`, `Queue`) e mais uma quando o último agiu (o que a ação mudou aparece no mesmo quadro). Mudança do livro neste quadro vira aviso. No standalone (`library`), `follow` abre e fecha o livro conforme o livro escolhido em `gate` (falha ao abrir volta a Escolher livro, com aviso; sessão terminada no servidor volta a Entrar) e recomeça as telas (`Screens.reset`), a busca e o período (`Shell.renew`) a cada troca de livro ou saída.
- `notices.zig`: o texto do aviso de cada mudança do livro (`Book.notice`); `screens/form/preferences.zig`: a tela Configuração (avisos; aceleração do scroll e fontes) e o `settings.txt` ao lado do livro; com sessão, `shell/account.zig` as lê e grava na conta do usuário.

`screens/` separa cada tela em três pastas (as de acesso e a Administração têm as suas, `access/` e `admin/`):

- `form/`: a tela que a opção do menu abre (e as partes dela, como `importing_review`, `project_view` e o painel `memory`).
- `dialog/`: o que aparece por cima da tela aberta (diálogos, gavetas, confirmações).
- `facade/`: as facades que trazem os dados da tela, onde houver (`local/` com as implementações locais).

Na raiz ficam só o que várias telas usam: `screens.zig`, `context.zig`, `names.zig`, `account_list.zig`, `entry_writes.zig` e `wait.zig` (e `chart.zig`, ainda a mover).

### Telas do MVP (E3.7)

Seguem o protótipo aprovado (barra lateral, barra superior com período, busca e ação; cartões; tabelas). Dinheiro e percentuais sempre com 2 casas.

- `home.zig`: onde fica o livro (`$XDG_DATA_HOME/dracma`, senão `~/.local/share/dracma`) e os ids do livro e do dispositivo.
- `book.zig`: `Book` = diário (`persistence/`) + `Replica` do domínio; `write` grava os eventos de uma mudança e os aplica; o que o diário não gravou volta como `ledger.write.disk`, sem mudar nada. No standalone o livro é o escolhido, no banco (`attach` sobre `application/ledger/store.zig`, sem diário): aplica, depois `persist`; o que não foi guardado volta à tela como `Refusal` (`ledger.write.denied`: o papel não grava; `ledger.changed`; `server.unreachable`; `access.session.expired`; `storage.unclaimed`: o banco está sem a trava deste `dracma`; `ledger.write.failed`: o resto) e é desfeito: o livro é relido ou, se a releitura também falha, volta ao que era antes da mudança e nenhuma outra é aceita até ele ser lido (`ledger.write.again`). Resposta que não veio não quer dizer que não gravou: o livro relido é conferido (`shell/confirm.zig`: gravar de novo não mudaria nada) e, se a mudança está lá, ela é dada como feita; sem releitura na hora, ela fica em dúvida e, lida depois, a gravação pedida é recusada com `ledger.write.saved`, para não ser feita duas vezes. A conferência não compara o que o banco não guarda (marcas de exclusão, versões vistas no fechamento). `Library` abre o livro escolhido.
- `actions.zig`: cada mudança passa pelo caso de uso do domínio e só vira evento quando aceita; devolve a recusa a mostrar ou null.
- `sample.zig`: livro de exemplo (contas, lançamentos, orçamento, projetos) para os testes e a medição; nome já usado vira `Nome (exemplo)`, e nada é gravado num livro com lançamentos ou com um dos meses fechado.
- `shell.zig`: a casca (menu; barra de cima só com o nome da tela; no conteúdo, a linha de ferramentas com período mês/ano/nenhum, busca e botão de ação; rodapé com Conflitos, mês fechado e uma linha de ícones: tema e, no fim, Configuração e Sair).
- `screens/screens.zig`: liga cada `Screen` ao seu estado; `context.zig` é o que toda tela recebe (livro, arena do quadro, período, hoje, busca, nomes, valores, recusas).
- Telas: `start` (Início, a primeira: fluxo de caixa das contas banco e dinheiro com `domain/reporting/cash_flow.zig`; cartão entra quando a fatura é paga, transferência entre contas de dinheiro não conta), `statement` (extrato; `dialog/statement_drawer` a gaveta do lançamento, `dialog/entry_form` lançar/editar), `installments`, `budget` (grade de meses, cada mês editado na própria célula com `widgets/cell.zig`), `projects` (`project_view`; `dialog/project_form` e `dialog/project_archive`: grupos em sanfona, busca na lateral sobre a lista, arquivar/reabrir, itens), `evolution` (a tabela; clique num valor marca a célula e abre o painel à direita, só então: título com o caminho da conta desde a raiz, legenda com mês/total/média, quantidade e valor, e os lançamentos com barra de rolagem sempre visível; fecha em Fechar; `memory.zig`), `net_worth` (tabela e painel lateral com a composição do ativo, ou a memória de cálculo do valor clicado), `chart` (plano de contas com ícones, `account_form` com tipo e grupo em `dropdown.zig`, o grupo só entre os que aceitam o tipo, `account_removal`; `account_list.zig` é a lista de contas dos diálogos, com filtro ao vivo), `importing` (`importing_review`, `dialog/file_pick`: arquivo escolhido nas pastas ou digitado, senha do PDF, passos, descrição e categoria na linha, conta provável, total conferido, linhas, tudo ou nada; na aba Prefixos, `prefixes`, `prefix_form` e `dialog/prefix_removal`), `conflicts` (fila de retidos: gravar de novo ou descartar, `dialog/conflict_discard`) e Configuração, com as abas Geral e Sobre (`about`).
- Testes de tela em `src/test/infrastructure/ui/*_screen_test.zig` com `support/desk.zig` (a app inteira num livro temporário) e imagens de referência em `src/test/infrastructure/ui/reference/` (`DRACMA_REFERENCE_UPDATE=1 zig build test` refaz).

## `platform/linux/` (E3.1, E3.2)

Wayland direto no socket (`std.os.linux`, sem libwayland), protocolos declarados à mão. Tudo é função pura sobre bytes, menos `system.zig` e `main.zig` (`// coverage: off`). O que vem do sistema (descritores, layout do teclado) entra na sessão por `session.System`, com versões de mentira nos testes.

- `wire.zig`: formato dos fios. `Outbox.send(objeto, opcode, tupla)` escreve o pedido (`u32`, `i32`, `[]const u8` = string, `Array`, `Fd`); `Inbox` corta os bytes em mensagens e guarda os descritores recebidos; `Args` lê os argumentos (`fd()` tira o próximo descritor).
- `protocol.zig`: interfaces e opcodes usados (wl_display/registry/compositor/shm/seat/pointer/keyboard, wl_data_device_manager v3, xdg-shell, xdg-decoration, wp-viewporter, wp-fractional-scale). `objects.zig`: ids criados e o que cada um é (`adopt` para os do compositor, ≥ 0xFF000000).
- `session.zig`: a conversa, sem socket: `feed(bytes, fds)` entra, `out` sai, `pop()` dá `platform/event.zig`. Faz o registro, a janela, responde ao ping, segue tamanho, estado e escala (fractional-scale em 1/120; sem ele, `preferred_buffer_scale` inteiro; sem os dois, 1). `tick(agora)`/`deadline()` para a repetição de tecla e o prazo da colagem; nenhum buffer antes do primeiro `configure`; ponteiro ou teclado tirado do seat é solto e pedido de novo quando volta; `copy`, `paste`, `pasting`, `pasteData`, `pasteDone` para a área de transferência.
- `pointer.zig`: sobre a área do app dá `pointer_motion`, `button` e `scroll` em px físicos (com os modificadores do teclado); sobre a decoração, o clique move, redimensiona, maximiza, minimiza ou fecha. Botão segurado mantém o ponteiro do app. A rolagem de um `frame` vira um evento (`dx`/`dy` em 1/64 px, `steps_*` dos entalhes); seat < 5 dá na hora.
- `keyboard.zig`: `keymap` vai para o `Keymap` (o `../xkb/layout.zig`); `key` dá `key` (+ `text` se digita algo, sem Ctrl/Alt); foco por `focus`; repetição pelo `repeat_info`. `keysym.zig`: keysym → `event.Key` e code point.
- `clipboard.zig`: copiar oferece o texto em três tipos e escreve para quem pede; colar pede o melhor tipo de texto por um pipe que o `main` lê, até 1 MiB (`most`) e com 3 s de espera sem nada chegar (`patience_ms`; o X11 usa os mesmos). Ofertas de arrastar são descartadas.
- `../xkb/`: o teclado em Zig, sem biblioteca (abaixo).
- `decoration.zig`: barra de título desenhada pelo cliente (GNOME não desenha); pede `server_side` ao compositor e só desenha se ele responder `client_side` ou não tiver o protocolo. Layout e acerto em px lógicos, desenho em físicos.
- `buffers.zig`: dois buffers num pool; `release` os libera; copia o quadro na tela para o buffer novo para valer só a área suja. `window.zig`: monta decoração + comandos do app, `damage.diff`, `cpu.render`, `commit` com `damage_buffer`; nada é mostrado se nada mudou.
- `system.zig`: socket (`sendmsg`/`recvmsg` com `SCM_RIGHTS`), `poll` do socket e do pipe de colar, relógio, `memfd_create` + `mmap`, pipes. `main.zig`: laço que só desenha após evento; passa os eventos à app (com `Host` sobre a sessão) e desenha o quadro dela na área do cliente.

- `cursor.zig`: a forma do ponteiro sobre a decoração (redimensionar nas bordas e cantos): `wp_cursor_shape_v1` quando o compositor tem; senão a imagem do tema Xcursor (`xcursor.zig`: `XCURSOR_THEME`/`XCURSOR_SIZE`, `Inherits`, Yaru, Adwaita, breeze) numa superfície própria.

Limites: `wl_output` só dá o tamanho inicial da janela (`output.zig`, `../placement.zig`; com vários monitores, o primeiro anunciado) e a escala vem só de fractional-scale ou `preferred_buffer_scale`; sem arrastar e soltar, sem IME; escrever o que foi copiado espera no máximo 1 s por vez o outro programa ler, e desiste do resto.

## `platform/x11/` (E3.9)

Reserva para onde não há Wayland: `platform/linux/backend.zig` escolhe Wayland se houver `WAYLAND_DISPLAY`, senão X11 se houver `DISPLAY` (o `main` do Linux chama `x11.run`). Protocolo X11 direto no socket, sem libX11/xcb, mesmo contrato da janela Wayland (`platform/app.zig`). Tudo é função pura sobre bytes, menos `system.zig` e `main.zig` (`// coverage: off`); o teclado usa o mesmo `platform/xkb/`, com o mapa das tabelas do servidor.

- `wire.zig`: pedidos (`Request` com tamanho em palavras) e leitura de respostas, eventos e erros de 32 bytes. `protocol.zig`: opcodes, eventos, máscaras e átomos usados.
- `setup.zig`: abertura (`MIT-MAGIC-COOKIE-1`), tela, visual de 24/32 bits e ordem dos bytes; recusa o que não for TrueColor.
- `session.zig`: a conversa, sem socket: `feed(bytes)` entra, `out` sai, `pop()` dá `platform/event.zig`. Pede os átomos, `MIT-SHM` (1.2, `AttachFd`) e `Xft.dpi` (escala), cria a janela, pede as tabelas do teclado (`GetKeyboardMapping` e `GetModifierMapping`, de novo a cada `MappingNotify` do teclado ou dos modificadores) com `WM_DELETE_WINDOW`, segue `ConfigureNotify`, `Expose`, foco e `MappingNotify`; casa respostas pelo número de sequência.
- `properties.zig`: leitura de propriedades e dos recursos (`Xft.dpi`). `input.zig`: botões 1–3, roda 4–7 (um entalhe = 10 px lógicos, `steps_*` = 1), teclas pelo keycode − 8 no `xkb` (layout pelas tabelas do servidor), repetição do servidor sem `key_up` falso, modificadores, entrada e saída do ponteiro.
- `clipboard.zig`: `CLIPBOARD` com `UTF8_STRING`/`STRING`/`TARGETS`; copiar toma a posse e responde `SelectionRequest`; colar pede `UTF8_STRING` numa propriedade da janela e lê em `SelectionNotify`.
- `image.zig`: o quadro em memória `memfd`; com `MIT-SHM`, `ShmPutImage` e espera o `ShmCompletion`; sem ele, `PutImage` em faixas que cabem no maior pedido. `window.zig`: comandos do app, `damage.diff`, `cpu.render` e só envia a área suja.
- `system.zig`: socket abstrato e depois `/tmp/.X11-unix/X<n>`, cookie de `XAUTHORITY` ou `~/.Xauthority`. `main.zig`: laço com `poll`, desenha só após evento.

Limites: a moldura, o redimensionar e o cursor de redimensionar vêm do gerenciador de janelas (sem decoração própria); sem `INCR` (textos grandes na área de transferência ficam de fora, acima do maior pedido); só socket Unix (sem `DISPLAY` por TCP); do mapa do servidor saem só os dois primeiros grupos e os quatro primeiros níveis, e os tipos são os automáticos (Shift faz `Sys_Req` do Print, que o XKB dá ao Alt).

## `platform/xkb/` (teclado sem biblioteca)

Decisão do dono (22/12/2026): o teclado não usa a `libxkbcommon`, para o binário musl estático. O que ela fazia para o client é feito em Zig, conferido contra ela (1.6) em 22 layouts (br, us, us intl, de, fr, pt, es, ru, gr, us+ru...) e nas 5.130 sequências do Compose do pt_BR (observado).

- `keysym.zig`: nome → keysym (`keysyms/names.txt`, x11proto e vendedores), keysym → code point (`keysyms/unicode.txt`), caixa alta e baixa por blocos e pares de letras (latim, grego, cirílico, armênio). As tabelas saem de `build/keysyms/update.zig`.
- `lexer.zig` + `text.zig` + `compile.zig`: o mapa em texto do compositor (`xkb_v1`) vira `keymap.zig`: tipos, `interpret`s (modificador virtual e repetição de cada tecla), símbolos, `modifier_map`; tecla sem `type` ganha o automático da libxkbcommon. Ações, indicadores e geometria são pulados: o compositor guarda o estado.
- `core.zig`: o mapa do servidor X11 pelas tabelas do núcleo (dois grupos, quatro níveis; AltGr pelo modificador de `ISO_Level3_Shift`, teclado numérico pelo de `Num_Lock`).
- `keymap.zig`: o nível pelos modificadores, a caixa alta do Lock não consumido e os caracteres de controle do Control (`translate`).
- `compose.zig`: teclas mortas e Compose dos arquivos do X (`include`, `%L`, `%H`, `%S`); a sequência mais longa vence a que é começo dela, a última escrita vence a repetida.
- `layout.zig`: o `keyboard.Keymap` (Wayland) e o `x11/input.Layout`; o Compose vem de `XCOMPOSEFILE` ou `~/.XCompose`, senão do arquivo do locale (`LC_ALL`, `LC_CTYPE`, `LANG`, depois `pt_BR.UTF-8` e `en_US.UTF-8`) em `XLOCALEDIR` ou `/usr/share/X11/locale`. Só `loadFd` (`mmap`) e `environmentSettings` ficam fora do coverage.

Diferenças da libxkbcommon aceitas (observado): Control com tecla não ASCII não busca o caractere em outro grupo (o app descarta o texto com Control); a caixa alta de um keysym antigo (cirílico, grego) é o keysym Unicode do mesmo caractere; `µ` com Lock e AltGr continua `µ` (a 1.6 dá um keysym sem texto).

## Testes

`src/test/all.zig` reúne os testes; os da UI ficam em `src/test/infrastructure/ui/`; coverage em 100% como nos demais projetos. Em `src/test/infrastructure/ui/support/`: `compositor.zig` (compositor de mentira para a sessão e a janela), `xserver.zig` (servidor X de mentira para a sessão X11), `fixture.zig` (sessão pronta com janela, ponteiro e teclado), `input.zig` (descritores e layout de teclado de mentira), `fake.zig` (superfície, glifos e imagens de mentira), `sfnt.zig` (monta fontes sintéticas, com ou sem tabelas de hinting), `hint.zig` (máquina para rodar programas de bytes), `direct.zig` (glifos rasterizados sem atlas), `pam.zig`, `reference.zig` e `screen.zig` (UI com fontes, tema e cache de glifos para testar widgets e desenhar referências).

Referências de imagem em `src/test/infrastructure/ui/reference/<nome>.pam`, comparadas pelo hash dos pixels. Referência nova começa como arquivo vazio; para gerar ou atualizar, `DRACMA_REFERENCE_UPDATE=1 zig build test` (confira a imagem antes de commitar). Numa diferença sem a variável, a imagem desenhada vai para `zig-out/reference/<nome>.actual.pam` e o teste falha. Os testes rodam a partir da raiz do repositório.
