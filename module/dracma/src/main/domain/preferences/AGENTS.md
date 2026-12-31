# domain/preferences

**API pública.** `domain/preferences.zig`; os arquivos de `preferences/` são privados (regra `layer`): `types.zig` tem os tipos, `settings.zig` só funções.

**Papel.** Preferências das telas (do usuário, não do ledger; o dispositivo guarda uma cópia): `settings.zig`, com `get`/`set` e recusas, o tema (`Scheme`) e `checked`, que confere uma preferência como a conta a guarda (`Named`: nome e valor em texto; o tema é `THEME`).

**Restrições.** Puro; sem arquivo. Importa só `domain/shared`/`commons`.

**Encaixe na arquitetura.** Usado por `application/usecases/preferences_use_case.zig`; o arquivo é guardado por `infrastructure/persistence/settings_file.zig` via a porta `settings_store`, e a conta do usuário (`app.user_preference`) pela porta `account_settings`.
