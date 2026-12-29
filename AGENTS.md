# Orientações

Ao responder uma pergunta evite explicações longas. Seja conciso e sucinto.

## Servidores MCP

Todos os comandos referentes a edição de código-fonte, e scripts `build/worktree` devem ser executado pelo MCP da IDE

## Arquitetura e padrões (regência)

Pedido do dono (24/12/2026): estes dois documentos regem o código e são lidos antes de qualquer mudança nele.

- [Arquitetura](docs/ARQUITETURA.md): modos, camadas, fluxo dos dados, servidor e interface.
- [Padrões de programação](docs/PADROES.md): limites, estilo, concorrência, protocolo, interface e testes.
- [Limites de negócio](docs/LIMITES.md): tabela que o build confere com o domínio.

- Código novo segue os dois. O que precisar desviar é decisão do dono, registrada no documento antes ou junto da mudança.
- Mudou a arquitetura ou um padrão, o documento muda junto, como o `AGENTS.md` do diretório.
- Divergência entre eles e um `AGENTS.md`: vale o código conferido e a decisão mais recente do dono; corrija o que ficou falso.

## Memória de decisões

Pedido do dono (28/12/2026): [`docs/decisoes/`](docs/decisoes/README.md) guarda as decisões de arquitetura e de negócio, com
data e motivo. Leia antes de propor mudança de rumo; decisão nova ou trocada é registrada lá no mesmo PR.

## Índice de features

Um arquivo por feature em `docs/features/` (pedido do dono, 24/12/2026). Mudou a feature, o arquivo dela muda junto.

- [acesso](docs/features/acesso.md): Entrar e Criar usuário
- [livros-e-membros](docs/features/livros-e-membros.md): Livros, papéis e convites
- [inicio](docs/features/inicio.md): Fluxo de caixa
- [evolucao](docs/features/evolucao.md): Receitas e despesas por mês
- [patrimonio](docs/features/patrimonio.md): Ativo, passivo e patrimônio líquido
- [extrato-e-lancamentos](docs/features/extrato-e-lancamentos.md): Partidas dobradas, estorno, mês fechado
- [parcelamentos](docs/features/parcelamentos.md): Compras parceladas
- [plano-de-contas](docs/features/plano-de-contas.md): Contas em árvore
- [orcamento](docs/features/orcamento.md): Previsto e realizado
- [projetos](docs/features/projetos.md): Projetos, grupos e itens
- [importacao](docs/features/importacao.md): Extratos e faturas, e onde o arquivo é lido
- [conflitos](docs/features/conflitos.md): Fila do que não foi aplicado
- [configuracao-e-avisos](docs/features/configuracao-e-avisos.md): Avisos
- [administracao](docs/features/administracao.md): Saúde do processo
- [modos](docs/features/modos.md): Standalone, server e client
- [desktop-sem-travar](docs/features/desktop-sem-travar.md): Filas do desktop
- [servidor-sob-carga](docs/features/servidor-sob-carga.md): Pool, prazos e testes de estresse

## `AGENTS.md` acompanham o código

- Regra do dono (21/12/2026): toda tarefa revisa o `AGENTS.md` de cada diretório onde editou (onde o diretório não tem um,
  o mais próximo acima) e o ajusta no mesmo PR: o que mudou, o que ficou falso, o que falta. Se a mudança altera o que um
  `AGENTS.md` de cima diz (este, `module/AGENTS.md`, o da camada), ele também é revisado.
- Escreva só o que o dono decidiu ou o que o código mostra; o que for deduzido do código, sem decisão dele, vai marcado como
  observado. Nada de regra inventada.

## O projeto Java só é consultado

- Regra do dono (21/12/2026): nada é feito no projeto Java (`bkaraujo/dracma`). Ele é fonte de consulta para o projeto Zig:
  lê-se o código, os testes e as migrações dele, mas nenhum arquivo, branch, PR ou banco dele é alterado. O que precisar
  mudar por causa do Java muda aqui.

