# Orientações

Ao responder uma pergunta evite explicações longas. Seja conciso e sucinto.

## Servidores MCP

Todos os comandos referentes a edição de código-fonte, e scripts `build/worktree` devem ser executado pelo MCP da IDE

## Zig puro

- Nenhuma biblioteca linkada: o que o client precisa do sistema (`libxkbcommon`, depois Vulkan e `libandroid`) é carregado em execução com `std.DynLib`; o Wayland é falado direto no socket.
- Ponto de extensão = struct com vtable (`{ context, fn }`), como o `Channel` do logger e o `Driver` do pool.
- Sincronização com `std.Io.Mutex` / `std.Io.Condition` (recebe `io`), ou `pthread` do libc quando não há `io` (logger).
- Erros com `!T`; alocação com `std.mem.Allocator` explícito.
- Cobertura de ramos em 100% (`coverage` do `build.conf`): toda mudança fecha com `zig build test` verde.

## Interface: protótipo e condutores

- O protótipo aprovado ("Protótipo Dracma desktop") é a fonte da verdade da interface. Mudança pedida que altere o que ele mostra
  entra primeiro no protótipo (nova versão no mesmo link) e só depois no código.
- Os condutores arquiteturais da interface são testados em código para não mudarem sem querer:
  `module/client/src/test/drivers_test.zig` (quadro da tela, tabelas e cartões na largura da janela, diálogos que guardam a linha
  do erro, avisos por cima de tudo, valores com 2 casas).
- Testes de navegação (`module/client/src/test/navigation_test.zig`: menu, ordem e nome das telas, ferramentas de cada tela,
  ações e diálogos) nunca são alterados depois do protótipo aprovado. Se a navegação tiver de mudar, muda o protótipo, ele é
  aprovado de novo, e só então o teste acompanha.
- Regras do dono: todo valor em dinheiro e todo percentual com 2 casas (49,50%); toda lista de escolha (dropdown) filtra ao vivo
  enquanto se digita; toda ação feita mostra um aviso (toast), com posição, tempo e quantidade configuráveis na tela Configuração.

## Alocação de memória

GPA (o `gpa` do `main`) para o que tem vida própria e é liberado item a item; arena para o que nasce e morre junto.

| Caso | Alocador |
|---|---|
| Pool de conexão | GPA: conexões abrem e fecham em momentos diferentes |
| Logger | GPA: canais e cache de níveis duram o processo (hoje o cache usa `std.heap.c_allocator`: trocar) |
| Mensageria | GPA para a fila e as mensagens pendentes; arena por mensagem para processá-la (abre, processa, fecha) |
| Requisição HTTP | arena por requisição |
| Sessão do usuário | arena por sessão; o que muda muito é reconstruído em arena nova |

- Cada requisição HTTP abre a sua arena na entrada (`Server.connection`, `commons/protocol/http/server.zig`) e a fecha depois de
  escrita a resposta. Tudo o que acontece na requisição (parse, filtros, handler, casos de uso, resposta) aloca nessa arena;
  quem está no caminho não cria outra nem usa o allocator padrão para o que é temporário.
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
   (`mvn -q -o compile`).
4. Antes de rodar testes ou commitar, rodar `git status --short` de novo e conferir que só há arquivos seus.
5. Sugira trabalhar em worktree separado, criado com o script (nunca com `git worktree add` direto):
   `build/worktree/setup.sh <branch>`. Ele cria, a partir do `master`, a branch, o worktree `build/worktree/<branch>` e o
   schema `<branch>`. O nome não aceita `/` (só `a-z`, `0-9`, `-`, `_`).

## Encerrar um worktree

Somente após o merge na `master`, e a pedido do usuário: `build/worktree/teardown.sh <branch>`, a partir do checkout principal.
Remove worktree, schema e branch; recusa se a branch não estiver na `master` ou houver alteração não commitada. Não contorne a
recusa nem remova manualmente.