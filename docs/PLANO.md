# Plano do zdracma

Etapas para levar o zdracma de POC a produto vendável. Cada etapa cabe num pedido a um agente: um branch, `zig build test` verde e o `AGENTS.md` do que mudou atualizado.

## Decisões que valem para tudo

- Zig 0.17.1 e só `std`: sem pacotes Zig, sem frameworks.
- Bibliotecas do sistema só carregadas em runtime com `std.DynLib`, nunca linkadas: `libvulkan`, `libxkbcommon`, `libobjc`/AppKit/UIKit, `libandroid`. O GTK sai.
- Ordem das plataformas: Linux → Windows → macOS → Android → iOS → web.
- Renderização única: a UI gera uma lista de primitivas próprias; uma camada de tradução leva a lista para Vulkan ou para a CPU.
  - Vulkan: Linux, Windows, Android.
  - CPU (buffer RGBA, redesenho só da área suja): macOS, iOS, web e qualquer máquina sem Vulkan.
  - Um atlas de glifos comum aos dois backends.
- A camada de plataforma só cuida de janela, entrada, relógio, área de transferência e apresentação.
- Quadro desenhado só quando há evento: sem laço contínuo (bateria).
- Dados locais num diário próprio de eventos (sem SQLite). O servidor entra para login, sincronização e assinatura.
- Dinheiro em centavos (`i64`), nunca `f64`.
- TLS do servidor terminado no proxy reverso; o client usa o TLS da `std`.

## Regras de cada etapa

- Uma etapa por branch/PR; a seguinte só começa com a anterior integrada.
- Regras de `layer` novas entram no `build.conf` antes do código que protegem.
- Cobertura 100%: a lógica fica em funções puras testáveis; só o arquivo fino de FFI de cada plataforma leva `// coverage: off`.
- Testes de desenho rodam no backend CPU em memória e comparam o hash do buffer com uma imagem de referência.

## Estrutura alvo

