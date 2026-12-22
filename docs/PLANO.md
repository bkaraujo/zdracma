# Plano do zdracma

Etapas para levar o zdracma de POC a produto vendável. Cada etapa cabe num pedido a um agente: um branch, `zig build test` verde e o `AGENTS.md` do que mudou atualizado.

## Decisões que valem para tudo

- Zig 0.17.1 e só `std`: sem pacotes Zig, sem frameworks. Única exceção: jQuery no client web.
- Bibliotecas do sistema só carregadas em runtime com `std.DynLib`, nunca linkadas: `libandroid`. O GTK sai. O teclado (mapa XKB, Compose) é lido em Zig, sem `libxkbcommon` (22/12/2026, para o binário musl estático).
- Ordem das plataformas: Linux → Windows → Android → web. Sem app nativo para macOS e iOS.
- Client nativo (desktop e Android): a UI gera uma lista de primitivas próprias, desenhada só na CPU (buffer `0xAARRGGBB` premultiplicado, mistura com correção de gama, redesenho só da área suja). Sem Vulkan.
- Client web: HTML5 e jQuery sobre a mesma API em protobuf do servidor (sem API JSON); não usa o renderizador nem wasm. O binário do `server` leva os arquivos do client web e os entrega ao navegador.
- A camada de plataforma só cuida de janela, entrada, relógio, área de transferência e apresentação.
- Quadro desenhado só quando há evento: sem laço contínuo (bateria).
- No client nativo, dados locais num diário próprio de eventos (sem SQLite); o servidor entra para login, sincronização e assinatura. No web, os dados ficam no servidor (sem uso offline).
- Dinheiro em centavos (`i64`), nunca `f64`.
- Internacionalização desde o início: pt-BR e en-US. Nenhum texto visível no código; mensagens em arquivos por idioma, mantidos pelo servidor, que envia as mensagens localizadas ao client. O instalador leva uma cópia inicial, para o uso offline.
- TLS do servidor terminado no proxy reverso; o client usa o TLS da `std`.

## Regras de cada etapa

- Uma etapa por branch/PR (a E1.3 em dois); dentro de uma fase, a seguinte só começa com a anterior integrada. As Fases 1 e 2 correm em paralelo.
- Regras de `layer` novas entram no `build.conf` antes do código que protegem.
- Texto visível novo entra como chave nos dois idiomas na mesma etapa.
- Cobertura 100%: a lógica fica em funções puras testáveis; só o arquivo fino de FFI de cada plataforma leva `// coverage: off`.
- Testes de desenho rodam no backend CPU em memória e comparam o hash do buffer com uma imagem de referência.

## Estrutura alvo

```
module/
  commons/   utilitários e leitor de PDF (`pdf/`); sem GTK ao fim da Fase 3
  domain/    novo: o negócio do dracma em Zig puro, usado por client e server
  server/    API, contas, sincronização, assinatura
  client/src/main/
    app/       liga tudo: telas, estado, laço de eventos
    store/     diário local de eventos
    ui/        layout, widgets → lista de primitivas
    gfx/       primitivas, fonte, texto (`text/`), atlas de glifos, backend cpu/
    platform/  linux/ windows/ android/
```

Camadas no `build.conf`:

- `domain` não importa `client`, `server`, `commons/web`, `commons/protocol`, `commons/persistence`.
- `client/ui` não importa `client/platform` nem os backends de `client/gfx`.
- `client/gfx` não importa `client/ui`, `client/app`, `client/platform`.
- `client/platform` não importa `client/ui`, `client/app`.
- `client/store` não importa `client/ui`, `client/gfx`, `client/platform`.
- `commons` não importa `domain`.

---

## Fase 0 — Fundação do build

Situação (2026-12-14): E0.1 a E0.4 concluídas. Fase 1 implementada e integrada (restam as pendências abaixo); Fase 2 implementada (2026-12-15), com a E2.4b. Detalhamento e decisões em `docs/fase-1.md` e `docs/fase-2.md`.

