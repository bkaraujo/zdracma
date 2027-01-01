# Arquitetura

Como o `zdracma` é construído hoje. Este documento e [`PADROES.md`](PADROES.md) regem o código (ver o `AGENTS.md` da raiz).
O detalhe de cada diretório fica no `AGENTS.md` dele; o comportamento de cada tela, em [`features/`](features/).

## Visão geral

- Zig 0.17.1, só `std`; nenhum pacote. Única exceção: jQuery no cliente web.
- Um binário, `dracma`, com três modos (`dracma.mode` ou argumento; [features/modos](features/modos.md)).
- Dois módulos em `module/`: `commons` (biblioteca, não conhece `dracma`) e `dracma` (o executável).

| Modo | Interface | Onde roda o caso de uso | Dados | Raiz de composição |
|---|---|---|---|---|
| `standalone` | nativa | no próprio processo | PostgreSQL, trava exclusiva | `standalone.zig` |
| `server` | cliente web | no servidor | PostgreSQL, trava compartilhada | `infrastructure/http/server/run.zig` |
| `client` | nativa | no servidor (com `dracma.client.api`) | os do servidor; sem `api`, o livro do aparelho | `client_mode.zig` |

## Camadas (hexagonal)

```
infrastructure  →  application  →  domain  →  commons
(adaptadores)      (casos de uso     (negócio     (utilitários)
                    e portas)         puro)
```

```
UI → Facade → UseCase → regra de domínio → evento
```

| Camada | Conteúdo | Não importa |
|---|---|---|
| `domain/` | contextos `shared`, `ledger`, `budget`, `projects`, `reporting`, `importing`, `replication`, `preferences`; `<contexto>.zig` é a API pública, `<contexto>/` é privada | `application`, `infrastructure`, web, protocolo, persistência |
| `application/` | casos de uso e portas por contexto: `access`, `admin`, `preferences`, `ledger`, `replication`, `entries`, `records`, `reporting`, `budget`, `importing`, `screens`; `<contexto>.zig` é a API pública, `<contexto>/` é privada | `infrastructure`, web, protocolo, persistência |
| `infrastructure/` | `ui`, `http/server`, `http/client`, `http/wire`, `persistence`, `importing`, `health`; `<parte>.zig` é a API pública, `<parte>/` é privada, e dentro de `ui/` também `gfx`, `platform`, `toolkit`, `widgets`, `shell` e `screens` | ver abaixo |
| `config.zig` | o que se lê do `application.yaml`: runtime compartilhado, que toda camada pode importar | tudo do `dracma`, menos `domain/shared.zig` |

- Só as raízes de composição (`main.zig`, `standalone.zig`, `client_mode.zig`, `run.zig` do servidor) escolhem as implementações das portas.
- `http/server` e `ui` não se importam; `persistence` não importa `ui`.
- Na UI: `toolkit`/`widgets` não importam `platform` nem `gfx/cpu`; `gfx` e `platform` não importam as telas.
- Nas três camadas, um assunto com tipos que têm métodos é uma interface (`<assunto>.zig`) e a pasta dela: `types.zig`, só com os tipos, que apontam para
  os seus métodos, e as funções nos demais. Assunto pequeno fica num arquivo só.
- As fronteiras valem pelas linhas `layer`, `area` e `ban` do `build.conf`, conferidas em todo build, sem exceção por comentário.

## Domínio e dados

- Uma regra só decide (`fn(ledger, scratch, spec) !Outcome`); o caso de uso aplica.
- Toda mudança é um evento com a entidade inteira; o estado é a redução deles (`domain/replication`).
- Contextos sem ciclo: `shared` ← `ledger` ← `budget`, `projects`, `reporting` ← `importing` ← `replication` (`layer`). O `ledger` guarda também os
  orçamentos, os projetos e as regras de importação; os outros contextos só têm as regras sobre eles.
