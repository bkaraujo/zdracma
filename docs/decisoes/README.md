# Memória de decisões

Por que o `zdracma` é como é: decisões de arquitetura e de negócio do dono, com data. Levantadas em 28/12/2026 das conversas do
projeto, dos PRs, dos commits, do protótipo e dos documentos.

| Arquivo | Assunto |
|---|---|
| [produto.md](produto.md) | Objetivo e regras de negócio |
| [arquitetura.md](arquitetura.md) | Linguagem, desenho, modos, servidor, banco e entrega |
| [interface.md](interface.md) | Protótipo, leiaute e comportamento das telas |
| [processo.md](processo.md) | Como o trabalho é feito: testes, build, Git e CI |

Esta pasta é histórico e motivo. A regra em vigor continua em [`ARQUITETURA.md`](../ARQUITETURA.md),
[`PADROES.md`](../PADROES.md), [`LEIAUTE.md`](../LEIAUTE.md), [`features/`](../features/) e nos `AGENTS.md`.

## Como registrar

- Decisão nova entra no mesmo PR da mudança: data, o que foi decidido, o motivo quando dito e, se houver, o que ela substitui.
- Só entra o que o dono decidiu ou aprovou. Pergunta sem resposta vai em "Em aberto"; o que só se lê no código vai marcado
  como observado. "(commit)" marca o que vem só do histórico do Git, sem conversa registrada.
- Decisão trocada não é apagada: passa para "Substituídas", no fim do arquivo, apontando a que vale.

"Palavras do dono" aparecem entre aspas, como foram escritas.