Fora das etapas, o build também ganhou: `build.conf` por projeto (`module/<projeto>/src/build/build.conf`) e os scripts `build/worktree` (diretório em `worktree_dir` do `build.conf` raiz) e `build/debug`.

**E0.1 Projeto `domain`** — ✅ concluída
- Objetivo: biblioteca de domínio compartilhada por client e server.
- Entregável: `module/domain/src/{main,test}`; `build.zig` com dependências por projeto (`domain/<caminho>` como já é `commons/<caminho>`); regras de `layer` acima.
- Pronto: `zig build test` mede a cobertura de `domain`; um import proibido no domínio quebra o build.
- Feito: `domain` com as cinco áreas vazias e as regras de negócio em `module/domain/AGENTS.md`; corrigido o check `layers`, que não aplicava nenhuma regra.

**E0.2 Alvos de compilação** — ✅ concluída
- Objetivo: compilar o client para todas as plataformas desde o início.
- Entregável: `main` vazio por plataforma escolhido por `builtin.os.tag`; passo `zig build cross` para x86_64-linux, x86_64-windows, aarch64-linux-android.
- Pronto: `zig build cross` compila tudo. Se o Android exigir sysroot (NDK), registrar aqui como decisão; sysroot não é pacote Zig.
- Feito: `main` de Linux, Windows e Android; `zig build cross` passa sem NDK nem sysroot (nada é linkado no cross).

**E0.3 CI** — ✅ concluída
- Objetivo: todo PR verificado sem depender da máquina do agente.
- Entregável: workflow do GitHub Actions com `zig build test` e `zig build cross`.
- Pronto: PR com teste quebrado fica vermelho.
- Feito: `.github/workflows/ci.yml`, verde no push para `master`; o PR #2, com teste quebrado de propósito, ficou vermelho (fechado sem merge).

**E0.4 Internacionalização** ✅
- Objetivo: o que o dracma Java faz com `messages*.properties`, `forms*.properties` e `br.commons.locale`.
- Entregável: `commons/i18n`: um arquivo `chave=valor` por idioma (pt-BR e en-US), fora do binário, lido em execução do diretório que o `application.yaml` (ao lado do binário) indica, com os textos de data, separadores e símbolo de moeda nas chaves `format.*`; parâmetros nomeados (`{nome}`); formatação de dinheiro, número, data e mês por idioma. `domain` devolve chave e parâmetros, nunca texto pronto; quem traduz é o servidor, que envia as mensagens ao client. O client parte da cópia do instalador e guarda em cache as versões do servidor.
- Idioma: o servidor escolhe pelo `Accept-Language` (o client nativo manda o do sistema); sem correspondência, pt-BR. Logs sempre em pt-BR.
- Pronto: o build e a leitura falham se uma chave faltar num dos idiomas ou se os parâmetros não baterem entre eles.
- Falta: o client ler a cópia inicial (E3.7); o servidor enviar as mensagens e o client atualizá-las (E7.3, E7.4).

## Fase 1 — Domínio e armazenamento local

Situação (2026-12-15): E1.1 a E1.13 concluídas, num só branch (`fase-1`) e não num por etapa; `zig build test` e `zig build cross` passam. Os números (E1.7, E1.10) e as linhas lidas (E1.12) foram comparados com o dracma Java. Detalhes por etapa em `docs/fase-1.md`.

Fonte: o dracma (Java), que já tem o negócio. Cada etapa porta um pedaço de `br.comunidade.dracma._0_context` e `_1_application` para `module/domain`, com os casos dos testes Java como referência. O código Java é a fonte da verdade: onde `data-model.md` ou este plano divergirem dele, vale o código. As regras levantadas estão em `module/domain/AGENTS.md`. O que muda é só o armazenamento: eventos e diário local em vez de PostgreSQL.

Estrutura de `domain`: `accounting/`, `budget/`, `project/`, `importing/`, `report/`.

