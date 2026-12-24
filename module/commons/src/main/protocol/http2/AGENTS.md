# commons::protocol::http2 — HTTP/2 do servidor e do cliente

HTTP/2 (RFC 9113) e HPACK (RFC 7541) só com a `std`, servidos pelo mesmo `protocol/http/server.zig`: a conexão que abre
com o prefácio do HTTP/2 (`PRI * HTTP/2.0...`) vira uma `Session`; qualquer outra segue em HTTP/1.1. Sem TLS e sem
`Upgrade: h2c`: o servidor ouve em loopback (ou no `Config.address` dado, como `0.0.0.0` num container), atrás do proxy reverso que termina o TLS e fala com ele em h2c por
conhecimento prévio (ou em 1.1).

| Arquivo | Papel |
|---|---|
| `huffman.zig` | código de Huffman do HPACK: canônico, montado em compile time a partir dos comprimentos; `encode`, `encodedLength`, `decode` |
| `hpack.zig` | `Decoder` (tabela dinâmica que o encoder do cliente enche), `encode`/`encodedLength` sem estado (só a tabela estática), `Encoder` (os blocos de uma conexão), `writeInteger` |
| `frame.zig` | cabeçalho de 9 bytes, tipos, flags, `ErrorCode`, `ConnectionError`/`codeOf`, `Settings.apply`, escrita dos quadros de controle |
| `fields.zig` | campos do HTTP/2 ↔ `Request`/`Response` de `protocol/http`: pseudo-campos, campos de conexão proibidos, cookies juntados, `content-length` |
| `session.zig` | lado servidor de uma conexão: `open` (SETTINGS), `step` (lê e trata um quadro), `goAway` |
| `client.zig` | lado cliente de uma conexão (h2c por conhecimento prévio): `open` (prefácio e SETTINGS), `handshake` (SETTINGS do servidor, ou `NotHttp2`), `exchange` (uma chamada por vez, num fluxo novo) |

## Comportamento

- Fluxos multiplexados; cada requisição é respondida assim que chega inteira, na thread que leu o último quadro, pelos mesmos
  filtros e handler do 1.1 (`x-request-id` incluso). Arena por fluxo = arena da requisição: vive até o último byte da
  resposta sair.
- Controle de fluxo: o que as janelas do cliente não aceitam espera no fluxo até um WINDOW_UPDATE (ou SETTINGS que aumente a
  janela). As janelas de recebimento voltam a cada DATA.
- Corpos inteiros na memória nos dois sentidos: `Response.stream` é juntado antes de sair (sem SSE em HTTP/2).
- Limites de `parser.Limits`: corpo acima de `max_body` (ou do que `body_of` dá à rota) → 413 (e o resto do fluxo é resetado); campos demais → 431; método
  fora de `Method` → 405; caminho inválido → 400; requisição malformada → RST_STREAM PROTOCOL_ERROR.
- Trailers são lidos (o HPACK não pode perder o passo) e descartados, também os que chegam depois de uma resposta antecipada:
  com a resposta ainda à espera de janela, ou com o fluxo já resetado (`Session.cut` lembra os últimos 128 resetados antes
  do fim). Trailers de fluxo que o cliente já tinha encerrado são erro de conexão.
- Cabeçalho: `max_head` é o anunciado em `SETTINGS_MAX_HEADER_LIST_SIZE`; os campos decodificados acima dele → 431; o bloco,
  ou os campos decodificados, acima do dobro → GOAWAY ENHANCE_YOUR_CALM. `Decoder.decode` recebe esse teto e para no campo
  que o passa, porque um byte do bloco pode valer uma entrada inteira da tabela (observado). No cliente → `HeadTooLarge`.
- Fluxos acima de `max_concurrent_streams` (padrão 100, `Config.max_streams` do servidor) → REFUSED_STREAM.
- Memória dos fluxos de uma conexão: `Config.max_memory` (64 MiB), somando os corpos que chegam e as respostas que o cliente
  ainda não aceitou. Acima dele o corpo é respondido com 503 e fluxo novo → REFUSED_STREAM; os outros fluxos seguem. O corpo
  cresce no `gpa` (a arena guardaria cada tamanho anterior), e a resposta que espera janela vai sozinha para uma arena nova
  (`settle`), sem o resto da requisição.
- Memória de todas as conexões juntas: `Config.total` (contador atômico do servidor) até `Config.max_total_memory`
  (256 MiB, `Config.max_stream_memory` do servidor), com a mesma recusa. É um teto aproximado: fluxos já aceitos ainda
  terminam, e corpos do HTTP/1.1 não entram na conta.
- Resposta que o cliente demora demais a aceitar (`Config.drain_ms`, o mesmo `arrival_timeout_ms` do servidor: a folga e
  mais 1 ms a cada 8 bytes aceitos) → RST_STREAM CANCEL. Como o prazo de chegada, é olhado quando um quadro chega; cliente
  calado cai pelo keep-alive.
- Requisição que demora demais para chegar inteira (`Config.arrival_ms`, o `arrival_timeout_ms` do servidor) → RST_STREAM
  CANCEL; no meio do bloco de campos, que trava os outros fluxos → GOAWAY ENHANCE_YOUR_CALM.
- Quadro que não traz nada (PING, SETTINGS, PRIORITY, RST_STREAM, DATA vazio...) conta em `max_idle_frames` (1000 seguidos
  em 10 s) → GOAWAY ENHANCE_YOUR_CALM; corpo que chega, requisição respondida ou resposta que anda zera a conta.
- Erro de conexão → GOAWAY com o código e a conexão fecha. Conexão ociosa além do keep-alive, ou servidor parando →
  GOAWAY NO_ERROR, escrito só se o cliente o aceitar na hora (`Socket.patient`): ali não há fibra, e esperar prenderia a
  thread do pool.
- Sem server push, sem prioridade (PRIORITY é lido e ignorado), sem `CONNECT`. O encoder não usa a tabela dinâmica: o
  cliente não guarda estado nosso. Quando o par pede uma tabela menor que os 4096 iniciais, o primeiro bloco seguinte abre
  com a atualização de tamanho (para 0) que o RFC 7541 exige (`hpack.Encoder`, nos dois lados).

## Cliente

Usado por `protocol/http/client.zig`. Uma chamada por vez: HEADERS (e CONTINUATION pelo tamanho de quadro do servidor),
o corpo em DATA dentro das janelas do servidor (espera WINDOW_UPDATE quando elas acabam; se o servidor responder antes,
o resto não vai), e lê quadros até o fim da resposta. Respostas 1xx são puladas, trailers descartados, padding e
prioridade lidos. As janelas de recebimento voltam a cada DATA. SETTINGS, PING e WINDOW_UPDATE são tratados; RST_STREAM
do fluxo → `StreamReset`; GOAWAY antes de o servidor aceitar o fluxo → `PeerLeft` (a chamada pode ir de novo noutra
conexão), depois → a chamada termina e a conexão não recebe outra. PUSH_PROMISE é erro (push desligado). Sem a tabela
dinâmica no encoder. Qualquer erro deixa a conexão inutilizável.

Testes: `protocol_http2_client_test` (quadros do servidor montados à mão), `protocol_http_client_test` (socket de
verdade, contra o servidor de `protocol/http` e contra servidores falsos), `protocol_http2_hpack_test` (vetores do RFC 7541), `protocol_http2_frame_test`, `protocol_http2_fields_test`,
`protocol_http2_session_test` (quadros montados à mão) e, por socket de verdade, em `protocol_http_server_test`.
