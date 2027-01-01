# Build

Zig **0.17.1** de `~/.local/share/zig/0.17.1` (o `build.zig` recusa outra versão): `export PATH=$HOME/.local/share/zig/0.17.1:$PATH`.

## Estrutura do projeto

`module/<projeto>/src/{main,test}`, com os projetos `commons` (biblioteca) e `dracma` (o único executável: `dracma [server|client|standalone]`, ou `dracma.mode` do `application.yaml`).
`dracma` enxerga os arquivos de `commons` (`deps` no `build.zig`) como `commons/<caminho>`; as camadas `domain/`, `application/` e `infrastructure/` são diretórios de `dracma`, e seus arquivos se importam por `domain/<caminho>` etc. (a partir do `src/main` de `dracma`).

Cada arquivo de `src/main` é um módulo Zig com o nome do seu caminho a partir de `src/main` e importa todos os outros do projeto, menos os das pastas privadas de `domain/` e `application/` de outro contexto (`sees` no `build.zig`):
`@import("lang/json.zig")` vale de qualquer arquivo do projeto. Nenhum pacote Zig nem biblioteca linkada além do libc (só no build nativo): o client não carrega nenhuma hoje (o que precisar do sistema será por `std.DynLib`), nem para o teclado (`platform/xkb/`).
De `commons`, `dracma` só recebe os públicos: a pasta `<nome>/` ao lado de um `<nome>.zig` é privada (`isPrivate` no `build.zig`). A lista de nomes que cada módulo importa vai ao compilador num arquivo que ele recusa acima de 10 MiB.

## Comandos

| Comando | O que faz |
|---|---|
| `zig build` | organiza os imports, roda os checks, compila e instala `dracma` em `zig-out/bin` |
| `zig build imports` | só organiza os imports (`module/organize_imports.zig`, abaixo) |
| `-Dimports=check` | em qualquer comando: só confere os imports, sem reescrever, e falha se algum não estiver organizado (o CI usa) |
| `zig build -Doptimize=ReleaseSafe` | idem, em release |
| `zig build run` | roda o `dracma` (`-- server` / `client` / `standalone`) |
| `zig build cross` | compila o `dracma` (só client) para Linux, Windows e Android em `zig-out/cross/<alvo>`, sem libs do sistema nem libc |
| `zig build musl` | compila o `dracma` inteiro (server, standalone e client) linkado estático ao musl, para x86_64 e aarch64, em `zig-out/musl/<alvo>` com as mensagens e o `application.yaml` ao lado; não carrega biblioteca nenhuma (o teclado é lido em Zig) e roda em qualquer Linux da CPU, glibc ou musl |
| `zig build appimage` | `zig-out/appimage/dracma-<cpu>.AppImage` (x86_64 e aarch64) do binário do `zig build musl`: `usr/bin/` como o `zig-out/bin`, `dracma.desktop` (`build/appimage/`), o ícone `dracma.png` (o `icon.png` de `platform/linux/`) e `AppRun` apontando para `usr/bin/dracma`. O runtime type2 é baixado do release fixado no `build.zig` e recusado se o SHA-256 não for o de lá (troca-se o runtime só mudando versão e hashes ali); `-Dappimage-runtime=<dir>` lê `runtime-<cpu>` de um diretório (sem rede, ou atrás de proxy que o `std.http` não atravessa), `-Dappimage-cpu=x86_64\|aarch64` faz só um. Use `-Doptimize=ReleaseSafe` para distribuir. Um `DRACMA_CONFIG` próprio precisa de `i18n.directory` absoluto: o relativo resolve a partir do arquivo dele, não do AppImage |
| `zig build docker` | `zig-out/docker/dracma-<imagem>-<cpu>.tar` (`server` e `desktop`, x86_64 e aarch64): as imagens `dracma-server:latest` e `dracma-desktop:latest` do binário do `zig build musl`, escritas em Zig (`module/docker.zig`, `tools/oci.zig`), para `docker load -i`. `-Ddocker-cpu=x86_64\|aarch64` faz só as de uma CPU. Como rodar: `build/docker/AGENTS.md` |
| `zig build test` | checks, testes dos projetos e testes dos próprios checks; sem o coverage, para ser rápido na máquina de quem desenvolve |
| `zig build test -Dcoverage=true` | idem, mais o coverage de todo projeto que tenha testes: é o que o CI roda |
| `-Dtest-shards=N` | em quantos processos os testes de cada projeto rodam ao mesmo tempo (padrão: o número de CPUs); os testes de um arquivo ficam juntos e em ordem no mesmo processo (`build/test_runner.zig`) |
| `zig build bench` | tempo de um quadro 1920×1080 do renderizador do client, sempre em ReleaseSafe; fora do `test` e do CI |
| `zig build bench-app` | tempo da troca de tela e de tema da app inteira |
| `zig build <grupo>` | roda só um grupo de checks: `of_file`, `of_function`, `of_complexity`, `of_architecture`, `of_correctness`, `of_mutability`, `of_standards`, `of_business` |
| `zig build coverage-<projeto>` | só o coverage de um projeto |
| `zig build test-database` | testes contra um PostgreSQL vivo (`module/dracma/src/test/database.zig`): migrações, trava, isolamento entre livros e o teste de stress do pool; `DRACMA_TEST_DB_PASSWORD` liga, fora do `test`; job `database` do CI |
| `zig build test-web` | o cliente web num navegador (`module/dracma/src/test/web.zig`: navegação do protótipo, condutores de leiaute e textos iguais aos da nativa (`screens_match.zig`)); `DRACMA_WEBDRIVER` (`host:porta` do chromedriver) liga, fora do `test`; job `web` do CI |

