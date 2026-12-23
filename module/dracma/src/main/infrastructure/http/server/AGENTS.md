# infrastructure/http/server

Adaptador de entrada do modo `server` de `dracma` (`run.zig`): o cliente web embutido no binário (`web_client.zig`) e a API em Protocol Buffers (`application/x-protobuf`, mensagens em `http/wire/`) sob `/api/v1`, sobre `commons/web` e `commons/protocol` (HTTP/2 h2c e HTTP/1.1). Chama os casos de uso; não importa `infrastructure/ui` (regra `layer`). A configuração (`application.yaml`) é lida por `infrastructure/config/`.

## Isolamento entre usuários (no app, não no banco)

O banco não sabe quem pede: o pool é um só, compartilhado, logado como dono do banco (as políticas de RLS não o seguram), e cada requisição pega uma conexão só durante a sua transação. Quem guarda cada usuário no que é seu:

1. **O filtro** (`guard.zig`): fora Entrar e Criar usuário, exige o token de uma sessão aberta (`401`). Rota sob `/api/v1/ledgers/{livro}` exige que o usuário esteja no livro (`404`, como livro que não existe) com papel que permita o que a rota faz (`403`; `needOf`: convites e remover o livro são do dono, renomear grava, membros lê). Deixa um `Ticket` (ator, sessão, token) no `context` da requisição.
2. **O caso de uso** (`AccessUseCase.actor`): confere o ator de novo antes de tocar um livro (`access.Actor.check`).
3. **O SQL** (`persistence/server_access_directory.zig`): toda consulta leva o usuário da sessão (`$me`), nunca um id que o cliente mande sozinho.

## Arquivos

