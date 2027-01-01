# infrastructure/persistence

**API pública.** `infrastructure/persistence.zig`: os adaptadores das portas saem direto (`FinanceLedger`, `PostgresAccessDirectory`, `ServerLedger`, `StandaloneProbe`, `ServerTotals`, `SessionTotals`); os demais, num namespace (`journal`, `snapshot`, `codec`, `startup`, `server_access_directory`, ...). Os arquivos da pasta são privados (regra `layer`; o build também não os mostra a quem é de fora). As variáveis com que os testes forçam falhas no disco (`forced_failures`, ...) ficam em `journal/journal.zig`, e só os testes as alcançam.

Adaptadores de saída que guardam dados. Dois mundos:

- Diário local de eventos do app (`journal`, `record`, `snapshot`, `codec`, `settings_file`): o livro do dispositivo, quando o `client` roda sem `dracma.client.api`. Uma janela por vez: `journal.lock` fica travado enquanto o livro está aberto. Onde o sistema de arquivos não tem trava (`FileLocksUnsupported`), o livro abre assim mesmo, com aviso no log. Compactar grava o retrato e recomeça o diário no mesmo arquivo; se o recomeço falhar, ele é feito antes da próxima gravação (`Journal.behind`), porque diário mais velho que o retrato não é lido. Gravação que falha não deixa no arquivo o que foi recusado. Diário danificado é copiado inteiro antes de ser cortado.
- Banco próprio do `dracma`, multiusuário, nos esquemas `app` (usuários e personalização) e `finance` (livros e dados financeiros, isolados por livro com RLS), com migrações próprias e a trava de uso: `schema/` (ver o `AGENTS.md` de lá). No standalone, as telas leem e gravam o livro escolhido nele (`finance_*`); no `server`, as rotas (`server_*`).

Fora dos dois: `export_file.zig` grava na pasta de downloads o CSV do Exportar do desktop, igual ao do cliente web (UTF-8 com BOM, campos com `;`).

## Acesso no banco próprio (`app`, `finance`)

| Arquivo | Papel |
|---|---|
| `access_rows.zig` | SQL do contexto de acesso (as funções de `finance` e `V003__access.sql`), linhas em texto → tipos de `application/access.zig`, e SQLSTATE → erro da porta (`P0002` NotFound, `23505`/`42710` AlreadyExists, `42501` Denied, `40001`/`40P01` Conflict: a transação perdeu para outra que gravou as mesmas linhas). |
| `server_access_directory.zig` | Adaptador de `application/access/directory.zig` do modo `server`: uma conexão do pool compartilhado, logada como dono, dentro da transação da requisição. O usuário é o ator que o filtro achou (`me`, e o livro da rota em `ledger`), e todo SQL (`sql`) o leva: só o que é dele ou de um livro em que está, como o papel deixa. Senha conferida e gravada como hash argon2id (`app.app_user.txt_password`); nunca a senha em claro no banco. CPF sem senha confere um hash fixo do mesmo custo (`no_hash`), para o tempo da resposta não dizer quem está cadastrado; quantas senhas são calculadas ao mesmo tempo é o `Gate` do backend que diz, e quem espera a vez não segura conexão. `importLegacy` não faz nada (o Java é do standalone). `// coverage: off`; testado em `src/test/database.zig` pela API. |
| `server_ledger.zig` | Adaptador de `application/ledger/shared.zig` no modo `server`, na conexão da transação da requisição: lê o livro como o standalone (`finance_reading`) com a versão, que só vem para um membro do livro (sem linha = `NotFound`, e nada mais é lido), e grava (`finance_writing`) só depois de subir a versão de onde a mudança foi feita (`update ... where num_version = $2`, só por quem é dono ou editor do livro), o que segura a linha do livro até o fim da transação; nenhuma linha = `Conflict`, assim como o `40001` de quem gravou depois do retrato da transação (`repeatable read`, aberta pelo `backend.zig`). `// coverage: off`. |
| `postgres_access_directory.zig` | Adaptador de `application/access/directory.zig`. A sessão é uma conexão aberta com o login (os 11 dígitos do CPF, que são o nome do papel) e a senha do próprio usuário (o RLS vê quem é); senha recusada (`28P01`) ou papel sem linha em `app.app_user` = entrar recusado. Criar usuário é a única coisa feita como dono, numa conexão aberta e fechada para isso (`schema/provisioning.zig`). Renomear: dono ou editor. `importLegacy`: na primeira entrada, os dados do Java viram um livro do usuário (`finance.import_legacy`), sem prazo de comando. Precisa de servidor: `// coverage: off`; testado em `src/test/database.zig`. Antes de cada escrita confere a trava do banco (`holder`): sem ela, `error.Unclaimed` e nada é gravado. Conexão da sessão que caiu não volta (a senha não é guardada): `error.Expired`, e a janela volta para Entrar; o mesmo no `finance_ledger.zig`. |

## O livro escolhido no banco próprio (`finance`)

