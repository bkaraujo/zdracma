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

    const two = (number) => String(number).padStart(2, "0");

    const card = (name, caption, cents, note) => h("div.figure", {"data-figure": name},
        h("span.caption", caption), h("span.value", Money.real(cents)), h("span.caption", note));

    const figures = (found, period) => {
        const count = found.count;
        const purchases = App.t(count === 1 ? "installments.current.one" : "installments.current.many", {count});
        const until = found.last ? App.t("installments.until", {month: Days.month(found.last, {full: true})}) : App.t("installments.until.none");
        return h("div.figures.four",
            card("total", App.t("installments.total"), found.total, purchases),
            card("after", App.t("installments.after.month", {month: Days.name(period.month)}), found.remaining, until));
    };

    const bars = (months) => {
        const top = months.reduce((most, month) => {
            const value = BigInt(month.total);
            return value > most ? value : most;
        }, 0n);
        return h("section.panel.ahead", {"aria-label": App.t("installments.commitment")},
            h("div.panel-head", h("h2", App.t("installments.commitment")), h("span.caption", App.t("installments.commitment.hint"))),
            h("div.bars", months.map((month, index) => {
                const value = BigInt(month.total);
                const bar = h("div.bar", {class: index === 0 ? "current" : ""});
                bar.style.height = `${top === 0n ? 0 : Number((value * 140n) / top)}px`;
                return h("div.column", {"data-month": Days.month(month)},
                    h("span.caption", Money.format(value)), bar, h("span.label", {class: index === 0 ? "strong" : "caption"}, Days.month(month)));
            })));
    };

    const progress = (purchase) => {
        const fill = h("span.fill");
        fill.style.width = `${Number(purchase.progress) / 100}%`;
        return h("span.progress", h("span.track", fill), h("span.caption", Money.hundredths(purchase.progress)));
    };

    const row = (purchase, year) => {
        const last = purchase.number === purchase.count ? h("span.badge.warning", App.t("installments.last")) : null;
        const line = h("div.line", {"data-purchase": purchase.name, tabindex: "0"},
            h("span.strong", purchase.name), h("span.muted", purchase.card),
            h("span.part", `${two(purchase.number)}/${two(purchase.count)}`, last ? " " : null, last, progress(purchase)),
            h("span.amount.strong", Money.real(purchase.value)), h("span.amount", Money.real(purchase.remaining)));
        line.addEventListener("click", () => Entry.open(purchase.transaction, {year}));
        line.addEventListener("keydown", (event) => {
            if (event.key === "Enter") Entry.open(purchase.transaction, {year});
        });
        return line;
    };

    const table = (found, period) => {
        const titles = [App.t("installments.column.purchase"), App.t("entry.ui.account"), App.t("installments.column.installment"),
            App.t("installments.column.month_value"), App.t("installments.column.remaining")];
        const empty = found.purchases.length === 0;
        return h("section.panel.plans", {"aria-label": App.t("installments.plans")},
            h("div.panel-head", h("h2", App.t("installments.plans.month", {month: Days.name(period.month), year: period.year})),
                h("span.caption", App.t("installments.plans.hint"))),
            empty ? h("p.muted.empty", {"data-empty": ""}, App.t("installments.none")) : h("div.table.installments",
                h("div.head", titles.map((title, index) => h(index >= 3 ? "span.amount" : "span", title))),
                found.purchases.map((purchase) => row(purchase, period.year))));
    };

    const draw = (body, ctx) => {
        const mine = ++asked;
        const params = new URLSearchParams({year: String(ctx.period.year), month: String(ctx.period.month)});
        if (ctx.search.trim() !== "") params.set("search", ctx.search.trim());
        const path = `/ledgers/${App.ledger.get().id}/installments?${params}`;
        Screens.load(body, () => App.api("GET", path, {as: "screen.Installments"}), (done) => {
            if (mine !== asked) return;
            if (!done.ok) return App.fill(body, h("p.said", App.said(done.refused)));
            App.fill(body, h("div.installments", figures(done.value, ctx.period), bars(done.value.months), table(done.value, ctx.period)));
        });
    };

    Shell.body("installments", {draw});
})();
