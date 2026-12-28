# Importação de extratos e faturas

Lê PDF de BTG, Sicoob e Santander e CSV da Flash, até 10 MiB. Layout desconhecido é recusado; a soma das linhas tem de bater com o total do arquivo. Nada é gravado antes de Importar, e a gravação é tudo ou nada.

## Onde o arquivo é lido

- **Desktop:** no próprio aparelho, numa fila própria. O servidor recebe só as mudanças.
- **Web:** é um pedido HTTP comum (`POST /import/review` e `/import/confirm`, o arquivo é lido nos dois).
  1. Uma thread do pool compartilhado confere sessão e permissão.
  2. A mesma thread lê o arquivo, sem conexão do banco. Só esta parte a ocupa sem soltar.
  3. Depois ela usa uma conexão do pool; enquanto o banco responde, a thread atende outros pedidos.

## Por que não há limite especial de threads

Decisão do dono (24/12/2026): a importação é um pedido comum.

Medido em 24/12/2026, em ReleaseSafe, numa máquina de 4 núcleos, só a leitura (`reader.read`):

| Arquivo | Tempo |
|---|---|
| PDFs de teste (1 a 3 KB) | 3 a 7 ms |
| CSV de 1 MiB (15.886 linhas) | 0,14 s |
| CSV de 10 MiB (158.874 linhas) | 1,5 s |

Inferência, não medido: que PDFs reais, maiores que os de teste, também sejam rápidos. Muitos arquivos de 10 MiB ao mesmo tempo ocupariam as threads por segundos; não foi medido com o servidor inteiro.

## Telas

Passos Arquivo, Revisão e Importado. Na revisão, caixa, descrição e categoria ficam na própria linha; Importar só vale com toda linha marcada com categoria. No desktop o arquivo é escolhido nas pastas (a partir de Downloads) ou digitado.

## Código

- `module/dracma/src/main/infrastructure/importing/reader.zig`
- `module/dracma/src/main/infrastructure/importing/layout/`
- `module/dracma/src/main/domain/importing/`
- `module/dracma/src/main/infrastructure/ui/screens/form/importing.zig`
- `module/dracma/src/main/infrastructure/http/server/screen_routes.zig`
- `module/dracma/src/web/import.js`
