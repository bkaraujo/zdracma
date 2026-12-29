# Arquitetura

O desenho atual está em [`ARQUITETURA.md`](../ARQUITETURA.md); aqui ficam as escolhas e os motivos.

## Base

| Data | Decisão |
|---|---|
| 13/12/2026 | Zig, sem framework e só com a `std`; construído por agentes de programação. |
| 13/12/2026 | Renderização única: primitivas próprias desenhadas pelo projeto, sem GTK. |
| 16/12/2026 | X11 como reserva onde não há Wayland. |
| 22/12/2026 | Binário musl estático; por isso o teclado (XKB, teclas mortas, Compose) é lido em Zig, sem `libxkbcommon`. |
| 25/12/2026 | Sem Vulkan: "Relatórios no servidor, só CPU". |
| 25/12/2026 | Texto visível e mensagens de erro em `resources`, nunca no código. |
| 25/12/2026 | Regras de negócio e de arquitetura declaradas no código, lidas pelo build e pelo próprio negócio; o build barra o desvio. |

Observado no código (sem decisão dele): Wayland, X11 e D-Bus são falados direto no socket, sem `libwayland-client`.

## Servidor e client

| Data | Decisão |
|---|---|
| 19/12/2026 | Modos `standalone`, `server` e `client`. |
| 19/12/2026 | HTTP/2 com volta para HTTP/1.1. A aplicação só fala HTTP; o HTTPS é de um proxy reverso externo. |
| 19/12/2026 | Conexão de banco por transação, pool compartilhado com o mínimo de conexões. Teste de stress do pool "é de absoluta importância". |
| 19/12/2026 | No `server` o isolamento sobe para o sistema: o banco não sabe quem pede; o filtro HTTP e o caso de uso garantem o usuário. |
| 19/12/2026 | Senha conferida pela aplicação no `server`. |
| 19/12/2026 | Gravação do livro com versão (lock otimista): quem chega depois relê. |
| 19/12/2026 | API em Protocol Buffers completo, com protobuf próprio no `commons`: struct anotada, campo desconhecido descartado. |
| 20/12/2026 | Driver de banco que não prende a thread: quem espera IO fica de lado (fibras próprias). |
| 20/12/2026 | O binário do `server` entrega o cliente web, como no Java. |
| 20/12/2026 | Web em jQuery falando o próprio protobuf, sem API JSON. |

## Banco

| Data | Decisão |
|---|---|
| 19/12/2026 | Tudo em PostgreSQL. Esquemas próprios `app` e `finance`; o `public` do Java não muda. |
| 19/12/2026 | `standalone`: um papel do PostgreSQL por usuário e trava de uso exclusivo do banco. |

## Concorrência

| Data | Decisão |
|---|---|
| 16/12/2026 | Pool genérico de objetos e um pool de threads compartilhado. "De preferência a locks otimistas". Prioridade: estabilidade, desempenho, memória. |
| 24/12/2026 | Desktop não trava esperando rede, banco ou disco: três filas próprias (exceção à regra de não criar threads). |

## Entrega

| Data | Decisão |
|---|---|
| 22/12/2026 | AppImage com o binário musl estático. |
| 22/12/2026 | Imagens Docker do desktop e do `server` geradas em Zig, sem Dockerfile. |

## Substituídas

| Data | Era | Vale hoje |
|---|---|---|
| 13/12/2026 | Portar para Rust. | Zig (corrigido no mesmo dia). |
| 13/12/2026 | Vulkan, com CPU quando não houver. | Só CPU (25/12). |
| 19/12/2026 | Isolamento pelo PostgreSQL também no `server`. | No `server`, pela aplicação (19/12); o RLS vale no `standalone`. |
| 21/12/2026 | Administradores por login (`dracma.admin.logins`). | Por CPF, `dracma.admin.cpfs` (23/12). |
| 28/12/2026 | Plano por etapas em `docs/PLANO.md`. | Removido; vale `ARQUITETURA.md`. |
