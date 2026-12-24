# Acesso (Entrar e Criar usuário)

O login é o CPF, guardado só com os 11 dígitos. A tela o mostra formatado.

- No `server`, a senha é guardada como hash argon2id; no máximo metade das threads calcula argon2id ao mesmo tempo.
- No `server`, Criar usuário pede um código de uso único, gerado por um administrador para aquele CPF, que vale 24 h.
- No `standalone`, o usuário é um papel do PostgreSQL.
- Senhas erradas seguidas fazem o CPF esperar (`429`).

## Código

- `module/dracma/src/main/domain/access/`
- `module/dracma/src/main/application/usecases/access_use_case.zig`
- `module/dracma/src/main/infrastructure/ui/screens/access/`
- `module/dracma/src/main/infrastructure/http/server/access_routes.zig`
- `module/dracma/src/main/infrastructure/http/server/sessions.zig`
- `module/dracma/src/web/access.js`
