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
| `domain/` | contextos `shared`, `ledger`, `budget`, `projects`, `reporting`, `importing`, `replication`, `preferences`, `access`, `admin` | `application`, `infrastructure`, web, protocolo, persistência |
| `application/` | `usecases/` e `ports/` | `infrastructure`, web, protocolo, persistência |
| `infrastructure/` | `ui/`, `http/server/`, `http/client/`, `http/wire/`, `persistence/`, `importing/`, `health/`, `config/` | ver abaixo |

- Só as raízes de composição (`main.zig`, `standalone.zig`, `client_mode.zig`, `run.zig` do servidor) escolhem as implementações das portas.
- `http/server` e `ui` não se importam; `persistence` não importa `ui`.
- Na UI: `toolkit`/`widgets` não importam `platform` nem `gfx/cpu`; `gfx` e `platform` não importam as telas.
- As fronteiras valem pelas linhas `layer` do `build.conf`, conferidas em todo build, sem exceção por comentário.

## Domínio e dados

- Uma regra só decide (`fn(ledger, scratch, spec) !Outcome`); o caso de uso aplica.
- Toda mudança é um evento com a entidade inteira; o estado é a redução deles (`domain/replication`).
- Livro (`ledger`) é a raiz dos dados de um dono; partidas dobradas. Regras de negócio em `domain/AGENTS.md`.
- Banco próprio, esquemas `app` e `finance`, migrações só para a frente (`infrastructure/persistence/schema/`). O `public` do Java não muda.
- Livro do aparelho: diário só de acréscimo com retrato (`infrastructure/persistence/`).

## Servidor

- HTTP/2 com volta para 1.1, só HTTP; o HTTPS é do proxy reverso.
- API em Protocol Buffers sob `/api/v1`; mensagens em `http/wire/`, das quais sai o `wire.js` da web.
- Um `ThreadPool` compartilhado; quem espera IO estaciona no `Reactor` (fibras), liberando a thread.
- Conexão de banco por transação (`repeatable read`), de um pool do dono do banco. Gravação concorrente é barrada por versão do livro (`409`).
- Isolamento entre usuários no app: filtro HTTP, caso de uso e o usuário em todo SQL. No `standalone`, o isolamento é o RLS do PostgreSQL.
- Cálculos no servidor; o navegador só exibe.

## Interface nativa

- Desenho próprio: telas → `toolkit`/`widgets` → lista de primitivas → `gfx` → `platform`. Hoje só na CPU.
- Linux: Wayland direto no socket, X11 de reserva, teclado lido em Zig. Windows e Android compilam, mas sem janela.
- Chamadas que esperam saem da thread da janela por três filas de uma thread (`ui/shell/AGENTS.md`).

## Commons

`concurrency`, `protocol/http` e `http2`, `web` (rotas), `persistence` (driver PostgreSQL, pool, repositório), `protobuf`,
`logger`, `i18n`, `lang`, `serializer`, `pdf`, `cripto`, `process`. Cada um com o seu `AGENTS.md` ou a linha em `module/commons/AGENTS.md`.

## Build e entrega

`zig build` organiza imports, roda os checks e compila; `zig build test` cobre testes e cobertura. Alvos: `cross`, `musl`
(estático), `appimage`, `docker`, `test-database`, `test-web`. O CI (`.github/workflows/ci.yml`) roda em PR e no `master`.
Detalhe em `build/AGENTS.md`.

## Divergências conhecidas (conferidas no código em 24/12/2026)

- **Cálculo no `client`:** o desktop recebe o livro inteiro (`GET .../state`) e calcula Início, Evolução, Patrimônio e
  Orçamento no próprio aparelho, com o mesmo `domain`. A regra "os cálculos ficam no servidor" hoje vale só para a web.
- **Vulkan:** `ui/AGENTS.md` registra a decisão por Vulkan com CPU de reserva; `PLANO.md` diz "Sem Vulkan". Só há CPU.
- **`PLANO.md`:** a "Estrutura alvo" (`module/domain`, `server`, `client`) é antiga; vale a deste documento.
- **Código sem uso:** `postgres_chart_repository` e `postgres_transaction_repository` (sobre o `public` do Java) não são montados por nenhuma raiz.
- **Domínio com E/S:** `domain/shared/messages.zig` lê os arquivos de mensagem do disco.
- **Adaptador dependendo de adaptador:** `http/client` importa as facades de `ui/screens/facade/`, que são portas morando na UI.
