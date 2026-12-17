# domain/preferences

**Papel.** Preferências das telas (do dispositivo, não do ledger): `settings.zig`, com `get`/`set` e recusas.

**Restrições.** Puro; sem arquivo. Importa só `domain/shared`/`commons`.

**Encaixe na arquitetura.** Usado por `application/usecases/preferences_use_case.zig`; o arquivo é guardado por `infrastructure/persistence/settings_file.zig` via a porta `settings_store`.
