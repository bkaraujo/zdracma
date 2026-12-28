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
    const kinds = ["all", "incoming", "outgoing"].map((kind) => [kind, App.t(`home.kind.${kind}`)]);
    const spans = [1, 3, 6, 12].map((span) => [span, App.t(`home.span.${span}`)]);
    const what = {all: App.t("home.flow.all"), incoming: App.t("home.kind.incoming"), outgoing: App.t("home.kind.outgoing")};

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
        return `${sign}${App.t("format.currency.symbol")} ${state.hidden ? "••••••" : Money.format(value < 0n ? -value : value)}`;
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
        const eye = h("button.quiet", {type: "button", "data-action": "eye"}, state.hidden ? App.t("home.values.show") : App.t("home.values.hide"));
        eye.addEventListener("click", () => choose("hidden", !state.hidden));
        return h("div.row.home-head", tabs, h("div.grow"), eye);
    };

    const legend = (found) => h("div.legend",
        state.kind !== "outgoing" ? h("span.legend-item", {"data-legend": "incoming"}, h("span.dot.in"), `${what.incoming} ${amount(found.incoming, false)}`) : null,
        state.kind !== "incoming" ? h("span.legend-item", {"data-legend": "outgoing"}, h("span.dot.out"), `${what.outgoing} ${amount(found.outgoing, false)}`) : null);

    const bars = (found) => {
        const top = found.months.reduce((most, month) => {
            const larger = BigInt(month.incoming) > BigInt(month.outgoing) ? BigInt(month.incoming) : BigInt(month.outgoing);
            return larger > most ? larger : most;
        }, 0n);
        const bar = (cents, kind) => {
            const made = h(`div.bar.${kind}`);
            made.style.height = `${top === 0n ? 0 : Number((BigInt(cents) * 100000n) / top) / 1000}%`;
            made.title = amount(cents, false);
            return h("div.slot", made);
        };
        return h("div.flow-bars", found.months.map((month) => h("div.column", {"data-month": `${month.year}-${month.month}`},
            h("div.plot", state.kind !== "outgoing" ? bar(month.incoming, "in") : null, state.kind !== "incoming" ? bar(month.outgoing, "out") : null),
            h("span.label.caption", App.t(`widgets.month.short.${month.month}`).toUpperCase()))));
    };

    const period = () => h("div.spans", spans.map(([span, label]) => {
        const made = h(state.span === span ? "button.primary" : "button.quiet", {type: "button", "data-span": String(span), "aria-pressed": String(state.span === span)}, label);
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
            App.fill(body,
                head(),
                h("section.panel.summary",
                    h("span.muted", `${what[state.kind]} ${App.t(`home.when.${state.span}`)}`),
                    h("span.display", {"data-figure": "flow"}, amount(figure[0], figure[1])),
                    legend(found),
                    h("span.caption.note", App.t("home.note")),
                    bars(found)),
                period());
        });
    };

    Shell.body("home", {draw});
})();
