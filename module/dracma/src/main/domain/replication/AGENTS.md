# domain/replication

**Papel.** Convergência entre dispositivos: eventos (`event.zig`), relógio lógico híbrido (`hlc.zig`), redução do estado (`reduce.zig`), aplicação por entidade (`apply_*`), réplica e snapshot canônico; `validation.zig` (`check`: primeiro dias do cartão de 1 a 31 e meses do orçamento de 1 a 12, senão `ledger.change.invalid`; depois as regras do domínio sobre o estado que cada payload deixa, quem quer que o tenha feito, para o que vem de fora, como a mudança que um client manda ao servidor: conta, lançamento, orçamento, projeto, grupo, item, regra e exclusões, com as mesmas recusas das telas; antes de tudo, o lançamento tem no máximo `check.legs_max` pernas e 999 parcelas; o lançamento mandado que só muda estornos passa pela regra do estorno, `closing.allowSent`; descartar um conflito só vale para o que está na fila; devolve o payload como a regra o escreve, com os textos limpos, e é esse que se aplica, não o recebido; texto igual ao gravado volta como está).

**Restrições.** Puro e determinístico: a ordem total dos eventos define o estado; sem rede nem disco (o diário vive em `infrastructure/persistence/`).

**Encaixe na arquitetura.** O `Book` da UI (`infrastructure/ui/shell/book.zig`) grava e relê eventos; `infrastructure/persistence/{journal,record,snapshot,codec}.zig` os serializa.