| Arquivo | Papel |
|---|---|
| `run.zig` | Raiz de composição: pool de threads, reator, pool do banco (com a manutenção `Periodic`), sessões (com a varredura `Periodic`), backend, filtros (medidor HTTP, cliente web, depois o guarda), avisos recentes do log, rotas e o servidor HTTP; termina em SIGINT/SIGTERM. `// coverage: off`. |
| `web_client.zig` | O cliente web que o servidor entrega ao navegador (`commons/web/static_files.zig`): os arquivos de `module/dracma/src/web`, que o `build.zig` embute no binário como `web_files` (ordenados, com ETag do SHA-256), sob `/static/`; o `index.html` no endereço de qualquer tela; `/api` passa direto. Com `dracma.server.web.directory`, lê a pasta do disco a cada pedido (desenvolvimento). O cliente web fala protobuf com a mesma API, sem API JSON. |
| `sessions.zig` | Sessões em memória: token aleatório de 256 bits em hex, só o SHA-256 guardado; expira por inatividade (`idle_timeout_ms`). Senhas erradas de um CPF (contadas pelos dígitos: com ou sem pontos e traço é o mesmo), a partir de `max_failures` seguidas, fazem esperar 1 s dobrando até 15 min (`429`); esquecidas 15 min após a espera ou na senha certa. Um `std.Io.Mutex`, segurado só para ler ou mudar as tabelas. Cada sessão guarda se é de administrador e até quando vale o sudo (`elevate`, `lower`, `stats`). |
| `backend.zig` | Porta do que as rotas pedem ao armazenamento: `begin` (uma transação por requisição, com o diretório de acesso preso ao ator; a conexão só é tomada do pool no primeiro comando), `Unit.finish` (commit ou rollback, e a conexão volta ao pool) e `roleOf` (a consulta do filtro, numa conexão emprestada só por ela). `Postgres` é o do servidor (`// coverage: off`, testado em `src/test/database.zig`); os testes usam um de memória. |
| `guard.zig` | O filtro acima, e as funções puras `public`, `bearer`, `ledgerOf`, `needOf`. Sob `/api/v1/admin`: quem não é administrador recebe `404`; fora de `/admin/sudo`, sem sudo ativo, `403` `admin.sudo.required`. |
| `admin_routes.zig` | Modo administrador (tela Administração): `GET /admin/sudo` (quanto falta), `POST /admin/sudo` (a senha confirmada de novo pelo caso de uso de acesso; errada conta nas senhas erradas da sessão, `403` `admin.password.refused`, e as seguidas fazem esperar, `429`), `DELETE /admin/sudo` (sai do modo, `204`) e `GET /admin/health` (a saúde do servidor). O sudo dura `dracma.admin.sudo_ms` e não renova com o uso. |
| `server_probe.zig` | A sonda da saúde no servidor (pool, threads, conexões, minutos do medidor HTTP, sessões; o banco medido sem esperar o pool). |
| `ledger_routes.zig` | Rotas de um livro: `GET /ledgers/{livro}/state` (o livro inteiro como os payloads que o refazem, mais a versão) e `POST /ledgers/{livro}/changes` (o que uma mudança fez, feita sobre a versão lida). O servidor carimba os eventos como seus (`replication_use_case.change`), aplica no livro lido e grava só se a versão ainda for a lida (`SharedLedger.keep`); versão velha = `409` `ledger.changed` (o client relê e avisa). Payload fora de faixa, vazio, `ledger_created` ou `transaction_held` = `422`. |
| `screen_routes.zig` | Rotas das telas que o servidor calcula para o cliente web (`entries_use_case`): `GET /ledgers/{livro}/statement` (Extrato do mês: `year`, `month`, `show`, `accounts` marcadas por vírgula, `search`), `GET /installments` (Parcelamentos do mês), `GET /accounts` (contas para escolher), `POST /transactions` (Lançar: de uma conta para outra) e `DELETE /transactions/{lançamento}` (Excluir); Plano de contas (`GET /chart?day=`, contas em `/chart/accounts`), Projetos (`/projects`, `/project-groups`, itens e arquivamento) e Orçamento (`GET /budget?year=`, `PUT /budget/{ano}/cells`, `POST /budget/{ano}/copy`, `DELETE /budget/{ano}`; ano inválido = `422` `screen.year.invalid`), por `records_use_case` e `planning_use_case`; Início (`GET /home?span=&day=`), Evolução (`GET /evolution?year=&planned=&search=`, `GET /evolution/detail?column=&account=`) e Patrimônio (`GET /net-worth?year=&search=`, `GET /net-worth/memory?column=&account=`), por `overview_use_case` e `worth_use_case`, em `report_wire.zig`; Importação (`POST /import/review`: o arquivo lido e a revisão calculada com as escolhas feitas, contagem, total, linhas sem categoria e aviso; `POST /import/confirm`: grava as linhas escolhidas, recusa de uma linha com o parâmetro `line`) e Conflitos (`GET /conflicts`), por `review_use_case`, em `import_wire.zig`; o corpo vai até 12 MiB (`run.zig`). A escrita passa pelo `ChangeUseCase` sobre o livro lido, carimbada como na replicação, e grava só na versão lida (`409` `ledger.changed`). Mês inválido = `422` `screen.month.invalid`. |
| `answers.zig` | O que as rotas dividem: ler e escrever o corpo em protobuf, recusa como `Refused` com o status, id do parâmetro do caminho. |
| `access_routes.zig` | Rotas de acesso: `POST`/`DELETE /sessions` (Entrar, Sair), `POST /users` (Criar usuário, fechável por `dracma.server.session.signup`), `GET`/`POST /ledgers`, `GET /invitations`, `POST /invitations/{convite}`, `PATCH`/`DELETE /ledgers/{livro}`, `GET /ledgers/{livro}/members`, `DELETE /ledgers/{livro}/members/{usuário}`, `GET`/`POST /ledgers/{livro}/invitations`, `DELETE /ledgers/{livro}/invitations/{convite}`; `POST /settings` (Configuração do web: confere os avisos pela regra do desktop, `preferences_use_case`, e devolve como ficam; quem guarda é o navegador). Commit só quando nada foi recusado. Recusa vai como `Refused` (chave da mensagem): `422` formulário, `409` regra, `404` não achado, `401` Entrar; corpo que não decodifica é `400`. |

## Cliente web (`module/dracma/src/web`)

O `AGENTS.md` do cliente web fica aqui, não em `src/web`: todo arquivo de lá é embutido no binário e servido (`build.zig`, `addWebFiles`).

