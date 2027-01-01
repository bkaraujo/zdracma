# application/access

**API pública.** `application/access.zig`, com os namespaces `access.reload`, `access.signup_code` e `access.directory`. Os arquivos de `access/` são privados (regra `layer`): `types.zig` (tipos e limites), `role.zig`, `cpf.zig`, `form.zig`, `signup_code.zig`, `reload.zig`, o caso de uso (`use_case/`) e as portas (`directory/`, `facade/`).

**Papel.** Quem usa o app e em que livro: papéis (`Dono`, `Editor`, `Leitor`), o que as telas Entrar, Escolher livro e Livro e membros mostram (livros, membros, convites) e o que um formulário confere antes de ir ao banco (CPF, senha, nome do livro, papel do convite).

**Login por CPF** (decisão do dono, 23/12/2026: "Faça o usuário de acesso ser por CPF e não por nome"; não havia usuários antes). O login é o CPF, guardado só com os 11 dígitos (`cpf_len`; `app.app_user.txt_cpf`); no standalone, também o nome do papel do PostgreSQL. Palavras do dono: "O texto pode ser colado com ou sem formatação. A tela exibe sempre formatado. No banco fica sem formatação".
- `cpfDigits` tira os pontos e o traço (e espaços em volta) e recusa outro caractere; `validCpf` confere os dois dígitos verificadores e recusa os 11 iguais; `validCpfText` faz os dois. Quem chama é o caso de uso (a tela é burra).
- `signInText` (Entrar) aceita, além de um CPF válido, dois logins que não são CPF: `initial_admin_cpf` (000.000.000-00) e `test_cpf` (999.999.999-99), o usuário de teste que o dono mandou gravar direto no banco com os cenários de teste (28/12/2026). Criar usuário, código e convite continuam a recusar os dois.
- Para a tela: `shownCpf` (`000.000.000-00`), `maskedCpf` (`***.000.000-**`, o CPF dos outros membros e dos convites, escolha do dono em 23/12/2026) e `typedCpf` (o campo formata enquanto se digita ou cola: `123.4`, como no protótipo). `Shown` guarda o texto por valor; `User.shown` é o CPF da sessão formatado.

**Restrições.** Puro: não fala com banco. Quem vê e grava o quê é decidido no PostgreSQL (RLS e funções de `finance`, ver `infrastructure/persistence/schema/`); aqui só se recusa o que nem precisa ir ao banco. `checkNewUser` e `checkInvite` não olham o CPF: o caso de uso confere com `validCpfText` (`access.login.invalid`). No modo `server`, onde o banco não sabe quem pede, `Actor` (usuário, livro e papel que o filtro achou) e `Need` (ler, gravar, gerir) dizem o que o caso de uso deixa fazer.

**Caso de uso** (`AccessUseCase`, em `use_case/`): entrar e sair, criar usuário, livros, convites, membros, renomear e apagar livro, e na primeira entrada a importação do Java (`importLegacy`, livro "Dracma Java"). Confere o formulário e traduz as recusas da porta em `Refusal` com chave `access.*`. O login é o CPF: aceita com ou sem pontos e traço, confere os dígitos verificadores, passa à porta só os 11 dígitos e devolve o CPF pronto para a tela, o da sessão em `User.shown`, os membros com o do próprio inteiro e os outros mascarados, os convites mascarados.

**Portas.**
- `access.directory` (saída): `AccessDirectory`, usuários, livros, membros e convites, e quem é o usuário da sessão. `signIn` abre a sessão com o papel Postgres do próprio usuário; recusas voltam como `Refused` = `NotFound`, `AlreadyExists`, `Denied`; `importLegacy` traz os dados do Java na primeira entrada.
- `AccessFacade` (entrada): o que as telas de acesso pedem. Fica aqui porque a UI (local) e `infrastructure/http/client/` a implementam, e `http/` não importa `ui/`.

**Encaixe na arquitetura.** Usado pelas telas de acesso e pelas rotas de acesso do servidor; `admin` usa o CPF daqui.

**Nomes.** Os limites (`name_max`, `ledger_name_max`) contam caracteres, como as colunas do banco. Criar e renomear recusam o nome de outro livro do usuário; apagar compara o que foi digitado com o nome que o diretório tem agora, não com um que o cliente mande.

**Código de cadastro** (`signup_code.zig`; achado da análise estática, protótipo aprovado pelo dono em 24/12/2026). No modo `server`, Criar usuário pede um código de uso único que um administrador gera para aquele CPF: 8 caracteres sem `0 O 1 I L`, mostrados `XXXX-XXXX`, digitados com ou sem traço, em qualquer caixa; vale 24 h; só o SHA-256 é guardado. No standalone não há código: quem cria usuário ali já tem a senha do dono do banco.

**Pausa entre recargas** (`reload.zig`; pedido do dono, 30/12/2026). No modo `server`, uma sessão só recarrega (F5) de novo quando a pausa termina: 5 s por padrão, de 1 a 60, do YAML ou da Administração. A recusa diz os segundos que faltam, contando inteiro o já começado.
