# Module

Dois módulos: `commons` (biblioteca) e `dracma` (o único binário).

## dracma

Escolhe o modo `server`, `client` ou `standalone` (`src/main/main.zig`). O código vive em `src/main/` em três camadas (arquitetura hexagonal):

| Diretório | Papel | Importa |
|---|---|---|
| `domain/` | o negócio em Zig puro, por bounded context (`shared`, `ledger`, `budget`, `projects`, `reporting`, `importing`, `replication`, `preferences`) | `commons` |
| `application/` | casos de uso (`usecases/`) e portas de saída (`ports/`) | `domain`, `commons` |
| `infrastructure/` | adaptadores: `ui/` (GUI), `http/server/`, `persistence/`, `importing/` (leitores de arquivo), `config/` | `application`, `domain`, `commons` |

Testes em `src/test/`, espelhando `src/main/`. Mensagens (`.properties`) em `src/resources/`. Cada camada tem o seu `AGENTS.md`.

### Modos de operação

- `server`: expõe a API HTTP; não tem interface.
- `client`: consome uma API HTTP externa (alvo; hoje roda a interface sobre o livro local, sem HTTP: `infrastructure/http/client/` ainda não existe).
- `standalone`: invoca direto as funções-alvo da API, sem iniciar o serviço HTTP (sem socket, sem serialização de rede).

A tela só enxerga a facade; quem monta a aplicação escolhe a implementação (local ou HTTP).

## commons

Commons traz em si um conjunto de utilitário padrão para construção do `dracma`. Não conhece `dracma`.