O cliente web do `dracma`: uma página (`index.html`) em HTML5, jQuery (`jquery-3.7.1.min.js`) e JavaScript puro, sem outra biblioteca nem passo de build. O servidor embute estes arquivos no binário (`web_files` do `build.zig`, servidos por `infrastructure/http/server/web_client.zig` sob `/static/`) e escreve em compile time mais dois: `wire.js` (as mensagens da API, das structs de `infrastructure/http/wire/`, por `web_schema.zig`) e `messages.js` (as mensagens do negócio). Com `dracma.server.web.directory`, a pasta é lida do disco a cada pedido (desenvolvimento).

| Arquivo | Papel |
|---|---|
| `app.js` | `App`: registro das telas (`App.screen({name, path, needs, draw})`), endereço e histórico, chamada da API (`api`), sessão e livro aberto em `sessionStorage`, `said`/`saidLine` (a linha do erro), `cpfField` (campo de CPF: teclado numérico e o que se digita ou cola formatado, só aparência; quem confere é o servidor), avisos de servidor fora do ar e sessão expirada. |
| `protobuf.js` | Protocol Buffers (proto3) sobre a tabela do `wire.js`, com as mesmas regras de `commons/protobuf.zig`, para os dois lados darem os mesmos bytes. |
| `components.js` | O que toda tela divide: toast, dinheiro e percentual com 2 casas, dias, lista de escolha com filtro ao vivo, diálogo. |
| `shell.js` | A casca do livro aberto, como no desktop: menu, nome da tela, ferramentas (período, busca, ação). |
| `access.js`, `members.js`, `admin.js`, `settings.js` | Entrar e Criar usuário, Escolher livro, Livro e membros, Administração, Configuração. |
| `home.js`, `statement.js`, `installments.js`, `chart.js`, `projects.js`, `budget.js`, `evolution.js`, `net_worth.js`, `import.js`, `conflicts.js`, `about.js`, `gallery.js` | Uma tela por arquivo. |
| `app.css`, `favicon.png` | Estilo e ícone. |

**Restrições (regras do dono).**
- Segue o protótipo aprovado ("Protótipo Dracma desktop"), como o desktop: mesma navegação (nomes, ordem, ferramentas).
- Tela burra: os cálculos ficam no servidor; a tela só desenha o que recebe e manda o que foi digitado. Recusa volta como chave de `messages.js` e aparece na linha do formulário.
- Fala só protobuf com a API (`application/x-protobuf`), sem JSON; o `wire.js` nunca é copiado à mão.
- Todo valor e todo percentual com 2 casas (49,50%); toda lista de escolha filtra ao vivo; toda ação mostra um toast com posição, tempo e quantidade da Configuração (guardados no navegador).
- Erro nunca mexe no leiaute (`docs/LEIAUTE.md`): a linha do erro existe sempre, vazia até a recusa (`App.saidLine()`); avisos flutuam por cima.
- Só HTTP até o proxy reverso, que dá o HTTPS.

**Testes.** `module/dracma/src/test/web.zig` num navegador (`zig build test-web`, job `web` do CI, `DRACMA_WEBDRIVER`): a navegação com as mesmas tabelas do `navigation_test.zig` do desktop, que não muda depois do protótipo aprovado, e os condutores de leiaute (testes `leiaute:`). Os scripts não têm coverage de Zig.

Senha: só o hash argon2id (`app.app_user.txt_password`), conferido no app sem conexão presa (Entrar lê o hash e devolve a conexão antes de conferir; Criar usuário calcula o hash antes de tomar uma); nunca logada, guardada ou enviada ao banco em claro.

Teste de stress do pool em `src/test/database.zig`: 32 usuários, 16 threads, 2 conexões; nenhum usuário vê ou grava o que é de outro, toda transação termina e nenhuma conexão fica emprestada. Depois, os 32 gravam ao mesmo tempo num livro só: cada mudança recusada por versão velha é relida e reenviada, e no fim a versão e as linhas gravadas contam todas as mudanças (nenhuma se perde).

Teste de stress da saúde em `src/test/database.zig`: com o pool de 2 conexões preso por consultas lentas e pedidos esperando, a saúde responde em menos de 100 ms e diz que o pool está cheio, sem esperar por ele.
