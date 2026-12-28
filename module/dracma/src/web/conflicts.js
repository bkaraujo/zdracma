/*
 * Conflitos, as on the desktop: the transactions made on another device that fell in a month already closed or on an
 * account deleted, held out of the balances until a decision. Buscar shows only those with what is typed.
 * A click on a line chooses it: Reenviar writes it again, Descartar (which asks first) takes it out of the queue.
 * The server gives the queue (GET /conflicts) and decides every change: the screen only draws it and sends what is asked.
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
        chosen = null;
    });
    /** The line chosen, by the id of its transaction. */
    let chosen = null;

    const address = (one) => `/ledgers/${App.ledger.get().id}/conflicts/${Protobuf.idText(one.id)}`;

    const retry = async (one) => {
        const done = await App.api("POST", `${address(one)}/retry`, {as: "screen.Done"});
        if (!done.ok) return Toast.show(App.said(done.refused));
        chosen = null;
        Toast.show(App.t("shell.notice.transaction.saved"));
        Shell.refresh();
    };

    const discard = (one) => Dialog.open({title: App.t("conflicts.ui.discard.title"),
        lines: [[App.t("conflicts.ui.discard.question", {name: one.description})]], button: App.t("conflicts.ui.discard"), confirm: async (dialog) => {
            const done = await App.api("DELETE", address(one), {as: "screen.Done"});
            if (!done.ok) return dialog.said(App.said(done.refused));
            dialog.close();
            chosen = null;
            Toast.show(App.t("shell.notice.transaction.discarded"));
            Shell.refresh();
        }});

    const foot = (one) => {
        const drop = h("button", {type: "button", "data-action": "discard"}, App.t("conflicts.ui.discard"));
        drop.addEventListener("click", () => discard(one));
        const again = h("button.primary", {type: "button", "data-action": "retry"}, App.t("conflicts.ui.retry"));
        again.addEventListener("click", () => App.busy(again, () => retry(one), () => Toast.show(App.said({key: "server.unreachable"}))));
        return h("div.row", {"data-foot": ""}, h("span.strong.grow", one.description), drop, again);
    };

    const rowOf = (one) => {
        const id = Protobuf.idText(one.id);
        const row = h("tr", {"data-held": "", class: chosen === id ? "chosen" : "", tabindex: "0"}, h("td", Days.day(one.day)),
            h("td.name", one.description), h("td", h("span.badge.warning", reasons[one.reason])), h("td.amount", Money.element(one.amount)));
        const pick = () => {
            chosen = id;
            Shell.refresh();
        };
        row.addEventListener("click", pick);
        row.addEventListener("keydown", (event) => {
            if (event.key === "Enter") pick();
        });
        return row;
    };

    const draw = (body, {search}) => {
        const mine = ++asked;
        Screens.load(body, () => App.api("GET", `/ledgers/${App.ledger.get().id}/conflicts`, {as: "import.Conflicts"}), (done) => {
            if (mine !== asked) return;
            if (!done.ok) return App.fill(body, h("p.said", App.said(done.refused)));
            const typed = Combo.plain(search.trim());
            const held = done.value.held.filter((one) => typed === "" || Combo.plain(one.description).includes(typed));
            const intro = h("p.muted", App.t("conflicts.ui.explained"));
            if (done.value.held.length === 0) return App.fill(body, h("div.conflicts", intro, h("p.muted", {"data-empty": ""}, App.t("conflicts.ui.none"))));
            const picked = held.find((one) => Protobuf.idText(one.id) === chosen);
            App.fill(body, h("div.conflicts", intro, h("section.panel", h("table.grid",
                h("thead", h("tr", titles.map((title) => h("th", {scope: "col"}, title)))),
                h("tbody", held.map(rowOf)))), picked ? foot(picked) : null));
        });
    };

    Shell.body("conflicts", {draw});
})();
