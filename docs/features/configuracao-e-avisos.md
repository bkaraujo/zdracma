# Configuração e avisos

A tela Configuração tem duas abas: Geral, onde ela abre (cartões Avisos e Exibição), e Sobre (programa, dados, fonte, ícones e valores). Sobre não é item do menu (pedido do dono, 29/12/2026).

Configuração abre pelo ícone de engrenagem ao lado do tema, no rodapé do menu; com sessão, o ícone de Sair fica depois dele (pedido do dono, 29/12/2026).

Toda ação mostra um aviso, que some no tempo configurado ou no clique do "×"; a linha no rodapé dele encolhe e marca o tempo que ainda fica visível (pedido do dono, 29/12/2026). A tela Configuração define posição, tempo e quantos aparecem. No desktop fica no aparelho; na web, no navegador.

O tema escolhido no rodapé também fica guardado: no desktop em `theme.txt`, na web no navegador. Trocar o tema mostra o aviso "Tema alterado"; se o desktop não conseguir gravar, o aviso diz isso.

No cartão Exibição (pedido do dono, 28/12/2026):

- Aceleração do scroll do mouse (`SCROLL_FACTOR`, 1 a 10, padrão 1): multiplica o que a roda move, em tabelas e em tudo o que rola.
- Fonte da barra lateral e fonte das telas (`FONT_SIDE`, `FONT_SCREENS`, 10 a 24 px, padrão 14): o tamanho do texto do corpo. Títulos, linhas e larguras daquela parte acompanham na mesma proporção, para nada ser cortado.
- Ctrl + scroll muda na hora a fonte do que está sob o mouse (barra lateral ou telas), 1 px por passo, sem aviso, e fica guardado. Na web substitui o zoom do navegador pelo mouse (Ctrl e `+`/`-` seguem do navegador).

## Caminhos

Na ordem em que as funções rodam: cada passo é chamado pelo anterior, pela mesma função que chamou o anterior ou por uma fila. O build confere que cada `arquivo:função` existe (regra `code_paths`), não a ordem.

**Web**

- **Salvar:** `settings.js:saving` → `POST /api/v1/settings` → `access_routes.zig:settings` → `preferences_use_case.zig:set` → `preferences/settings.zig:set` (só confere; quem guarda é o navegador)
- **Mudar a fonte com Ctrl+roda:** `components.js:resize` → `components.js:step` → `components.js:apply`
- **Mostrar aviso:** `components.js:show`

**Desktop**

- **Abrir o app:** `ui/run.zig:runWith` → `preferences.zig:load` → `settings_file.zig:load`
- **Salvar:** `preferences.zig:saveNotices` ou `preferences.zig:saveDisplay` → `preferences/settings.zig:set` → `preferences.zig:keep` → `preferences.zig:store` → `settings_file.zig:save`
- **Mudar a fonte com Ctrl+roda:** `shell/app.zig:onEvent` → `shell/app.zig:resize` → `preferences.zig:step`; parada a roda, `preferences.zig:settle` → `preferences.zig:store`
- **Trocar o tema:** `preferences.zig:keepTheme` → `settings_file.zig:saveTheme`
- **Mostrar aviso:** `toast.zig:push` guarda; a cada quadro, `toast.zig:describe` desenha e `toast.zig:expire` tira os vencidos

## Código

- `module/dracma/src/main/domain/preferences/settings.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/preferences.zig`
- `module/dracma/src/main/infrastructure/ui/shell/input.zig` e `app.zig` (`resize`)
- `module/dracma/src/main/infrastructure/ui/widgets/toast.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/about.zig`
- `module/dracma/src/web/settings.js`
- `module/dracma/src/web/about.js`
- `module/dracma/src/web/components.js` (`Toast`, `Display`)