```
module/
  commons/   utilitários (sem GTK ao fim da Fase 3)
  domain/    novo: o negócio do dracma em Zig puro, usado por client e server
  server/    API, contas, sincronização, assinatura
  client/src/main/
    app/       liga tudo: telas, estado, laço de eventos
    store/     diário local de eventos
    ui/        layout, widgets, texto → lista de primitivas
    gfx/       primitivas, atlas de glifos, backends cpu/ e vulkan/
    platform/  linux/ windows/ macos/ android/ ios/ web/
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

**E0.1 Projeto `domain`**
- Objetivo: biblioteca de domínio compartilhada por client e server.
- Entregável: `module/domain/src/{main,test}`; `build.zig` com dependências por projeto (`domain/<caminho>` como já é `commons/<caminho>`); regras de `layer` acima.
- Pronto: `zig build test` mede a cobertura de `domain`; um import proibido no domínio quebra o build.

**E0.2 Alvos de compilação**
- Objetivo: compilar o client para todas as plataformas desde o início.
- Entregável: `main` vazio por plataforma escolhido por `builtin.os.tag`; passo `zig build cross` para x86_64-linux, x86_64-windows, aarch64-macos, aarch64-linux-android, aarch64-ios e wasm32-freestanding.
- Pronto: `zig build cross` compila tudo. Se Android ou iOS exigirem sysroot (NDK/Xcode), registrar aqui como decisão; sysroot não é pacote Zig.

**E0.3 CI**
- Objetivo: todo PR verificado sem depender da máquina do agente.
- Entregável: workflow do GitHub Actions com `zig build test` e `zig build cross`.
- Pronto: PR com teste quebrado fica vermelho.

## Fase 1 — Domínio e armazenamento local

Fonte: o dracma (Java), que já tem o negócio. Cada etapa porta um pedaço de `br.comunidade.dracma._0_context` e `_1_application` para `module/domain`, com as regras do `data-model.md` de lá e os casos dos testes Java como referência. O que muda é só o armazenamento: eventos e diário local em vez de PostgreSQL.

Estrutura de `domain`: `accounting/`, `budget/`, `project/`, `importing/`, `report/`.

**E1.1 Dinheiro e datas**
- Entregável: `Money` (centavos, BRL, soma com overflow verificado, formato e leitura `R$ 1.234,56`, rateio truncado no centavo com a sobra na primeira parte) e `Date` civil (soma de meses caindo no último dia do mês mais curto).
- Pronto: R$ 100,00 em 3 partes = 33,34 + 33,33 + 33,33; 31/01 + 1 mês = 28/02 ou 29/02.

**E1.2 Plano de contas** (`accounting`)
- Entregável: naturezas (FINANCE, ACCOUNTING) e tipos (BANK, CASH, CREDIT, BROKER, ASSET, LIABILITY, EQUITY, EXPENSE, INCOME) com as mesmas flags do dracma (extrato, sinal invertido, balanço, evolução, receita); conta em árvore sob 5 raízes, sequência por livro, dia de fechamento e de vencimento do cartão, saldo de abertura; criar, editar, inativar, mover de pai e excluir.
- Pronto: regras de `AccountRules`/`LedgerAccountRules` portadas, com os mesmos casos de teste.

**E1.3 Transações em partidas dobradas** (`accounting`)
- Entregável: transação (data, nome, descrição, nota, total de parcelas) com pernas que somam zero; à vista sem parcela; parcelada com um par de pernas por parcela e vencimento projetado (editável); perna planejada não entra no saldo; data efetiva = vencimento da parcela ou data da transação; estorno; reenvio de uma parcela com outro valor; compra vista a partir da parcela k.
- Pronto: regras de `TransactionRules`/`LedgerTransactionRules`, `Installments` e `Reversal` portadas com os casos do Java.

**E1.4 Livro e fechamento** (`accounting`)
- Entregável: livro como raiz de tudo de um usuário (o tenant do servidor depois); fechamento mensal que impede gravar, reescrever ou remover pernas com data efetiva até o dia fechado, salvo a parcela ainda aberta.
- Pronto: tentar mexer em período fechado é recusado com erro próprio.

**E1.5 Eventos**
- Objetivo: toda mudança das etapas acima é um evento; o estado é a redução dos eventos (base para sync).
- Entregável: eventos com id, relógio lógico híbrido e dispositivo; `reduce` por livro.
- Pronto: aplicar eventos repetidos ou fora de ordem dá o mesmo estado.

**E1.6 Diário local** (`client/store`)
- Entregável: arquivo só de acréscimo; registro = tamanho + crc32 + evento em binário próprio; compactação em snapshot.
- Pronto: teste de escrita cortada no meio recupera tudo até o último registro íntegro.

**E1.7 Extrato e saldos** (`accounting`, `StatementUseCase`)
- Entregável: extrato por conta e período (data da transação, mais recente primeiro), saldo por conta numa data com o sinal do tipo, saldo de abertura.
- Pronto: mesmos números do dracma para uma fixture exportada dele.

**E1.8 Orçamento** (`budget`)
- Entregável: um orçamento por ano e livro; itens por conta e mês (valor > 0); previsto x realizado; itens seguem a conta quando ela muda de pai.
- Pronto: casos de `BudgetUseCaseImpl` portados.

**E1.9 Projetos** (`project`)
- Entregável: projeto com itens planejados (conta de despesa, descrição, valor, data opcional) e grupos; transação em no máximo um projeto, sempre num item; consumido = pernas realizadas em despesa; tela do projeto = previsto e consumido por grupo.
- Pronto: casos de `ProjectUseCaseImpl` e `ProjectReportUseCaseImpl` portados.

**E1.10 Relatórios** (`report`)
- Entregável: fluxo mensal, patrimônio líquido mês a mês e evolução de receitas e despesas (os relatórios de `_1_application`).
- Pronto: mesmos números do dracma para a fixture da E1.7.

**E1.11 Importação: revisão e regras** (`importing`)
- Entregável: documento lido → linhas → revisão (proposta de conta, já visto, já importado); regras de categoria por prefixo do nome (maiúsculas, mínimo 3 letras, contagem de uso); confirmação gera as transações; histórico evita duplicar.
- Pronto: importar o mesmo documento duas vezes não duplica.

**E1.12 Importação: leitores dos bancos**
- Entregável: os leitores que o dracma tem (BTG, Sicoob, Santander, Flash; extrato e fatura). CSV primeiro; PDF com um leitor próprio de texto (objetos e streams com `std.compress.flate`), só o necessário para esses layouts.
- Pronto: os documentos de exemplo do dracma (anonimizados) dão as mesmas linhas.

**E1.13 Configurações**
- Entregável: as configurações de `SettingsUseCase` (chave e valor por livro).

## Fase 2 — Renderizador (CPU, sem janela)

**E2.1 Primitivas** (`gfx/commands.zig`)
- Entregável: retângulo cheio com cantos arredondados, borda, linha, glifo do atlas, imagem, recorte (push/pop); caixa delimitadora de cada comando.
- Pronto: testes de construção e de caixas.

**E2.2 Backend CPU**
- Entregável: rasteriza a lista num buffer RGBA premultiplicado, com recorte e mistura alfa, só nos retângulos sujos.
- Pronto: testes por hash contra imagens de referência.

**E2.3 Área suja**
- Entregável: compara a lista do quadro com a anterior e devolve os retângulos alterados, fundindo os próximos.
- Pronto: mudar um botão suja só a área dele.

**E2.4 Fonte TrueType**
- Entregável: leitura de `cmap`, `glyf`, `loca`, `hmtx`, `kern`; rasterizador de contornos com antialiasing por cobertura; fonte OFL embutida com `@embedFile`.
- Pronto: `Ação R$ 1.234,56` bate com a referência.

**E2.5 Atlas de glifos**
- Entregável: glifos por (fonte, tamanho, escala) numa textura de um canal, despejo LRU; mesma estrutura para CPU e Vulkan, com regiões alteradas expostas para envio.
- Pronto: testes de empacotamento e despejo.

**E2.6 Texto**
- Entregável: medir, quebrar linhas, reticências, alinhamento; UTF-8 com acentos (sem shaping complexo).
- Pronto: testes de quebra e medida.

## Fase 3 — Linux e UI (primeiro app utilizável)

**E3.1 Janela Wayland**
- Entregável: cliente Wayland com xdg-shell (interfaces declaradas à mão, sem wayland-scanner), `wl_shm` para o backend CPU, escala HiDPI.
- Decisão em aberto: protocolo direto no socket ou `libwayland-client` via `DynLib`. A superfície Vulkan (E4.4) exige os ponteiros da `libwayland-client`.
- Pronto: janela abre, redimensiona e fecha no GNOME e no KDE.

**E3.2 Entrada**
- Entregável: ponteiro, rolagem, teclado com `libxkbcommon` via `DynLib`, área de transferência; tudo convertido para `platform/event.zig` (tipos próprios, testáveis).
- Pronto: eventos chegam à app; FFI isolado com `coverage: off`.

**E3.3 Núcleo da UI**
- Entregável: modo imediato (a app descreve a tela a cada evento), layout linha/coluna com flex, espaçamento e alinhamento, ids estáveis, foco e Tab.
- Pronto: testes de layout sem janela.

**E3.4 Widgets base**
- Entregável: texto, botão, campo de texto (cursor, seleção, copiar/colar), caixa de seleção, lista com rolagem virtual, tabela, abas, diálogo.
- Pronto: cada widget testado com eventos simulados e hash de imagem.

**E3.5 Widgets de finanças**
- Entregável: campo de dinheiro com máscara pt-BR, seletor de data, gráficos de barras e linhas, barra de orçamento.

**E3.6 Tema**
- Entregável: claro e escuro; tokens de cor, espaço e tipografia num só arquivo.

**E3.7 MVP desktop**
- Entregável: as telas do dracma (plano de contas, extrato, lançar, orçamento, projetos, importação, relatórios) sobre o diário local, seguindo o `docs/CRUD.md` do dracma.
- Pronto: dá para usar no dia a dia, offline, no Linux.

**E3.8 Retirar o GTK**
- Entregável: apagar `commons/gtk*`, a flag `gtk` do `build.zig`, as regras de `layer` e a seção do `AGENTS.md` raiz sobre GObject.
- Pronto: o client não carrega nenhuma biblioteca GTK/GLib.

## Fase 4 — Vulkan

**E4.1 Carregador**
- Entregável: `libvulkan` via `DynLib`, só as funções e structs usadas; sem Vulkan, cai para CPU com aviso no log.
- Pronto: numa máquina sem Vulkan o client abre em CPU.

**E4.2 Shaders**
- Entregável: dois shaders (cor/retângulo arredondado e textura do atlas) em SPIR-V gerado no build e embutido. Decidir na etapa: compilar Zig para `spirv64-vulkan` ou um emissor SPIR-V próprio; sem `glslc`.
- Pronto: o pipeline cria sem erro de validação.

**E4.3 Tradução**
- Entregável: lista de primitivas → vértices/índices e desenhos por recorte (scissor); envio só das regiões alteradas do atlas. Tradução pura e testada; chamadas Vulkan com `coverage: off`.
- Pronto: a mesma tela em CPU e em Vulkan (captura por readback) difere abaixo de um limite de pixels.

**E4.4 Apresentação**
- Entregável: `VK_KHR_wayland_surface`, swapchain FIFO, recriação ao redimensionar.
- Pronto: janela ociosa sem uso de CPU nem GPU.

## Fase 5 — Windows

**E5.1 Win32**
- Entregável: janela, laço de mensagens, DPI por monitor, teclado (`WM_CHAR`, IME básico), área de transferência; CPU via `StretchDIBits`.

**E5.2 Vulkan no Windows**
- Entregável: `vulkan-1.dll` e `VK_KHR_win32_surface`.

**E5.3 Distribuição**
- Entregável: dados em `%APPDATA%`, pacote zip/instalador.
- Pronto: roda numa máquina limpa.

## Fase 6 — macOS

**E6.1 Cocoa**
- Entregável: `libobjc`/AppKit via `DynLib` e `objc_msgSend`; `NSWindow` com layer; backend CPU apresentado como `CGImage` no `CALayer`, só a área suja; entrada e Retina.

**E6.2 Distribuição**
- Entregável: pacote `.app`, assinatura e notarização.
- Pronto: abre sem aviso do Gatekeeper. Exige Mac e conta Apple Developer.

## Fase 7 — Servidor, login e sincronização

**E7.1 Esquema**
- Entregável: PostgreSQL com usuários, livros, dispositivos e eventos por livro (id único, relógio híbrido); migrações versionadas próprias; row-level security como segunda barreira de isolamento.
- Pronto: teste prova que um usuário não lê eventos de outro.

**E7.2 Login**
- Entregável: cadastro, confirmação por e-mail, senha com argon2id (`std.crypto.pwhash`), sessão por token opaco com expiração, limite de tentativas, recuperação de senha.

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
- Entregável: avaliar e ligar a UI às APIs de leitor de tela de cada plataforma (UI Automation, NSAccessibility, AT-SPI).

## Fase 9 — Android

**E9.1 Empacotamento**
- Entregável: `.so` e APK montados pelo build (zip, manifesto AXML, assinatura v2 com `std.crypto`); se travar, decidir pelas ferramentas do SDK.

**E9.2 Plataforma**
- Entregável: NativeActivity (`ANativeWindow`, entrada), teclado virtual via JNI, ciclo de vida (pausa salva e solta a superfície).

**E9.3 Vulkan e queda para CPU**
- Entregável: `VK_KHR_android_surface`; CPU via `ANativeWindow_lock`.

**E9.4 Toque**
- Entregável: alvos mínimos de toque, rolagem com inércia, telas em coluna única.

**E9.5 Publicação** na Play Store.

## Fase 10 — iOS

**E10.1 UIKit**
- Entregável: `objc_msgSend`, backend CPU no `CALayer`, toque e teclado.

**E10.2 Publicação** na App Store (exige Xcode e conta Apple Developer).

## Fase 11 — Web

**E11.1 wasm32**
- Entregável: shim JS mínimo (`putImageData` da área suja, eventos, `fetch`, armazenamento em OPFS/IndexedDB).
- Pronto: app roda no navegador com sync.

**E11.2 Servir o client**
- Entregável: arquivos estáticos servidos pelo `server` (falta em `commons/web`).

---

## Pontos em aberto

- Wayland: protocolo direto no socket ou `libwayland-client` (ver E3.1).
- macOS e iOS: build final e assinatura dependem de um Mac com Xcode.
- Android/iOS: confirmar na E0.2 se compilam sem sysroot.
- Shaping de texto complexo fora do escopo (só alfabeto latino).
- Open Finance para importar extratos direto dos bancos: regulado, avaliar depois da Fase 8.
