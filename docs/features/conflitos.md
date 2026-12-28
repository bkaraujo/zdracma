# Conflitos

Lançamento que não pôde ser aplicado (conta excluída sem destino, ou escrito num mês que outro dispositivo fechou) fica numa fila. Pode ser gravado de novo ou descartado; descartar só tira da fila.

Desktop e web fazem o mesmo: um clique escolhe a linha, Gravar de novo ou Descartar (que pergunta antes).

## Código

- `module/dracma/src/main/domain/replication/reduce.zig`
- `module/dracma/src/main/application/usecases/review_use_case.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/conflicts.zig`
- `module/dracma/src/main/infrastructure/http/server/screen_routes.zig`
- `module/dracma/src/web/conflicts.js`