**E1.1 Dinheiro e datas** — ✅ concluída
- Entregável: `Money` (centavos, BRL, soma com overflow verificado, formato e leitura `R$ 1.234,56`, rateio truncado no centavo com a sobra na primeira parte) e `Date` civil (soma de meses caindo no último dia do mês mais curto).
- Pronto: R$ 100,00 em 3 partes = 33,34 + 33,33 + 33,33; 31/01 + 1 mês = 28/02 ou 29/02.
- Feito: `Money` em `commons/money.zig`, `Date` no domínio.

**E1.2 Plano de contas** (`accounting`) — ✅ concluída
- Entregável: naturezas (FINANCE, ACCOUNTING) e tipos (BANK, CASH, CREDIT, BROKER, ASSET, LIABILITY, EQUITY, EXPENSE, INCOME) com as mesmas flags do dracma (extrato, sinal invertido, balanço, evolução, receita); conta em árvore sob 5 raízes, sequência por livro; criar, editar, inativar, mover de pai e excluir.
- Além do Java: o domínio valida o que só o banco barrava (nome ≤ 60), o tipo da conta segue o da raiz e o tipo das raízes não muda. Dia de fechamento e de vencimento são campos opcionais das contas de cartão.
- Pronto: regras de `AccountRules`/`LedgerAccountRules` portadas, com os mesmos casos de teste.
- Feito: plano de contas em `accounting/`.

**E1.3 Transações em partidas dobradas** (`accounting`) — ✅ concluída
- Entregável: transação (data, nome, descrição, nota, total de parcelas) com pernas que somam zero; à vista sem parcela; parcelada com um par de pernas por parcela e vencimento projetado (editável); perna planejada não entra no saldo; data efetiva = vencimento da parcela ou data da transação; estorno de parcela e reembolso de item; memo por perna; reenvio de uma parcela com outro valor; compra vista a partir da parcela k.
- Além do Java: memo ≤ 80 e reembolso > 0 validados no domínio.
- Pronto: regras de `TransactionRules`/`LedgerTransactionRules`, `Installments` e `Reversal` portadas com os casos do Java.
- Feito: transações, parcelas, estorno e reembolso.

**E1.4 Livro e fechamento** (`accounting`) — ✅ concluída
- Entregável: livro como raiz de tudo de um usuário (o tenant do servidor depois); fechamento mensal que impede gravar, reescrever ou remover pernas com data efetiva até o dia fechado, salvo a parcela ainda aberta.
- Pronto: tentar mexer em período fechado é recusado com erro próprio.
- Feito: `Ledger`, fechamento e exclusão com destino.

**E1.5 Eventos** — ✅ concluída
- Objetivo: toda mudança das etapas acima é um evento; o estado é a redução dos eventos (base para sync).
- Entregável: eventos com id, relógio lógico híbrido e dispositivo; `reduce` por livro; fila de conflitos.
- Conflitos: cada evento leva a entidade inteira, a última escrita vence e apagar vence editar. Lançamento offline em mês já fechado, ou em conta apagada sem destino, fica retido na fila, fora dos saldos, até o usuário resolver.
- Pronto: aplicar eventos repetidos ou fora de ordem dá o mesmo estado.
- Feito: eventos, relógio híbrido, redução, snapshot e fila de conflitos (sem tela: E3.7).

**E1.6 Diário local** (`client/store`) — ✅ concluída
- Entregável: arquivo só de acréscimo; registro = tamanho + crc32 + evento em binário próprio; `fsync` por comando; compactação em snapshot de eventos de estado.
- Pronto: teste de escrita cortada no meio recupera tudo até o último registro íntegro.
- Feito: `client/store` com diário, snapshot, compactação e preferências do dispositivo.

**E1.7 Extrato e saldos** (`accounting`, `StatementUseCase`) — ✅ concluída
- Entregável: extrato por conta e período (período pela data efetiva; ordem pela data da transação, mais recente primeiro), saldo por conta numa data com o sinal do tipo, saldo inicial do período.
- Também o cálculo de parcelamentos (a pagar por mês).
- Pronto: mesmos números do dracma para uma fixture gravada por um teste novo no projeto Java, sobre um livro sintético.
- Feito: extrato, saldos e parcelamentos; fixture gravada pelo `ZigFixtureTest` do projeto Java e conferida por `java_fixture_test.zig`, sem divergência.

