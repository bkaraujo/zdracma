# infrastructure/config

**Papel.** Leitura do `application.yaml` (o da raiz, ou o de `DRACMA_CONFIG`). Em `dracma.server`: `threads`, `http` (`address`, o IP ouvido: `127.0.0.1` por padrão, `0.0.0.0` na imagem Docker; `port` e os limites das conexões), `web.directory` (desenvolvimento: a pasta do cliente web lida a cada pedido), banco (`database.options`, senha só por `DRACMA_DB_PASSWORD`) pool (`pool.overridden`) e sessões (`dracma.server.session`: `idle_timeout_ms`, `signup`, `max_failures`); em `dracma.admin`, `cpfs` (lista dos CPFs, com ou sem pontos e traço, de quem entra no modo administrador; vazia, ninguém; decisão do dono, 23/12/2026) e `sudo_ms` (quanto dura o modo, 15 min por padrão; não renova com o uso); em `dracma.standalone`, `cache_ttl_ms` (quanto tempo o ledger lido do banco fica em memória; 0 lê a cada chamada; observado em 21/12/2026: lido, mas sem uso fora da config); em `dracma.client`, `api` (`http://host:porta`, só HTTP: o TLS é do proxy reverso; `endpoint` recusa outra forma) e o tempo limite das chamadas. `dracma.mode` é lido por `mode.zig`; `dracma.i18n.directory`, pelo catálogo de mensagens (`domain/shared/messages.zig`).

**Restrições.** Só configura; sem lógica de negócio. A senha nunca vem de arquivo.

**Encaixe na arquitetura.** Usada pelas raízes de composição (`standalone.zig`, `client_mode.zig`, `infrastructure/http/server/run.zig`).
