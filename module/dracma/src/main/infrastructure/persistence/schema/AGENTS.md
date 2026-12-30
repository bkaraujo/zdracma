# infrastructure/persistence/schema

**Papel.** O banco próprio do `dracma` no PostgreSQL, multiusuário, ao lado do `public` do dracma Java (que não muda): as migrações, a trava de uso e a criação de usuário.

| Arquivo | Papel |
|---|---|
| `V001__app.sql` | Esquema `app`: usuário (`app_user`, um papel do PostgreSQL que faz login, membro de `dracma_user`; desde a V007 o papel e a linha são o CPF) e personalização (`user_preference`). Nunca dado financeiro. |
| `V002__finance.sql` | Esquema `finance`: livro (`ledger`), membros (`ledger_member`, papéis `OWNER`/`EDITOR`/`READER`), convites (`ledger_invite`) e os dados do livro (contas, lançamentos, pernas, projetos, orçamento, regras), com RLS e as funções `create_ledger`, `invite`, `answer_invite`, `revoke_invite`, `remove_member`, `remove_ledger`. |
| `V003__access.sql` | O que as telas de acesso leem através da parede, só o que o usuário da sessão pode saber: `finance.my_invitations()`, `finance.ledger_members(livro)` e `finance.ledger_invites(livro)` (este só para o dono). |
| `V004__legacy.sql` | `finance.import_legacy(nome)`: na primeira entrada de alguém, uma vez só (`app.legacy_import` guarda que foi feito e por quem), os dados do `public` do Java viram um livro desse usuário, que é o dono. Sem tabelas ou sem contas do Java, marca feito sem livro. O `public` não muda. Corrige `remove_ledger` para livro com pernas (as pernas saem antes). |
| `V005__server.sql` | `app.app_user.txt_password`: o hash argon2id da senha, conferido no modo `server`, onde o banco não sabe quem pede (nulo para usuário do standalone criado antes de ele gravar o hash, até o primeiro Entrar no `server`). |
| `V006__version.sql` | `finance.ledger.num_version`: a versão do livro para o modo `server` (lock otimista; ver `server_ledger.zig`). |
| `V007__cpf.sql` | O login é o CPF (decisão do dono, 23/12/2026): `app.app_user.txt_login` vira `txt_cpf`, `varchar(11)` só com os dígitos (`ck_app_user_cpf`), e as funções que liam o login (`app.current_user_id`, `app.find_user`, `finance.invite`, `finance.ledger_members`, `finance.ledger_invites`) são refeitas com ele. Não converte nada: não havia usuários antes (palavras do dono: "Não existem usuários antigos"). |
| `V008__split.sql` | `finance.transaction_split.num_split` vira `integer`: uma compra de 999 parcelas tem duas pernas ou mais por parcela, e `numeric(3)` não as contava. |
| `V009__order.sql` | O standalone também sobe `finance.ledger.num_version` (o `grant` da coluna), e `finance.remove_ledger` trava a linha do livro antes das pernas, a ordem de toda mudança (no servidor, `sql.owned`): na ordem contrária, apagar e gravar ao mesmo tempo acabava em deadlock. |
| `V010__installment.sql` | Cai o índice único das pernas parceladas (`uq_transaction_split_installment`): duas linhas da mesma parcela podem ser iguais em conta, anotação e item, e as regras as aceitam; a posição (`uq_transaction_split`) as distingue. |
| `V011__signup_code.sql` | `app.signup_code`: o código de cadastro do modo `server`, um por CPF (hash e validade). Nenhum papel de usuário tem acesso; o `server` consome o código na transação que cria o usuário. |
| `V012__server_setting.sql` | `app.server_setting`: o que um administrador muda do modo `server` em tela (a pausa entre recargas), por nome. Nenhum papel de usuário tem acesso. |
| `migrations.zig` | A lista das migrações (scripts embutidos no binário) e o checksum SHA-256 de cada uma. |
| `plan.zig` | Quais rodam: as que faltam depois da última que rodou; recusa banco de `dracma` mais novo (`MigrationUnknown`) ou migração alterada depois de rodar (`MigrationChanged`). |
| `migrator.zig` | Roda o plano, cada migração numa transação com a sua linha em `app.migration`; trava consultiva própria para dois processos não migrarem juntos. Sem nada a rodar, só lê `app.migration`, sem a trava e nos prazos da conexão. `// coverage: off`. |
| `claim.zig` | A trava de uso: `standalone` pega exclusiva (`pg_try_advisory_lock`), `server` compartilhada; uma recusa a outra (`DatabaseInUse`). Fica na conexão que a pegou, aberta e vigiada enquanto o modo roda; o PostgreSQL a solta se o processo morrer ou a conexão cair. |
| `provisioning.zig` | Novo usuário: `create role "<CPF, 11 dígitos>" login password '<verificador SCRAM>' in role dracma_user` e a linha em `app.app_user`, com o hash argon2id para o modo `server`, numa transação. A senha nunca vai ao servidor. |
| `startup.zig` | O que `standalone` e `server` fazem antes de tudo: abre a conexão da trava, pega a trava e migra (`prepare`), nos prazos da configuração; só fica sem prazo enquanto há migração a rodar (`migrator`), então retomar a trava de um banco que não responde não espera para sempre. `Holder` guarda a trava pega agora ou depois: o standalone abre em Entrar mesmo com outro `dracma` no banco, e Tentar de novo chama `take` (false enquanto o outro a tem). `watch` (tarefa de um `Periodic`, a cada `watch_ms`) confere a conexão da trava com um `ping`; se caiu, `holding` fica falso, ninguém grava, e a trava é pedida de novo até voltar (`taken` conta quantas vezes foi pega). A conexão é de quem está com a vez (`enter`, por compare-and-swap); a vigia não espera a vez, pula. `Watch`: uma thread e um reator só para isso, no standalone, que não tem os do servidor. |

