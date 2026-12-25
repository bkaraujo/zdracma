/*
 * Conflitos, as on the desktop: the transactions made on another device that fell in a month already closed or on an
 * account deleted, held out of the balances until a decision. Buscar shows only those with what is typed.
 * The server gives the queue (GET /conflicts): the screen only draws it.
 */
(() => {
    "use strict";
    const h = App.h;
    const reasons = {month_closed: App.t("conflicts.ui.reason.month_closed"), account_deleted: App.t("conflicts.ui.reason.account_deleted")};

    const titles = ["day", "entry", "reason", "amount"].map((column) => App.t(`conflicts.ui.${column}`));

    /** Each draw asks the server; only the answer of the last one is drawn. */
    let asked = 0;
    App.on("owner", () => {
        asked += 1;
    });

    const draw = (body, {search}) => {
        const mine = ++asked;
        Screens.load(body, () => App.api("GET", `/ledgers/${App.ledger.get().id}/conflicts`, {as: "import.Conflicts"}), (done) => {
            if (mine !== asked) return;
            if (!done.ok) return App.fill(body, h("p.said", App.said(done.refused)));
            const typed = Combo.plain(search.trim());
            const held = done.value.held.filter((one) => typed === "" || Combo.plain(one.description).includes(typed));
            const intro = h("p.muted", App.t("conflicts.ui.explained"));
            if (done.value.held.length === 0) return App.fill(body, h("div.conflicts", intro, h("p.muted", {"data-empty": ""}, App.t("conflicts.ui.none"))));
            App.fill(body, h("div.conflicts", intro, h("section.panel", h("table.grid",
                h("thead", h("tr", titles.map((title) => h("th", {scope: "col"}, title)))),
                h("tbody", held.map((one) => h("tr", {"data-held": ""}, h("td", Days.day(one.day)), h("td.name", one.description),
                    h("td", h("span.badge.warning", reasons[one.reason])), h("td.amount", Money.element(one.amount)))))))));
        });
    };

    Shell.body("conflicts", {draw});
})();
