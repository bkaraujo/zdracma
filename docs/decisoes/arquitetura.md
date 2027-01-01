# Arquitetura

O desenho atual está em [`ARQUITETURA.md`](../ARQUITETURA.md); aqui ficam as escolhas e os motivos.

## Base

| Data | Decisão |
|---|---|
| 13/12/2026 | Zig, sem framework e só com a `std`; construído por agentes de programação. |
| 13/12/2026 | Renderização única: primitivas próprias desenhadas pelo projeto, sem GTK. |
| 15/12/2026 | O desenho não usa emoji, rosca, sombra nem degradê; a letra é a Liberation Sans. |
| 16/12/2026 | Ícones do Font Awesome Free (SVG, não fonte), guardados no `commons`, com crédito na tela Sobre. |
| 16/12/2026 | X11 como reserva onde não há Wayland. |
| 22/12/2026 | Binário musl estático; por isso o teclado (XKB, teclas mortas, Compose) é lido em Zig, sem `libxkbcommon`. Escolhido no lugar do musl dinâmico. |
| 25/12/2026 | Sem Vulkan: "Relatórios no servidor, só CPU". |
| 25/12/2026 | Texto visível e mensagens de erro em `resources`, nunca no código. |
| 25/12/2026 | Regras de negócio e de arquitetura declaradas no código, lidas pelo build e pelo próprio negócio; o build barra o desvio. |
| 31/12/2026 | O domínio repete o padrão do `commons`: um arquivo público por contexto (`domain/<contexto>.zig`), a pasta privada também para os outros contextos (`layer`), tipos separados das funções, sem mudar comportamento, formato em disco nem protocolo. `access` e `admin` vão para `application/`; `config` vai para a raiz. |
| 01/01/2027 | `application` e `infrastructure` seguem o mesmo padrão do domínio: "Faça o mesmo trabalho realizado no domain em application, e em commit separado em infraestrutura". `usecases/` e `ports/` acabam: cada contexto tem os seus casos de uso e as suas portas. Sem mudar comportamento, formato em disco nem protocolo. |
| 01/01/2027 | O domínio não tem dependência cíclica: "em pr separado remova dependência cíclica do domínio". Os tipos e a guarda de orçamentos, projetos e regras de importação descem para o `ledger`, que já os tinha no `Ledger`; `budget`, `projects` e `importing` ficam com as regras. A ordem dos contextos é cobrada pelo `layer`. |

Observado no código (sem decisão dele): Wayland, X11 e D-Bus são falados direto no socket, sem `libwayland-client`.

## Servidor e client

| Data | Decisão |
|---|---|
| 19/12/2026 | Modos `standalone`, `server` e `client`. |
| 19/12/2026 | HTTP/2 com volta para HTTP/1.1. A aplicação só fala HTTP; o HTTPS é de um proxy reverso externo. |
| 19/12/2026 | Conexão de banco por transação, pool compartilhado com o mínimo de conexões. Teste de stress do pool "é de absoluta importância". |
| 19/12/2026 | No `server` o isolamento sobe para o sistema: o banco não sabe quem pede; o filtro HTTP e o caso de uso garantem o usuário. |
| 19/12/2026 | Senha conferida pela aplicação no `server`. |
| 19/12/2026 | `client` e `server` falam só HTTP; o `client` usa HTTPS apenas com HTTP/1.1 (a `std` não negocia o protocolo). A aplicação aceita o estado "servidor fora do ar", aprovado no protótipo. |
| 19/12/2026 | O servidor confere cada mudança recebida; a inválida é recusada (`422`). |
| 19/12/2026 | Gravação do livro com versão (lock otimista): quem chega depois relê. |
| 19/12/2026 | API em Protocol Buffers completo, com protobuf próprio no `commons`: struct anotada, campo desconhecido descartado. |
| 20/12/2026 | Driver de banco que não prende a thread: quem espera IO fica de lado (fibras próprias). |
| 20/12/2026 | O binário do `server` entrega o cliente web, como no Java. |
| 20/12/2026 | Web em jQuery falando o próprio protobuf, sem API JSON. O `wire.js` é gerado na compilação a partir das estruturas em Zig. |
| 24/12/2026 | Gravação sem resposta é conferida relendo o livro, para não ser feita duas vezes. |
| 24/12/2026 | Entrar e Criar usuário só aceitam corpo protobuf; `chunk` malformado é recusado. Versão mínima do PostgreSQL elevada para as com correções de segurança (15.20, 16.16, 17.12, 18.7). |
| 25/12/2026 | Os relatórios (Início, Evolução, Patrimônio e Orçamento) vêm calculados do servidor também para o desktop; ele desenha as próprias telas. |
| 29/12/2026 | Extrato (com a gaveta do lançamento), Parcelamentos, Projetos e Plano de contas também vêm calculados do servidor no `client`: "fazendo o calculo ocorrer somente no servidor usando a tela para visualização". |
| 29/12/2026 | A resposta de uma gravação já traz recalculado o que as telas abertas mostram, e o cliente (desktop e web) não relê nada: "espero que a tela não recarregue de forma alguma". O cálculo continua só no servidor; calcular no cliente e ajustar só a linha editada foram descartados. |
| 30/12/2026 | Pausa de 5 s entre dois F5 da mesma sessão no `server`, para um F5 abusivo não ocupar o servidor; configurável no YAML e em tela. Na web, o F5 adiantado espera e carrega sozinho. |
| 30/12/2026 | Totalizadores por conta e mês no banco (`finance.account_month`), atualizados na gravação de cada lançamento, para o Patrimônio e a Evolução não lerem todas as transações. O recálculo de tudo é manual, na Administração. |
| 30/12/2026 | `finance.account_month` vira o resumo do livro: uma linha por livro, conta e mês, com o realizado, o planejado, as parcelas e os saldos acumulados. As telas leem dele, e a transação "deveria ser usada somente para informações específicas de transação". O saldo é guardado, e um lançamento antigo regrava os meses seguintes: "queremos otimizar a leitura". Cada perna guarda o dia em que conta, com índice. |
| 30/12/2026 | Nenhuma tela do servidor lê o livro inteiro. Início e Projetos leem transações filtradas, não o resumo: transferência entre contas de dinheiro e vínculo com item não aparecem num total por conta. Continuam inteiros a gravação, a revisão da importação e o `/state`, a cópia com que o desktop no `client` decide as gravações. |
| 30/12/2026 | O `standalone` se comporta como o `client` em todas as telas: "o que está mudando é a visualização entre cliente remoto e cliente embarcado. Mas o comportamento deve ser igual". Cada tela lê do banco a tabela de totais e só os lançamentos de que precisa; o livro inteiro só é lido ao abrir e no F5, para decidir as gravações, como o `/state`. |

