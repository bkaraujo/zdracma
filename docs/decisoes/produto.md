# Produto e negócio

## Objetivo

| Data | Decisão |
|---|---|
| 13/12/2026 | SaaS de finanças pessoais. `zdracma` e `dracma` são provas de conceito com meta de virar produto: "chegar ao ponto de comercialização". |
| 13/12/2026 | Porte para Zig do `dracma` (Java, web em HTML5 e jQuery), inspirado nele. Ordem pedida: desktop primeiro, depois mobile, por fim web. A web foi feita em 20 e 21/12; mobile ainda não. |
| 21/12/2026 | O projeto Java só é consultado, nunca alterado: "O projeto java é fonte de consulta para o oriento zig". |

## Acesso e livros

| Data | Decisão |
|---|---|
| 19/12/2026 | Vários usuários desde já, sem um ver os dados do outro. O livro de contas é o que isola; um usuário pode ser convidado para o livro de outro. Papéis: dono, editor e leitor. |
| 19/12/2026 | Personalização do app e dados financeiros separados. |
| 19/12/2026 | Os dados do Java viram um livro do usuário "na primeira entrada", sem botão. |
| 23/12/2026 | O login é o CPF, não um nome. "O texto pode ser colado com ou sem formatação. A tela exibe sempre formatado. No banco fica sem formatação." CPF de outros membros e de convites aparece mascarado. |
| 24/12/2026 | No `server`, criar usuário exige prova do CPF: código de uso único gerado por um administrador, válido por 24 h. No `standalone` não há código. |
| 24/12/2026 | Administrador inicial no `server`: login `000.000.000-00`, senha no `application.yaml`. |
| 28/12/2026 | O CPF `999.999.999-99` é o usuário de teste: entra, mas não pode ser cadastrado nem convidado. |
| 28/12/2026 | Usuário criado no `standalone` entra também no `server`. |

## Administração

| Data | Decisão |
|---|---|
| 21/12/2026 | Tela de saúde do processo num modo administrador, "uma espécie de web sudo", também no `standalone`. Administradores listados só no `application.yaml`; a senha é pedida de novo e o modo dura 15 minutos, sem renovar com o uso. Desde 23/12 a lista é de CPFs (`dracma.admin.cpfs`). |

## Cálculos e dados

| Data | Decisão |
|---|---|
| 15/12/2026 | Todo valor e percentual com 2 casas decimais. |
| 15/12/2026 | Projetos agrupados em sanfona; projeto pode ser arquivado, deixa de mudar e sai da lista principal. |
| 16/12/2026 | A fatura antiga do BTG não é suportada na importação. |
| 19/12/2026 | Estado inválido é detectado no caso de uso; "Tela deve ser burra". |
| 20/12/2026 | "Os cálculos precisam estar no servidor. O cliente recebe cálculos prontos para não cair em diferenças." |
| 24/12/2026 | Importar arquivo é um pedido comum, sem limite próprio de threads. |

## Em aberto (sem decisão)

- `client`: Extrato, Parcelamentos, Projetos e Plano de contas ainda são calculados no aparelho.
- As telas mostram só `pt_BR`; o `en_US` existe nos arquivos, escolher o idioma não foi decidido.
- Todas as telas do desktop seguem o mesmo mês; o protótipo liga só Extrato e Parcelamentos.
