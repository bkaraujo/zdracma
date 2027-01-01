# application/preferences

**API pública.** `application/preferences.zig`. Os arquivos de `preferences/` são privados (regra `layer`).

**Casos de uso.** `PreferencesUseCase`, as do aparelho: só o que a regra de `domain/preferences.zig` aceita é guardado. `AccountPreferencesUseCase`, as da conta do usuário: grava todas ou nenhuma, e ao ler deixa de fora o que a regra não aceita.

**Portas.** `SettingsStore` (saída, as do aparelho; o adaptador é `infrastructure/persistence/settings_file.zig`), `AccountStore` (saída, campo `settings` do `access.directory.AccessDirectory`) e `AccountFacade` (entrada, campo `settings` da `access.AccessFacade`).
