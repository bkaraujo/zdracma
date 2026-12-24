/*
 * Patrimônio, after the prototype, in the shell: what is owned and owed in the year of the top bar, only the realized.
 * Ativo, Passivo, Patrimônio líquido and how much it grew in the year, at the end of the last month gone by; the net
 * worth of each month in bars; and the balance of every account month by month (a debt negative), with how much it
 * changed in the year. At the right, what the assets are made of, or, after a click on a value, its memória de cálculo:
 * the balance before, what raised and lowered it, the balance after and the transactions. Exportar saves the table.
 * The server computes everything (GET /net-worth and /net-worth/memory): the screen only draws what comes.
 */
(() => {
    "use strict";
    const h = App.h;
    const colors = ["#3B82F6", "#14B8A6", "#A855F7", "#F59E0B", "#22C55E", "#EC4899", "#EAB308", "#EF4444"];

    /** The value whose memory is open: {year, row, column, account}. */
    const state = {chosen: null};
    let asked = 0;
    /** What the table shows ({year, worth, rows}); none while it is read, so Exportar never saves another year, or another ledger. */
    let shown = null;
    App.on("owner", () => {
        asked += 1;
        state.chosen = null;
        shown = null;
    });

    const ledgerId = () => App.ledger.get().id;
    const keyOf = (row) => row.id ? Protobuf.idText(row.id) : "total";
    const colorOf = (color) => colors[(color - 1) % colors.length];

    const card = (name, caption, value, note, kind = "") => h("div.figure", {"data-figure": name},
        h("span.caption", caption), h(`span.value${kind}`, value), h("span.caption", note));

    const figures = (found, year) => {
        const growth = found.growth === undefined || found.growth === null ? null : found.growth;
        return h("div.figures.four",
            card("assets", "Ativo", Money.real(found.assets), `${Money.real(found.assets_change, {signed: true})} desde janeiro`),
            card("liabilities", "Passivo", Money.real(found.liabilities), "faturas em aberto", BigInt(found.liabilities) < 0n ? ".neg" : ""),
            card("worth", "Patrimônio líquido", Money.real(found.worth[found.last]), `${Money.real(found.month_change, {signed: true})} no mês`),
            card("growth", `Crescimento em ${year}`, growth === null ? Money.real(found.grown, {signed: true}) : Money.hundredths(growth),
                growth === null ? "sem patrimônio antes do ano" : `de ${Money.real(found.previous)}`));
    };

    const bars = (found, year) => {
        const top = found.worth.reduce((most, value) => {
            const size = BigInt(value) < 0n ? -BigInt(value) : BigInt(value);
            return size > most ? size : most;
        }, 0n);
        return h("section.panel.worth-bars", {"aria-label": "Patrimônio líquido por mês"},
            h("div.panel-head", h("h2", "Patrimônio líquido por mês")),
            h("div.bars", found.worth.map((value, index) => {
                const size = BigInt(value) < 0n ? -BigInt(value) : BigInt(value);
                const bar = h("div.bar", {class: [index === found.last ? "current" : "", BigInt(value) < 0n ? "neg" : ""].join(" ")});
                bar.style.height = `${top === 0n ? 0 : Number((size * 120n) / top)}px`;
                const month = Days.month({year, month: index + 1});
                return h("div.column", {"data-month": month}, h("span.caption", Money.format(value)), bar, h("span.label.caption", month));
            })));
    };

    const cellOf = (year, row, value, column) => {
        const chosen = state.chosen && state.chosen.year === year && state.chosen.row === keyOf(row) && state.chosen.column === column;
        const when = column < 12 ? Days.month({year, month: column + 1}) : "variação no ano";
        const button = h("button.value", {type: "button", "aria-label": `${row.name}, ${when}: ${Money.real(value)}. Ver memória de cálculo`},
            column < 12 ? Money.format(value) : Money.real(value, {signed: true}));
        button.addEventListener("click", () => {
            state.chosen = {year, row: keyOf(row), column, account: row.id ? Protobuf.idText(row.id) : null};
            Shell.refresh();
        });
        return h("td", {class: [BigInt(value) < 0n ? "neg" : "", chosen ? "chosen" : ""].join(" ")}, button);
    };

    const rowOf = (year, row) => {
        const name = h("span.name", row.color > 0 ? h("span.dot") : null, row.name);
        if (row.color > 0) name.firstChild.style.background = colorOf(row.color);
        name.style.paddingLeft = `${row.kind === "account" ? 16 * row.depth : 0}px`;
        return h(`tr.${row.kind}`, {"data-row": row.name}, h("th", {scope: "row"}, name),
            row.balances.map((value, column) => cellOf(year, row, value, column)), cellOf(year, row, row.variation, 12));
    };

    const composition = (found) => {
        const month = Days.name(found.last + 1);
        return h("aside.detail", {"aria-label": "Detalhamento"},
            h("h2", `Composição do ativo em ${month}`),
            found.parts.map((part) => {
                const fill = h("span.fill");
                fill.style.width = `${Math.max(0, Math.min(100, Number(part.share) / 100))}%`;
                fill.style.background = colorOf(part.color);
                const mark = h("span.dot");
                mark.style.background = colorOf(part.color);
                return h("div.part", {"data-part": part.name},
                    h("div.row", mark, h("span.grow", part.name), h("span.caption", Money.hundredths(part.share)), h("strong", Money.real(part.balance))),
                    h("span.track", fill));
            }),
            h("div.row.total", h("span.grow", "Ativo"), h("strong", Money.real(found.assets))));
    };

    const memory = (year) => {
        const chosen = state.chosen;
        const panel = h("aside.detail", {"aria-label": "Detalhamento"}, h("p.muted", "Carregando…"));
        const params = new URLSearchParams({year: String(year), column: String(chosen.column)});
        if (chosen.account) params.set("account", chosen.account);
        Screens.load(panel, () => App.api("GET", `/ledgers/${ledgerId()}/net-worth/memory?${params}`, {as: "report.Memory"}), (done) => {
            if (!done.ok) return App.fill(panel, h("p.said", App.said(done.refused)));
            const found = done.value;
            const close = h("button", {type: "button", "data-action": "close"}, "Fechar");
            close.addEventListener("click", () => {
                state.chosen = null;
                Shell.refresh();
            });
            App.fill(panel, h("div.panel-head", h("h2", found.title), close),
                found.lines.map((line) => h(`div.row.memory-line${line.strong ? ".strong" : ""}`, h("span.grow", line.label), h("span", Money.real(line.value)))),
                found.entries.length === 0 ? null : h("div.entries",
                    h("div.head", h("span", "Data"), h("span", "Descrição"), h("span.amount", "Valor")),
                    h("div.scroll", found.entries.map((entry) => h("div.line", {"data-entry": entry.description},
                        h("span", Days.day(entry.day)), h("span", entry.description),
                        h(`span.amount${BigInt(entry.value) < 0n ? ".neg" : ""}`, Money.real(entry.value, {signed: true})))))));
        });
        return panel;
    };

    const draw = (body, ctx) => {
        const mine = ++asked;
        shown = null;
        const year = ctx.period.year;
        if (state.chosen && state.chosen.year !== year) state.chosen = null;
        const params = new URLSearchParams({year: String(year), day: String(Days.today())});
        if (ctx.search.trim() !== "") params.set("search", ctx.search.trim());
        Screens.load(body, () => App.api("GET", `/ledgers/${ledgerId()}/net-worth?${params}`, {as: "report.NetWorth"}), (done) => {
            if (mine !== asked) return;
            if (!done.ok) return App.fill(body, h("p.said", App.said(done.refused)));
            const found = done.value;
            shown = {year, worth: found.worth, rows: found.rows};
            const months = found.worth.map((_, index) => h("th.amount", {scope: "col"}, Days.month({year, month: index + 1})));
            App.fill(body, h("div.report",
                h("div.report-main",
                    figures(found, year),
                    bars(found, year),
                    h("section.panel", h("div.scroll-x", h("table.grid.worth",
                        h("thead", h("tr", h("th", {scope: "col"}, "Conta"), months, h("th.amount", {scope: "col"}, "Variação no ano"))),
                        h("tbody", found.rows.map((row) => rowOf(year, row)))))),
                    h("p.caption", "Saldos no último dia de cada mês. Só contas de ativo e passivo entram no patrimônio. " +
                        "Clique num valor para ver a memória de cálculo.")),
                state.chosen ? memory(year) : composition(found)));
        });
    };

    const exported = () => {
        if (!shown) return Toast.show("Nada a exportar: a tela ainda não carregou.");
        const year = shown.year;
        const head = ["Conta", ...shown.worth.map((_, index) => Days.month({year, month: index + 1})), "Variação no ano"];
        const lines = shown.rows.map((row) => [row.name, ...row.balances.map((value) => Money.format(value)), Money.format(row.variation)]);
        Screens.save(`patrimonio-${year}.csv`, [head, ...lines]);
        Toast.show("Arquivo exportado");
    };

    const tools = () => {
        const exporting = h("button", {type: "button", "data-action": "export"}, "Exportar");
        exporting.addEventListener("click", exported);
        return [exporting];
    };

    Shell.body("net_worth", {draw, tools});
})();
