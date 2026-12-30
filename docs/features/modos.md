# Modos: standalone, server e client

Um binário só.

- `standalone`: interface nativa direto no PostgreSQL, com trava de uso exclusivo do banco.
- `server`: API em Protocol Buffers sob `/api/v1` e o cliente web. Só HTTP; o HTTPS é do proxy reverso.
- `client`: interface nativa sobre a API do servidor (HTTP/2, com volta para 1.1). Sem `dracma.client.api`, usa o livro do aparelho.

No `client`, o que as telas mostram do livro vem calculado do servidor (Início, Evolução, Patrimônio, Orçamento, Extrato, Parcelamentos, Plano de contas e Projetos). O livro recebido serve ao que grava (lançamentos, Importação, Conflitos) e às listas dos formulários.

O `standalone` se comporta como o `client`, sem HTTP: ao abrir, cada tela lê do banco só a parte dela (os totais de `finance.account_month` e os lançamentos que lista), e o log diz quanto (`part read (N totals, M transactions)`, em `finance_reading.zig`, o mesmo do `server`). Depois de gravar nada é relido: a tela é recalculada sobre o livro em memória. Só o livro do aparelho (`client` sem `dracma.client.api`) é calculado todo da memória.

A interface nativa no Linux grava ao iniciar o seu `.desktop` e o ícone em `~/.local/share` (menos com `DRACMA_CONFIG`), para a barra de tarefas mostrar o ícone.

Log no diretório de trabalho: `dracma-standalone.log`, ou `dracma-<server|client>-YYYYmmdd-HHMMSS.log` com o início do processo. `DRACMA_LOG_FILE` troca o arquivo.

## Caminhos

Na ordem em que as funções rodam: cada passo é chamado pelo anterior, pela mesma função que chamou o anterior ou por uma fila. O build confere que cada `arquivo:função` existe (regra `code_paths`), não a ordem.

- **Escolher o modo:** `main/main.zig:main` → `main/main.zig:choose` → um dos três abaixo
- **`client`:** `client_mode.zig:run` → `ui/run.zig:runWith`
- **`standalone`:** `standalone.zig:run` → `startup.zig:take` (a posse do banco) → `ui/run.zig:runWith`
- **`server`:** `server/run.zig:run` → `server/run.zig:persist` → `startup.zig:take` → `server/run.zig:guarded` → `server/run.zig:serve`, que registra as rotas com `access_routes.zig:register`, `ledger_routes.zig:register`, `screen_routes.zig:register` e `admin_routes.zig:register`
- **Preparar o banco, nos dois modos que o abrem:** `startup.zig:take` → `startup.zig:renew` → `startup.zig:prepare` → `migrator.zig:migrate`
- **Atalho do Linux:** `linux/main.zig:main` → `linux/main.zig:list` → `launcher.zig:install` → `launcher.zig:entry`

## Código

- `module/dracma/src/main/infrastructure/ui/platform/linux/launcher.zig`
- `module/dracma/src/main/main.zig`
- `module/dracma/src/main/standalone.zig`
- `module/dracma/src/main/client_mode.zig`
- `module/dracma/src/main/infrastructure/http/server/run.zig`
- `module/dracma/src/main/infrastructure/persistence/`
