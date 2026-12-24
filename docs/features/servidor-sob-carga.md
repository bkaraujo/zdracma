# Servidor sob carga

Um pool de threads compartilhado atende tudo; quem espera banco ou cliente solta a thread. A conexão do banco é tomada por transação.

| Limite | Valor padrão |
|---|---|
| Espera por conexão do banco | 10 s, depois `503` |
| Pedido que não termina de chegar ou cliente que não lê | prazo do HTTP (`request_timeout_ms`, `arrival_timeout_ms`) |
| Senhas calculadas ao mesmo tempo | metade das threads |

Testes de estresse (`zig build test-database`): muitos usuários em poucas conexões, sem vazamento entre eles; consultas lentas com pedidos que não usam o banco; 128 clientes lentos junto com consultas lentas; pool sem vaga no prazo, que recusa o excesso e volta a atender.

## Código

- `module/commons/src/main/protocol/http/server.zig`
- `module/commons/src/main/persistence/pooling/`
- `module/dracma/src/main/infrastructure/http/server/backend.zig`
- `module/dracma/src/test/database.zig`
