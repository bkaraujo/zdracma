# infrastructure/ui/screens

**Papel.** As telas do app e o que elas compartilham: `screens.zig` (estado e quadro de cada tela), `context.zig` (o que toda tela recebe por quadro: livro, período, hoje, `source`/`shown` do Plano de contas), `names.zig` (palavras da UI), `account_list.zig` (lista de contas filtrável) e `chart.zig` (Plano de contas). Subpastas: `form/` (a tela que a opção do menu abre e as partes dela), `dialog/` (o que aparece por cima da tela aberta) e `facade/` (portas que trazem os dados da tela).

**Restrições.** Não importa `platform` nem `http/server`. Não escreve no domínio direto: usa `shell/actions.zig` (livro local) ou a facade (`facade/`). O Plano de contas só lê a cópia da facade dentro de `chart.zig`.

**Encaixe na arquitetura.** Camada de apresentação (adaptador de entrada). Cadeia: UI → `facade/` → `application/usecases` → `domain`. A navegação não muda sem o protótipo mudar (`navigation_test.zig`).
