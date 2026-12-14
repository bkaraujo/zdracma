# commons

Biblioteca de utilitários para os demais módulos, importada como `commons/<caminho>`. Não depende de `domain`, `server` nem `client`.

| Caminho em `src/main` | O que faz |
|---|---|
| `logger.zig`, `logger/` | log com níveis, filtro por escopo e canais |
| `lang/` | JSON, XML, YAML, HTML e HTMX |
| `serializer/` | documento em árvore, binding e pipeline de leitura e escrita |
| `protocol/http/` | parser, mensagens e servidor HTTP |
| `web/` | rotas, requisição, resposta e erros da API |
| `persistence/` | pool de conexões e driver PostgreSQL |
| `cripto/` | criptografia: SCRAM, AES-CBC, RC4, hash de senha do PDF R6 |
| `pdf/` | texto de PDF em linhas de células com posição (objetos, filtros, cifra padrão, fontes); `text.zig` é a entrada |
| `uuid.zig` | UUID |
| `money.zig` | `Money`: centavos com aritmética (`plus`/`minus` para valores já limitados; `add`/`sub` verificados), comparação, rateio, leitura e escrita por idioma |
| `text.zig`, `latin.zig` | texto digitado: espaços Unicode, comprimento, normalização, composição |
| `i18n.zig`, `i18n/` | idiomas (pt-BR, en-US), mensagens `chave=valor` lidas em execução, formatação de número, dinheiro e data |
| `gtk.zig`, `gtk/` | binding de GTK 4 e GObject (só o client usa; sai na E3.8) |

Detalhes nos `AGENTS.md` das subpastas.
