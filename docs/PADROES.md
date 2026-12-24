# Padrões de programação

Regem todo o código, junto com [`ARQUITETURA.md`](ARQUITETURA.md). "Dono" marca regra decidida por ele; "check" é o que o
build ou o CI cobra. O detalhe está no lugar citado; aqui não se repete.

## Dependências e processo

- Só `std`, zero framework; o que for do sistema é carregado em execução (`std.DynLib`). Dono.
- O projeto Java (`bkaraujo/dracma`) só é consultado, nunca alterado. Dono.
- Toda tarefa revisa o `AGENTS.md` de onde editou; feature mudada, `features/<nome>.md` junto. Dono.
- Estado de Git conferido antes de mudar código (`AGENTS.md`, "Antes de começar").

## Limites (check: `build.conf`)

| Limite | Valor |
|---|---|
| Linha / arquivo | 150 caracteres / 2000 linhas |
| Função | 100 linhas de código, 5 parâmetros |
| Complexidade | ciclomática 20, cognitiva 20, aninhamento 10 |
| Arquivo / struct | 10 imports; 20 campos, 20 funções públicas |
| `errdefer` | 0 alocações sem ele |
| `.?` e `unreachable` | 0 por função, fora de testes |
| Cobertura de ramos | 100% |

Exceção só por comentário `// <chave>: N` no lugar (não existe para camadas nem imports relativos).

## Código

- **Imports:** caminho a partir da raiz do projeto, nunca relativo. O usado só numa função vai para dentro dela. O `zig build`
  organiza; não se organiza à mão. Dono; check (`AGENTS.md`, "Imports").
- **Logging:** `module_name` por arquivo como escopo; mensagem curta em inglês minúsculo; nunca dado financeiro ou pessoal;
  nada em caminho quente; `domain/` não loga. Dono (`AGENTS.md`, "Logging").
- **Alocação:** `Allocator` explícito; GPA para vida própria, arena para o que morre junto (`AGENTS.md`, "Alocação").
- **Erros:** `!T`; recusa de negócio é valor (chave de mensagem e parâmetros), nunca texto pronto no domínio.
- **Dinheiro:** `Money` em centavos, nunca `f64` nem inteiro solto.
- **Texto visível:** chave em `resources/pt_BR.properties` e `en_US.properties`; check (o build falha se faltar).
- **Extensão:** struct com vtable (`{ context, fn }`).

## Concorrência e banco

- Prioridade: estabilidade, desempenho, memória. Dono.
- Preferir atômicos otimistas a locks; compare-and-swap por `atomics.swap`. Dono (preferência por otimista).
- Nenhuma thread própria: `ThreadPool` compartilhado; espera de IO ou tempo vai para o `Reactor`. Exceção do dono: as filas do desktop.
- Nunca esperar ou estacionar segurando lock.
- Conexão por transação, pool pequeno para muitos usuários. Dono.
- Mudança no pool, no backend do servidor ou no isolamento passa pelo teste de stress (`zig build test-database`). Dono.
- No pool, explicar o racional antes de mexer no código. Dono.
- Migração que já rodou não muda; check (checksum).

## Protocolo

- Protocol Buffers de ponta a ponta, sem API JSON (o JSON de `commons/web` não é usado pela API). `wire.js` é gerado. Dono.
- A aplicação só fala HTTP; HTTPS é do proxy reverso. Dono.

## Interface

- O protótipo aprovado é a fonte da verdade: muda primeiro o protótipo, depois o código. Dono.
- Condutores de arquitetura de interface testados em código (`drivers_test.zig`, `web.zig`; [`LEIAUTE.md`](LEIAUTE.md)). Dono.
- Testes de navegação não mudam depois do protótipo aprovado. Dono.
- Tela burra: validação e regra no caso de uso. Cálculos no servidor. Dono.
- Dinheiro e percentual com 2 casas. Dono.
- Todo dropdown filtra ao vivo. Dono.
- Toda ação mostra toast, com posição, tempo e quantidade configuráveis. Dono.
- Mensagem de erro nunca muda o leiaute. Dono.

## Testes

- `module/<projeto>/src/test/`, um `<assunto>_test.zig` por unidade, reunidos em `all.zig`.
- O que precisa de servidor, sistema ou janela fica em função fina com `// coverage: off` e é testado à parte.
- Antes de fechar: `zig build test` verde.

## Pendências frente a estes padrões (24/12/2026)

- Compare-and-swap fora de `atomics.swap`: `concurrency/reactor.zig`, `logger/core.zig`, `persistence/schema/startup.zig`.
- `commons/i18n.zig` usa `std.log` em vez do logger do projeto.
- 11 arquivos logam com escopo diferente do diretório (telas em `ui/screens/`, `protocol/http/client.zig`, `client_mode.zig`, `standalone.zig`).

## O que o build não cobra

Conferido lendo `build.zig`, `build/rules` e o CI: pureza do domínio além da lista `layer`, camadas em diretório novo
(lista de proibições), escopo de log, `std.log`, `atomics.swap`, criação de thread, dinheiro em `f64`. Os comentários
`// <chave>: N` e `// coverage: off` passam sem aprovação.