## Zig puro

- Nenhuma biblioteca linkada além do libc (só no build nativo; `zig build cross` sai sem ele): o que o client precisar do sistema (depois `libandroid`) é carregado em execução com `std.DynLib`; hoje nada é carregado (observado): Wayland, X11 e D-Bus são falados direto no socket.
- O teclado não usa biblioteca do sistema (decisão do dono, 22/12/2026, para o binário musl estático): o mapa XKB, as teclas mortas e o Compose são lidos em Zig (`platform/xkb/`).
- Binário musl estático (pedido do dono, 22/12/2026): `zig build musl` (`build/AGENTS.md`). Nada nele pode depender de carregar biblioteca: no musl estático `std.DynLib` não abre nenhuma. O CI confere que o binário não pede loader, roda os testes no Void musl (x86_64) e abre a janela dele nos desktops.
- AppImage (pedido do dono, 22/12/2026): `zig build appimage` (`build/AGENTS.md`) empacota esse binário com o runtime oficial do projeto AppImage, fixado por versão e SHA-256 no `build.zig`; o squashfs é escrito em Zig (`build/tools/squashfs.zig`), sem `appimagetool` nem `mksquashfs`. O renderizador é só o da CPU. O CI abre a janela do AppImage com FUSE nos desktops e, extraído (`APPIMAGE_EXTRACT_AND_RUN`), no labwc do Arch (x86_64) e do Debian (aarch64).
- Docker (pedido do dono, 22/12/2026, imagem "em Zig"): `zig build docker` (`build/docker/AGENTS.md`) escreve as imagens do server e do desktop em Zig (`build/tools/oci.zig`), sem Dockerfile nem `docker build`: o binário musl sobre nada (sem shell nem libc), usuário 65532, carregadas com `docker load`. Nada é publicado em registro. O CI sobe o server no compose com o PostgreSQL e abre a janela do desktop pelo socket do host.
- Ponto de extensão = struct com vtable (`{ context, fn }`), como o `Channel` do logger e a `Factory` do `ObjectPool`.
- Sincronização com `std.Io.Mutex` / `std.Io.Condition` (recebe `io`), ou o `Lock` de `commons/logger/core.zig` (gira um pouco e dorme num futex) quando não há `io`.

## Concorrência (`commons/concurrency/`)

- Prioridade do dono: estabilidade, depois desempenho, por fim memória.
- Prefira atômicos otimistas a locks. Todo compare-and-swap é feito em `atomics.zig` (check `ban`): nos laços `atomics.swap`,
  para o teste forçar a corrida perdida com `atomics.forced_failures`; numa transição tentada uma vez, `atomics.swapStrong`; esperas com prazo usam `atomics.waitAtMost`.
- Nada cria thread própria: trabalho assíncrono vai para o `ThreadPool` compartilhado e o que espera IO ou tempo sai da thread
  e fica no `Reactor` (`park`), para o pool seguir aceitando tarefas. Exceção (decisão do dono, 24/12/2026): o desktop faz as chamadas que esperam em três filas próprias, cada uma um pool de uma thread (`ui/shell/AGENTS.md`). Tarefa repetida é `Periodic`; objeto reaproveitável
  (conexão, buffer) é `ObjectPool(T)`.
- Nunca estacionar nem esperar segurando lock. Toda espera tolera acordar espúrio: relê o valor e volta a esperar.
- Quem estaciona de novo dentro da própria tarefa segura uma referência (contador, como `holds` do `Periodic` e `live` do
  servidor HTTP) até parar de tocar `self`; `stop` espera o contador zerar. Sem isso a espera dispara, `stop` retorna e a
  tarefa ainda usa memória liberada.
- Pilha de thread com pelo menos `thread_pool.min_stack_kb`: builds com checagem guardam 256 KiB de pilha de sinal no TLS de
  cada thread, e o glibc recusa a thread cuja pilha não cabe o TLS.
