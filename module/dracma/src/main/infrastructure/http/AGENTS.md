# infrastructure/http

**Papel.** Agrupa o transporte HTTP do `dracma`: hoje só `server/`. Reservado para `client/` (facade que fala com a API externa, ainda por fazer).

**Restrições.** `server/` não importa `ui/`. Quem usa protocolo/web (`commons/web`, `commons/protocol`) fica aqui, nunca em `application`/`domain`.

**Encaixe na arquitetura.** Adaptador de entrada do modo `server`; o `client` fará a mesma porta `ChartFacade` por HTTP (ver `ui/screens/facade/AGENTS.md`).
