/*
 * Início, as the desktop draws it (the prototype has no Início): the money that came into and went out of the accounts of
 * money (bank and cash) in the last months. Geral, Entradas or Saídas; the figure of the period in large type, with
 * what came in and went out; a pair of bars for each month; and the period (this month, 3, 6 or 12 months). A card's
 * purchase counts when its invoice is paid. The eye hides the values.
 * The server computes everything (GET /home): the screen only draws what comes.
 */
(() => {
    "use strict";
    const h = App.h;
    const kinds = [["all", "Geral"], ["incoming", "Entradas"], ["outgoing", "Saídas"]];
    const spans = [[1, "Este mês"], [3, "3m"], [6, "6m"], [12, "1a"]];
    const upper = ["JAN", "FEV", "MAR", "ABR", "MAI", "JUN", "JUL", "AGO", "SET", "OUT", "NOV", "DEZ"];
    const what = {all: "Fluxo geral", incoming: "Entradas", outgoing: "Saídas"};
    const when = {1: "neste mês", 3: "nos últimos 3 meses", 6: "nos últimos 6 meses", 12: "nos últimos 12 meses"};

    const state = {kind: "all", span: 6, hidden: false};
    let asked = 0;
    // The values hidden stay hidden: whoever looks over the shoulder is the same.
    App.on("owner", () => {
        asked += 1;
        Object.assign(state, {kind: "all", span: 6});
    });

    const ledgerId = () => App.ledger.get().id;

    /** R$ 1.234,56, with its sign when `signed`; dots when hidden. */
    const amount = (cents, signed) => {
        const value = BigInt(cents);
        const sign = signed ? (value > 0n ? "+" : (value < 0n ? "-" : "")) : "";
        return state.hidden ? `${sign}R$ ••••••` : `${sign}R$ ${Money.format(value < 0n ? -value : value)}`;
    };

    const choose = (name, value) => {
        state[name] = value;
        Shell.refresh();
    };

    const head = () => {
        const tabs = kinds.map(([kind, label]) => {
            const made = h(state.kind === kind ? "button.primary" : "button", {type: "button", "data-kind": kind, "aria-pressed": String(state.kind === kind)}, label);
            made.addEventListener("click", () => choose("kind", kind));
            return made;
        });
        const eye = h("button.link", {type: "button", "data-action": "eye"}, state.hidden ? "Mostrar valores" : "Ocultar valores");
        eye.addEventListener("click", () => choose("hidden", !state.hidden));
        return h("div.row.home-head", tabs, h("div.grow"), eye);
    };

    const legend = (found) => h("div.legend",
        state.kind !== "outgoing" ? h("span.legend-item", {"data-legend": "incoming"}, h("span.dot.in"), `Entradas ${amount(found.incoming, false)}`) : null,
        state.kind !== "incoming" ? h("span.legend-item", {"data-legend": "outgoing"}, h("span.dot.out"), `Saídas ${amount(found.outgoing, false)}`) : null);

    const bars = (found) => {
        const top = found.months.reduce((most, month) => {
            const larger = BigInt(month.incoming) > BigInt(month.outgoing) ? BigInt(month.incoming) : BigInt(month.outgoing);
            return larger > most ? larger : most;
        }, 0n);
        const bar = (cents, kind) => {
            const made = h(`div.bar.${kind}`);
            made.style.height = `${top === 0n ? 0 : Number((BigInt(cents) * 160n) / top)}px`;
            made.title = amount(cents, false);
            return made;
        };
        return h("div.flow-bars", found.months.map((month) => h("div.column", {"data-month": `${month.year}-${month.month}`},
            h("div.pair", state.kind !== "outgoing" ? bar(month.incoming, "in") : null, state.kind !== "incoming" ? bar(month.outgoing, "out") : null),
            h("span.label.caption", upper[month.month - 1]))));
    };

    const period = () => h("div.spans", spans.map(([span, label]) => {
        const made = h(state.span === span ? "button.primary" : "button", {type: "button", "data-span": String(span), "aria-pressed": String(state.span === span)}, label);
        made.addEventListener("click", () => choose("span", span));
        return made;
    }));

    const draw = (body) => {
        const mine = ++asked;
        const params = new URLSearchParams({span: String(state.span), day: String(Days.today())});
        Screens.load(body, () => App.api("GET", `/ledgers/${ledgerId()}/home?${params}`, {as: "report.Home"}), (done) => {
            if (mine !== asked) return;
            if (!done.ok) return App.fill(body, h("p.said", App.said(done.refused)));
            const found = done.value;
            const figure = {all: [found.net, true], incoming: [found.incoming, false], outgoing: [found.outgoing, false]}[state.kind];
            App.fill(body, h("div.home",
                head(),
                h("section.panel.summary",
                    h("span.caption", `${what[state.kind]} ${when[state.span]}`),
                    h("span.display", {"data-figure": "flow"}, amount(figure[0], figure[1])),
                    legend(found),
                    h("span.caption.note", "Considera só o dinheiro que entrou e saiu das contas. Compras no cartão entram quando a fatura é paga."),
                    bars(found)),
                period()));
        });
    };

    Shell.body("home", {draw});
})();
