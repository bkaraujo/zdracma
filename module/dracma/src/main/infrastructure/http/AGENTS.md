# infrastructure/http

**Papel.** Agrupa o transporte HTTP do `dracma`: `server/` (API do modo `server`) e `wire/` (as mensagens em Protocol Buffers que o servidor e o cliente trocam). Reservado para `client/` (adaptador das portas por HTTP, ainda por fazer).

**Restrições.** `server/` não importa `ui/`; `server/` e o futuro `client/` não se importam, só `wire/`. Quem usa protocolo/web (`commons/web`, `commons/protocol`) fica aqui, nunca em `application`/`domain`.

**Encaixe na arquitetura.** Adaptador de entrada do modo `server`; o `client` fará as mesmas portas (`AccessDirectory`, `LedgerStore`) por HTTP.

`wire/access_wire.zig`: credenciais, sessão, novo usuário, livros, convites, membros, convites pendentes (data em dias desde 1970-01-01), nome, resposta, convite, remoção e `Refused`. Ids vão como os 16 bytes; papel `0` é nenhum (proto3).
