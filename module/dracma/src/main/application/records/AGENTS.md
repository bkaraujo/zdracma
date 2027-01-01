# application/records

**API pública.** `application/records.zig`. Os arquivos de `records/` são privados (regra `layer`). Só lê o livro; os resultados vivem no `scratch`.

- `RecordsUseCase` (`use_case/`): Plano de contas com saldos do dia, Projetos por grupo e um projeto inteiro, prontos para a tela. `chartPart` e `projectsPart` dizem o que a tela lê do livro.
- `ProjectsUseCase` (`projects.zig`) ainda é um marcador, sem uso (observado).
