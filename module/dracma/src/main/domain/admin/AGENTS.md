# domain/admin

**Papel.** O modo administrador, uma espécie de sudo (`admin.zig`): quem pode entrar (só os CPFs de `dracma.admin.cpfs`, com ou sem pontos e traço, comparados pelos dígitos; nada no app torna alguém administrador; e o administrador inicial `00000000000` do modo `server`, com a senha de `dracma.admin.password`), por quanto tempo (`sudo_ms` a partir da entrada, sem renovar com o uso; sair ou o fim da sessão encerram antes) e a espera após senhas erradas seguidas. E a saúde do processo como a tela Administração mostra (`health.zig`): o que foi medido (`Sample`) vira cartões de linhas, requisições por minuto e avisos recentes (`Report`), com os níveis `attention` e `problem` e os textos prontos, das chaves `health.*` dos `resources` (nenhum escrito no código).

**Restrições.** Puro: não mede nada (quem mede são as sondas de `infrastructure/`, pela porta `application/ports/health_probe.zig`). Valores com 2 casas, percentuais também (49,50%), contagens inteiras. Importa só `domain/shared`, `domain/access` (o CPF) e o `commons` (`i18n`, para os textos e separadores dos `resources`), além da `std`.

**Encaixe na arquitetura.** Usado por `application/usecases/admin_use_case.zig`. O servidor monta o relatório e a tela só mostra (desktop e web); vai ao cliente em `infrastructure/http/wire/admin_wire.zig`. A tela segue o protótipo aprovado (`Administração`).
