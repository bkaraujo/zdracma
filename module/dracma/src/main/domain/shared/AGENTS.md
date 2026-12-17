# domain/shared

**Papel.** Tipos e regras comuns a todos os contextos: `date`, `id` (16 bytes v4), `money`, `refusal` (erro de negócio como valor: chave + parâmetros) e `messages` (catálogo das mensagens por chave).

**Restrições.** Não depende de nenhum outro contexto; nada daqui conhece `application` ou `infrastructure`. Mensagens ficam em `src/resources/*.properties` (pt_BR e en_US devem ter as mesmas chaves: o build falha se diferirem).

**Encaixe na arquitetura.** Base de todo o `domain`; a `Refusal` é como o negócio recusa e a UI traduz pela chave.