**E1.8 Orçamento** (`budget`) — ✅ concluída
- Entregável: um orçamento por ano e livro; itens por conta e mês (valor > 0); previsto x realizado; itens seguem a conta quando ela muda de pai.
- Pronto: casos de `BudgetUseCaseImpl` portados.
- Feito: orçamento anual.

**E1.9 Projetos** (`project`) — ✅ concluída
- Entregável: projeto com itens planejados (conta de despesa, descrição, valor) e grupos de projetos (um projeto em no máximo um); vínculo por perna, cada uma em no máximo um item, uma transação podendo tocar vários projetos; consumido = pernas realizadas em despesa; tela do projeto = previsto e consumido por item e por grupo de despesa.
- Pronto: casos de `ProjectUseCaseImpl`, `ProjectGroupUseCaseImpl` e `ProjectReportUseCaseImpl` portados.
- Feito: projetos, grupos, vínculo por perna e relatório.

**E1.10 Relatórios** (`report`) — ✅ concluída
- Entregável: fluxo mensal, patrimônio líquido mês a mês e evolução de receitas e despesas (os relatórios de `_1_application`).
- Pronto: mesmos números do dracma para a fixture da E1.7.
- Feito: evolução, patrimônio líquido e as linhas de uma conta no período; conferidos com a fixture da E1.7, sem divergência.

**E1.11 Importação: revisão e regras** (`importing`) — ✅ concluída
- Entregável: documento lido → linhas → revisão (proposta de conta, já visto, já importado); regras de categoria por prefixo do nome (maiúsculas, mínimo 3 letras, contagem de uso); confirmação gera as transações; histórico evita duplicar. Soma diferente do total declarado é recusada, salvo confirmação explícita. Texto de entrada (importado ou digitado) é composto em NFC.
- Pronto: importar o mesmo documento duas vezes não duplica.
- Feito: revisão, regras, histórico, estornos e confirmação.

**E1.12 Importação: leitores dos bancos** — ✅ concluída
- Entregável: os leitores de extrato que o dracma tem (BTG, Sicoob, Santander; Flash em CSV, como extrato de conta) e leitores novos de fatura de cartão (BTG e Santander), sem referência no Java. CSV primeiro; PDF com um leitor próprio de texto em `commons/pdf` (objetos e streams com `std.compress.flate`), só o necessário para esses layouts.
- Amostras: os arquivos reais ficam em `docs/sensivel` (fora do git) e servem só de molde para arquivos fictícios de teste.
- Pronto: os documentos de exemplo (fictícios) dão as linhas esperadas; nos extratos, as mesmas do dracma.
- Feito: leitores de extrato (BTG, Sicoob, Santander nos dois layouts, Flash), de fatura (BTG, Santander) e PDF em `commons/pdf`. As linhas dos extratos fictícios, lidas pelo dracma Java (`ZigReadersTest`), são idênticas às do Zig (20 arquivos).

**E1.13 Configurações** — ✅ concluída
- Entregável: as configurações de `SettingsUseCase` (chave e valor). Regras financeiras são por livro e sincronizam; preferência de tela (as duas atuais, tempos de aviso e destaque) é local do dispositivo, fora dos eventos.
- Feito: `domain/settings.zig` e gravação local, sem evento.

## Fase 2 — Renderizador (CPU, sem janela)

Situação (2026-12-15): E2.1 a E2.6 e E2.4b implementadas em `module/dracma/src/main/infrastructure/ui/gfx/`; `zig build test` (coverage 100%) e `zig build cross` passam. Desvios do detalhamento em `docs/fase-2.md`.

**E2.1 Primitivas** (`gfx/commands.zig`) — ✅ concluída
- Entregável: retângulo cheio com cantos arredondados, borda, linha, glifo do atlas (um comando por glifo), imagem com redimensionamento, recorte (push/pop); caixa delimitadora de cada comando. Escala da tela em 1/120.
- Pronto: testes de construção e de caixas.
- Feito: `gfx/commands.zig` e `gfx/sources.zig`.