- Erros com `!T`; alocação com `std.mem.Allocator` explícito.
- Cobertura de ramos em 100% (`coverage` do `build.conf`): toda mudança fecha com `zig build test` verde; o coverage é
  medido no CI (`-Dcoverage=true`) ou, localmente, por `zig build coverage-<projeto>`.

## Rede e banco

- HTTPS é dado por um proxy reverso externo; a aplicação só fala HTTP (servidor e cliente). Nada de TLS no `dracma`.
- O servidor ouve em `dracma.server.http.address` (`127.0.0.1` por padrão); a imagem Docker usa `0.0.0.0`, para a porta publicada chegar a ele.
- O pool de conexões e o seu teste de stress são de absoluta importância (palavras do dono): mudança no pool
  (`commons/persistence/pooling/`, `commons/concurrency/object_pool.zig`), no backend do servidor ou no isolamento entre
  usuários passa pelo teste de stress de `module/dracma/src/test/database.zig` (`zig build test-database`, job `database` do CI).
- A conexão é tomada por transação, de um pool compartilhado, para servir muitos usuários com poucas conexões. No modo
  `server` o banco não sabe quem pede: o filtro HTTP e o caso de uso garantem que um usuário só toca o que é seu
  (`module/dracma/src/main/infrastructure/http/server/AGENTS.md`).

## Imports

O `zig build` aplica as duas regras abaixo sozinho, antes dos checks e da compilação (`build/module/organize_imports.zig`,
`build/AGENTS.md`): não organize imports à mão, rode `zig build` (ou só `zig build imports`) e commite o que ele reescreveu.
No CI (`-Dimports=check`) ele não reescreve: falha se algum arquivo não estiver organizado.

### Ordem (a do CLion, como no commit "Organização imports")

- Os imports que abrem o arquivo formam dois grupos separados por uma linha em branco, e uma linha em branco os separa do resto:
  1. `std`, `builtin` e, por nome, os apelidos tirados deles (`const Allocator = std.mem.Allocator;`);
  2. os imports do projeto em ordem alfabética do caminho (`app/book.zig` antes de `domain/date.zig`), cada um seguido dos
     seus apelidos por nome (`const Book = books.Book;`). Com o mesmo caminho, o import puro vem antes do que tem campo
     (`@import("x.zig").X`).
- O comentário acima de um import anda com ele. `pub` reexporta e fica no grupo, na sua ordem.
- Só os imports que abrem o arquivo entram; os declarados depois de outra declaração ficam onde estão.

### `@import` no menor escopo

- Um `@import` do projeto usado só dentro de uma função (ou de um bloco `test`) é declarado dentro dela, com os seus
  apelidos, na linha antes do comando que o usa primeiro (antes dos comentários desse comando), separado do comando
  anterior por uma linha em branco (como em `infrastructure/http/server/run.zig`). Função aninhada: vai para a mais interna.
- Fica no topo do arquivo quando:
  - é `std` ou `builtin`;
  - é `pub` (reexporta algo) ou tem apelido `pub`;
  - é usado em mais de uma função ou teste, num tipo, campo ou outra declaração do topo, ou na assinatura de uma função
    (parâmetro ou retorno);
  - levá-lo para dentro faria a função passar do `function_length`, uma linha passar do `line_length` ou o arquivo passar
    do `file_length` do `build.conf` (não subir o limite por isso);
  - tem comentário `///`, ou a função abre e fecha o corpo na mesma linha.
- Na dúvida fica: o mesmo nome em qualquer outro lugar (outra função, parâmetro, variável) conta como uso.
- O organizador não sobe para o topo um import que está dentro de uma função: se passar a ser usado em outra, suba à mão.
- Não muda desempenho: o `@import` é resolvido na compilação. Medido no `dracma`: em ReleaseFast, as mesmas 7.928 funções com
  os mesmos tamanhos; em Debug, `.text` idêntico byte a byte. Só a informação de depuração muda (números de linha).
