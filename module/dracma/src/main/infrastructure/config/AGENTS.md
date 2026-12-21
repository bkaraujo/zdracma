# infrastructure/config

**Papel.** Leitura do `application.yaml` do servidor: `threads`, `http`, banco (`database.options`, senha só por `DRACMA_DB_PASSWORD`) pool (`pool.overridden`) e sessões (`dracma.server.session`: `idle_timeout_ms`, `signup`, `max_failures`); em `dracma.admin`, `logins` (lista de quem entra no modo administrador; vazia, ninguém) e `sudo_ms` (quanto dura o modo, 15 min por padrão; não renova com o uso); em `dracma.standalone`, `cache_ttl_ms` (quanto tempo o ledger lido do banco fica em memória; 0 lê a cada chamada).

**Restrições.** Só configura; sem lógica de negócio. A senha nunca vem de arquivo.

**Encaixe na arquitetura.** Usada pelas raízes de composição (`standalone.zig`, `infrastructure/http/server/run.zig`).
