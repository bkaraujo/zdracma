# infrastructure/ui/screens

**API pública.** `ui/screens.zig`: `Screens` e `Context`, os namespaces `gate`, `members`, `requests`, `admin`, `preferences` e `reported`, e as `Local*Facade`. Os arquivos da pasta são privados (regra `layer`; o build também não os mostra a quem é de fora).

**Papel.** As telas do app e o que elas compartilham: `screens.zig` (estado e quadro de cada tela; `reset` recomeça tudo quando o livro fecha, para nada passar a outro livro ou usuário), `context.zig` (o que toda tela recebe por quadro: livro, período, hoje, `reports` e `visit` para os relatórios do servidor), `names.zig` (palavras da UI), `account_list.zig` (lista de contas filtrável), `chart.zig` (Plano de contas) e `entry_writes.zig` (a escrita de um lançamento pelas telas, no livro). Subpastas: `form/` (a tela que a opção do menu abre e as partes dela), `dialog/` (o que aparece por cima da tela aberta), `facade/` (portas que trazem os dados da tela), `access/` (as telas de acesso, standalone e client) e `admin/` (Administração).

**Restrições.** Não importa `platform` nem `http/server`. Tela burra (regra do dono): sem validação de negócio aqui, só mostra o que a facade ou o caso de uso devolve. Mensagem de erro nunca mexe no leiaute (`docs/LEIAUTE.md`). Não escreve no domínio direto: usa `shell/actions.zig` (livro local) ou a facade (`facade/`). As linhas do Plano de contas são as do relatório (`form/reported.zig`); a busca dele compara o nome mostrado, que nas raízes não é o gravado. Extrato, a gaveta, Parcelamentos, Plano de contas e Projetos desenham o relatório; o livro local só entra no que grava e nas listas de escolha dos formulários (observado). Percentual sai de `contexts.percent` (ou de `contexts.share`, quando a fração já vem calculada), com o arredondamento do servidor (`Money.shareOf`).

**Textos.** Nenhum texto visível no código: `messages.text`/`messages.fill` (`domain/shared/messages.zig`) com a chave `<área>.ui.*` dos `src/resources/*.properties`, a mesma do cliente web quando o texto é o mesmo.

**Livro sem lançamentos.** As telas mostram zeros, como na web; não há cartão de livro vazio.

**Encaixe na arquitetura.** Camada de apresentação (adaptador de entrada). Cadeia: UI → `facade/` → `application` → `domain`. A navegação não muda sem o protótipo mudar (`navigation_test.zig`).

## Acesso (`access/`, modos standalone e client)

| Arquivo | Papel |
|---|---|
| `gate.zig` | `Gate`: a sessão (o CPF formatado, nome, livro aberto e papel), as fases `sign_in` → `create_user` → `choose` → `open`, os formulários (`Forms`, senha esquecida após o envio), as listas lidas de novo só quando `stale` (arena própria) e `Here` (o que a tela recebe no quadro: ui, tema, scratch, catálogo, toasts). Aviso com texto de `resources/*.properties`: `Here.told(chave, args)`; `Here.tell` só para texto já pronto. `busy`: outro Dracma usa o banco (trava), Tentar de novo chama `facade.claim()`. `expire`: a sessão terminou no servidor, volta a Entrar com o motivo na linha do formulário; `refuse` põe a recusa na linha do formulário, ou expira a sessão se for isso. Sair esvazia todos os formulários; a sessão expirada deixa só o CPF. |
| `entry.zig` | Entrar e Criar usuário, janela inteira, coluna de 400 no meio (protótipo `Entrada`). `labeled` (campo com legenda e dica), `typedCpf` (o campo de CPF formata o que se digita ou cola, `access.typedCpf`, com o cursor depois dos mesmos dígitos) e `refusal` (linha do erro) são usados pelas outras telas de acesso. |
| `ledgers.zig` | Escolher livro (protótipo `Livros`): cabeçalho com quem entrou e Sair, convites (Recusar/Aceitar), cartões dos livros (um por linha, na largura do Novo livro; clique abre), Novo livro. |
| `members.zig` | Livro e membros (tela do menu, protótipo `Livro`): papel, nome do livro (dono e editor salvam), membros (dono tira; os demais saem), Convidar com papel em dropdown de filtro ao vivo, convites pendentes, Apagar livro. Rola com `widgets/scroller.zig`. |
| `confirm.zig` | Diálogo de tirar membro, sair do livro e apagar livro (este pede o nome digitado). |

Regras: toda ação mostra toast; recusas aparecem na linha do formulário, pelo catálogo (`access.*`, `storage.unavailable`). Sair do livro ou apagá-lo volta a Escolher livro. No modo client com `dracma.client.api`, a `Gate` usa a `RemoteAccessFacade` (`infrastructure/http/client/`) e o servidor fora do ar aparece em Entrar; sem `api`, não há `Gate` e o app abre direto no shell, sobre o livro do dispositivo. Testes: `src/test/infrastructure/ui/access_screen_test.zig` (diretório em memória, `memory_access.zig`), referências `access_*.pam`.

## Administração (`admin/`)

`maintenance.zig`: a aba Manutenção (Recalcular totalizadores, com diálogo, perguntado à parte da saúde). `admin.zig` (e `password.zig`, o diálogo Confirme sua senha): a tela do protótipo `Administração`, só para administrador, no rodapé depois de Livro e membros. Confirme sua senha abre o modo (o servidor ou, no standalone, o processo deste computador); no modo, o aviso com Sair do modo administrador, os cartões, requisições por minuto e avisos recentes com nível em dropdown de filtro ao vivo; lê de novo a cada 5 s (também quando a leitura falha) e no Atualizar, sempre no começo da passagem (`prepare`), porque os textos do quadro são do relatório anterior; quando a sessão acaba, por qualquer Sair ou pelo servidor, `Application.gated` encerra o modo também onde ele é guardado (`Administration.reset`). Facade em `application/admin/facade.zig` (local: `facade/local/local_admin_facade.zig`, a senha conferida abrindo uma conexão com o papel; client: `http/client/remote_admin_facade.zig`). No modo client, o cartão Código de cadastro (`signup.zig`, só quando a facade tem `code_fn`): CPF, Gerar código, o código mostrado uma vez em lugar fixo, que sai da tela quando o modo acaba; e o cartão Pausa entre recargas (`pause.zig`, só quando a facade tem `reload_pause_fn`), que chega com o estado do modo. Testes: `src/test/infrastructure/ui/admin_screen_test.zig`.

**Espera.** As telas de acesso e a Administração perguntam pela facade com `Gate.ask` / `Administration.ask`
(`access/requests.zig`, `admin/requests.zig`) e agem em `settle`, quando a resposta chega; nunca chame a facade direto de
uma tela. Diálogo que grava no livro usa `wait.zig`: fica aberto enquanto `Book.writing()` e fecha ou mostra a recusa
quando a resposta chega (ver `shell/AGENTS.md`).

**Tela burra (`of_business`).** Soma de dinheiro e limite de número digitado vêm do domínio.