Backend: **o próprio do Zig em x86_64** (compila mais rápido), **LLVM nas outras CPUs** (em aarch64 o do Zig não termina de compilar o `dracma`). `-Dllvm=true|false` força: `true` dá debug info completo e, com `-Doptimize=ReleaseSafe`, o executável mais rápido.

## Estrutura de `build/`

- `module/`: programas executados durante o build: o organizador de imports (`organize_imports.zig`), os grupos de checks (`build.of_<grupo>.zig`), o coverage (`coverage.zig`, `coverage_instrument.zig`), os empacotadores do AppImage (`appimage.zig`) e das imagens Docker (`docker.zig`) e o compilador das folhas do cliente web (`sass.zig`: cada `.scss` ou `.sass` de `src/web`, menos os `_nome`, vira `/static/<nome>.css` no binário; usa `commons/lang/scss.zig`).
- `rules/`: uma regra por arquivo (`cyclomatic.zig`, `layers.zig`...), sem `main`; cada grupo de `module/` lista as suas.
- `tools/`: apoio importado pelos de `module/` e `rules/` (`conf.zig`, `source.zig`, `group.zig`, `flow.zig`, `containers.zig`, `source_index.zig`, `types.zig`, `coverage_probe.zig`).
  Cada arquivo é um módulo que importa os outros pelo caminho a partir da raiz do projeto (`@import("build/tools/source.zig")`, `@import("build/rules/layers.zig")`); `module/` importa todos eles do mesmo jeito. Não use caminhos relativos (`../tools/...`): o Zig os recusa fora da raiz do módulo.
- `test_runner.zig`: o executor dos testes dos projetos, o da biblioteca do Zig (sem fuzzing) mais `--shard=<k>/<n>`, que roda só uma parte dos arquivos.
- `docker/`: o que as imagens Docker levam além do binário (o `application.yaml` de cada uma, `server.yaml` e `desktop.yaml`), o `compose.yaml` do server com o PostgreSQL e o `desktop.sh` que abre o desktop na tela do host (`docker/AGENTS.md`); o empacotador é `module/docker.zig`.
- `appimage/`: o `.desktop` do AppImage; o empacotador é `module/appimage.zig` (roda o `squashfs.zig` de `tools/` sobre o AppDir e põe o runtime na frente), com os testes no próprio arquivo.
- `debug/` e `worktree/`: scripts fora do `zig build` (ver o fim deste arquivo).
- `keysyms/update.zig`: gera as tabelas de keysyms de `platform/xkb/keysyms/` (nome → keysym, keysym → code point) a partir dos cabeçalhos do x11proto (`zig run build/keysyms/update.zig -- /usr/include/X11 module/dracma/src/main/infrastructure/ui/platform/xkb/keysyms`); fora do `zig build`.
- `fontawesome/update.zig`: gera os ícones de `commons/icons.zig` a partir do pacote npm do Font Awesome Free (`zig run build/fontawesome/update.zig -- <package> module/commons/src/main/icons/catalog`); fora do `zig build`.

