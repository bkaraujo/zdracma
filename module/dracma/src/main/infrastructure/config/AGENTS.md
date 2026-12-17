# infrastructure/config

**Papel.** Leitura do `application.yaml` do servidor: `threads`, `http`, banco (`database.options`, senha só por `DRACMA_DB_PASSWORD`) e pool (`pool.overridden`).

**Restrições.** Só configura; sem lógica de negócio. A senha nunca vem de arquivo.

**Encaixe na arquitetura.** Usada pelas raízes de composição (`standalone.zig`, `infrastructure/http/server/run.zig`).
