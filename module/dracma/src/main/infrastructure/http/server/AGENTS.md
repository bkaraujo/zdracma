# infrastructure/http/server

Adaptador de entrada do modo `server` de `dracma` (`run.zig`): API REST/JSON que serve a `application` (chama os casos de uso; as `Local*Facade` ficam na `ui`) sobre `commons/web`, `commons/protocol` e `commons/persistence`. Não importa `infrastructure/ui` (regra `layer`). A configuração (`application.yaml`) é lida por `infrastructure/config/`.

Na Fase 7 (`docs/PLANO.md`) passa a cuidar de contas de usuário, login, sincronização de eventos e assinatura.

Hoje: pool de threads, reator, pool do banco (com a manutenção `Periodic`) e o servidor HTTP sem rotas (toda requisição é 404); termina em SIGINT/SIGTERM.