## Organizador de imports (`build/module/organize_imports.zig`)

Roda antes de tudo que lê os fontes (checks, testes do build, compilações, coverage, bench), como
`organize_imports [--check] build.conf <diretório>...`, sobre `src/main`, `src/test` e `src/bench` de cada projeto e sobre
`build/module`, `build/rules` e `build/tools`. Aplica as regras de "Imports" do `AGENTS.md` da raiz: ordena os imports que
abrem o arquivo e leva para dentro da função o `@import` do projeto usado só nela. Reescreve no disco os arquivos que mudam;
com `-Dimports=check` (`--check`) só lista e falha, para o CI nunca compilar um código diferente do commit.
- Usa o `std.zig.Ast`: arquivo que não compila, ou cujos imports de abertura dividem a linha com outro código, fica como está.
- Respeita `function_length`, `line_length` e `file_length` do `build.conf` (e do projeto, e os comentários `// <chave>: N`):
  o import que passaria de um limite fica no topo.
- Conservador: qualquer outro uso do mesmo nome (outra função, parâmetro, campo, variável) segura o import no topo. Não sobe
  imports de dentro das funções, nem mexe nos declarados depois de outra declaração do topo.
- É idempotente: a segunda execução não muda nada. Os testes ficam no próprio arquivo (`zig build test`).

## Checks (`build/module/build.of_<grupo>.zig` + `build/rules/<regra>.zig`)

Todo `build.<nome>.zig` de `module/` é um grupo de checks descoberto sozinho pelo `build.zig` (basta criar o arquivo). Roda antes de compilar como
`<nome> build.conf module/commons/src/main module/dracma/src/main`; lê cada arquivo uma vez, faz no máximo um parse (e um `flow.controls`) por arquivo e passa o resultado a cada regra do grupo. Sai com código ≠ 0 se alguma violar, e isso quebra o build.
Regra que compara arquivos entre si declara também `finish(context)`, chamada depois do último arquivo de cada diretório.
Uma regra é um arquivo de `rules/` com `Context`, `read(arena, settings) !Context` e `check(unit, context) !usize` (imprime os erros e devolve quantos); `group.limit("<chave>")` serve de `read` para as de um número só. Para uma regra nova: crie o arquivo e liste-o no `main` do grupo (`group.run(init, &.{ ... })`).
Os limites vêm de `build.conf` (`chave = valor`).
`module/<projeto>/src/build/build.conf`, se existir, sobrescreve para aquele projeto só as chaves que definir (as demais vêm do geral);
chave repetida (`layer`, `arenas`) substitui todas as linhas do geral. Vale também para o `coverage`.
Alguns limites aceitam um comentário `// <chave>: N` acima da função (ou abrindo o arquivo) para elevar o limite só ali.

