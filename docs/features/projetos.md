# Projetos

Planejamento sem datas: projetos, grupos e itens com valor esperado. O vínculo é pela perna do lançamento, então uma compra pode servir a mais de um projeto. Projeto arquivado não muda.

O clique num item o edita. Arquivar pergunta num diálogo. O grupo do projeto é escolhido numa fileira de botões.

No modo `client` o cálculo vem pronto do servidor; o desktop só desenha.

No `server`, a tela lê só as transações ligadas aos itens (do projeto aberto, ou de todos na lista). O resumo por conta e mês não separa por item.

## Código

- `module/dracma/src/main/domain/projects/`
- `module/dracma/src/main/application/usecases/records_use_case.zig`
- `module/dracma/src/main/infrastructure/ui/screens/form/projects.zig`
- `module/dracma/src/main/infrastructure/http/server/screen_routes.zig`
- `module/dracma/src/web/projects.js`
- `module/dracma/src/main/infrastructure/ui/screens/form/reported.zig`
- `module/dracma/src/main/infrastructure/http/client/remote_report_facade.zig`
