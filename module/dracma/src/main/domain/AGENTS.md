# domain

Negócio do dracma em Zig puro, usado pela `application` e pela `infrastructure`. Sem UI, web, protocolo nem persistência (regra `layer` do `build.conf`); só pode importar `commons` (não importa `application` nem `infrastructure`).

Bounded contexts em `src/main/domain/`: `shared/` (kernel: `id`, `money`, `refusal`, `messages`), `ledger/` (ex-`accounting`), `budget/`, `projects/`, `reporting/`, `importing/` (regras; a leitura de arquivo está em `infrastructure/importing/`), `replication/` (ex-`event`; o `codec` está em `infrastructure/persistence/`) e `preferences/` (`settings`). Quem usa o app (`access`) e o modo administrador (`admin`) não são negócio e ficam em `application/` (decisão do dono, 31/12/2026). `<contexto>.zig` é a API pública do contexto; a pasta é privada, também para os outros contextos (regra `layer`). Todo contexto pode importar `shared/`. Em `replication/` e `importing/` também: tipos em `types.zig`, funções nos outros arquivos.

**Sem ciclo entre contextos** (pedido do dono, 01/01/2027; linhas `layer` do `build.conf`): `shared` ← `ledger` ← `budget`, `projects`, `reporting` ← `importing` ← `replication`; cada um só importa os que estão antes dele. `budget`, `projects` e `reporting` não se conhecem, `importing` não importa `budget` nem `reporting`, `replication` não importa `reporting`, e `preferences` só importa `shared`. O `ledger` tem o estado inteiro de um dono, inclusive o que é dos outros (`ledger.budgets`, `ledger.projects`, `ledger.rules`): são os tipos e a guarda. As regras sobre eles ficam em `budget`, `projects` e `importing`. Se o `ledger` precisar de algo de outro contexto, o que falta é estado dele, e desce para lá.

## Regras e eventos

Uma regra do domínio só decide: `fn(ledger, scratch, spec) !Outcome(entidade)`; aplicar é `chart.put`, `transactions.put`/`remove`, `removal.apply` (quem orquestra são os casos de uso de `application/`). Os eventos (`replication/`) carregam a entidade inteira.

- `replication.hlc`, `replication.event` (tags do payload são o formato em disco: nunca reusar); o binário canônico é `infrastructure/persistence/codec.zig`.
- `replication.reduce`: ordena por `(hlc, device, id)`, ignora repetidos, aplica sem recusar. Exclusão vence escrita; mudança que faria ciclo mantém o pai; perna em conta excluída segue para o destino, senão a transação vai para a fila de conflitos (`replica.held`); o que foi escrito no mês fechado sem o dispositivo que fechou saber também (`ledger_closed` leva o que ele tinha visto). Descartar um conflito é `conflict_discarded`: só tira da fila; o lançamento como estava no livro fica (`transaction_deleted` apaga os dois).
- `replication.snapshot`: o estado como lista canônica de eventos (compactação e comparação).

## Onde está o quê

- `ledger/`: plano de contas, transações, estorno, fechamento; `ledger.closing`, `ledger.statement` (extrato), `ledger.period` e `ledger.installment` (parcelamentos); `ledger.budgets`, `ledger.projects` e `ledger.rules` guardam os orçamentos, os projetos e as regras de importação do livro.
- `budget`, `preferences/` (preferência do dispositivo; sem evento).
- `reporting`: `reporting.sums`, `.evolution`, `.net_worth` e `.cash_flow`.
- Em `budget/`, `projects/` e `reporting/`: os tipos ficam em `types.zig`; os outros arquivos têm só funções.
- `projects`: `projects.project`, `.item`, `.link`, `.entry` e `.report`; o vínculo com item fica na própria perna (`Leg.item`); quem liga informa a linha (conta + memo), e o estorno herda.
- `importing/` e `infrastructure/importing/`: `reader.zig` (arquivo → `Document`), `layout/` (um por banco), `bank/` (datas, valores, texto, fatura); no domínio, `importing.document`, `.review`, `.rule`, `.history` e `.confirm` (`confirm.confirm` devolve `Changes`; `confirm.changes.apply` grava).

Leitores:

- Posições em pontos imitam o PDFBox do Java; um espaço logo antes do texto inicia a célula (o extrato consolidado do Santander depende disso).
- Lançamento de valor zero é descartado na leitura.
- Conferência principal: a soma das linhas tem de bater com o total declarado; todo leitor o obtém (sem total, o arquivo não é lido), de preferência do resumo, não do próprio detalhe.
- Testes com dados inventados. `docs/sensivel` nunca entra no git; serve só para conferir localmente.
- `src/test/fixtures/<emissor>-<tipo>-<aaaa-mm>.{pdf,csv}` + `.expected`: arquivo inteiro até as linhas. A geometria (posições, corpo da fonte, quebras) copia a de documentos reais; layout novo ou alterado pede fixture tirada da geometria do documento, nunca das colunas que o leitor procura.
- `src/test/fixtures/java/`: o que o dracma Java respondeu (fonte da verdade), gravado por testes só adicionados lá (cópias `ZigFixtureTest.java`, `ZigReadersTest.java` na pasta). `ledger.txt`: livro sintético (`tx`) + extratos, parcelamentos, evolução e patrimônio, reescritos pelo domínio e comparados em `java_fixture_test.zig`; `readers/<nome>.txt`: linhas que o Java leu dos extratos fictícios, iguais aos `.expected`. Mudou regra de conta ou de relatório: a divergência se corrige no Zig. Regravar as fixtures exige rodar esses testes dentro do projeto Java, que não se altera (regra do dono, 21/12/2026): só o dono decide e faz isso. Só dados inventados.
- `src/test/samples.zig` (fora do `all.zig`, não conta na cobertura): em `zig build test`, se houver `docs/sensivel`, lê cada arquivo real; falha se não for lido, se o banco não for o da pasta ou se a soma não bater. Com senha só é conferido com `DRACMA_PDF_PASSWORDS` (separadas por vírgula); sem ela, só é contado (o Zig imprime `failed command` junto do aviso, mesmo passando).
- Fatura (BTG, Santander): pagamento da fatura anterior não vira linha; parcela k cai k − 1 meses depois da compra, nunca após o fechamento (antecipada fica na data escrita); só entra em conta CREDIT; preenche fechamento e vencimento vazios e sinaliza divergência (`Review.cycle`).

## Regras de negócio

Levantadas do dracma Java (`br.comunidade.dracma._0_context`, `_1_application` e a persistência). O código Java é a fonte da verdade.

### Geral

- Limite numérico é declarado com `shared/limit.zig` (`Limit.of`), a regra valida com ele e a tabela `docs/LIMITES.md` acompanha; o build lê e cobra (`of_business`).
- Dinheiro é `Money` (`commons/money.zig`), nunca inteiro solto; `money.zig` do domínio só tem `max_leg` e a recusa da leitura. Maior valor de perna ou item: 9.999.999.999,99.
- Textos: nome/descrição de transação, memo, descrição de item e prefixo de regra até 80; nota 500; nomes de conta, projeto e grupo 60.
- Texto visível nunca é escrito no código: o domínio o pega dos `resources` pela chave, com `messages.text`/`messages.fill` (`shared/messages.zig`), como a saúde e o nome dos papéis em `application/`; erro leva chave de mensagem e parâmetros (mesmas chaves do `messages*.properties` do Java, ex.: `account.name.duplicate`); pt-BR e en-US (E0.4).
- Mensagens em `src/resources/<idioma>.properties`, instaladas ao lado do binário no mesmo caminho relativo do repositório. Onde ficam: `dracma.i18n.directory` do `application.yaml` (o único, na raiz, copiado para o lado do binário; ou o de `DRACMA_CONFIG`). Textos de data, separadores e símbolo de moeda são as chaves `format.*`. Chave nova entra nos dois arquivos, senão o build falha.
- Erros são valores (validação, regra, não encontrado). Recusa não grava nada; cada operação é atômica.
- `ledger` (livro) é a raiz dos dados de um dono.

### Plano de contas (`ledger`)

| Tipo | Natureza | Extrato | Sinal invertido | Balanço | Evolução | Receita |
|---|---|---|---|---|---|---|
| BANK, CASH, CREDIT, BROKER | FINANCE | sim | | | | |
| ASSET, LIABILITY | ACCOUNTING | | | sim | | |
| EQUITY | ACCOUNTING | | sim | | | |
| EXPENSE | ACCOUNTING | | | | sim | |
| INCOME | ACCOUNTING | | sim | | sim | sim |