| Grupo | Regra | Chave de `build.conf` | Limita |
|---|---|---|---|
| `of_file` | `file_length` | `file_length` | linhas do arquivo |
| | `line_length` | `line_length` | caracteres por linha |
| | `imports` | `imports` | módulos importados no topo do arquivo (`std` e `builtin` fora; os `@import` de dentro de função ou `test` não contam) |
| | `fields` | `fields` | campos de uma struct |
| | `public_functions` | `public_functions` | funções públicas de uma struct |
| `of_function` | `function_length` | `function_length` | linhas de código da função |
| | `parameters` | `parameters` | parâmetros da função |
| `of_complexity` | `cyclomatic` | `complexity` | complexidade ciclomática da função |
| | `cognitive` | `cognitive` | complexidade cognitiva da função |
| | `nesting` | `nesting` | `if`/`while`/`for`/`switch` aninhados |
| `of_architecture` | `layers` | `layer` (várias linhas) | imports proibidos entre camadas; **sem comentário de exceção** |
| | `absolute_imports` | — | imports relativos ou que não sejam um arquivo a partir da raiz (abaixo); **sem exceção** |
| `of_standards` | `banned` | `ban` (várias linhas) | nomes proibidos por arquivo (`std.log`, `Thread.spawn`, `f64`...); `!arquivo` tira um; **sem comentário de exceção** |
| | `log_scope` | `log_forward` | `module_name` é o diretório e é o escopo de toda chamada; `log_forward` são os arquivos que repassam um escopo |
| | `areas` | `area` (várias linhas) | arquivo fora das áreas do projeto |
| | `exceptions` | `exceptions` (por projeto) | total de `// coverage: off` e `// <limite>: N` |
| `of_business` | `limits` | `limit_home`, `limit_doc` | limites do domínio (`Limit.of`): só ali, únicos, aplicados e iguais à tabela do documento; número solto como limite; **sem exceção** |
| | `dumb_screen` | `screen`, `screen_debt` | tela que põe limite em número digitado ou soma dinheiro; o que já existe é contado por arquivo |
| | `code_paths` | `path_docs`, `path_root` (várias linhas) | passo `arquivo:função` da seção "Caminhos" de `docs/features/` cujo arquivo ou função não existe, ou cujo nome serve a mais de um arquivo; a interface de um assunto (`x.zig` ao lado de `x/`) vale também pelos arquivos da pasta dela; não confere a ordem das chamadas; **sem exceção** |
| `of_correctness` | `errdefer` | `errdefer` | alocações sem `errdefer` antes da próxima; `arenas` lista alocadores que são arenas |
| | `unwraps` | `unwraps` | `.?` e `unreachable` por função (testes fora) |
| `of_mutability` | `never_mutated` | — | `var` que nunca é mutada e devia ser `const`; **sem exceção** |

`layer = <arquivos>: <módulos proibidos>`: nomes como `<projeto>/<caminho>`, separados por espaço; terminar em `/` é um diretório, e começar com `!`, nos arquivos, deixa de fora.
Em `layers`, imports sem prefixo contam como do próprio projeto (`dracma/domain/...`); `commons/...` é sempre a biblioteca.

**`absolute_imports`:** todo `@import("....zig")` é o caminho de um arquivo, igual em qualquer lugar:
- `module/<projeto>/src/main`: a partir do `src/main` do projeto (`lang/json.zig`), ou `commons/<caminho>` para a biblioteca;
- `build/module`, `build/rules` e `build/tools`: a partir da raiz do projeto (`build/tools/source.zig`).

Recusa `./x.zig`, `../x.zig` e nomes que não são arquivo a partir dessa raiz (`json.zig` dentro de `lang/`). Esta regra também olha `build/` (`reads_build = true`; o `of_architecture` passa os diretórios do build depois de `--`), e a `never_mutated` olha tudo; as demais, só os `src/main`.

**`never_mutated`:** o compilador já recusa a `var` local que só é lida, mas conta como mutação qualquer `&x` e qualquer chamada de método, e não olha as de container. A regra pega o que ele deixa passar:
- `&x` ou `x[a..b]` entregue a um `*const T` ou `[]const T`, e `_ = &x`;
- método que recebe `self: T` ou `self: *const T` (o `close` de `std.Io.Dir`);
- slice ou ponteiro nunca reatribuído: muda o que ele aponta, não ele;
- `var` de container ou do arquivo que ninguém muda (as `pub`, `extern` e `export` ficam de fora).

