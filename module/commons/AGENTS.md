# commons

Biblioteca de utilitários para os demais módulos, importada como `commons/<caminho>`. Não depende de `dracma` (regra `layer`).

| Caminho em `src/main` | O que faz |
|---|---|
| `logger.zig`, `logger/` | log com níveis, filtro por escopo e canais; `logger.zig` é a API pública, `logger/` é privado (regra `layer`) |
| `concurrency.zig`, `concurrency/` | atômicos, pool de threads, reator (`epoll`), fibras, socket, tarefa periódica, pool de objetos; `concurrency.zig` é a API pública, `concurrency/` é privado (regra `layer`) |
| `process.zig`, `process/` | o processo: `process.signals` bloqueia e espera SIGINT/SIGTERM; `process/` é privado (regra `layer`) |
| `lang/` | JSON, XML, YAML, HTML, HTMX, CSS (leitura) e SCSS/Sass (viram CSS) |
| `serializer.zig`, `serializer/` | documento em árvore, binding e pipeline de leitura e escrita; `serializer.zig` é a API pública, `serializer/` é privado (regra `layer`) |
| `protobuf.zig`, `protobuf/` | Protocol Buffers (proto3, binário) sobre structs Zig anotadas com os números dos campos; `protobuf.zig` é a API pública, `protobuf/` é privado (regra `layer`) |
| `protocol/http.zig`, `protocol/http/` | parser, mensagens, servidor e cliente HTTP (1.1, e 2 por conhecimento prévio, com fallback para 1.1 no cliente); `http.zig` é a API pública, com `http/client.zig`, `http/message.zig` e `http/server.zig` para cada parte; o resto de `http/` é privado (regra `layer`) |
| `protocol/http2.zig`, `protocol/http2/` | HTTP/2: HPACK, Huffman, quadros, sessão do servidor e conexão do cliente; `http2.zig` é a API que `protocol/http` usa, com `http2/client.zig` e `http2/server.zig` para cada lado; as pastas de `http2/` são privadas |
| `web.zig` | rotas, requisição, resposta e erros da API, arquivos estáticos do cliente web; `web/` é privado (regra `layer`) |
| `persistence.zig` | a porta `Connection`, o provedor PostgreSQL (`postgresql`: adaptador `PgConnection` e pool de conexões, com teste de stress obrigatório, ver `persistence/AGENTS.md`) e repositório genérico de uma tabela; `persistence/` é privado (regra `layer`) |
| `cripto.zig`, `cripto/` | criptografia, um namespace por algoritmo: `cripto.scram`, `cripto.aes` (CBC), `cripto.rc4`; `cripto/` é privado (regra `layer`) |
| `pdf.zig`, `pdf/` | texto de PDF em linhas de células com posição (objetos, filtros, cifra padrão, fontes); `pdf.read` é a entrada; `pdf/` é privado (regra `layer`): `document/`, `object/`, `xref/`, `filter/`, `encryption/` (com o hash de senha R6), `font/`, `content/`, `page/` e `budget/`; o arquivo vem de fora: índice e tamanho lidos dele são conferidos antes do uso, e o que não fecha é `error.Unreadable` (observado); `budget/` é o que um documento pode gastar na leitura inteira (128 MiB de memória pedida e 128 Mi de trabalho: bytes lidos, relidos inclusive, e entradas percorridas), e o que passa disso também é `error.Unreadable`: código novo aloca por `file.a` e chama `budget.spend` onde percorre algo sem alocar; stream de objetos e fonte são lidos uma vez só |
| `uuid.zig` | UUID |
| `time.zig`, `time/` | `time.clock`: relógio monotônico (`nanos`, `micros`, `millis`, `seconds`), sem alocar nem `Io`; `time.clock.Stopwatch` marca trechos e loga o tempo (só em debug; em release não faz nada). `time.date`: dia e mês civis, sem fuso, anos de 1 a 9999 (`date.valid`); `date.plus` satura (ano 0 ou 65535, os dois inválidos) e nunca derruba o processo: quem recebe de fora confere com `date.valid`. `time.zone`: fuso do aparelho em Zig (serve ao musl estático): TZif de `/etc/localtime` ou o que `TZ` diz (nome, arquivo ou regra POSIX), com a regra do rodapé para depois da última mudança; o que não se lê é UTC. `time/` é privado (regra `layer`) |
| `money.zig`, `money/` | `Money`: centavos com aritmética (`plus`/`minus` para valores já limitados; `add`/`sub` verificados), comparação, rateio, percentual (`shareOf`: centésimos de %, meio para cima; o único arredondamento de percentual das telas), leitura e escrita por idioma |
| `text.zig`, `text/` | texto digitado: espaços Unicode, comprimento, normalização, composição; `text/` é privado (regra `layer`), com as tabelas geradas em `latin.zig` |
| `icons.zig`, `icons/` | todos os ícones do Font Awesome Free 7.3.1 (solid, regular, brands), busca por nome ou apelido; `icons.outline` dá o contorno em quadráticas (y para cima, quadrado de 640). Dados gerados por `build/fontawesome/update.zig` do pacote npm; licença em `icons/catalog/LICENSE.txt` (ícones CC BY 4.0: quem os mostra dá o crédito `icons.attribution`). `icons/` é privado (regra `layer`): `catalog/` (dados e busca) e `outline/` |
| `i18n.zig`, `i18n/` | idiomas (pt-BR, en-US), mensagens `chave=valor` lidas em execução, formatação de número, dinheiro e data (`i18n.format`). `i18n/` é privado (regra `layer`): `catalog/`, `format/`, `locale/` e `message/` |

Detalhes nos `AGENTS.md` das subpastas.
