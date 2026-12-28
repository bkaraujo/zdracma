# infrastructure/ui/screens/facade/local

**Papel.** Implementações das facades sem HTTP (`Local*Facade`: acesso, Administração, Configuração): chamam o caso de uso direto.

**Restrições.** Importam `application` (casos de uso, portas) e `domain`; não importam HTTP.

**Encaixe na arquitetura.** Usadas no modo `standalone` (montadas em `standalone.zig`). O `server` não as usa: não importa `ui` (regra `layer`) e chama os casos de uso direto. Ver `../AGENTS.md`.