Olha `src/main`, `src/test` e `src/bench` dos projetos, `build/module`, `build/rules`, `build/tools` e os arquivos de `loose_sources` do `build.zig` (ele mesmo, o `test_runner.zig` e os geradores). Os tipos vêm de `tools/types.zig`, só pela sintaxe, e entram no `std` do Zig (`--std=<lib>`, só para este grupo). O que ele não consegue seguir conta como mutação: a regra não acusa errado, mas pode deixar passar (argumento de `anytype`, item de tupla, tipo vindo de desestruturação).

Ferramentas de `tools/`: `conf.zig` (lê `build.conf`), `source.zig` (acha funções e os comentários `// chave: N`), `group.zig` (lê os fontes uma vez e roda as regras de um grupo; `Unit` guarda o parse e o fluxo), `source_index.zig` (declarações por nome e imports resolvidos, cada arquivo lido uma vez) e `types.zig` (o tipo de uma expressão, até onde a sintaxe diz),
`flow.zig` (fluxo de controle: nesting e cognitive), `containers.zig` (structs: fields e public_functions), `unit_path.zig` (o nome `<projeto>/<caminho>` das regras), `coverage_probe.zig` (usado pelo coverage), `directory.zig` (os arquivos de um diretório como os nós do `squashfs.zig`, lidos pelos dois empacotadores), `oci.zig` (imagem OCI de uma camada, no arquivo que o `docker load` lê: layout OCI 1.0 e o `manifest.json` do `docker save`; tar ustar sem compressão, tudo de root salvo o que a entrada diz, data 0 e ordenado, para a mesma entrada dar os mesmos digests), `squashfs.zig` (imagem squashfs 4.0 do AppImage: blocos em zlib quando encolhem, sem fragmentos, metadados sem compressão, tudo de root e com a mesma data, para a mesma entrada dar a mesma imagem).
O `build.zig` também roda os `test` de **todo** `.zig` de `module/`, `rules/` e `tools/`.

## Testes e coverage

Os testes de cada projeto ficam em `module/<projeto>/src/test/`:
- `all.zig` é a raiz: só reúne os arquivos, `test { _ = @import("uuid_test.zig"); }`. Sem `all.zig` o projeto não tem testes nem coverage (hoje todos têm).
- Um arquivo `<assunto>_test.zig` por unidade testada. Dentro de `src/test` os imports são pelo nome do módulo do código (`@import("uuid.zig")`, `@import("logger.zig")`) e, nos outros projetos, `commons/<caminho>`.
- O que o teste chama precisa ser `pub`. Para `std.Io` use `std.testing.io`, e `std.testing.failing_allocator` para o caminho de falta de memória.

`zig build test` roda os testes e os dos próprios checks; o coverage só entra com `-Dcoverage=true` (o CI passa), porque compila e roda tudo uma segunda vez. Os testes rodam com o diretório de trabalho na raiz do repositório (`setCwd`), como o coverage: os de desenho leem e escrevem imagens de referência por caminho.
`zig build coverage-<projeto>` roda só o coverage; em sucesso não imprime nada, em falha lista por arquivo as linhas dos ramos não tomados.
Para ver o número, suba `coverage` em `build.conf` temporariamente (ex.: 100).

Testes de `commons` (`module/commons/src/test/`), um prefixo por pasta de `src/main`:

| Arquivos | Cobrem |
|---|---|
| `concurrency_*_test.zig` | `atomics`, `ring`, `thread_pool`, `reactor`, `fiber`, `socket`, `gate`, `periodic`, `object_pool`, `settings` |
| `logger_*_test.zig` | `logger.zig`, `Core`, `LogFilter`, `LogLevel`, ambiente (`DRACMA_LOG_LEVEL*`), `FileChannel`, `RecentChannel` |
| `protocol_http_*_test.zig`, `protocol_http2_*_test.zig`, `web_test.zig`, `web_static_files_test.zig` | HTTP (status, mensagem, parser, socket, medidor, servidor, cliente), HTTP/2 (HPACK, quadros, campos, sessão, cliente), rotas/JSON e arquivos estáticos |
| `json_test`, `yaml_test`, `xml_test`, `html_test`, `htmx_test`, `css_test`, `scss_test` (folhas em `fixtures/scss/`), `serializer_test`, `document_test` | `lang/` e `serializer/` |
| `protobuf_wire_test`, `protobuf_test` | `protobuf.zig` e `protobuf/` |
| `pg_test`, `pool_pg_test`, `persistence_repository_test`, `scram_test` | driver PostgreSQL, pool de conexões, repositório genérico, SCRAM |
| `pdf_*_test.zig` | `pdf/` (com `pdf_builder.zig`) |
| `clock_test`, `process_signals_test`, `i18n_test`, `icons_test`, `money_test`, `text_test`, `uuid_test`, `zone_test` | os demais |