**E2.2 Backend CPU** — ✅ concluída
- Entregável: rasteriza a lista num buffer `0xAARRGGBB` premultiplicado, com recorte e mistura alfa com correção de gama, só nos retângulos sujos.
- Pronto: testes por hash contra imagens de referência (PAM no repositório); quadro cheio 1920×1080 em menos de 16 ms em ReleaseSafe, medido por comando à parte, fora do CI.
- Feito: `gfx/cpu/`, referências em `module/dracma/src/test/infrastructure/ui/reference/`; `zig build bench`: 4,7 ms por quadro.

**E2.3 Área suja** — ✅ concluída
- Entregável: compara a lista do quadro com a anterior e devolve os retângulos alterados, fundindo os próximos.
- Pronto: mudar um botão suja só a área dele.
- Feito: `gfx/damage.zig`.

**E2.4 Fonte TrueType** — ✅ concluída
- Entregável: leitura de `cmap`, `glyf`, `loca`, `hmtx`, `kern`; rasterizador de contornos com antialiasing por cobertura; Liberation Sans regular e negrito (OFL, com `OFL.txt`) embutidas com `@embedFile`.
- Pronto: `Ação R$ 1.234,56` bate com a referência.
- Feito: `gfx/font/` e `gfx/raster.zig`; referências em 16 e 32 px.

**E2.4b Hinting TrueType** — ✅ concluída
- Entregável: interpretador das instruções TrueType (`fpgm`, `prep`, `cvt `), ajustando só na vertical; larguras não mudam.
- Pronto: referências de texto regeneradas com hinting; fonte com instruções malformadas cai no contorno sem hinting.
- Feito: `gfx/font/hint/`; o cache de glifos desenha com hinting. Os contornos batem com o FreeType 2.13 (v40) em todos os glifos das duas faces de 6 a 64 px.

**E2.5 Atlas de glifos** — ✅ concluída
- Entregável: glifos por (fonte, tamanho, escala, posição em quartos de pixel) numa textura de um canal, despejo LRU por glifo.
- Pronto: testes de empacotamento e despejo.
- Feito: `gfx/atlas.zig` e o cache `gfx/glyphs.zig`.

**E2.6 Texto** — ✅ concluída
- Entregável: em `gfx/text/`: medir, quebrar linhas, reticências, alinhamento; UTF-8 com acentos (sem shaping complexo); glifos posicionados em quartos de pixel.
- Pronto: testes de quebra e medida.
- Feito: `gfx/text/measure.zig` e `gfx/text/layout.zig`; referência de um bloco quebrado e centralizado.

## Fase 3 — Linux e UI (primeiro app utilizável)

**E3.1 Janela Wayland** — ✅ concluída
- Entregável: cliente Wayland com xdg-shell (interfaces declaradas à mão, sem wayland-scanner), `wl_shm` para o backend CPU, escala HiDPI.
- Decisão: protocolo direto no socket, sem `libwayland-client` (não há Vulkan).
- O GNOME não desenha a barra de título: a janela traz a própria decoração.
- Pronto: janela abre, redimensiona e fecha no GNOME e no KDE.
- Feito: `platform/linux/` (ver `module/dracma/src/main/infrastructure/ui/AGENTS.md`); `zig build test` (coverage 100%) e `cross` passam; aberta de verdade no GNOME (decoração própria, escala 1/120). Falta conferir no KDE (decoração do servidor). Ponteiro só para a decoração; `run` passou a receber o `Init`.

**E3.2 Entrada** — ✅ concluída (falta conferir no GNOME e no KDE)
- Entregável: ponteiro, rolagem, teclado com `libxkbcommon` via `DynLib`, área de transferência; tudo convertido para `platform/event.zig` (tipos próprios, testáveis).
- Pronto: eventos chegam à app; FFI isolado com `coverage: off`.
- Feito: `pointer.zig`, `keyboard.zig` (repetição de tecla com `tick`/`deadline`), `keysym.zig`, `clipboard.zig` (`wl_data_device`, texto, colar por pipe) e `xkb.zig` (`DynLib`, `coverage: off`); a sessão recebe os serviços do sistema por `System`. `zig build test` (coverage 100%) e `cross` passam; `xkb.zig` conferido com a `libxkbcommon` local (layout br). Sem `libxkbcommon` o teclado é ignorado com aviso. Em 22/12/2026 o `xkb.zig` saiu: o teclado é lido em Zig (`platform/xkb/`), também no X11.
- Falta: abrir no GNOME e no KDE (digitar, Ctrl+C/Ctrl+V com outro programa, roda e touchpad, repetição). Arrastar e soltar, cursor próprio e método de entrada (IME) ficam fora.

