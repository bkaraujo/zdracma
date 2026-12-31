# Produto e negócio

## Objetivo

| Data | Decisão |
|---|---|
| 13/12/2026 | SaaS de finanças pessoais. `zdracma` e `dracma` são provas de conceito com meta de virar produto: "chegar ao ponto de comercialização". |
| 13/12/2026 | Porte para Zig do `dracma` (Java, web em HTML5 e jQuery), inspirado nele. Ordem pedida: desktop primeiro, depois mobile, por fim web. A web foi feita em 20 e 21/12; mobile ainda não. |
| 21/12/2026 | O projeto Java só é consultado, nunca alterado: "O projeto java é fonte de consulta para o oriento zig". |

## Escopo

| Data | Decisão |
|---|---|
| 14/12/2026 | O plano de porte parte do que o Java já tem: "Lá já tem o negócio implementado". Partidas dobradas, plano de contas em árvore com 9 tipos, parcelamentos, estorno, fechamento de mês, orçamento anual por conta e mês, projetos com itens, importação de BTG, Sicoob, Santander e Flash (CSV e PDF) e regras de categoria. |
| 15/12/2026 | Lançamento é "previsto" ou "realizado", no lugar de pago ou pendente. Sem tela de assinaturas. A importação é de PDF e CSV, não OFX. |
| 15/12/2026 | A tela inicial é o fluxo de caixa das contas de banco e dinheiro; o cartão conta quando a fatura é paga. O painel de últimos lançamentos saiu em 16/12 (PR #19). |

## Acesso e livros

| Data | Decisão |
|---|---|
| 19/12/2026 | Vários usuários desde já, sem um ver os dados do outro. O livro de contas é o que isola; um usuário pode ser convidado para o livro de outro. Papéis: dono, editor e leitor. |
| 19/12/2026 | Personalização do app e dados financeiros separados. |
| 19/12/2026 | Os dados do Java viram um livro do usuário "na primeira entrada", sem botão. |
| 19/12/2026 | Criar usuário pode ser desligado na configuração do servidor. A sessão expira após 30 minutos sem uso. |
| 19/12/2026 | Quem não é membro de um livro recebe "não existe" (`404`); o leitor que tenta gravar recebe `403`. |
| 23/12/2026 | O login é o CPF, não um nome. "O texto pode ser colado com ou sem formatação. A tela exibe sempre formatado. No banco fica sem formatação." CPF de outros membros e de convites aparece mascarado. Os dígitos verificadores são conferidos e CPF de dígitos repetidos é recusado. Não havia usuários antigos a converter. |
| 24/12/2026 | No `server`, criar usuário exige prova do CPF: código de uso único gerado por um administrador, válido por 24 h. No `standalone` não há código. |
| 24/12/2026 | Administrador inicial no `server`: login `000.000.000-00`, senha no `application.yaml`; sem a senha (ausente ou vazia), ele fica bloqueado. |
| 28/12/2026 | O CPF `999.999.999-99` é o usuário de teste: entra, mas não pode ser cadastrado nem convidado. |
| 28/12/2026 | Usuário criado no `standalone` entra também no `server`. |

## Administração

| Data | Decisão |
|---|---|
| 21/12/2026 | Tela de saúde do processo num modo administrador, "uma espécie de web sudo", também no `standalone`. Administradores listados só no `application.yaml`; a senha é pedida de novo e o modo dura 15 minutos, sem renovar com o uso. Ninguém vira administrador pelo app. Para quem não é administrador a tela não existe (`404`); sem o modo ligado, `403`. No menu, fica entre Configuração e Sair. Desde 23/12 a lista é de CPFs (`dracma.admin.cpfs`). |

## Cálculos e dados

| Data | Decisão |
|---|---|
| 15/12/2026 | Todo valor e percentual com 2 casas decimais. |
| 15/12/2026 | Projetos agrupados em sanfona, porque a lista só cresce; projeto pode ser arquivado, deixa de mudar e sai da lista principal. |
| 16/12/2026 | A fatura antiga do BTG não é suportada na importação. |
| 19/12/2026 | Estado inválido é detectado no caso de uso; "Tela deve ser burra". |
| 20/12/2026 | "Os cálculos precisam estar no servidor. O cliente recebe cálculos prontos para não cair em diferenças." |
| 24/12/2026 | Limites de negócio declarados no domínio, lidos pelo próprio negócio e conferidos pelo build (até 999 parcelas, por exemplo); há teto também para o tamanho do que o cliente envia. |
| 24/12/2026 | Conta usada por item de projeto arquivado não pode ser excluída. |
| 25/12/2026 | Textos em `pt_BR` e `en_US`, fora do código. |
| 24/12/2026 | Importar arquivo é um pedido comum, sem limite próprio de threads. |
| 29/12/2026 | O plano de contas tem no máximo 3 níveis, contando a raiz: "não deve ser possível cadastrar 4to nível de conta". O que já estava mais fundo continua lido, renomeado e trazido para cima. |
| 31/12/2026 | O prefixo de importação dá à linha descrição, categoria e anotação, cada uma opcional e ao menos uma preenchida; vale o prefixo mais longo, e sem categoria nele ela vem do histórico. Regras aprovadas pelo dono. |

## Em aberto (sem decisão)

- As telas mostram só `pt_BR`; o `en_US` existe nos arquivos, escolher o idioma não foi decidido.
- Todas as telas do desktop seguem o mesmo mês; o protótipo liga só Extrato e Parcelamentos.
