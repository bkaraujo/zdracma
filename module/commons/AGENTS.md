# commons

Biblioteca de utilitários para os demais módulos, importada como `commons/<caminho>`. Não depende de `dracma` (regra `layer`).

| Caminho em `src/main` | O que faz |
|---|---|
| `logger.zig`, `logger/` | log com níveis, filtro por escopo e canais |
| `concurrency/` | atômicos, fila sem trava, pool de threads, reator (`epoll`), tarefa periódica, pool de objetos |
| `process/` | sinais do processo (`signals.zig`: bloquear e esperar SIGINT/SIGTERM) |
| `lang/` | JSON, XML, YAML, HTML e HTMX |
| `serializer/` | documento em árvore, binding e pipeline de leitura e escrita |
| `protobuf.zig`, `protobuf/` | Protocol Buffers (proto3, binário) sobre structs Zig anotadas com os números dos campos |
| `protocol/http/` | parser, mensagens, servidor e cliente HTTP (1.1, e 2 por conhecimento prévio, com fallback para 1.1 no cliente) |
| `protocol/http2/` | HTTP/2: HPACK, Huffman, quadros, sessão do servidor e conexão do cliente |
| `web/` | rotas, requisição, resposta e erros da API, arquivos estáticos do cliente web |
| `persistence/` | driver PostgreSQL, pool de conexões (com teste de stress obrigatório, ver `pooling/AGENTS.md`) e repositório genérico de uma tabela |
| `cripto/` | criptografia: SCRAM, AES-CBC, RC4, hash de senha do PDF R6 |
| `pdf/` | texto de PDF em linhas de células com posição (objetos, filtros, cifra padrão, fontes); `text.zig` é a entrada; o arquivo vem de fora: índice e tamanho lidos dele são conferidos antes do uso, e o que não fecha é `error.Unreadable` (observado) |
| `uuid.zig` | UUID |
| `clock.zig` | relógio monotônico em µs, sem alocar nem `Io`; `Stopwatch` marca trechos e loga o tempo (só em debug; em release não faz nada) |
| `money.zig` | `Money`: centavos com aritmética (`plus`/`minus` para valores já limitados; `add`/`sub` verificados), comparação, rateio, leitura e escrita por idioma |
| `text.zig`, `latin.zig` | texto digitado: espaços Unicode, comprimento, normalização, composição |
| `icons.zig`, `icons/` | todos os ícones do Font Awesome Free 7.3.1 (solid, regular, brands), busca por nome ou apelido; `icons/outline.zig` dá o contorno em quadráticas (y para cima, quadrado de 640). Dados gerados por `build/fontawesome/update.zig` do pacote npm; licença em `icons/LICENSE.txt` (ícones CC BY 4.0: quem os mostra dá o crédito `icons.attribution`) |
| `i18n.zig`, `i18n/` | idiomas (pt-BR, en-US), mensagens `chave=valor` lidas em execução, formatação de número, dinheiro e data |

Detalhes nos `AGENTS.md` das subpastas.