**E3.3 Núcleo da UI** — ✅ concluída (falta conferir no GNOME e no KDE)
- Entregável: modo imediato (a app descreve a tela a cada evento), layout linha/coluna com flex, espaçamento e alinhamento, ids estáveis, foco e Tab.
- Pronto: testes de layout sem janela.
- Feito: `ui/` (`id.zig`, `layout.zig`, `input.zig`, `ui.zig`) e `app/` (conversão de eventos, `Application`); a plataforma recebe a app por `platform/app.zig`. A janela mostra três botões de exemplo (hover, clique, Tab, Enter/Espaço). Testes sem janela; coverage 100%.

**E3.4 Widgets base** — ✅ concluída (falta conferir no GNOME e no KDE)
- Entregável: texto, botão, campo de texto (cursor, seleção, copiar/colar), caixa de seleção, lista com rolagem virtual, tabela, abas, diálogo.
- Pronto: cada widget testado com eventos simulados e hash de imagem.
- Feito: `ui/theme.zig` (paleta clara, espaços, tamanhos, fontes regular e negrito) e `ui/widgets/` (`text`, `button` com caixa de seleção, `editor` + `field`, `list`, `table`, `tabs`, `dialog`). A janela mostra uma galeria com abas Campos, Lista (1000 itens) e Tabela, e um diálogo de confirmação. Testes com eventos simulados e referências `widgets_*`; coverage 100%.
- Falta: barra de rolagem visível (rola só pela roda), texto com quebra de linha, e o diálogo precisa ser descrito por último na raiz.

**E3.5 Widgets de finanças** — ✅ concluída (falta conferir no GNOME e no KDE)
- Entregável: campo de dinheiro com máscara pt-BR, seletor de data, gráficos de barras e linhas, barra de orçamento.
- Feito: `money.zig` (centavos, digitação de calculadora, `-`/`+`, copiar/colar lendo `R$ 1.234,56`), `date.zig` (datas, dia da semana, `dd/mm/aaaa`), `picker.zig` (campo de data e calendário em diálogo: setas, Page Up/Down, Enter, Esc), `chart.zig` (barras com zero e linhas com legenda, sobre as pintas novas `patch` e `segment` da `Ui`), `budget.zig` (verde até 80%, âmbar até 100%, vermelho além). Aba Finanças na galeria; referências `finance_widgets` e `picker_calendar`; coverage 100%.
- Falta: valores no eixo e dica ao passar o mouse nos gráficos; o calendário não abre colado ao campo (é um diálogo).

**E3.6 Tema** — ✅ concluída (falta conferir no GNOME e no KDE)
- Entregável: claro e escuro; tokens de cor, espaço e tipografia num só arquivo.
- Feito: `ui/theme.zig` com `light` e `dark` nas cores do guia do protótipo (slate claro e Dark Slate), espaços, tamanhos de texto, raio, altura de linha e o quadro da tela (barra lateral 220/64, barra superior 48, painel 380); `of(scheme)` escolhe. Botão "Tema escuro"/"Tema claro" na galeria. Referência `theme_dark`; as de tema claro foram refeitas com as cores novas.
- Falta: seguir o tema do sistema (portal `org.freedesktop.appearance`) e guardar a escolha.

