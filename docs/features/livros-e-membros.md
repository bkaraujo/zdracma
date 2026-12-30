# Livros e membros

Cada livro tem os seus membros, com o papel `Dono`, `Editor` ou `Leitor`. Convites e apagar o livro são do dono.

- No `server`, o banco não sabe quem pede: o filtro HTTP, o caso de uso e o SQL conferem o usuário e o livro.
- No `standalone`, as políticas do PostgreSQL (RLS) fazem o isolamento.

## Caminhos

Na ordem em que as funções rodam: cada passo é chamado pelo anterior, pela mesma função que chamou o anterior ou por uma fila. O build confere que cada `arquivo:função` existe (regra `code_paths`), não a ordem.

**Em toda rota de livro:** `guard.zig:run` → `server/backend.zig:roleOf` diz o papel, e `guard.zig:needOf` o que a rota exige.

**Web** (sob `/api/v1`). Cada rota que escreve passa por `access_routes.zig:begun`, chama a função de mesmo nome do caso de uso e termina em `access_routes.zig:conclude`.

- **Escolher livro:** `access.js:choose` → `GET /ledgers` (`access_routes.zig:ledgers`) e `GET /invitations` (`access_routes.zig:invitations`)
- **Criar livro:** `access.js:novel` → `POST /ledgers` → `access_routes.zig:createLedger` → `access_use_case.zig:createLedger`
- **Responder convite:** `access.js:invitations` → `POST /invitations/{invitation}` → `access_routes.zig:answer` → `access_use_case.zig:answer`
- **Ver os membros:** `members.js:draw` → `GET /ledgers/{ledger}/members` (`access_routes.zig:members`) e `GET /ledgers/{ledger}/invitations` (`access_routes.zig:pending`)
- **Convidar:** `members.js:inviting` → `POST /ledgers/{ledger}/invitations` → `access_routes.zig:invite` → `access_use_case.zig:invite`
- **Cancelar convite:** `members.js:pendingOf` → `DELETE /ledgers/{ledger}/invitations/{invitation}` → `access_routes.zig:revoke` → `access_use_case.zig:revoke`
- **Remover membro ou sair do livro:** `members.js:confirmRemove` ou `members.js:confirmLeave` → `DELETE /ledgers/{ledger}/members/{user}` → `access_routes.zig:removeMember` → `access_use_case.zig:removeMember`
- **Renomear:** `members.js:naming` → `PATCH /ledgers/{ledger}` → `access_routes.zig:rename` → `access_use_case.zig:rename`
- **Excluir livro:** `members.js:confirmDelete` → `DELETE /ledgers/{ledger}` → `access_routes.zig:removeLedger` → `access_use_case.zig:removeLedger`

**Desktop**

- **Criar livro e responder convite:** `ledgers.zig:novel` ou `ledgers.zig:invitations` → `access/gate.zig:ask`
- **Convidar, cancelar convite e renomear:** `members.zig:inviting`, `members.zig:pendingOf` ou `members.zig:naming` → `access/gate.zig:ask`
- **Remover, sair e excluir:** `access/confirm.zig:act` → `access/gate.zig:ask`
- **Daí em diante:** `access/gate.zig:ask` → `access/requests.zig:perform` → a função de mesmo nome da fachada remota (`client`, como `remote_access_facade.zig:invite`) ou da local (`standalone`, como `local_access_facade.zig:invite`)
- **Abrir o livro:** `access/gate.zig:open`; no quadro seguinte, `shell/app.zig:follow` → `shell/app.zig:opening` → `shell/book.zig:open`

## Código

- `module/dracma/src/main/domain/access/access.zig`
- `module/dracma/src/main/infrastructure/ui/screens/access/ledgers.zig`
- `module/dracma/src/main/infrastructure/ui/screens/access/members.zig`
- `module/dracma/src/main/infrastructure/http/server/guard.zig`
- `module/dracma/src/web/members.js`