## Banco

| Data | Decisão |
|---|---|
| 19/12/2026 | Tudo em PostgreSQL. Esquemas próprios `app` e `finance`; o `public` do Java não muda. O `zdracma` tem as próprias migrações, só para a frente; pede PostgreSQL 15+ e um dono com `createrole`. |
| 19/12/2026 | `standalone`: um papel do PostgreSQL por usuário e trava de uso exclusivo do banco. |

## Concorrência

| Data | Decisão |
|---|---|
| 16/12/2026 | Pool genérico de objetos e um pool de threads compartilhado. "De preferência a locks otimistas". Prioridade: estabilidade, desempenho, memória. |
| 20/12/2026 | Fibras próprias para o driver, porque a `std` do Zig 0.17.1 não tem rede assíncrona (PRs #32 a #34). |
| 24/12/2026 | "As conexões http, o pool db, o a interface gtk devem cada uma rodar em threads próprias... não devem congelar a aplicação". "Fluidez e acertividade são prioridade antes do desempenho". |
| 24/12/2026 | Desktop não trava esperando rede, banco ou disco: três filas próprias (exceção à regra de não criar threads). |

## Entrega

| Data | Decisão |
|---|---|
| 22/12/2026 | AppImage com o binário musl estático, o runtime oficial do projeto AppImage fixado por versão e o squashfs escrito em Zig; distribuição em `ReleaseSafe`. |
| 22/12/2026 | Imagens Docker do desktop e do `server` geradas em Zig, sem Dockerfile: sem shell nem libc, usuário sem privilégio, compose com PostgreSQL; nada é publicado em registro. |
| 28/12/2026 | O log leva no nome o modo e a hora de início; o do `standalone` é reiniciado a cada execução (commit). |
| 30/12/2026 | O desktop grava o próprio `.desktop` e o ícone em `~/.local/share` ao iniciar, para a barra de tarefas mostrar o ícone: no Wayland ele não vem da janela, e o Mutter não tem `xdg_toplevel_icon`. O ícone é feito do `docs/logo.jpeg`. |

## Substituídas

| Data | Era | Vale hoje |
|---|---|---|
| 13/12/2026 | Portar para Rust. | Zig (corrigido no mesmo dia). |
| 13/12/2026 | Vulkan, com CPU quando não houver. | Só CPU (25/12). |
| 19/12/2026 | Isolamento pelo PostgreSQL também no `server`. | No `server`, pela aplicação (19/12); o RLS vale no `standalone`. |
| 16/12/2026 | Sem fibras por enquanto. | Fibras próprias no driver (20/12). |
| 21/12/2026 | Alterar as migrações do Java só depois da primeira versão. | Nada é alterado no projeto Java (21/12). |
| 21/12/2026 | Administradores por login (`dracma.admin.logins`). | Por CPF, `dracma.admin.cpfs` (23/12). |
| 28/12/2026 | Plano por etapas em `docs/PLANO.md`. | Removido; vale `ARQUITETURA.md`. |
| 31/12/2026 | Ciclos entre os contextos do domínio, passando só pelas APIs públicas. | Sem ciclo, em ordem cobrada pelo build (01/01/2027). |
