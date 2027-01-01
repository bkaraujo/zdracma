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
- **Logging:** `module_name` por arquivo como escopo; quem é dono do fato loga, uma vez só (fato de negócio, no caso de uso).
  Dono (`ARQUITETURA.md`, "Logging").
- **Alocação:** `Allocator` explícito; GPA para vida própria, arena para o que morre junto (`AGENTS.md`, "Alocação").
- **`const`:** variável que não sofre mutação é `const`, também nos testes e no build; sem exceção. Dono; check (`of_mutability`).
- **Erros:** `!T`; recusa de negócio é valor (chave de mensagem e parâmetros), nunca texto pronto no domínio.
- **Dinheiro:** `Money` em centavos, nunca `f64` nem inteiro solto.
- **Texto visível e mensagem de erro:** chave em `resources/pt_BR.properties` e `en_US.properties`, lida por `messages.text`/`messages.fill`
  (`domain/shared/messages.zig`) no Zig e `App.t` na web; nunca escrito no código. Dono; check (o build falha se a chave faltar, não se houver
  texto fixo). As telas e a web mostram o `pt_BR` do binário.
- **Extensão:** struct com vtable (`{ context, fn }`).
- **Arquivos de um assunto:** `<assunto>.zig` é a interface; em `<assunto>/`, `types.zig` só tem tipos, que apontam para os seus métodos, e os
  outros só têm funções. Até umas 60 linhas, tudo num arquivo só. Quem é de fora da parte importa só o arquivo público dela. Dono; check (`layer`), menos a
  separação entre tipos e funções.

## Concorrência e banco

- Prioridade: estabilidade, desempenho, memória. Dono.
- Preferir atômicos otimistas a locks; compare-and-swap só em `concurrency/atomics.zig`: `swap` nos laços, `swapStrong` numa
  transição tentada uma vez. Dono (preferência por otimista); check.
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
- Web e nativa escrevem os mesmos textos em cada tela (`screens_match.zig`, job `web` do CI). Dono.
- Testes de navegação não mudam depois do protótipo aprovado. Dono.
- Tela burra: validação e regra no caso de uso. Cálculos no servidor. Dono.
- Dinheiro e percentual com 2 casas. Dono.
- Todo dropdown filtra ao vivo. Dono.
- Toda ação mostra toast, com posição, tempo e quantidade configuráveis. Dono.
- Mensagem de erro nunca muda o leiaute. Dono.

## Testes

- `module/<projeto>/src/test/`, um `<assunto>_test.zig` por unidade, reunidos em `all.zig`.
- O que precisa de servidor, sistema ou janela fica em função fina com `// coverage: off` e é testado à parte.
- Antes de fechar: `zig build test` verde; o coverage é cobrado no CI (`zig build coverage-<projeto>` mede localmente).

## O que o build barra (grupo `of_standards` e `layer`, testado em 25/12/2026)

Chaves em `build.conf`; detalhe em `build/AGENTS.md`. Nenhuma tem exceção por comentário.

| Desvio | Chave |
|---|---|
| Domínio que loga, usa threads, processo, `lang` ou o sistema; `f32`/`f64` no domínio | `layer`, `ban` |
| `std.log`, `std.debug.print`, `Thread.spawn`, compare-and-swap direto, `std.json`, `lang/json` | `ban`, `layer` |
| Escopo de log diferente do diretório | regra `log_scope` (`log_forward`) |
| Arquivo de `dracma` fora das áreas conhecidas | `area` |
| Comentário de exceção além do que há hoje | `exceptions` (por projeto) |

## Regras de negócio que o build lê (grupo `of_business`)

| Desvio | Como |
|---|---|
| Limite declarado fora do domínio, sem literal, repetido, ou que nenhuma regra aplica | `limit_home` |
| `const` `min`, `max`, `*_min` ou `*_max` do domínio com número solto | `limit_home` |
| Tabela de [`LIMITES.md`](LIMITES.md) diferente do código | `limit_doc` |
| Tela que compara número digitado com limite próprio, ou que soma ou subtrai dinheiro | `screen`; exceção só contada em `screen_debt` (hoje nenhuma) |

- Limite de negócio novo: `pub const x = Limit.of(.{ .id = "...", .min = N, .max = N });` no domínio, a regra usa
  `x.holds`, `.under` ou `.over`, e a linha entra em `LIMITES.md`.
- `screen_debt` conta por arquivo o que já desvia: mais falha, menos também (baixe o número ao corrigir).

## O que o build não cobra

- `var` que podia ser `const` quando o tipo não é seguido pela regra (`build/AGENTS.md`, "`never_mutated`"), ou `pub` de container.
- Dado financeiro ou pessoal no texto do log, onde o cálculo é feito, `f64` para dinheiro fora do domínio.
- Tela burra além do acima: outra validação na tela, o JavaScript da web, somas em centavos inteiros.
- Isolamento por usuário (rota, caso de uso, SQL) e texto pronto no código.
- Limite que não é um número literal (`max_leg`, `max_wait_ms`) ou escrito direto num `if`, sem `const`.
- A contagem de `exceptions` é um teto: tirar uma exceção e pôr outra passa; baixe o número quando uma sair.
- `zig build` local reorganiza os imports em vez de falhar; quem barra é o CI (`-Dimports=check`).
- `test-database` e `test-web` só rodam com servidor (no CI). O `master` não é protegido: push direto não é barrado.
