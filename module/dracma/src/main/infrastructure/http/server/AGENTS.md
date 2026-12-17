# infrastructure/http/server

Adaptador de entrada do modo `server` de `dracma` (`run.zig`): API REST/JSON que serve a `application` (as `Local*Facade`) sobre `commons/web`, `commons/protocol` e `commons/persistence`. Sem GTK; não importa `infrastructure/ui` (regra `layer`). A configuração (`application.yaml`) é lida por `infrastructure/config/`.

Na Fase 7 (`docs/PLANO.md`) passa a cuidar de contas de usuário, login, sincronização de eventos e assinatura.

Hoje só o `main` mínimo.
