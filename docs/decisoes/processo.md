# Processo

| Data | Decisão |
|---|---|
| 13/12/2026 | Mudança vai em PR sem merge; o dono revisa, e o merge só é feito quando ele pede. |
| 15/12/2026 | Cada pedido vira uma tarefa: protótipo primeiro, depois o código, PR e CI. |
| 16/12/2026 | `@import` usado só numa função vai para dentro dela; padrão de logging único, sem dado financeiro ou pessoal. |
| 16/12/2026 | CI abre a janela no GNOME, KDE e XFCE e testa em Arch, Debian e Void. |
| 19/12/2026 | Mudanças de pool: "Antes de mexer no código me explique o racional". |
| 21/12/2026 | "Toda tarefa deve revisar agent.md de onde foi editado." |
| 21/12/2026 | Branches remotas já mescladas são apagadas pelo dono, à mão. |
| 22/12/2026 | Mudanças grandes em PRs separados (teclado, musl, AppImage: #45 a #47). |
| 22/12/2026 | O `zig build` organiza os imports; ninguém organiza à mão. |
| 24/12/2026 | Um arquivo por feature em `docs/features/`, com índice no `AGENTS.md`. |
| 24/12/2026 | Análise estática: um PR com um commit por nível de gravidade, reanalisando até ficar limpo. |
| 24/12/2026 | Teste de estresse da importação e documentação por feature direto no `master`, sem PR: "Faça direto na Master sem pr" (só aquele trabalho). |
| 24/12/2026 | Merges um por vez, cada um seguindo a pipeline inteira. |
| 24/12/2026 | `ARQUITETURA.md` e `PADROES.md` regem o código. |
| 25/12/2026 | O build barra desvios de arquitetura, padrões e negócio; exceção nova exige subir o contador em `build.conf`, à vista de quem revisa. |
| 25/12/2026 | CI enxuto (17 jobs), com imagens pelo espelho do Google, nada do Docker Hub. |
| 28/12/2026 | Cobertura medida só no CI, para o `zig build test` local ser rápido. |
| 28/12/2026 | Testes não escrevem log no console; em `verbose`, o log traz os parâmetros SQL. |
| 28/12/2026 | O limite de imports conta só os do topo do arquivo. |
| 29/12/2026 | "Variável que não sofre mutação deve ser const": o build barra, no código, nos testes e no próprio build (`of_mutability`). |
| 29/12/2026 | Log: "O log deve ficar no caso de uso, o ponto central que ambas interfaces devem utlizar". Recurso aberto e fechado e tela aberta, em `debug`; o CPF de quem entra, em `info`. A regra fica em `ARQUITETURA.md`, "Logging". |
