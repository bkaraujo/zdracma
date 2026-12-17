# infrastructure

**Papel.** Adaptadores da arquitetura hexagonal: entrada (`ui/`, `http/server/`) e saída (`persistence/`, `importing/`), mais `config/`.

**Restrições.** Importa `application`, `domain` e `commons`. `ui` e `http/server` não se importam; `persistence` não importa `ui`; `gfx` isola `toolkit`/`widgets`/`platform`. Regras exatas: `layer` em `build.conf`.

**Encaixe na arquitetura.** Implementa as portas de `application/ports` e chama os casos de uso. `application` e `domain` nunca importam esta camada: a ligação é feita na raiz de composição (`main.zig`, `standalone.zig`).