- Árvore com 5 raízes fixas: ASSET, LIABILITY, EQUITY, INCOME, EXPENSE. Sequência por livro.
- Conta financeira (FINANCE) nunca é pai. O tipo contábil dela é o do pai.
- **Grupo** de uma conta: a conta de 1º nível (logo abaixo da raiz) à qual pertence.
- Criar: nome com 2+ caracteres, pai obrigatório, nome único entre irmãs (ignora acento e caixa).
- Editar: raiz continua sem pai; sem ciclo; conta com filhas não vira financeira.
- Inativar: raiz não. Inativa (ela ou um ancestral) está **congelada**: não recebe transação nova nem é trazida para uma; as que já a usam continuam editáveis, estornáveis e removíveis.
- Excluir: raiz não; leva as subcontas. Se há transações, exige conta de destino: fora da subárvore, ACCOUNTING, sem filhas, não congelada. Recusado se alguma delas for até o mês fechado, ou se um lançamento ficaria com o destino de um lado e do outro (`account.rebase.repeated`).

### Transações em partidas dobradas (`ledger`)

- Perna: conta, direção (entra/sai), valor **positivo**, parcela, vencimento, realizada, memo (item de compra, 2+ caracteres).
- 2+ pernas; entra = sai; ao menos uma em ASSET/LIABILITY (pelo tipo contábil); a mesma conta não é origem e destino.
- Criar exige descrição; nome (texto original) é opcional e nunca muda. Editar aceita sem descrição se houver nome.
- **Nome efetivo** = descrição, ou o nome (texto original) se não houver descrição: `Transaction.shown()`. É o que toda tela mostra, nos três modos (pedido do dono, 29/12/2026); a busca do extrato também acha pelo nome original.
- Data da compra é a exibida no extrato. **Data efetiva** da perna = vencimento, ou data da compra se à vista; vale para saldo, período, relatórios e fechamento.
- Não realizada = planejada: aparece no extrato, não entra em saldo. A marca pode ser por perna; mudar a da transação prevalece.

### Parcelamento

- 2 a 999 parcelas; exatamente uma origem e um destino; ao menos 1 centavo por parcela.
- Um par de pernas por parcela, somando zero. Valor = total ÷ parcelas truncado no centavo; a sobra vai na primeira gravada (100,00 em 3 = 33,34 + 33,33 + 33,33).
- Vencimento = compra + (n − 1) meses; mês curto usa o último dia. Vencimento gravado (antecipação do banco) é preservado nas edições.
- Vista a partir da parcela k: grava só k..N; data da compra = data vista − (k − 1) meses.
- Editar mantém nome, data e parcelas. Com as duas pernas da compra: mesmo total mantém o valor de cada parcela; total novo redistribui. Ou perna a perna: cada parcela zera e tem um só vencimento.
- Parcelas novas só depois da última, em sequência, e nunca em compra no cartão (origem CREDIT). No cartão, todas as parcelas usam as mesmas contas.
- Reenviar uma parcela com outro valor muda só o par dela; a dividida em várias contas é recusada.
- Compra à vista não ganha número de parcela na edição.

### Estorno e reembolso

- **Estorno** de parcela inteira: pernas espelhadas (direção oposta) na data do crédito. Parcela estornada não pode mudar de valor.
- **Reembolso** de item: valor qualquer, na data do crédito, sem parcela; sai da conta do item (mesmo memo) e volta para a conta que pagou. Soma das parcelas estornadas e dos reembolsos ≤ valor da compra (`Transaction.overBack`), também na edição e no que vem de fora.
- Situação: nenhum, parcial (inclui só reembolso) ou total. O valor da transação não diminui com estorno.

### Fechamento

- Fechar um mês bloqueia criar, reescrever ou remover perna com data efetiva até o último dia dele (estorno e reembolso também). Fechar outro mês move o limite; fechar "nenhum" reabre. O mês fechado é de 1 a 12, de um ano de 1 a 9999 (`closing.periodRefusal`). A edição conta pelas datas de antes e pelas novas: não leva um lançamento para dentro do mês fechado.
- Exceção: compra parcelada pode ser reescrita se data, textos, marca de realizada e parcelas fechadas ficam iguais; parcela ainda aberta pode ser reenviada.
- Vínculo de perna fechada com item de projeto não muda.

### Extrato e saldos

- Só contas com extrato; inclui subcontas; por mês ou ano.
- Entrada aumenta o saldo e saída diminui, exceto em INCOME e EQUITY.
- Saldo inicial = realizadas antes do período; "pendente" = planejadas antes; final = inicial + aumentos + reduções.
- Mais recente primeiro pela data da compra. Contrapartes = contas fora do escopo.
- Mês padrão: o da última transação até o fim do mês atual; sem nenhuma, o atual.

### Orçamento (`budget`)

