# Module

Dois módulos: `commons` (biblioteca) e `dracma` (o único binário).

## dracma

Escolhe o modo `server`, `client` ou `standalone` (`src/main/main.zig`). O código vive em `src/main/` em três camadas (arquitetura hexagonal):

| Diretório | Papel | Importa |
|---|---|---|
| `config.zig`, `config/` | o que se lê do `application.yaml`, aberto a todas as camadas; `config/` é privado | `commons`, `domain/shared.zig` |
| `domain/` | o negócio em Zig puro, por bounded context (`shared`, `ledger`, `budget`, `projects`, `reporting`, `importing`, `replication`, `preferences`); `<contexto>.zig` é a API pública e `<contexto>/`, privada | `commons` |
| `application/` | casos de uso e portas, por contexto (`access`, `admin`, `preferences`, `ledger`, `replication`, `entries`, `records`, `reporting`, `budget`, `importing`, `screens`); `<contexto>.zig` é a API pública e `<contexto>/`, privada | `domain`, `commons` |
| `infrastructure/` | adaptadores: `ui/` (GUI), `http/server/`, `http/client/`, `http/wire/` (mensagens protobuf), `persistence/`, `importing/` (leitores de arquivo), `health/` (saúde do processo); cada um com um arquivo público (`persistence.zig`, `http/server.zig`, `ui.zig`, ...) e a pasta privada | `application`, `domain`, `commons` |

Testes em `src/test/`, espelhando `src/main/`. Mensagens (`.properties`) em `src/resources/`. O cliente web (HTML5/jQuery, protobuf) em `src/web/`, embutido no binário do `server`; o `AGENTS.md` dele é a seção "Cliente web" de `src/main/infrastructure/http/server/AGENTS.md` (todo arquivo de `src/web` é servido). Cada camada tem o seu `AGENTS.md`.

### Modos de operação

- `server`: expõe a API HTTP em protobuf (HTTP/2 com fallback para 1.1, só HTTP: o HTTPS é do proxy reverso) e entrega o cliente web; não tem interface nativa (`infrastructure/http/server/run.zig`).
- `client`: a interface nativa sobre o servidor de `dracma.client.api`, pelos adaptadores de `infrastructure/http/client/` (`client_mode.zig`); sem `api`, segue com o livro do dispositivo.
- `standalone`: invoca direto os casos de uso, sem iniciar o serviço HTTP (sem socket, sem serialização de rede), sobre o banco próprio com a trava exclusiva (`standalone.zig`).

A tela só enxerga a facade e as portas; quem monta a aplicação escolhe a implementação (local ou HTTP).

## commons

Commons traz em si um conjunto de utilitário padrão para construção do `dracma`. Não conhece `dracma`.
