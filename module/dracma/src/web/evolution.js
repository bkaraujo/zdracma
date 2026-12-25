/*
 * Evolução, after the prototype, in the shell: Receitas, each account right under Despesas and the result, month by month
 * in the year of the top bar, with the total and the average; each expense month with its share of the month's income,
 * in red when well above the average of its row and in green when well below. A click on a value opens at the right
 * what it is made of: the path of its account, the value and its transactions. Considerar planejados counts the planned
 * too; Exportar saves the table as a file.
 * The server computes everything (GET /evolution and /evolution/detail): the screen only draws what comes.
 */
(() => {
    "use strict";
    const h = App.h;
    const colors = ["#3B82F6", "#22C55E", "#F97316", "#A855F7", "#14B8A6", "#EC4899", "#EAB308", "#EF4444"];
    const short = Array.from({length: 12}, (_, index) => App.t(`widgets.month.short.${index + 1}`));

    /** The value open at the right ({year, row, column}), and whether the planned count. */
    const state = {chosen: null, planned: true};
    let asked = 0;
    /** What the table shows ({year, rows}); none while it is read, so Exportar never saves another year, or another ledger. */
    let shown = null;
    App.on("owner", () => {
        asked += 1;
        Object.assign(state, {chosen: null, planned: true});
        shown = null;
    });

    const ledgerId = () => App.ledger.get().id;
    const keyOf = (row) => row.id ? Protobuf.idText(row.id) : "result";
    const columnName = (year, column) => column < 12 ? Days.month({year, month: column + 1}) : App.t(column === 12 ? "evolution.ui.total" : "evolution.ui.average", {year});

    const dot = (row) => {
        if (row.kind === "result") return null;
        const made = h("span.dot");
        if (row.kind === "income") made.classList.add("income");
        else if (row.color > 0) made.style.background = colors[(row.color - 1) % colors.length];
        else return null;
        return made;
    };

    const cellOf = (year, row, cell, column) => {
        const chosen = state.chosen && state.chosen.year === year && state.chosen.row === keyOf(row) && state.chosen.column === column;
        const period = column < 12 ? Days.name(column + 1) : App.t(column === 12 ? "evolution.ui.cell.total" : "evolution.ui.cell.average");
        const label = App.t("evolution.ui.cell", {row: row.name, period, value: Money.real(cell.value)});
        const button = h("button.value", {type: "button", "aria-label": label}, h("span", Money.format(cell.value)),
            cell.share !== undefined && cell.share !== null ? h("span.share", Money.hundredths(cell.share)) : null);
        button.addEventListener("click", () => {
            state.chosen = {year, row: keyOf(row), column, account: row.id ? Protobuf.idText(row.id) : null};
            Shell.refresh();
        });
        return h("td", {class: [cell.heat !== "none" ? `heat-${cell.heat}` : "", chosen ? "chosen" : ""].join(" ").trim()}, button);
    };

    const rowOf = (year, row) => h(`tr.${row.kind}`, {"data-row": row.name},
        h("th", {scope: "row"}, h("span.name", dot(row), row.name)),
        row.cells.map((cell, column) => cellOf(year, row, cell, column)));

    /** The panel of the value chosen, drawn when the server answers. */
    const detail = (year) => {
        const chosen = state.chosen;
        const panel = h("aside.detail", {"aria-label": App.t("web.common.detail")}, h("p.muted", App.t("widgets.loading")));
        const params = new URLSearchParams({year: String(year), column: String(chosen.column), planned: String(state.planned), day: String(Days.today())});
        if (chosen.account) params.set("account", chosen.account);
        Screens.load(panel, () => App.api("GET", `/ledgers/${ledgerId()}/evolution/detail?${params}`, {as: "report.EvolutionDetail"}), (done) => {
            if (!done.ok) return App.fill(panel, h("p.said", App.said(done.refused)));
            const found = done.value;
            const count = found.entries.length;
            const caption = chosen.account
                ? `${columnName(year, chosen.column)} · ${App.t(count === 1 ? "evolution.ui.count.one" : "evolution.ui.count.many", {count})} · ${Money.format(found.value)}`
                : `${columnName(year, chosen.column)} · ${Money.format(found.value)}`;
            const close = h("button", {type: "button", "data-action": "close"}, App.t("ui.common.close"));
            close.addEventListener("click", () => {
                state.chosen = null;
                Shell.refresh();
            });
            App.fill(panel, h("div.panel-head", h("div", h("h2", found.title), h("span.caption", caption)), close),
                h("div.entries",
                    h("div.head", h("span", App.t("widgets.column.date")), h("span", App.t("widgets.column.description")), h("span.amount", App.t("widgets.column.value"))),
                    h("div.scroll", found.entries.map((entry) => h("div.line", {"data-entry": entry.description},
                        h("span", Days.day(entry.day)), h("span", entry.description), h("span.amount", Money.real(entry.value)))),
                    count === 0 ? h("p.muted.empty", chosen.account ? App.t("evolution.ui.none")
                        : App.t("evolution.ui.none.result")) : null)));
        });
        return panel;
    };

    const draw = (body, ctx) => {
        const mine = ++asked;
        shown = null;
        const year = ctx.period.year;
        if (state.chosen && state.chosen.year !== year) state.chosen = null;
        const params = new URLSearchParams({year: String(year), planned: String(state.planned), day: String(Days.today())});
        if (ctx.search.trim() !== "") params.set("search", ctx.search.trim());
        Screens.load(body, () => App.api("GET", `/ledgers/${ledgerId()}/evolution?${params}`, {as: "report.Evolution"}), (done) => {
            if (mine !== asked) return;
            if (!done.ok) return App.fill(body, h("p.said", App.said(done.refused)));
            shown = {year, rows: done.value.rows};
            const months = short.map((month) => h("th.amount", {scope: "col"}, month));
            App.fill(body, h("div.report",
                h("section.panel.evolution",
                    h("div.panel-head", h("h2", App.t("evolution.ui.title", {year})),
                        h("span.caption", App.t("evolution.ui.hint"))),
                    h("div.scroll-x", h("table.grid", h("thead", h("tr", h("th", {scope: "col"}, App.t("evolution.ui.column.group")), months,
                        h("th.amount", {scope: "col"}, App.t("widgets.column.total")), h("th.amount", {scope: "col"}, App.t("widgets.column.average")))),
                    h("tbody", shown.rows.map((row) => rowOf(year, row)))))),
                state.chosen ? detail(year) : null));
        });
    };

    /** The table as a file: one line per row, the values with 2 places. */
    const exported = () => {
        if (!shown) return Toast.show(App.t("web.common.export.empty"));
        const lines = shown.rows.map((row) => [row.name, ...row.cells.map((cell) => Money.format(cell.value))]);
        Screens.save(App.t("evolution.ui.file", {year: shown.year}), [[App.t("evolution.ui.column.group"), ...short, App.t("widgets.column.total"), App.t("widgets.column.average")], ...lines]);
        Toast.show(App.t("web.common.exported"));
    };

    const tools = () => {
        const box = h("input", {type: "checkbox", name: "planned", checked: state.planned});
        box.checked = state.planned;
        box.addEventListener("change", () => {
            state.planned = box.checked;
            state.chosen = null;
            Shell.refresh();
        });
        const exporting = h("button", {type: "button", "data-action": "export"}, App.t("web.common.export"));
        exporting.addEventListener("click", exported);
        return [h("label.check", box, App.t("evolution.ui.planned")), exporting];
    };

    Shell.body("evolution", {draw, tools});
})();
