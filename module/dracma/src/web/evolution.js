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
    const short = Array.from({length: 12}, (_, index) => App.t(`widgets.month.short.${index + 1}`));

    /** The value open at the right ({year, row, column}), and whether the planned count. */
    const state = {chosen: null, planned: true};
    let asked = 0;
    const folded = Screens.folding();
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

    const cellOf = (year, row, cell, column) => {
        const chosen = state.chosen && state.chosen.year === year && state.chosen.row === keyOf(row) && state.chosen.column === column;
        const period = column < 12 ? Days.name(column + 1) : App.t(column === 12 ? "evolution.ui.cell.total" : "evolution.ui.cell.average");
        const label = App.t("evolution.ui.cell", {row: row.name, period, value: Money.real(cell.value)});
        const button = h("button.value", {type: "button", "aria-label": label}, Money.format(cell.value));
        button.addEventListener("click", () => {
            state.chosen = {year, row: keyOf(row), column, account: row.id ? Protobuf.idText(row.id) : null};
            Shell.refresh();
        });
        return h("td.pick", {class: [cell.heat !== "none" ? `heat-${cell.heat}` : "", chosen ? "chosen" : ""].join(" ").trim()}, button);
    };

    const rowOf = (year, row) => ({name: row.name, depth: row.depth, strong: row.depth === 0, attributes: {"data-row": row.name},
        cells: row.cells.map((cell, column) => cellOf(year, row, cell, column))});

    /** The panel of the value chosen, drawn when the server answers. */
    const detail = (year) => {
        const chosen = state.chosen;
        const shut = () => {
            state.chosen = null;
            Shell.refresh();
        };
        const panel = Screens.detail("", shut, h("p.muted", App.t("widgets.loading")));
        const params = new URLSearchParams({year: String(year), column: String(chosen.column), planned: String(state.planned), all: "true", day: String(Days.today())});
        if (chosen.account) params.set("account", chosen.account);
        Screens.load(panel, () => App.api("GET", `/ledgers/${ledgerId()}/evolution/detail?${params}`, {as: "report.EvolutionDetail"}), (done) => {
            if (!done.ok) return App.fill(panel, h("p.said", App.said(done.refused)));
            const found = done.value;
            const count = found.entries.length;
            const counted = chosen.account ? [App.t(count === 1 ? "evolution.ui.count.one" : "evolution.ui.count.many", {count})] : [];
            panel.replaceWith(Screens.detail(found.title, shut,
                h("span.muted", [columnName(year, chosen.column), ...counted, Money.format(found.value)].join(" · ")),
                chosen.account ? Screens.entries(found.entries) : h("p.muted.empty", App.t("evolution.ui.none.result"))));
        });
        return panel;
    };

    const draw = (body, ctx) => {
        const mine = ++asked;
        shown = null;
        const year = ctx.period.year;
        if (state.chosen && state.chosen.year !== year) state.chosen = null;
        const params = new URLSearchParams({year: String(year), planned: String(state.planned), all: "true", day: String(Days.today())});
        if (ctx.search.trim() !== "") params.set("search", ctx.search.trim());
        Screens.load(body, () => App.api("GET", `/ledgers/${ledgerId()}/evolution?${params}`, {as: "report.Evolution"}), (done) => {
            if (mine !== asked) return;
            if (!done.ok) return App.fill(body, h("p.said", App.said(done.refused)));
            shown = {year, rows: done.value.rows};
            App.fill(body, h("div.report", Screens.grid({name: "evolution", kind: "evolution", end: true,
                titles: [App.t("widgets.column.account"), ...short, App.t("widgets.column.total"), App.t("widgets.column.average")],
                rows: folded(shown.rows, ctx.search.trim() !== "", (row) => rowOf(year, row))}), state.chosen ? detail(year) : null));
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