- O check `imports` conta só os `@import` do topo (tipos de campo e assinaturas incluídos), nunca os de dentro do corpo de uma função ou de um bloco `test` (pedido do dono, 28/12/2026).

## Logging

- Todo arquivo que loga declara no topo `const module_name: []const u8 = "<escopo>";` e passa `module_name` como escopo de
  toda chamada, nunca o texto literal.
- Escopo: o diretório do arquivo a partir de `src/main`, com pontos. Em `commons`, sem prefixo
  (`concurrency/object_pool.zig` → `concurrency`); em `dracma`, o mesmo diretório com o nome do projeto na frente
  (`infrastructure/persistence/journal.zig` → `dracma.infrastructure.persistence`; `infrastructure/http/server/run.zig` →
  `dracma.infrastructure.http.server`; `infrastructure/config/config.zig` → `dracma.infrastructure.config`); arquivo na raiz de `src/main` usa só o nome do projeto (`dracma`).
  Assim `DRACMA_LOG_LEVEL_DRACMA=trace` liga o dracma inteiro.
- Recurso de vida longa (conexão, pool, servidor, roteador, catálogo, livro, diário, janela, cache de glifos) loga o próprio
  ciclo de vida na primeira linha de `init`/`open`/`start`/`load` e de `deinit`/`close`/`stop`. Mensagem curta, em inglês,
  minúscula: `"<coisa> <verbo em -ing>"`, com números entre parênteses quando ajudam (`"pool initializing"`,
  `"journal creating (generation {d})"`, `"server starting on port {d}"`).
- Níveis:
  - `verbose`: passo de protocolo de baixo nível (abrir, autenticar, encerrar uma conexão do driver) e os parâmetros de cada instrução SQL, em linha própria;
  - `trace`: ciclo de vida de componente e decisões internas (o pool reusou ou abriu conexão, um worker começou) e cada instrução SQL, sem os parâmetros, e o tempo dela;
  - `debug`: marcos do processo (janela criada, conectado ao compositor), a criação do pool de conexões, do servidor HTTP e das
    sessões (`"pool {s} initializing"`), e o fechamento de recurso compartilhado (pool,
    servidor, reator, pool de threads), com o que ele ainda tinha (`"pool {s} closing ({d} idle, {d} lent)"`);
  - `info`: o que se quer ver por padrão (servidor ouvindo na porta);
  - `warn` e `error`: anomalia, com o nome do erro (`{t}`).
- Nunca logar dado financeiro ou pessoal: valores, descrições, contas, nomes, conteúdo de arquivo importado, senha ou DSN.
  Pode: contagens, tamanhos, portas, gerações, nomes de erro.
  Exceção (pedido do dono, 28/12/2026): em `verbose`, os parâmetros das instruções SQL, que têm dado financeiro e pessoal; senha e hash
  continuam fora (`commons/persistence/driver/statement_log.zig`). Não ligar `verbose` em produção.
- Nada de log em caminho quente: por quadro (desenho, layout, rasterização, glifo), por tecla ou evento de ponteiro, por linha
  importada, por byte do protocolo. Cada chamada consulta o nível do escopo sob uma trava, mesmo com o nível desligado.
- `domain/` não loga: é puro; quem o chama loga.
- Só o `main` de `dracma` chama `logger.init`/`useEnvironment`/`deinit` e abre o arquivo de log. Nenhum modo (servidor,
  cliente, standalone, plataforma) fecha o logger: o `main` o fecha depois que o modo retorna, quando o desligamento
  (pool, reator, servidor) já foi logado.

## Interface: protótipo e condutores

- O protótipo aprovado ("Protótipo Dracma desktop") é a fonte da verdade da interface. Mudança pedida que altere o que ele mostra
  entra primeiro no protótipo (nova versão no mesmo link) e só depois no código.