## Regras

- Migração que já rodou nunca muda: mudança é uma migração nova no fim da lista (o checksum recusa a alterada).
- No `standalone`, o isolamento é do próprio banco: toda tabela de `finance` tem `cod_ledger`, as chaves estrangeiras levam `cod_ledger` (uma perna só aponta para conta do mesmo livro) e as políticas mostram a linha só a quem é membro do livro (`finance.readable_ledgers()`), e deixam gravar só `OWNER` e `EDITOR` (`writable_ledgers()`). Quem entra num livro só entra pelas funções (convite aceito); `ledger_member` e `ledger_invite` não têm escrita direta.
- No `standalone`, o usuário é o papel da sessão (`session_user`), que se chama pelos 11 dígitos do CPF (`txt_cpf = session_user`): o desktop fala direto com o banco, então quem tem só a senha do próprio papel não lê outro livro, mesmo trocando qualquer variável de sessão.
- O dono do banco (o `user` do `application.yaml`, senha em `DRACMA_DB_PASSWORD`) roda as migrações e cria usuários: precisa de `CREATEROLE`. No PostgreSQL 16+, se `dracma_user` já existir (outro banco do mesmo cluster), precisa também de `grant dracma_user to <dono> with admin option`. Exige PostgreSQL 15+ (`on delete set null (cod_item)`).
- No `server`, o pool é do dono do banco e a RLS não segura: o isolamento é do app (filtro HTTP, caso de uso e o `$me` de todo SQL; ver `infrastructure/http/server/AGENTS.md`).
- Funções `security definer` com `search_path` fixo, `revoke ... from public` e `grant` só a `dracma_user`.

## Testes

- Sem servidor: `src/test/infrastructure/persistence/schema_test.zig` (ordem e checksum das migrações, toda tabela de `finance` atrás da RLS, plano, trava, login e SQL do papel).
- Com servidor: `src/test/database.zig`, por `zig build test-database` (fora do `zig build test`) e pelo job `database` do CI. Liga com `DRACMA_TEST_DB_PASSWORD`; `DRACMA_TEST_DB_USER` e `DRACMA_TEST_DB_NAME` (padrão `dracma_test`) nomeiam um dono com `CREATEROLE`. Testa a migração, a trava e o muro entre livros como os próprios usuários (leitor não grava, quem não é membro não vê, ninguém se convida), o livro guardado e relido pelas telas e a importação do Java (cria as tabelas mínimas do Java no `public` e as apaga no fim; pula se o banco já tem o Java).