**E3.7 MVP desktop** — ✅ concluída (falta conferir no GNOME e no KDE)
- Entregável: as telas do dracma (plano de contas, extrato, lançar, orçamento, projetos, importação, relatórios) sobre o diário local, seguindo o `docs/CRUD.md` do dracma; mais parcelamentos, fila de conflitos e "sobre" (licença da fonte).
- Pronto: dá para usar no dia a dia, offline, no Linux.
- Feito, no padrão do protótipo aprovado: livro local em `$XDG_DATA_HOME/dracma` com livro de exemplo; casca (menu, período, busca, ação, mês fechado, tema); extrato com gaveta do lançamento e lançar/editar; parcelamentos; plano de contas (criar, editar, inativar, apagar com destino); orçamento (grade de meses, previsto e realizado); evolução; patrimônio; projetos (grupos em sanfona, arquivar e reabrir, itens com previsto e utilizado); importação (caminho do arquivo, senha do PDF mascarada, conta provável, total conferido, categoria e situação por linha, tudo ou nada); fila de conflitos (gravar de novo, descartar); sobre; página inicial (Início) de fluxo de caixa: Geral/Entradas/Saídas, saldo do período, barras de entradas e saídas por mês, período (este mês, 3, 6 ou 12 meses), últimos lançamentos que moveram dinheiro e ocultar valores. Dinheiro e percentuais com 2 casas. Testes de tela com imagens de referência; coverage 100%.
- Falta: seletor de arquivo nativo na importação (hoje digita o caminho); na importação, devolução de crédito, descrição e item de projeto por linha; apagar projeto, grupo e item pela tela; extrato sem "% do orçado" e sem coluna de conta; lançar não filtra as categorias; editar só lançamento de duas pernas sem parcelas; larguras fixas das tabelas não seguem a escala; grade sem rolagem pelo teclado.

**E3.8 Retirar o GTK** ✅
- Entregável: apagar `commons/gtk*`, a flag `gtk` do `build.zig`, as regras de `layer` e a seção do `AGENTS.md` raiz sobre GObject.
- Pronto: o client não carrega nenhuma biblioteca GTK/GLib.

**E3.9 Janela X11 de reserva** — ✅ concluída
- Entregável: onde não há Wayland (`WAYLAND_DISPLAY` vazio), abrir em X11 pelo `DISPLAY`, com o mesmo contrato da janela Wayland: janela, redimensionar, ponteiro, rolagem, teclado (layout do servidor via `libxkbcommon`), área de transferência e cópia do quadro.
- Decisão: protocolo X11 direto no socket, só `std`, sem libX11/xcb; `MIT-SHM` (`AttachFd` + `memfd`) quando houver, senão `PutImage` em faixas. A moldura e o cursor de redimensionar ficam com o gerenciador de janelas.
- Pronto: abre, desenha, redimensiona, digita e copia/cola num servidor X.
- Feito: `platform/x11/` e `platform/linux/backend.zig` (ver `module/dracma/src/main/infrastructure/ui/AGENTS.md`); servidor X de mentira nos testes (`support/xserver.zig`), coverage 100%, `cross` passa; conferido no Xvfb com e sem `MIT-SHM` e com o xfwm4 (moldura do XFCE, cliques, tema, Ctrl+C/Ctrl+V com o `xclip`, redimensionar, layout br); o CI abre a janela no XFCE em X11 (`xfce-x11`).
- Falta: `INCR` para textos grandes na área de transferência e compose de teclas mortas (também falta no Wayland).

## Fase 5 — Windows

**E5.1 Win32**
- Entregável: janela, laço de mensagens, DPI por monitor, teclado (`WM_CHAR`, IME básico), área de transferência; CPU via `StretchDIBits`.

**E5.3 Distribuição**
- Entregável: dados em `%APPDATA%`, pacote zip/instalador.
- Pronto: roda numa máquina limpa.

## Fase 7 — Servidor, login e sincronização

**E7.1 Esquema**
- Entregável: PostgreSQL com usuários, livros, dispositivos e eventos por livro (id único, relógio híbrido); migrações versionadas próprias; row-level security como segunda barreira de isolamento.
- Pronto: teste prova que um usuário não lê eventos de outro.