| Arquivo | Papel |
|---|---|
| `finance_rows.zig` | SQL do livro (todo upsert só atualiza linha do mesmo livro: um id de outro livro não muda nada lá) (leitura de cada tabela de `finance` por `cod_ledger`, upserts, deletes e as podas) e linhas em texto → tipos do domínio (grupo, projeto, item, regra, orçamento). |
| `finance_reading.zig` | `read`: o livro inteiro numa `Replica` (contas → raízes → plano; lançamentos + pernas; mês fechado; orçamentos; grupos, projetos e arquivados; itens; regras). São vários SELECTs: quem chama garante o retrato único (no `server`, a transação `repeatable read`; no `standalone`, a trava exclusiva do banco: ninguém mais grava). `part`: só o que uma tela mostra (`shared_ledger.Part`): as contas, o mês fechado, os totais dos meses dela e o último antes deles de cada conta (`finance.account_month`, em `Ledger.totals`) e os lançamentos que ela lista, inteiros, achados pelo dia efetivo da perna (`dat_effective`). As duas dizem no log quanto leram, nos dois modos: quem chama não repete. |
| `finance_writing.zig` | `write`: uma mudança = o que seus eventos tocaram, gravado como está agora na memória (ou apagado quando sumiu). Excluir conta regrava os lançamentos que a tocavam e os orçamentos, e poda itens, regras e contas. As contas das pernas que saíram e das que entraram são anotadas, e no fim, uma vez só, os totais e os saldos por mês delas são tirados de novo das pernas, todos os meses (`clear_totals`, `sum_totals`): mudar um lançamento antigo regrava os saldos dos meses seguintes. |
| `finance_ledger.zig` | Adaptador de `application/ledger/store.zig` na conexão do usuário da sessão (`PostgresAccessDirectory.session`), então o RLS vê quem grava. `persist` é uma transação do banco (`begin`, a versão do livro sobe uma, `write`, `commit`; `rollback` no erro). Leitor recebe `Denied` antes de ir ao banco; `42501` do banco também vira `Denied`. Antes de gravar confere a trava do banco (`Holder.confirm`): sem ela, `Unclaimed`; pega de novo depois da leitura do livro, `Changed` (outro `dracma` pode ter gravado no meio): o livro é relido. `parts` é a porta `LedgerParts`: a parte de uma tela, numa transação `repeatable read` só de leitura, na segunda sessão. |

Os três últimos precisam de servidor (`// coverage: off`): o SQL e as linhas são testados em `finance_rows_test.zig`, o todo em `src/test/database.zig` (livro preenchido como as telas fazem, relido igual; leitor recusado e desfeito; importação do Java).

## Saúde (tela Administração)

| Arquivo | Papel |
|---|---|
| `health_queries.zig` | O que se mede do PostgreSQL numa conexão do dono: tempo de um `select 1`, versão do servidor, tamanho do banco e a última migração. Nunca falha: o que não responde vai como não medido. |
| `standalone_probe.zig` | A sonda do standalone: o processo, a conexão da sessão (papel do próprio usuário), a trava do banco e o PostgreSQL medido na conexão que segura a trava. Sem pool, threads de servidor nem HTTP. |
| `totals_recount.zig` | O recálculo dos totais por mês (aba Manutenção): `ServerTotals` (todos os livros, uma conexão do pool por livro) e `SessionTotals` (`standalone`, na sessão do usuário: as políticas dizem quais). Uma transação `read committed` por livro, que segura a linha dele; só muda as linhas que diferem; `num_version` fica. Se corrigiu algo, regrava a linha do livro para uma gravação do servidor com leitura mais antiga virar conflito. |

## Linhas do plano de contas (`account`)

Usadas por `finance_reading` e `finance_writing`. O `public` do Java só é lido pela importação (`schema/V004__legacy.sql`).

| Arquivo | Papel |
|---|---|
| `ledger_table.zig`, `account_table.zig` | As colunas de `account`; `ledger_table.current` é o ledger único do Java (`0000…0000`). |
| `account_row_mapper.zig` | `columns`, `map` (linha → `Account`, `numeric` como `5` ou `5.0`), `values` (todas as colunas em texto; os tempos são o `now` do servidor). |
| `chart_assembler.zig` | Contas → `Chart`: as 5 sem pai são as raízes, uma de cada tipo (`rootsOf`, usado também por `finance_reading`). |

Regras: a senha vem de `DRACMA_DB_PASSWORD`, nunca de arquivo; logs só com contagens (os dados são reais). Esta camada pode importar `commons/persistence`; `application` e `domain` não.

## Linhas dos lançamentos (`transaction`, `transaction_split`)

| Arquivo | Papel |
|---|---|
| `transaction_table.zig` | As colunas das duas tabelas (`Split` para as pernas). |
| `cell_text.zig` | Texto do servidor ↔ domínio: `date` (`2026-12-17`), `numeric(12, 2)` em centavos (`-12.30`), inteiro de `numeric`. `keptDay` (lançamento, perna) e `monthClosed` (fechamento): dia gravado depois do ano 9999, que o domínio hoje recusa, é lido como 31/12/9999, para o livro continuar abrindo; o `codec` do diário faz o mesmo. |
| `transaction_row_mapper.zig` | O cabeçalho: linha → `Transaction` sem pernas, e a volta. |
| `split_row_mapper.zig` | A perna (`Split = { transaction, position, leg }`): `dec_amount` com sinal (positivo entra) ↔ `direction` + valor positivo; `flg_reversal` 0/1/2 ↔ `LegKind`; `cod_item` ↔ `item`. |
| `transaction_assembler.zig` | Cabeçalhos + pernas → `Transactions` (ordem de escrita = ordem de criação); realizado quando todas as pernas são. Perna sem cabeçalho é `BadRow`. `splitsOf` faz o caminho de volta; mais pernas do que posições (`u16`) é `TooManyLegs`. |

## Versão do PostgreSQL

Antes de pegar a trava, `schema/startup.zig` recusa (`error.DatabaseTooOld`, com o aviso no log) servidor sem as correções
de segurança de novembro de 2026: 15.20, 16.16, 17.12, 18.7 ou mais novo (`supported`).
