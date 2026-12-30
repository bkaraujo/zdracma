# Modos: standalone, server e client

Um binário só.

- `standalone`: interface nativa direto no PostgreSQL, com trava de uso exclusivo do banco.
- `server`: API em Protocol Buffers sob `/api/v1` e o cliente web. Só HTTP; o HTTPS é do proxy reverso.
- `client`: interface nativa sobre a API do servidor (HTTP/2, com volta para 1.1). Sem `dracma.client.api`, usa o livro do aparelho.

No `client`, o que as telas mostram do livro vem calculado do servidor (Início, Evolução, Patrimônio, Orçamento, Extrato, Parcelamentos, Plano de contas e Projetos). O livro recebido serve ao que grava (lançamentos, Importação, Conflitos) e às listas dos formulários.

A interface nativa no Linux grava ao iniciar o seu `.desktop` e o ícone em `~/.local/share` (menos com `DRACMA_CONFIG`), para a barra de tarefas mostrar o ícone.

Log no diretório de trabalho: `dracma-standalone.log`, ou `dracma-<server|client>-YYYYmmdd-HHMMSS.log` com o início do processo. `DRACMA_LOG_FILE` troca o arquivo.

## Código

- `module/dracma/src/main/infrastructure/ui/platform/linux/launcher.zig`
- `module/dracma/src/main/main.zig`
- `module/dracma/src/main/standalone.zig`
- `module/dracma/src/main/client_mode.zig`
- `module/dracma/src/main/infrastructure/http/server/run.zig`
- `module/dracma/src/main/infrastructure/persistence/`