O logger é um singleton do processo e os testes de um arquivo rodam em série no mesmo processo: cada teste de `logger_test.zig` recomeça do mesmo estado
(`begin()`: `logger.init(std.testing.allocator)`, canal novo, nível `info`, escopos limpos) e termina em `end()`: `logger.deinit()`, que devolve o console ao logger, antes de soltar o canal.
O canal do console não escreve nada nos binários de teste (pedido do dono, 28/12/2026): o build não mostra log, só o que os próprios testes imprimem (`std.debug.print`). Para ver as linhas num teste, use um `MemoryChannel`.

Os próprios programas do build têm testes, rodados por `zig build test` fora do coverage: `build/module/organize_imports.zig` (ordem, import local e o que fica no topo), `build/module/coverage.zig` (contagem de ramos),
`build/module/coverage_instrument.zig` (reescrita de `if`/`while`, `orelse` aninhado, o que fica de fora), `build/tools/coverage_probe.zig` (valor e tipo conhecidos em compile time), `build/module/appimage.zig`, `build/module/docker.zig` (opções da imagem), `build/tools/directory.zig` e `build/tools/oci.zig` (o tar relido pelo `std.tar`, os digests e os JSON do layout).

Medido em `commons` e em `dracma`: `coverage = 100` em `build.conf`, e o build falha abaixo disso.

Como o coverage funciona, por projeto:

1. `module/coverage_instrument.zig` copia o `src/main` do projeto, trocando cada ramo (`if`, `while`, `orelse`, `catch`, prongs de `switch`) por uma chamada a `tools/coverage_probe.zig`, e escreve `branches.tsv`.
2. Os testes são compilados sobre a cópia instrumentada (as dependências de `commons` entram sem instrumentação).
3. `module/coverage.zig` roda os testes com `DRACMA_COVERAGE=<arquivo>`, onde o probe grava os ramos executados, e falha se a porcentagem ficar abaixo de `coverage` em `build.conf`.

`// coverage: off` acima de uma função, ou abrindo o arquivo, tira da medição. Decisões conhecidas em compile time, `unreachable` e `@panic` não contam.
Arquivos sem ramos (como `uuid.zig`) não pesam na porcentagem: ficam valendo pelo comportamento testado. Projeto sem nenhum ramo conta 100%.

## `debug/` e `worktree/`

Scripts de apoio, fora do `zig build`: `debug/gdbserver.sh` (deixa o binário parado sob gdbserver para o CLion) e `worktree/setup.sh` / `teardown.sh` (worktree + banco por branch).
O `setup.sh` copia o banco `dracma` inteiro para `worktree_<branch>` e escreve `.excluded/application.yaml` no worktree, com esse banco, a porta HTTP dele (`DRACMA_PORT`, 5001) e o `i18n.directory` absoluto. Os papéis do PostgreSQL (usuários e senhas de login) são do servidor inteiro, comuns a todos os bancos; o `teardown.sh` apaga os dos usuários que só existem no banco do worktree.
O `zig build run` executa o binário instalado (`zig-out/bin`) e lê o `application.yaml` ao lado dele, ou o que `DRACMA_CONFIG` disser. O `build.zig` não define nem lê a variável: o Zig guarda a configuração em cache sem rastrear o ambiente.
