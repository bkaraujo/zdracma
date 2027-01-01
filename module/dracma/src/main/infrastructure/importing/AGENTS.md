# infrastructure/importing

**API pública.** `infrastructure/importing.zig`, só com `reader`. Os arquivos da pasta são privados (regra `layer`; o build também não os mostra a quem é de fora).

**Papel.** Leitores de arquivos de bancos: `reader.zig` lê PDF em linhas de células e entrega ao primeiro layout que o reconhece (outros formatos, como CSV, têm leitor próprio), produzindo o `domain/importing/document.zig`.

**Restrições.** Só E/S e parsing de formatos; a decisão do que importar é do `domain/importing`. Layouts novos entram em `layout/` sem tocar o domínio.

**Encaixe na arquitetura.** Adaptador de saída/entrada de dados: arquivo do banco → `Document` → revisão no domínio.