**E7.2 Login**
- Entregável: cadastro, confirmação por e-mail, senha com argon2id (`std.crypto.pwhash`), sessão por token opaco com expiração, limite de tentativas, recuperação de senha.
- Memória: cada sessão logada tem arena própria para o que persiste entre requisições, liberada no logout ou na expiração; a requisição mantém a sua (regras no `AGENTS.md` raiz).

**E7.3 API de sync**
- Entregável: enviar eventos (idempotente pelo id) e receber eventos desde um cursor.
- Pronto: dois dispositivos simulados convergem.

**E7.4 Sync no client**
- Entregável: `std.http.Client` com TLS da `std`, fila offline, tela de login.
- Pronto: editar offline em dois dispositivos e convergir depois.

**E7.5 Implantação**
- Entregável: imagem de container, proxy reverso com TLS, backup do Postgres, logs sem dado pessoal.

## Fase 8 — Produto comercial

**E8.1 LGPD**
- Entregável: consentimento registrado, exportação completa (JSON), exclusão da conta e dos eventos, registro de acesso. Política e termos revisados por advogado.

**E8.2 Criptografia local**
- Entregável: diário cifrado com XChaCha20-Poly1305 e chave derivada da senha (argon2id).

**E8.3 Assinatura**
- Entregável: planos, período de teste, cobrança por provedor de pagamento (decidir: Pix e cartão), webhook verificado; ao vencer, sync bloqueado sem perder dados locais.

**E8.4 Atualização**
- Entregável: checagem de versão e download assinado (ed25519 da `std`).

**E8.5 Acessibilidade**
- Entregável: avaliar e ligar a UI às APIs de leitor de tela de cada plataforma (UI Automation, AT-SPI).

## Fase 9 — Android

**E9.1 Empacotamento**
- Entregável: `.so` e APK montados pelo build (zip, manifesto AXML, assinatura v2 com `std.crypto`); se travar, decidir pelas ferramentas do SDK.

**E9.2 Plataforma**
- Entregável: NativeActivity (`ANativeWindow`, entrada), teclado virtual via JNI, ciclo de vida (pausa salva e solta a superfície).

**E9.3 Apresentação**
- Entregável: backend CPU via `ANativeWindow_lock`, só a área suja.

**E9.4 Toque**
- Entregável: alvos mínimos de toque, rolagem com inércia, telas em coluna única.

**E9.5 Publicação** na Play Store.

## Fase 11 — Web

Depende da Fase 7 (servidor e login).

**E11.1 Entrega do client web** ✅
- Entregável: o `server` entrega o client web embutido no binário, como o dracma Java: os arquivos de `module/dracma/src/web` sob `/static/`, o `index.html` no endereço de qualquer tela, ETag com `no-cache` e 304, CSP só do próprio servidor; em desenvolvimento, `dracma.server.web.directory` lê do disco (`commons/web/static_files.zig`, `infrastructure/http/server/web_client.zig`).
- Pronto: `GET /` devolve a página e `/static/jquery-3.7.1.min.js` o jQuery, sem tocar a API.

**E11.2 Client HTML5/jQuery**
- Entregável: as telas do dracma numa página só, como no client do dracma Java, falando protobuf com a API `/api/v1` (a mesma dos clients nativos; sem API JSON). O que o web grava vira evento e chega aos clients nativos pelo sync.
- Decisão do dono: os cálculos ficam no servidor; o navegador recebe cada tela pronta (rotas de leitura e de ação por tela, sobre os mesmos casos de uso do desktop) e só exibe.
- Em PRs: (1) codec gerado (`wire.js`), casca, Entrar, Escolher livro, Livro e membros e o teste no navegador ✅; (2) Extrato e Parcelamentos (rotas `statement`, `installments`, `accounts`, `transactions`; o painel do lançamento fica para depois); (3) Plano de contas, Projetos e Orçamento; (4) Início, Evolução e Patrimônio; (5) Importação, Conflitos, Configuração, Sobre e Componentes.
- Pronto: app usável no navegador com login.

---

## Pontos em aberto

- Shaping de texto complexo fora do escopo (só alfabeto latino).
- Open Finance para importar extratos direto dos bancos: regulado, avaliar depois da Fase 8.
