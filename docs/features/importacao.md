# Importação de extratos e faturas

Lê PDF de BTG, Sicoob e Santander e CSV da Flash, até 10 MiB. Layout desconhecido é recusado; a soma das linhas tem de bater com o total do arquivo. Nada é gravado antes de Importar, e a gravação é tudo ou nada.

## Onde o arquivo é lido

- **Desktop:** no próprio aparelho, numa fila própria. O servidor recebe só as mudanças.
- **Web:** é um pedido HTTP comum (`POST /import/review` e `/import/confirm`, o arquivo é lido nos dois).
  1. Uma thread do pool compartilhado confere sessão e permissão.
  2. A mesma thread lê o arquivo, sem conexão do banco. Só esta parte a ocupa sem soltar.
  3. Depois ela usa uma conexão do pool; enquanto o banco responde, a thread atende outros pedidos.

## Por que não há limite especial de threads

Decisão do dono (24/12/2026): a importação é um pedido comum.

Medido em 24/12/2026, em ReleaseSafe, numa máquina de 4 núcleos, só a leitura (`reader.read`):

| Arquivo | Tempo |
|---|---|
| PDFs de teste (1 a 3 KB) | 3 a 7 ms |
| CSV de 1 MiB (15.886 linhas) | 0,14 s |
| CSV de 10 MiB (158.874 linhas) | 1,5 s |

Inferência, não medido: que PDFs reais, maiores que os de teste, também sejam rápidos. Muitos arquivos de 10 MiB ao mesmo tempo ocupariam as threads por segundos; não foi medido com o servidor inteiro.

## Telas

Duas abas, Importar e Prefixos.

**Importar:** passos Arquivo, Revisão e Importado. Na revisão, caixa, descrição e categoria ficam na própria linha; Importar só vale com toda linha marcada com categoria. No desktop o arquivo é escolhido nas pastas (a partir de Downloads) ou digitado.

**Prefixos:** a lista dos prefixos do livro, com busca, e os diálogos para criar, editar e excluir.

## Prefixos

O prefixo dá à linha importada a descrição, a categoria e a anotação que tem preenchidas.

- Cada um dos três é opcional, mas ao menos um tem de estar preenchido.
- Vale para a linha cujo nome no banco começa com o prefixo, sem diferenciar maiúsculas. Quando mais de um serve, vale o mais longo.
- Sem categoria no prefixo, ela vem do histórico, como nas outras linhas.
- Na revisão, descrição e categoria vêm preenchidas e podem ser mudadas; apagar a descrição volta à do prefixo. A anotação só aparece, e se muda depois, no lançamento.
- Usos conta as linhas importadas em que o prefixo valeu, mesmo com a categoria trocada na revisão.
- Categoria excluída sai do prefixo; se ele não tinha mais nada, é excluído junto. Categoria inativa continua no prefixo que já a tinha, mas não é sugerida.
- Excluir o prefixo não muda o que já foi importado.

## Caminhos

Na ordem em que as funções rodam: cada passo é chamado pelo anterior, pela mesma função que chamou o anterior ou por uma fila. O build confere que cada `arquivo:função` existe (regra `code_paths`), não a ordem. *Gravar* e o fim das escritas do desktop estão nos [caminhos do extrato](extrato-e-lancamentos.md#caminhos).

**Web** (sob `/api/v1/ledgers/{ledger}`)

- **Ler o arquivo e conferir:** `import.js:review` → `POST /import/review` → `screen_routes.zig:importReview` → `screen_routes.zig:readFile` → `importing/reader.zig:read`; depois `review_use_case.zig:review` → `importing/review/view.zig:likely` (a conta) e `importing/review/view.zig:review` (as linhas)
- **Importar:** `import.js:importLines` → `POST /import/confirm` → `screen_routes.zig:importConfirm` → *gravar* com `screen_routes.zig:importSaved` → `review_use_case.zig:specOf` → `change_use_case.zig:importLines` → `importing/confirm/write.zig:confirm`
- **Ver os prefixos:** `import.js:list` → `GET /import/prefixes` → `screen_routes.zig:prefixList` → `importing_use_case.zig:prefixes`
- **Criar ou editar um prefixo:** `import.js:form` → `POST /import/prefixes` ou `PUT /import/prefixes/{prefixo}` → `screen_routes.zig:createPrefix` ou `screen_routes.zig:changePrefix` → *gravar* com `screen_routes.zig:prefixSaved` → `change_use_case.zig:saveRule` → `importing/rule/rules.zig:save`
- **Excluir um prefixo:** `import.js:remove` → `DELETE /import/prefixes/{prefixo}` → `screen_routes.zig:deletePrefix` → *gravar* com `change_use_case.zig:deleteRule`

**Desktop**

- **Ler o arquivo:** `screens/form/importing.zig:load` → `runner.zig:ask` (fila local) → `screens/form/importing.zig:readFile` → `importing/reader.zig:read`
- **Conferir:** `screens/form/importing.zig:arrived` → `screens/form/importing.zig:guess` → `screens/form/importing.zig:choose` → `screens/form/importing.zig:reviewed` → `importing/review/view.zig:review`
- **Importar:** `screens/form/importing.zig:act` → `screens/form/importing.zig:write` → `actions.zig:importLines`
- **Ver os prefixos:** `prefixes.zig:build` → `importing_use_case.zig:prefixes`
- **Criar ou editar um prefixo:** `prefix_form.zig:save` → `actions.zig:saveRule` → `change_use_case.zig:saveRule`
- **Excluir um prefixo:** `prefix_removal.zig:delete` → `actions.zig:deleteRule` → `change_use_case.zig:deleteRule`

## Código

- `module/dracma/src/main/infrastructure/importing/reader.zig`
- `module/dracma/src/main/infrastructure/importing/layout/`
- `module/dracma/src/main/domain/importing/`
- `module/dracma/src/main/application/usecases/importing_use_case.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/importing.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/prefixes.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/prefix_form.zig`
- `module/dracma/src/main/infrastructure/ui/screens/dialog/prefix_removal.zig`
- `module/dracma/src/main/infrastructure/http/server/screen_routes.zig`
- `module/dracma/src/web/import.js`
