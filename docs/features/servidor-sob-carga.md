# Servidor sob carga

Um pool de threads compartilhado atende tudo; quem espera banco ou cliente solta a thread. A conexão do banco é tomada por transação.

| Limite | Valor padrão |
|---|---|
| Espera por conexão do banco | 10 s, depois `503` |
| Pedido que não termina de chegar ou cliente que não lê | prazo do HTTP (`request_timeout_ms`, `arrival_timeout_ms`) |
| Senhas calculadas ao mesmo tempo | metade das threads |
| Pausa entre dois F5 da mesma sessão | 5 s, depois `429` com quanto falta |

F5: antes de recarregar, o `client` e a web pedem `POST /api/v1/reloads`, que só olha a memória e não toma conexão do banco. Dentro da pausa, a web mostra "Aguarde N s" e segue sozinha; o `client` mantém os dados na tela e avisa. A pausa vem de `dracma.server.session.reload_pause_s` (1 a 60) ou, antes dele, do que um administrador gravou na Administração. É um acordo com os nossos clientes: quem chama as outras rotas direto não passa por ela.

Testes de estresse (`zig build test-database`): muitos usuários em poucas conexões, sem vazamento entre eles; consultas lentas com pedidos que não usam o banco; 128 clientes lentos junto com consultas lentas; pool sem vaga no prazo, que recusa o excesso e volta a atender.

## Código

- `module/commons/src/main/protocol/http/server.zig`
- `module/commons/src/main/persistence/pooling/`
- `module/dracma/src/main/infrastructure/http/server/backend.zig`
- `module/dracma/src/main/domain/access/reload.zig`
- `module/dracma/src/main/infrastructure/http/server/sessions.zig`
- `module/dracma/src/test/database.zig`
