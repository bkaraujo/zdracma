# Livros e membros

Cada livro tem os seus membros, com o papel `Dono`, `Editor` ou `Leitor`. Convites e apagar o livro são do dono.

- No `server`, o banco não sabe quem pede: o filtro HTTP, o caso de uso e o SQL conferem o usuário e o livro.
- No `standalone`, as políticas do PostgreSQL (RLS) fazem o isolamento.

## Código

- `module/dracma/src/main/domain/access/access.zig`
- `module/dracma/src/main/infrastructure/ui/screens/access/ledgers.zig`
- `module/dracma/src/main/infrastructure/ui/screens/access/members.zig`
- `module/dracma/src/main/infrastructure/http/server/guard.zig`
- `module/dracma/src/web/members.js`
