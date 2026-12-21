# src/main (raiz)

**Papel.** Pontos de entrada e composição do binário único `dracma`: `main.zig` (escolhe o modo por argumento ou `application.yaml`), `mode.zig` (`server`, `client`, `standalone`), `client_mode.zig` (raiz de composição do modo client: o cliente HTTP do `commons` para `dracma.client.api` e os adaptadores de `infrastructure/http/client/` entregues à UI; sem `api`, a UI fica com o livro do dispositivo) e `standalone.zig` (raiz de composição do modo standalone: pega a trava exclusiva do banco e migra os esquemas (`infrastructure/persistence/schema/startup.zig`), monta o diretório de acesso (a sessão é a conexão do próprio usuário) e o livro do banco (`FinanceLedger`) e entrega os dois à UI; o `server` pega a mesma trava compartilhada; a raiz do `server` é `infrastructure/http/server/run.zig`).

**Restrições.** Só orquestra a montagem; nenhuma regra de negócio. Fora de `domain/`, `application/` e `infrastructure/`, é o único lugar que conhece todas as camadas e escolhe as implementações das portas. O servidor só entra onde há libc/POSIX (`has_server`); `zig build cross` compila só o cliente.

**Encaixe na arquitetura.** Arquitetura hexagonal: `domain` (negócio puro) ← `application` (casos de uso e portas) ← `infrastructure` (adaptadores). A raiz liga os adaptadores às portas. Camadas e regras de import em `build.conf` (`layer`); ver `module/AGENTS.md`.
