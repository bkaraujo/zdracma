# domain/shared

**API pública.** `domain/shared.zig`: um namespace por assunto (`shared.id`, `shared.limit`, `shared.messages`, `shared.money`, `shared.refusal`). Os arquivos de `shared/` são privados (regra `layer`). Em cada assunto, `<assunto>.zig` é a interface, `<assunto>/types.zig` tem os tipos e os demais arquivos, só funções; `messages` e `money` são um arquivo só.

**Papel.** Tipos e regras comuns a todos os contextos: `id` (16 bytes v4), `money`, `refusal` (erro de negócio como valor: chave + parâmetros) `messages` (catálogo das mensagens por chave) e `limit` (limite de negócio declarado, que o build lê; `docs/LIMITES.md`).

Datas vêm de `commons/time.zig` (`time.date`). Do `time`, o domínio só usa `date`: relógio (`clock`), calendário do aparelho (`calendar`) e fuso (`zone`) são barrados pelo `ban` do `build.conf`, e o dia de hoje chega por parâmetro.

**Restrições.** Não depende de nenhum outro contexto; nada daqui conhece `application` ou `infrastructure`. Mensagens ficam em `src/resources/*.properties` (pt_BR e en_US devem ter as mesmas chaves: o build falha se diferirem).

**Encaixe na arquitetura.** Base de todo o `domain`; a `Refusal` é como o negócio recusa e a UI traduz pela chave.
