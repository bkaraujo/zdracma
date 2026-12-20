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
| `run.zig` | Raiz de composição: pool de threads, reator, pool do banco (com a manutenção `Periodic`), sessões (com a varredura `Periodic`), backend, filtros (cliente web, depois o guarda), rotas e o servidor HTTP; termina em SIGINT/SIGTERM. `// coverage: off`. |
| `web_client.zig` | O cliente web que o servidor entrega ao navegador (`commons/web/static_files.zig`): os arquivos de `module/dracma/src/web`, que o `build.zig` embute no binário como `web_files` (ordenados, com ETag do SHA-256), sob `/static/`; o `index.html` no endereço de qualquer tela; `/api` passa direto. Com `dracma.server.web.directory`, lê a pasta do disco a cada pedido (desenvolvimento). O cliente web fala protobuf com a mesma API, sem API JSON. |
| `sessions.zig` | Sessões em memória: token aleatório de 256 bits em hex, só o SHA-256 guardado; expira por inatividade (`idle_timeout_ms`). Senhas erradas de um login, a partir de `max_failures` seguidas, fazem esperar 1 s dobrando até 15 min (`429`); esquecidas 15 min após a espera ou na senha certa. Um `std.Io.Mutex`, segurado só para ler ou mudar as tabelas. |
| `backend.zig` | Porta do que as rotas pedem ao armazenamento: `begin` (uma transação por requisição, com o diretório de acesso preso ao ator; a conexão só é tomada do pool no primeiro comando), `Unit.finish` (commit ou rollback, e a conexão volta ao pool) e `roleOf` (a consulta do filtro, numa conexão emprestada só por ela). `Postgres` é o do servidor (`// coverage: off`, testado em `src/test/database.zig`); os testes usam um de memória. |
| `guard.zig` | O filtro acima, e as funções puras `public`, `bearer`, `ledgerOf`, `needOf`. |
| `ledger_routes.zig` | Rotas de um livro: `GET /ledgers/{livro}/state` (o livro inteiro como os payloads que o refazem, mais a versão) e `POST /ledgers/{livro}/changes` (o que uma mudança fez, feita sobre a versão lida). O servidor carimba os eventos como seus (`replication_use_case.change`), aplica no livro lido e grava só se a versão ainda for a lida (`SharedLedger.keep`); versão velha = `409` `ledger.changed` (o client relê e avisa). Payload fora de faixa, vazio, `ledger_created` ou `transaction_held` = `422`. |
| `screen_routes.zig` | Rotas das telas que o servidor calcula para o cliente web (`entries_use_case`): `GET /ledgers/{livro}/statement` (Extrato do mês: `year`, `month`, `show`, `accounts` marcadas por vírgula, `search`), `GET /installments` (Parcelamentos do mês), `GET /accounts` (contas para escolher), `POST /transactions` (Lançar: de uma conta para outra) e `DELETE /transactions/{lançamento}` (Excluir). A escrita passa pelo `ChangeUseCase` sobre o livro lido, carimbada como na replicação, e grava só na versão lida (`409` `ledger.changed`). Mês inválido = `422` `screen.month.invalid`. |
| `answers.zig` | O que as rotas dividem: ler e escrever o corpo em protobuf, recusa como `Refused` com o status, id do parâmetro do caminho. |
| `access_routes.zig` | Rotas de acesso: `POST`/`DELETE /sessions` (Entrar, Sair), `POST /users` (Criar usuário, fechável por `dracma.server.session.signup`), `GET`/`POST /ledgers`, `GET /invitations`, `POST /invitations/{convite}`, `PATCH`/`DELETE /ledgers/{livro}`, `GET /ledgers/{livro}/members`, `DELETE /ledgers/{livro}/members/{usuário}`, `GET`/`POST /ledgers/{livro}/invitations`, `DELETE /ledgers/{livro}/invitations/{convite}`. Commit só quando nada foi recusado. Recusa vai como `Refused` (chave da mensagem): `422` formulário, `409` regra, `404` não achado, `401` Entrar; corpo que não decodifica é `400`. |

Senha: só o hash argon2id (`app.app_user.txt_password`), conferido no app sem conexão presa (Entrar lê o hash e devolve a conexão antes de conferir; Criar usuário calcula o hash antes de tomar uma); nunca logada, guardada ou enviada ao banco em claro.

Teste de stress do pool em `src/test/database.zig`: 32 usuários, 16 threads, 2 conexões; nenhum usuário vê ou grava o que é de outro, toda transação termina e nenhuma conexão fica emprestada. Depois, os 32 gravam ao mesmo tempo num livro só: cada mudança recusada por versão velha é relida e reenviada, e no fim a versão e as linhas gravadas contam todas as mudanças (nenhuma se perde).
