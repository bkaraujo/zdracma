# Acesso (Entrar e Criar usuário)

O login é o CPF, guardado só com os 11 dígitos. A tela o mostra formatado.

- No `server`, a senha é guardada como hash argon2id; no máximo metade das threads calcula argon2id ao mesmo tempo.
- No `server`, Criar usuário pede um código de uso único, gerado por um administrador para aquele CPF, que vale 24 h.
- No `standalone`, o usuário é um papel do PostgreSQL; ao criá-lo, o hash argon2id também é gravado, para ele entrar no `server`.
- Usuário do `standalone` sem hash (criado antes disso): no primeiro Entrar do `server`, a senha é conferida pelo papel dele no PostgreSQL e o hash é gravado.
- O contrário não vale: usuário criado no `server` não tem papel e não entra no `standalone`.
- Senhas erradas seguidas fazem o CPF esperar (`429`).

## Caminhos

Na ordem em que as funções rodam: cada passo é chamado pelo anterior, pela mesma função que chamou o anterior ou por uma fila. O build confere que cada `arquivo:função` existe (regra `code_paths`), não a ordem.

**Web** (sob `/api/v1`)

- **Entrar:** `access.js:signIn` → `POST /sessions` → `access_routes.zig:signIn` → `sessions.zig:attempt` (espera depois de senhas erradas) → `access_use_case.zig:signIn` → `access_use_case.zig:authenticate` → `server_access_directory.zig:signIn` → `sessions.zig:open`
- **Criar usuário:** `access.js:creating` → `POST /users` → `access_routes.zig:createUser` → `access_use_case.zig:createUser` → `server_access_directory.zig:createUser`
- **Sair:** `access.js:signOut` → `DELETE /sessions` → `access_routes.zig:signOut` → `sessions.zig:close`
- **Gerar código de cadastro:** `admin.js:signupCard` → `POST /admin/signup-codes` → `admin_routes.zig:signupCode` → `access_use_case.zig:issueCode`

**Desktop**

- **Entrar ou criar usuário:** `access/entry.zig:signing` ou `access/entry.zig:made` → `access/gate.zig:ask` → `access/requests.zig:perform` → no `client`, `remote_access_facade.zig:signIn` ou `remote_access_facade.zig:createUser`; no `standalone`, `local_access_facade.zig:signIn` ou `local_access_facade.zig:createUser`
- **A resposta:** `access/gate.zig:settle` → `access/entry.zig:signed` ou `access/entry.zig:created`
- **Sair:** `access/gate.zig:signOut`

## Código

- `module/dracma/src/main/application/access/`
- `module/dracma/src/main/application/usecases/access_use_case.zig`
- `module/dracma/src/main/infrastructure/ui/screens/access/`
- `module/dracma/src/main/infrastructure/http/server/access_routes.zig`
- `module/dracma/src/main/infrastructure/http/server/sessions.zig`
- `module/dracma/src/web/access.js`