- Os condutores arquiteturais da interface estão em `docs/LEIAUTE.md` e são testados em código para não mudarem sem querer:
  `module/dracma/src/test/infrastructure/ui/drivers_test.zig` (quadro da tela, tabelas e cartões na largura da janela, diálogos e formulários que
  guardam a linha do erro, recusas fora de formulário como aviso, avisos por cima de tudo, valores com 2 casas) e os testes `leiaute:` do
  `web.zig`.
- Abrir ou fechar um nível de uma lista nunca redimensiona a tela (`docs/LEIAUTE.md`, seção 4; pedido do dono, 28/12/2026):
  toda lista em níveis entra em `levels_layout_test.zig`.
- Erro nunca mexe no leiaute (`docs/LEIAUTE.md`, seção 2): em formulário, diálogo e painel, a linha do erro existe sempre, vazia
  até a recusa (`dialogs.said` no desktop, `App.saidLine()` na web); fora de formulário, a recusa é aviso (`Context.warn`,
  `Toast.show`); o aviso de servidor fora do ar ou banco em uso flutua no alto da janela.
- Testes de navegação (`module/dracma/src/test/infrastructure/ui/navigation_test.zig`: menu, ordem e nome das telas, ferramentas de cada tela,
  ações e diálogos) nunca são alterados depois do protótipo aprovado. Se a navegação tiver de mudar, muda o protótipo, ele é
  aprovado de novo, e só então o teste acompanha.
- Regras do dono: todo valor em dinheiro e todo percentual com 2 casas (49,50%); toda lista de escolha (dropdown) filtra ao vivo
  enquanto se digita; toda ação feita mostra um aviso (toast), com posição, tempo e quantidade configuráveis na tela Configuração.
- Tela burra (desktop e web): a validação e a regra de negócio ficam no caso de uso; a tela só mostra o que recebe e a recusa
  que volta. Os cálculos ficam no servidor: o cliente recebe pronto, para não haver diferença entre os dois lados.
- Web e nativa escrevem o mesmo (pedido do dono, 29/12/2026): `module/dracma/src/test/screens_match.zig` (`zig build test-web`,
  job `web` do CI) abre o mesmo livro do mesmo servidor na nativa (relatórios do servidor e do aparelho) e no navegador, e
  compara os textos de cada tela, com os diálogos de Nova conta, Novo projeto e Lançar. Compara o que está escrito, quantas
  vezes aparece; não a ordem, os tamanhos, as cores, os ícones nem o protótipo. Diferença nova falha, e a declarada em `known`
  que sumir também. Declarar uma diferença é decisão do dono. Tela, aba ou diálogo novo entra nesse teste (observado: nada o
  cobra sozinho).
- Client web (`module/dracma/src/web`): segue o mesmo protótipo. Os cálculos ficam no servidor; o navegador recebe pronto e só
  exibe (tela burra). Fala protobuf com o `wire.js` que o servidor escreve em compile time a partir de `http/wire`
  (`web_schema.zig`), nunca uma cópia à mão; sem API JSON (regra do dono). A navegação web é testada num navegador
  (`module/dracma/src/test/web.zig`, `zig build test-web`, job `web` do CI) com as mesmas tabelas do `navigation_test.zig`, e
  também não muda depois do protótipo aprovado. O `AGENTS.md` do cliente web é a seção "Cliente web" de
  `module/dracma/src/main/infrastructure/http/server/AGENTS.md`: `src/web` não tem um, porque tudo lá é embutido e servido.

## Alocação de memória

GPA (o `gpa` do `main`) para o que tem vida própria e é liberado item a item; arena para o que nasce e morre junto.

