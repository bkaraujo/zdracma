/*
 * Parcelamentos, after the prototype, in the shell: the total of the month and what is left after it, the invoice of each
 * card; the installments of the months ahead in bars; and the purchases with an installment in the month (which one, how
 * far it went, what it cost, what is left, its months and the day it is due), with their sums.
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
        const purchases = `${count} ${count === 1 ? "compra parcelada vigente" : "compras parceladas vigentes"}`;
        const until = found.last ? `até ${Days.month(found.last, {full: true})}` : "nada a pagar depois";
        return h("div.figures.four",
            card("total", "Total do mês", found.total, purchases),
            card("after", `Total a pagar depois de ${Days.name(period.month)}`, found.remaining, until),
            found.cards.map((invoice) => {
                const installments = `${invoice.count} ${invoice.count === 1 ? "parcela" : "parcelas"}`;
                const ending = invoice.ending > 0 ? `${installments}, ${invoice.ending} ${invoice.ending === 1 ? "termina" : "terminam"} agora`
                    : `${installments} nesta fatura`;
                return card("card", `Fatura ${invoice.card} · vence ${Days.dayMonth(invoice.due)}`, invoice.total, ending);
            }));
    };

    const bars = (months) => {
        const top = months.reduce((most, month) => {
            const value = BigInt(month.total);
            return value > most ? value : most;
        }, 0n);
        return h("section.panel.ahead", {"aria-label": "Comprometimento por mês"},
            h("div.panel-head", h("h2", "Comprometimento por mês"), h("span.caption", "Soma das parcelas vigentes, em R$")),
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

    const row = (purchase) => {
        const last = purchase.number === purchase.count ? h("span.badge.warning", "última") : null;
        return h("div.line", {"data-purchase": purchase.name},
            h("span.strong", purchase.name), h("span.muted", purchase.card),
            h("span", `${two(purchase.number)}/${two(purchase.count)}`, last ? " " : null, last), progress(purchase),
            h("span.amount.strong", Money.real(purchase.value)), h("span.amount", Money.real(purchase.total)),
            h("span.amount", Money.real(purchase.remaining)),
            h("span.muted", `${Days.month(purchase.first)} a ${Days.month(purchase.last)}`), h("span", Days.dayMonth(purchase.due)));
    };

    const table = (found, period) => {
        const titles = ["Compra", "Conta", "Parcela", "Andamento", "Parcela do mês", "Total da compra", "Restante", "Período", "Vence"];
        const sums = found.sums ?? {value: 0, total: 0, remaining: 0};
        const empty = found.purchases.length === 0;
        return h("section.panel.plans", {"aria-label": "Parcelas vigentes"},
            h("div.panel-head", h("h2", `Parcelas vigentes em ${Days.name(period.month)} de ${period.year}`),
                h("span.caption", "Vencimento projetado pela data da compra")),
            empty ? h("p.muted.empty", {"data-empty": ""}, "Nenhuma parcela neste mês.") : h("div.table.installments",
                h("div.head", titles.map((title, index) => h(index >= 4 && index <= 6 ? "span.amount" : "span", title))),
                found.purchases.map(row),
                h("div.line.total", h("span.strong", "Total"), h("span"), h("span"), h("span"),
                    h("span.amount.strong", {"data-sum": "value"}, Money.real(sums.value)),
                    h("span.amount", {"data-sum": "total"}, Money.real(sums.total)),
                    h("span.amount.strong", {"data-sum": "remaining"}, Money.real(sums.remaining)), h("span"), h("span"))));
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