- Livro (`ledger`) é a raiz dos dados de um dono; partidas dobradas. Regras de negócio em `domain/AGENTS.md`.
- Banco próprio, esquemas `app` e `finance`, migrações só para a frente (`infrastructure/persistence/schema/`). O `public` do Java não muda.
- Livro do aparelho: diário só de acréscimo com retrato (`infrastructure/persistence/`).

## Servidor

- HTTP/2 com volta para 1.1, só HTTP; o HTTPS é do proxy reverso.
- API em Protocol Buffers sob `/api/v1`; mensagens em `http/wire/`, das quais sai o `wire.js` da web.
- Um `ThreadPool` compartilhado; quem espera IO estaciona no `Reactor` (fibras), liberando a thread.
- Conexão de banco por transação (`repeatable read`), de um pool do dono do banco. Gravação concorrente é barrada por versão do livro (`409`).
- Isolamento entre usuários no app: filtro HTTP, caso de uso e o usuário em todo SQL. No `standalone`, o isolamento é o RLS do PostgreSQL.
Cálculos no servidor; o navegador só exibe, e o desktop no `client` também: o que as telas mostram do livro (Início, Evolução,
  Patrimônio, Orçamento, Extrato, a gaveta do lançamento, Parcelamentos, Plano de contas e Projetos) vem pela porta
  `application/screens/facade.zig`. O livro recebido (`GET .../state`) serve ao que grava e às listas dos formulários.
- O `standalone` implementa a mesma porta (`local_report_facade.zig`): cada tela lê do banco só a parte dela, como as rotas do servidor.
- Gravar não relê: o cliente diz no cabeçalho `x-dracma-views` o que tem na tela (até 4 caminhos sob o livro), e a resposta da
  gravação traz cada um recalculado sobre o livro que já está em memória (`http/server/kept_views.zig`). O que não vier é
  pedido como ao abrir a tela.

## Interface nativa

- Desenho próprio: telas → `toolkit`/`widgets` → lista de primitivas → `gfx` → `platform`. Só CPU, sem Vulkan.
- Linux: Wayland direto no socket, X11 de reserva, teclado lido em Zig. Windows e Android compilam, mas sem janela.
- Chamadas que esperam saem da thread da janela por três filas de uma thread (`ui/shell/AGENTS.md`).

## Commons

`concurrency`, `protocol/http` e `http2`, `web` (rotas), `persistence` (driver PostgreSQL, pool, repositório), `protobuf`,
`logger`, `i18n`, `lang`, `serializer`, `pdf`, `cripto`, `process`, `time`, `text`, `money`. Cada um com o seu `AGENTS.md` ou a linha em `module/commons/AGENTS.md`.

## Logging

Regra única de como e onde criar mensagem de log (pedido do dono, 29/12/2026).

### Onde: quem é dono do fato loga, uma vez só

| O que aconteceu | Quem loga | Exemplo |
|---|---|---|
| Fato de negócio (entrou, criou, removeu) | o caso de uso, em `application/`, por onde toda interface passa | `AccessUseCase.signIn` |
| Recurso aberto ou fechado | o próprio recurso, em `init`/`open`/`start` e `deinit`/`close`/`stop` | `persistence/provider/postgresql/driver.zig`, `object_pool.zig`, `journal.zig` |
| Tela aberta | a casca de cada interface, porque trocar de tela não passa por caso de uso | `Application.sayOpen` (nativa), `render` do `app.js` (web, no console do navegador) |
| Requisição HTTP | o filtro do servidor, nunca cada rota | `request_logger.zig` |
| Instrução SQL | o driver, nunca quem consulta | `statement_log.zig` |
| Falha | quem a trata e não a devolve; quem repassa o erro (`try`) não loga. Quem o troca por outro mais genérico loga antes o detalhe que se perde (SQLSTATE, linha do arquivo, número da migração) | `answers.unavailable`; `settled` dos diretórios de acesso |
| Modo e configuração escolhidos | a raiz de composição | `standalone.zig`, `client_mode.zig`, `run.zig` |

