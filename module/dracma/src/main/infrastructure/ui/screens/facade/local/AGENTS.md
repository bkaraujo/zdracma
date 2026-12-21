# infrastructure/ui/screens/facade/local

**Papel.** Implementações das facades sem HTTP (`Local*Facade`: acesso, Administração, Plano de contas, lançamentos, Configuração): chamam o caso de uso direto. O Plano de contas e os lançamentos recarregam o que leem antes de cada chamada, ou só na primeira com o `Cache` (`cache.zig`: no standalone este processo é o único que grava; relê passado o `ttl_ms`, e uma escrita que falha descarta o que foi lido). Observado em 21/12/2026: `dracma.standalone.cache_ttl_ms` é lido pela config, mas nenhuma raiz monta estas facades com o `Cache`.

**Restrições.** Importam `application` (casos de uso, portas) e `domain`; não importam HTTP.

**Encaixe na arquitetura.** Usadas no modo `standalone` (montadas em `standalone.zig`). O `server` não as usa: não importa `ui` (regra `layer`) e chama os casos de uso direto. Ver `../AGENTS.md`.
