# infrastructure/http

**API pública.** `http/server.zig` (`run`), `http/client.zig` (`remote` e os adaptadores `Remote*`) e `http/wire.zig`, um namespace por arquivo de mensagens (`wire.access`, `wire.screen`, `wire.ledger`, ...). Os arquivos da pasta são privados (regra `layer`; o build também não os mostra a quem é de fora).

**Papel.** Agrupa o transporte HTTP do `dracma`: `server/` (API do modo `server` e o cliente web embutido), `client/` (as portas do modo `client` por HTTP) e `wire/` (as mensagens em Protocol Buffers que o servidor, o client nativo e o cliente web trocam). Só HTTP (h2c por conhecimento prévio, com fallback para 1.1): o HTTPS é do proxy reverso externo.

**Restrições.** `server/` não importa `ui/`; `server/` e `client/` não se importam, só `wire/`. A API fala protobuf (`application/x-protobuf`), sem JSON. Quem usa protocolo/web (`commons/web`, `commons/protocol`) fica aqui, nunca em `application`/`domain`.

**Encaixe na arquitetura.** Adaptador de entrada do modo `server`; no modo `client`, adaptador de saída das portas das telas.

`client/` (montado em `src/main/client_mode.zig`): `remote.zig` (o servidor por um `Transport`: o cliente HTTP do `commons`, ou as próprias rotas nos testes; token da sessão em `Authorization: Bearer`; recusa sem corpo do guarda: 401 sessão terminada, 403 `access.denied`, 404 `access.ledger.gone`), `remote_access_facade.zig` (telas de acesso; servidor inalcançável = `server.unreachable`, "Servidor fora do ar" em Entrar), `remote_ledger_store.zig` (o livro escolhido, com a versão: `409` relê e a tela diz; `401` é `error.Expired` e a janela volta a Entrar) `remote_admin_facade.zig` (Administração pelas rotas `/admin`) e `remote_report_facade.zig` (o que as telas mostram, calculado pelas rotas de telas: relatórios, Extrato, gaveta, Parcelamentos, Plano de contas e Projetos; 401 volta a Entrar, 404 de projeto ou lançamento é "não há", o que não tem o tamanho esperado é `server.failed`). `screen_views.zig` (`ScreenViews`, dividido pelas duas conexões): guarda o último caminho pedido de cada relatório na tela; a gravação os nomeia em `x-dracma-views`, e o relatório pedido de novo (`again`) usa uma vez o que veio na resposta, sem ir ao servidor.

`wire/ledger_wire.zig`: uma mensagem para cada coisa do livro (conta, lançamento e pernas, orçamento, projeto, grupo, item, regra, fechamento) e o `Payload` dos eventos, com os números do oneof iguais às tags de `domain/replication/event/types.zig`; `State` (versão e payloads), `Change` (versão lida e payloads), `Kept` (versão nova e `views`). `wire/view_wire.zig`: o cabeçalho `x-dracma-views` e a `View` (caminho e corpo) que vem na resposta de uma gravação. Dinheiro em centavos, data em dias desde 1970-01-01; o que vem do fio fora de faixa (número, dia, mês fechado fora dos anos 1 a 9999) é `error.Invalid`.

`wire/admin_wire.zig`: senha do sudo, `Sudo` (quanto falta, até quando, quanto dura) e `Health` (fonte, hora, cartões com linhas e nível, minutos, avisos), tudo em texto pronto.

`wire/access_wire.zig`: credenciais (o CPF como foi digitado), sessão (o CPF formatado para a tela, e `admin`: pode entrar no modo administrador), novo usuário (com o código de cadastro), livros, convites, membros, convites pendentes (data em dias desde 1970-01-01), nome, resposta, convite, remoção e `Refused`. Ids vão como os 16 bytes; papel `0` é nenhum (proto3).

`wire/screen_wire.zig`: as telas que o servidor calcula (Extrato, Parcelamentos, Lançar, Plano de contas, Projetos e Orçamento), prontas para o cliente só desenhar; as funções `*From` as leem de volta no desktop, como `entry_wire.sheetFrom` faz com a gaveta.

`wire/entry_wire.zig`: o painel do lançamento (o que ele mostra, o Salvar e o Estornar ou desfazer), com a versão do livro lida.

`wire/report_wire.zig`: os relatórios calculados no servidor (Início, Evolução, Patrimônio); fração em centésimos de ponto percentual. As funções `*From` leem de volta no desktop e recusam o que não tem o tamanho de um relatório.

`wire/import_wire.zig`: Importação (o arquivo enviado e as escolhas, a revisão calculada, os prefixos) e Conflitos.

`wire/web_schema.zig`: escreve em compile time o `wire.js` do cliente web a partir das mesmas structs (todo struct público com declaração `protobuf` dos arquivos de `wire/`); campo novo em Zig chega ao navegador sem cópia à mão.

Em todas: ids como os 16 bytes, dinheiro em centavos, dia em dias desde 1970-01-01, o padrão de cada campo é o zero do tipo (proto3).
