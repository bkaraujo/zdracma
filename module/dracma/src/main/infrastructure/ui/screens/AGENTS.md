# infrastructure/ui/screens

**Papel.** As telas do app e o que elas compartilham: `screens.zig` (estado e quadro de cada tela), `context.zig` (o que toda tela recebe por quadro: livro, período, hoje, `source`/`shown` do Plano de contas), `names.zig` (palavras da UI), `account_list.zig` (lista de contas filtrável) e `chart.zig` (Plano de contas). Subpastas: `form/` (a tela que a opção do menu abre e as partes dela), `dialog/` (o que aparece por cima da tela aberta), `facade/` (portas que trazem os dados da tela) e `access/` (as telas de acesso do modo standalone).

**Restrições.** Não importa `platform` nem `http/server`. Não escreve no domínio direto: usa `shell/actions.zig` (livro local) ou a facade (`facade/`). O Plano de contas só lê a cópia da facade dentro de `chart.zig`.

**Encaixe na arquitetura.** Camada de apresentação (adaptador de entrada). Cadeia: UI → `facade/` → `application/usecases` → `domain`. A navegação não muda sem o protótipo mudar (`navigation_test.zig`).

## Acesso (`access/`, modo standalone)

| Arquivo | Papel |
|---|---|
| `gate.zig` | `Gate`: a sessão (login, nome, livro aberto e papel), as fases `sign_in` → `create_user` → `choose` → `open`, os formulários (`Forms`, senha esquecida após o envio), as listas lidas de novo só quando `stale` (arena própria) e `Here` (o que a tela recebe no quadro: ui, tema, scratch, catálogo, toasts). `busy`: outro Dracma usa o banco (trava), Tentar de novo chama `facade.claim()`. |
| `entry.zig` | Entrar e Criar usuário, janela inteira, coluna de 400 no meio (protótipo `Entrada`). `labeled` (campo com legenda e dica) e `refusal` (linha do erro) são usados pelas outras telas de acesso. |
| `ledgers.zig` | Escolher livro (protótipo `Livros`): cabeçalho com quem entrou e Sair, convites (Recusar/Aceitar), cartões dos livros (clique abre), Novo livro. |
| `members.zig` | Livro e membros (tela do menu, protótipo `Livro`): papel, nome do livro (dono e editor salvam), membros (dono tira; os demais saem), Convidar com papel em dropdown de filtro ao vivo, convites pendentes, Apagar livro. Rola com `widgets/scroller.zig`. |
| `confirm.zig` | Diálogo de tirar membro, sair do livro e apagar livro (este pede o nome digitado). |

Regras: toda ação mostra toast; recusas aparecem na linha do formulário, pelo catálogo (`access.*`, `storage.unavailable`). Sair do livro ou apagá-lo volta a Escolher livro. No modo cliente não há `Gate`: o app abre direto no shell. Testes: `src/test/infrastructure/ui/access_screen_test.zig` (diretório em memória, `memory_access.zig`), referências `access_*.pam`.
