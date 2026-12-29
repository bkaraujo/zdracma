/*
 * Patrimônio, after the prototype, in the shell: what is owned and owed in the year of the top bar, only the realized.
 * Ativo, Passivo, Patrimônio líquido and how much it grew in the year, at the end of the last month gone by; the net
 * worth of each month in bars; and the balance of every account month by month (a debt negative), with how much it
 * changed in the year. At the right, what the assets are made of, or, after a click on a value, its memória de cálculo:
 * the balance before, what raised and lowered it, the balance after and the transactions.
 * The server computes everything (GET /net-worth and /net-worth/memory): the screen only draws what comes.
 */
(() => {
    "use strict";
    const h = App.h;
    /** The value whose memory is open: {year, row, column, account}. */
    const state = {chosen: null};
    let asked = 0;
    const folded = Screens.folding();
    App.on("owner", () => {
        asked += 1;
        state.chosen = null;
    });

    const ledgerId = () => App.ledger.get().id;
    const keyOf = (row) => row.id ? Protobuf.idText(row.id) : "total";
    /** What is owed, as it is said: a debt positive. */
    const owed = (cents) => String(-BigInt(cents));

    const figures = (found) => {
        const growth = found.growth === undefined || found.growth === null ? "" : Money.hundredths(found.growth);
        return Screens.figures(
            Screens.figure("assets", App.t("networth.assets"), Money.format(found.assets)),
            Screens.figure("liabilities", App.t("networth.liabilities"), Money.format(owed(found.liabilities))),
            Screens.figure("worth", App.t("networth.worth"), Money.format(found.worth[found.last])),
            Screens.figure("growth", App.t("networth.growth"), Money.format(found.grown), {tone: Screens.toneOf(found.grown), note: growth}));
    };

    const bars = (found, year) => h("section.panel.worth-bars", {"aria-label": App.t("networth.worth.monthly")},
        h("span.caption", App.t("networth.worth.monthly")),
        Screens.bars(found.worth.map((value, index) => ({label: App.t(`widgets.month.short.${index + 1}`), value, tone: BigInt(value) < 0n ? "neg" : "pos"})),
            (column) => ({"data-month": column.label})));

    const cellOf = (year, row, value, column) => {
        const chosen = state.chosen && state.chosen.year === year && state.chosen.row === keyOf(row) && state.chosen.column === column;
        const when = column < 12 ? Days.month({year, month: column + 1}) : App.t("networth.cell.variation");
        const button = h("button.value", {type: "button", "aria-label": App.t("networth.cell", {row: row.name, period: when, value: Money.real(value)})},
            Money.format(value));
        button.addEventListener("click", () => {
            state.chosen = {year, row: keyOf(row), column, account: row.id ? Protobuf.idText(row.id) : null};
            Shell.refresh();
        });
        return h("td.pick", {class: [chosen ? "chosen" : ""].join(" ")}, button);
    };

    const rowOf = (year, row) => {
        const said = (cents) => row.liability ? owed(cents) : cents;
        return {name: row.name, depth: row.depth, strong: row.depth === 0, attributes: {"data-row": row.name},
            cells: [...row.balances, row.variation].map((value, column) => cellOf(year, row, said(value), column))};
    };

    const composition = (found) => Screens.detail(App.t("networth.composition"), null, h("div.wheels.parts", found.parts.map((part) =>
        h("div.part.row", {"data-part": part.name}, h("span.grow.cut", {title: part.name}, part.name), h("span.muted", Money.hundredths(part.share)),
            h("strong", Money.format(part.balance))))));

    const memory = (year) => {
        const chosen = state.chosen;
        const shut = () => {
            state.chosen = null;
            Shell.refresh();
        };
        const panel = Screens.detail("", shut, h("p.muted", App.t("widgets.loading")));
        const params = new URLSearchParams({year: String(year), column: String(chosen.column)});
        if (chosen.account) params.set("account", chosen.account);
        Screens.load(panel, () => App.api("GET", `/ledgers/${ledgerId()}/net-worth/memory?${params}`, {as: "report.Memory"}), (done) => {
            if (!done.ok) return App.fill(panel, h("p.said", App.said(done.refused)));
            const found = done.value;
            panel.replaceWith(Screens.detail(found.title, shut,
                found.lines.map((line) => h(`div.row.memory-line${line.strong ? ".strong" : ""}`, h("span.grow", line.label), h("span", Money.format(line.value)))),
                Screens.entries(found.entries)));
        });
        return panel;
    };

    const draw = (body, ctx) => {
        const mine = ++asked;
        const year = ctx.period.year;
        if (state.chosen && state.chosen.year !== year) state.chosen = null;
        const params = new URLSearchParams({year: String(year), day: String(Days.today())});
        if (ctx.search.trim() !== "") params.set("search", ctx.search.trim());
        Screens.load(body, () => App.api("GET", `/ledgers/${ledgerId()}/net-worth?${params}`, {as: "report.NetWorth"}), (done) => {
            if (mine !== asked) return;
            if (!done.ok) return App.fill(body, h("p.said", App.said(done.refused)));
            const found = done.value;
            const months = found.worth.map((_, index) => App.t(`widgets.month.short.${index + 1}`));
            App.fill(body, h("div.report", h("div.report-main", figures(found), bars(found, year),
                Screens.grid({name: "worth", kind: "worth", end: true, titles: [App.t("widgets.column.account"), ...months, App.t("networth.variation")],
                    rows: folded(found.rows.filter((row) => row.kind !== "total"), ctx.search.trim() !== "", (row) => rowOf(year, row))})),
            state.chosen ? memory(year) : composition(found)));
        });
    };

    Shell.body("net_worth", {draw});
})();