- Um por ano (1900–9999) e livro; salvar substitui tudo.
- Item: conta **folha** sob INCOME ou EXPENSE, mês, valor > 0; um por conta e mês. Vazio ou zero não planeja.
- Previsto × realizado: realizado vem do relatório de evolução do ano.
- Conta excluída: os valores vão para a conta de destino se ela for orçável; senão somem.

### Projetos (`projects`)

Projeto é um planejamento simples, sem a formalidade do orçamento: sem datas. O vínculo é por perna porque uma mesma compra (mercado, por exemplo) pode levar coisas para mais de um projeto.

- Projeto e grupo de projetos: nome obrigatório, gravado composto (NFC) e único (ignora caixa). Projeto em no máximo um grupo; excluir o grupo não exclui projetos.
- Item: descrição 2–80, conta de despesa (abaixo da raiz), valor esperado > 0.
- O vínculo é por **perna**: cada perna em no máximo um item; uma transação pode tocar vários projetos. Estorno e reembolso seguem o item da perna original.
- "Novo item" a partir de uma linha: nome = memo, senão descrição, senão nome; conta = a despesa de maior valor; esperado = o gasto em despesas; recusado se não houver despesa.
- Excluir item ou desvincular: a perna sai do projeto, a transação fica. Excluir projeto: itens somem. Excluir a conta: itens dela somem (recusado se algum for de projeto arquivado).
- Usado = pernas realizadas em contas de despesa. A tela mostra previsto e usado por item e por grupo de despesa (omite grupos zerados).

### Relatórios (`reporting`)

- Saem de somas por conta e mês pela data efetiva; o valor de uma conta inclui o das subcontas; período de 1+ meses.
- **Evolução**: receitas e despesas mês a mês, realizado ou com planejado; a raiz de receita é a base dos percentuais.
- **Patrimônio líquido**: realizado; por mês, saldo anterior, entradas, saídas e saldo final de ASSET e LIABILITY (passivo lido como dívida). PL = ativo − passivo.
- **Gasto do projeto**: realizado, por grupo de despesa.

### Importação (`importing`)

- Emissores: BTG, Sicoob, Santander, Flash. Layout desconhecido é recusado, nunca adivinhado. Total declarado confere com a soma das linhas.
- Linha: data, nome do banco, valor (negativo = saída).
- Conta alvo: com extrato e não congelada; sugerida a que tem o emissor no nome.
- Situação: **fechada** (mês fechado), **duplicada** (já há na conta tantas linhas de mesma data, valor e nome; ou crédito já lançado como estorno de mesma data e valor) ou **nova**.
- Categoria proposta: regra, senão histórico, senão nenhuma; conta inativa (ou sob uma inativa) nunca é proposta.
- Chave do nome no histórico: sem acento, maiúsculas, só palavras de 2+ letras, sem o prefixo da maquininha (IFD, PAG, PG, EC, MP).
- Regra (na tela, Prefixo): prefixo de 3–80, composto (NFC), maiúsculo, único; dá descrição, categoria e anotação, ao menos uma; categoria ativa abaixo de uma raiz (a que ficou inativa depois continua na regra que já a tinha, e não é proposta); vence o maior prefixo; conta toda linha importada em que valeu. Conta excluída sai da regra, que sai junto se não sobrar nada.
- Confirmação: tudo ou nada; só linhas novas; gera transação de 2 pernas com o nome do banco, cortado em 80 caracteres (sem descrição, repete o nome) e a anotação da regra.
- Crédito pode estornar compra paga pela conta nos 12 meses anteriores: parcela inteira se os itens somam o crédito; senão reembolso de item com memo e valor ≥ crédito. Inteiras primeiro, depois as mais recentes. Compra de projeto arquivado, ou cujo crédito passaria do valor pago com o já devolvido, não é oferecida.

### Configurações

- `DURATION_TOAST` (3) e `DURATION_HIGHLIGHT` (5): segundos inteiros de 1 a 60; `TOAST_POSITION` (6): onde os avisos aparecem, 1 a 3 no alto e 4 a 6 embaixo, da esquerda para a direita; `TOAST_LIMIT` (3): quantos avisos ao mesmo tempo, 1 a 5; `SCROLL_FACTOR` (1): quantas vezes mais a roda do mouse rola, 1 a 10; `FONT_SIDE` e `FONT_SCREENS` (14): a fonte da barra lateral e a das telas, em px, 10 a 24. Ausente ou inválido usa o padrão; nome desconhecido é recusado.
- Regra do dono: toda ação feita mostra um aviso (toast) configurável em posição, tempo e quantidade (as três chaves acima).
