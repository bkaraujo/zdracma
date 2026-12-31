# Configuração e avisos

A tela Configuração tem duas abas: Geral, onde ela abre (cartões Avisos e Exibição), e Sobre (programa, dados, fonte, ícones e valores). Sobre não é item do menu (pedido do dono, 29/12/2026).

Configuração abre pelo ícone de engrenagem ao lado do tema, no rodapé do menu; com sessão, o ícone de Sair fica depois dele (pedido do dono, 29/12/2026).

Toda ação mostra um aviso, que some no tempo configurado ou no clique do "×"; a linha no rodapé dele encolhe e marca o tempo que ainda fica visível (pedido do dono, 29/12/2026). A tela Configuração define posição, tempo e quantos aparecem.

Trocar o tema, no rodapé, mostra o aviso "Tema alterado"; se o desktop não conseguir gravar, o aviso diz isso.

**Onde ficam** (pedido do dono, 30/12/2026). As preferências e o tema (`THEME`) são de quem entrou: ficam em `app.user_preference`, no `client`, na web e no `standalone`, e valem em qualquer aparelho.

- Ao entrar, as da conta tomam o lugar das do aparelho. O que a conta não tem fica como está no aparelho.
- O que muda na sessão é gravado na conta, só o que mudou; a fonte do Ctrl + scroll, 500 ms depois de a roda parar. Se a gravação falhar, um aviso diz o motivo.
- O aparelho guarda uma cópia, para antes de Entrar e para quando a conta não puder ser lida: `settings.txt` e `theme.txt` no desktop, `localStorage` na web. O `client` sem servidor só tem essa.

No cartão Exibição (pedido do dono, 28/12/2026):

- Aceleração do scroll do mouse (`SCROLL_FACTOR`, 1 a 10, padrão 1): multiplica o que a roda move, em tabelas e em tudo o que rola.
- Fonte da barra lateral e fonte das telas (`FONT_SIDE`, `FONT_SCREENS`, 10 a 24 px, padrão 14): o tamanho do texto do corpo. Títulos, linhas e larguras daquela parte acompanham na mesma proporção, para nada ser cortado.
- Ctrl + scroll muda na hora a fonte do que está sob o mouse (barra lateral ou telas), 1 px por passo, sem aviso, e fica guardado. Na web substitui o zoom do navegador pelo mouse (Ctrl e `+`/`-` seguem do navegador).

## Caminhos

Na ordem em que as funções rodam: cada passo é chamado pelo anterior, pela mesma função que chamou o anterior ou por uma fila. O build confere que cada `arquivo:função` existe (regra `code_paths`), não a ordem.

**Web**

- **Entrar:** `components.js:load` → `GET /api/v1/settings` → `access_routes.zig:settings` → `preferences_use_case.zig:load` → `server_access_directory.zig:settings`; na volta, `components.js:take`
- **Salvar:** `settings.js:saving` → `POST /api/v1/settings` → `access_routes.zig:keepSettings` → `preferences_use_case.zig:keep` → `preferences/settings.zig:checked` → `server_access_directory.zig:keepSettings`; na volta, `components.js:take`
- **Trocar o tema:** `components.js:keep` → `POST /api/v1/settings`, como em Salvar
- **Mudar a fonte com Ctrl+roda:** `components.js:resize` → `components.js:step` → `components.js:apply`; parada a roda, `components.js:rest` → `components.js:keep`
- **Mostrar aviso:** `components.js:show`

**Desktop**

- **Abrir o app:** `ui/run.zig:runWith` → `form/preferences.zig:load` → `settings_file.zig:load`
- **Entrar:** `shell/app.zig:pass` → `shell/account.zig:follow` → `local_access_facade.zig:settings` (standalone) ou `remote_access_facade.zig:settings` (client) → `form/preferences.zig:take`
- **Gravar na conta o que mudou:** `shell/account.zig:follow` → `form/preferences.zig:changes` → `local_access_facade.zig:keepSettings` → `postgres_access_directory.zig:keepSettings` (standalone) ou `remote_access_facade.zig:keepSettings` (client)
- **Salvar:** `form/preferences.zig:saveNotices` ou `form/preferences.zig:saveDisplay` → `preferences/settings.zig:set` → `form/preferences.zig:keep` → `form/preferences.zig:store` → `settings_file.zig:save`
- **Mudar a fonte com Ctrl+roda:** `shell/app.zig:onEvent` → `shell/app.zig:resize` → `form/preferences.zig:step`; parada a roda, `form/preferences.zig:settle` → `form/preferences.zig:store`
- **Trocar o tema:** `form/preferences.zig:keepTheme` → `settings_file.zig:saveTheme`
- **Mostrar aviso:** `toast.zig:push` guarda; a cada quadro, `toast.zig:describe` desenha e `toast.zig:expire` tira os vencidos

## Código

- `module/dracma/src/main/domain/preferences.zig` e `preferences/`
- `module/dracma/src/main/application/ports/account_settings.zig`
- `module/dracma/src/main/infrastructure/ui/shell/account.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/preferences.zig`
- `module/dracma/src/main/infrastructure/ui/shell/input.zig` e `app.zig` (`resize`)
- `module/dracma/src/main/infrastructure/ui/widgets/toast.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/about.zig`
- `module/dracma/src/web/settings.js`
- `module/dracma/src/web/about.js`
- `module/dracma/src/web/components.js` (`Toast`, `Display`, `Account`)
