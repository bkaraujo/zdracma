# application/admin

**API pública.** `application/admin.zig`: um namespace por assunto, `admin.sudo`, `admin.health` e `admin.totals`; os casos de uso `AdminUseCase` e `Recounts`; as portas `HealthProbe`, `TotalsKeeper` e `AdminFacade`. Os arquivos de `admin/` são privados (regra `layer`): tipos em `types.zig`, só funções nos demais.

**Papel.** O modo administrador, uma espécie de sudo (`sudo.zig`): quem pode entrar (só os CPFs de `dracma.admin.cpfs`, com ou sem pontos e traço, comparados pelos dígitos; nada no app torna alguém administrador; e o administrador inicial `00000000000` do modo `server`, com a senha de `dracma.admin.password`), por quanto tempo (`sudo_ms` a partir da entrada, sem renovar com o uso; sair ou o fim da sessão encerram antes) e a espera após senhas erradas seguidas. E a saúde do processo como a tela Administração mostra (`health/`): o que foi medido (`Sample`) vira cartões de linhas, requisições por minuto e avisos recentes (`Report`), com os níveis `attention` e `problem` e os textos prontos, das chaves `health.*` dos `resources` (nenhum escrito no código). E o último recálculo dos totais por mês pronto para mostrar (`totals/`), que vai no `Report`.

**Restrições.** Puro: não mede nada (quem mede são as sondas de `infrastructure/`, pela porta `application/admin/probe.zig`). Valores com 2 casas, percentuais também (49,50%), contagens inteiras. Importa só `domain/shared`, `application/access.zig` (o CPF) e o `commons` (`i18n`, para os textos e separadores dos `resources`), além da `std`.

**Casos de uso.** `AdminUseCase` (`use_case.zig`): quem é administrador por `dracma.admin.cpfs`, até quando vale o sudo, e o relatório de saúde montado a partir da `HealthProbe`. `Recounts` (`recounts.zig`): o recálculo dos totais por mês pedido na Administração (aba Manutenção): roda a porta `TotalsKeeper`, diz no log como terminou (`warn` se corrigiu algo, só contagens) e guarda o último enquanto o processo roda.

**Portas.** `HealthProbe` (saída): o que mede o processo, uma `health.Sample`; o que não dá para medir vai na amostra, não como erro. `TotalsKeeper` (saída): soma de novo os totais por mês e corrige os que diferem, um livro por transação (`infrastructure/persistence/totals_recount.zig`). `AdminFacade` (entrada): o que a tela Administração pede; a UI (local) e `infrastructure/http/client/` a implementam.

**Encaixe na arquitetura.** O servidor monta o relatório e a tela só mostra (desktop e web); vai ao cliente em `infrastructure/http/wire/admin_wire.zig`. A tela segue o protótipo aprovado (`Administração`).
