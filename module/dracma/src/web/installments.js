/*
 * Parcelamentos, after the prototype, in the shell: the total of the month and what is left after it; the installments of
 * the months ahead in bars; and the purchases with an installment in the month (account, which one and how far it went,
 * the value of the month and what is left). A purchase opens its drawer (entry.js).
 * The server computes everything (GET /installments): the screen only draws what comes.
 */
(() => {
    "use strict";
    const h = App.h;
    let asked = 0;

    const figures = (found) => Screens.figures(
        Screens.figure("total", App.t("installments.total"), Money.format(found.total)),
        Screens.figure("after", App.t("installments.after"), Money.format(found.remaining)));

    const ahead = (months) => h("section.panel.ahead", {"aria-label": App.t("installments.ahead")}, h("span.caption", App.t("installments.ahead")),
        Screens.bars(months.map((month) => ({label: Days.month(month), value: month.total})), (column) => ({"data-month": column.label})));

    const progress = (purchase) => {
        const fill = h("span.fill");
        fill.style.width = `${Number(purchase.progress) / 100}%`;
        return h("span.track", fill);
    };

    const row = (purchase, year) => {
        const line = h("div.line", {"data-purchase": purchase.name, tabindex: "0"},
            h("span", {title: purchase.name}, purchase.name), h("span", purchase.card),
            h("span.part", h("span.count", `${purchase.number}/${purchase.count}`), progress(purchase)),
            h("span.amount", Money.format(purchase.value)), h("span.amount", Money.format(purchase.remaining)));
        line.addEventListener("click", () => Entry.open(purchase.transaction, {year}));
        line.addEventListener("keydown", (event) => {
            if (event.key === "Enter") Entry.open(purchase.transaction, {year});
        });
        return line;
    };

    const table = (found, period) => found.purchases.length === 0 ? h("p.muted.empty", {"data-empty": ""}, App.t("installments.none"))
        : Screens.table("installments", [App.t("installments.column.purchase"), App.t("installments.column.card"), App.t("installments.column.installment"),
            [App.t("entry.ui.value"), "amount"], [App.t("installments.column.remaining"), "amount"]],
        found.purchases.map((purchase) => row(purchase, period.year)));

    const draw = (body, ctx) => {
        const mine = ++asked;
        const params = new URLSearchParams({year: String(ctx.period.year), month: String(ctx.period.month)});
        if (ctx.search.trim() !== "") params.set("search", ctx.search.trim());
        const path = `/ledgers/${App.ledger.get().id}/installments?${params}`;
        Screens.load(body, () => App.api("GET", path, {as: "screen.Installments"}), (done) => {
            if (mine !== asked) return;
            if (!done.ok) return App.fill(body, h("p.said", App.said(done.refused)));
            App.fill(body, figures(done.value), ahead(done.value.months), table(done.value, ctx.period));
        });
    };

    Shell.body("installments", {draw});
})();