- `domain/` não loga: é puro; quem o chama loga.
- Rota, fachada e adaptador de persistência não logam fato de negócio: a mensagem se repetiria, ou faltaria, conforme a interface.
- A mesma ação com outro sentido é outra função do caso de uso: `authenticate` confere a senha sem logar, `signIn` confere e loga.
- Só o `main` do `dracma` abre e fecha o logger e o arquivo; nenhum modo o fecha, para o desligamento ainda ser logado.

### Nível: quem precisa ler

| Nível | Uso | Exemplo |
|---|---|---|
| `error` | o processo ou o modo não segue, ou falha inesperada que pede ação (resposta 500, gravação incerta) | `database in use by a standalone dracma` |
| `warn` | anomalia, e o programa segue | `connections cannot be opened: {t}` |
| `info` | o que se quer ver por padrão: servidor no ar, modo escolhido, fato de negócio, fim de uma anomalia avisada em `warn` | `listening on {s} port {d}` |
| `debug` | recurso aberto e fechado (sessão inclusive), tela aberta, URL pedida, o detalhe de uma falha que outro relata, saída do usuário (`signed out`) | `connection opened` |
| `trace` | início de cada etapa, decisão interna, SQL sem parâmetros | `journal opening` |
| `verbose` | passo de protocolo e parâmetros do SQL; nunca em produção | `conn authentication` |

### Como: a mensagem

- Escopo: `const module_name` no topo do arquivo, com o diretório dele em pontos (o build confere, regra `log_scope`); nunca o texto literal
  na chamada. Começa sempre pelo nome do módulo (`commons.concurrency.reactor`, `dracma.infrastructure.persistence`); arquivo na raiz de
  `src/main`, só `dracma` ou, em `commons`, o nome dele (`commons.uuid`). Assim `DRACMA_LOG_LEVEL_COMMONS=trace` liga a biblioteca
  inteira, e `DRACMA_LOG_LEVEL_DRACMA=trace`, o dracma.
- Curta, em inglês, minúscula, `"<coisa> <verbo>"`, com números entre parênteses: `"pool {s} opened (up to {d})"`.
- O verbo diz o momento: em `-ing` antes de fazer (`trace`), no particípio depois de dar certo (`debug`). O que falhou não aparece como
  aberto. Exceção: pool, servidor, sessões, reator e pool de threads logam em `debug` também o `-ing` do fechamento, com o que ainda
  tinham (`"pool {s} closing ({d} idle, {d} lent)"`); pool, servidor e sessões, o da criação.
- Erro entra pelo nome (`{t}`). Duração, por `time.clock.Stopwatch` (`watch.trace`, `watch.debug`), que só mede em build de depuração.
- Nunca dado financeiro ou pessoal: valores, descrições, contas, nomes, conteúdo de arquivo importado, senha, hash ou DSN.
  Pode: contagens, tamanhos, portas, gerações, nomes de erro. Exceções, só do dono:
  - o CPF de quem entra, em `info`: `"usuário autenticado {s}"`, em português como ele pediu (29/12/2026);
  - os parâmetros do SQL, em `verbose`, menos senha e hash (28/12/2026).
- Nunca em caminho quente: por quadro, tecla, ponteiro, linha importada ou byte. Mesmo desligada, a chamada consulta o nível sob uma trava.
- Mensagem que é requisito tem teste, com o `MemoryChannel`: que sai, no nível certo e uma vez só.

## Build e entrega

`zig build` organiza imports, roda os checks (inclusive os de negócio, que leem os limites do domínio) e compila; `zig build test` cobre testes e cobertura. Alvos: `cross`, `musl`
(estático), `appimage`, `docker`, `test-database`, `test-web`. O CI (`.github/workflows/ci.yml`) roda em PR e no `master`.
Detalhe em `build/AGENTS.md`.
- O caso de uso loga quando a porta confirma. No servidor o `commit` vem depois: se ele falhar, a linha seguinte é o `warn` do `backend.zig`.