| Caso | Alocador |
|---|---|
| Pool de conexão | GPA: conexões abrem e fecham em momentos diferentes |
| Logger | GPA: níveis por escopo e o cache deles duram o processo (`logger.init(gpa)`) |
| Mensageria | GPA para a fila e as mensagens pendentes; arena por mensagem para processá-la (abre, processa, fecha) |
| Requisição HTTP | arena por requisição |
| Sessão do usuário | arena por sessão; o que muda muito é reconstruído em arena nova |

- Cada requisição HTTP abre a sua arena na entrada (`Server.answer`, `commons/protocol/http/server.zig`) e a fecha depois de
  escrita a resposta. Tudo o que acontece na requisição (parse, filtros, handler, casos de uso, resposta) aloca nessa arena;
  quem está no caminho não cria outra nem usa o allocator padrão para o que é temporário. Exceção: um laço cujo gasto cresce
  com o que o cliente manda usa uma arena filha, limpa a cada volta (`replication_use_case.change`).
- Usuário logado (a partir da Fase 7): cada sessão tem a sua arena, para o que persiste entre requisições daquele usuário.
  Nasce no login e é liberada no logout ou na expiração, depois que as requisições em andamento terminam. A requisição continua
  com a arena própria.
  - Dado da requisição que vai para a sessão é copiado para a arena da sessão; a sessão nunca guarda ponteiro para a arena da
    requisição.
  - Requisições do mesmo usuário correm em paralelo: ler e alterar os dados da sessão sob a trava dela, e copiar para a arena
    da requisição o que a resposta usa.
  - Arena não devolve o que é trocado ou apagado: dados de sessão que mudam muito são reconstruídos numa arena nova (e a antiga
    liberada), ou a memória cresce enquanto a sessão durar.
- O que não é de um usuário e dura mais que a requisição (catálogo de mensagens, rotas, pool de conexões, cache global) fica
  no allocator padrão (o `gpa` do `main`), nunca numa arena. Dado que vai para um cache global é copiado para o `gpa`.
- O nome diz o tempo de vida: `arena` ou `scratch` para arena, `gpa` para o allocator padrão (o check `errdefer` confia nisso).

## Commit e push

- Pedidos de commit/push são delegados ao subagente `git-commit` (Haiku): informar quais mudanças entram, se faz push e para qual branch/remote.
- Se houver outro trabalho no pedido, delegar só depois de concluí-lo e conferi-lo.

## Antes de começar qualquer mudança de código

O snapshot de `git status` do início da sessão fica velho: o usuário (IDE) ou outra sessão pode editar arquivos no meio da conversa.
Antes de criar branch ou editar o primeiro arquivo, sempre:

1. Rodar `git status --short` agora (não confiar no snapshot) e `git stash list`.
2. Se houver alteração que não é sua (modificada, staged ou nova): **parar e perguntar** ao usuário antes de qualquer edição — não
   criar branch por cima, não misturar com o trabalho novo. Sugerir: commit/stash do usuário, ou `git worktree` separado.
3. Só começar com a árvore limpa (ou com a decisão explícita do usuário) e com o build compilando no ponto de partida
   (`zig build`).
4. Antes de rodar testes ou commitar, rodar `git status --short` de novo e conferir que só há arquivos seus.
5. Sugira trabalhar em worktree separado, criado com o script (nunca com `git worktree add` direto):
   `build/worktree/setup.sh <branch>`. Ele cria, a partir do `master`, a branch, o worktree `build/worktree/<branch>` e o
   banco `worktree_<branch>`, cópia do `dracma`. O nome não aceita `/` (só `a-z`, `0-9`, `-`, `_`; até 54 caracteres).

## Encerrar um worktree

Somente após o merge na `master`, e a pedido do usuário: `build/worktree/teardown.sh <branch>`, a partir do checkout principal.
Remove worktree, banco e branch; recusa se a branch não estiver na `master` local (vale o merge por squash; atualize a `master`
antes) ou houver alteração não commitada. Não contorne a
recusa nem remova manualmente.