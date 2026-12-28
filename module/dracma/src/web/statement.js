/*
 * Extrato, after the prototype, in the shell: what is counted (Realizado, Realizado + planejado, Planejado), the figures
 * of the month (Saldo inicial, Entradas, Saídas, Saldo final), the accounts with a statement by group, each with its box,
 * and the lines of the month, newest first, with Editar and Excluir; a line opens its drawer (entry.js). Lançar (the action of the screen) writes a new one: from the
 * account it leaves (Sai de) to the one it enters (Entra em).
 * The server computes everything (GET /statement and /accounts): the screen only draws what comes and sends what is
 * typed, and what the server refuses is said as it comes.
 */
(() => {
    "use strict";
    const h = App.h;
    const shows = ["realized", "both", "planned"].map((show) => [show, App.t(`statement.ui.show.${show}`)]);
    const groups = ["bank", "credit", "broker"].map((group) => [group, App.t(`statement.ui.group.${group}`)]);
    const colors = ["#F97316", "#14B8A6", "#A855F7", "#FB923C", "#3B82F6", "#22C55E", "#EC4899", "#EAB308"];

    /** What is counted, and the accounts checked (null until the user changes them: those of their type). */
    const state = {show: "both", checked: null};
    /** Each draw asks the server; only the answer of the last one is drawn. */
    let asked = 0;
    App.on("owner", () => {
        asked += 1;
        Object.assign(state, {show: "both", checked: null});
    });

    const ledgerId = () => App.ledger.get().id;

    const query = ({period, search}) => {
        const params = new URLSearchParams({year: String(period.year), month: String(period.month)});
        if (state.show !== "both") params.set("show", state.show);
        if (state.checked !== null) params.set("accounts", state.checked.join(","));
        if (search.trim() !== "") params.set("search", search.trim());
        return params.toString();
    };

    const figure = (name, caption, cents, {signed = false, highlight = false} = {}) => {
        const value = BigInt(cents);
        const kind = signed ? (value > 0n ? ".pos" : value < 0n ? ".neg" : "") : "";
        return h(`div.figure${highlight ? ".highlight" : ""}`, {"data-figure": name},
            h("span.caption", caption), h(`span.value${kind}`, Money.real(value, {signed})));
    };

    const modes = (ctx) => h("div.modes", {role: "group", "aria-label": App.t("entry.ui.status")}, shows.map(([show, label]) => {
        const button = h("button", {type: "button", "data-show": show, "aria-pressed": String(state.show === show),
            class: state.show === show ? "current" : ""}, label);
        button.addEventListener("click", () => {
            state.show = show;
            Shell.refresh();
        });
        return button;
    }));

    const accountsOf = (accounts) => {
        const checked = accounts.filter((account) => account.checked).map((account) => Protobuf.idText(account.id));
        return h("aside.accounts", {"aria-label": App.t("statement.ui.accounts")}, groups.map(([group, title]) => {
            const members = accounts.filter((account) => account.group === group);
            if (members.length === 0) return null;
            return h("fieldset", {"data-group": group}, h("legend", title), members.map((account) => {
                const id = Protobuf.idText(account.id);
                const box = h("input", {type: "checkbox", checked: account.checked});
                box.addEventListener("change", () => {
                    state.checked = box.checked ? [...checked, id] : checked.filter((other) => other !== id);
                    Shell.refresh();
                });
                const dot = h("span.dot");
                dot.style.background = colors[accounts.indexOf(account) % colors.length];
                return h("label.account", {"data-account": account.name}, box, dot, h("span", account.name));
            }));
        }), h("span.caption.count", App.t("statement.ui.accounts.counted", {checked: checked.length, total: accounts.length})));
    };

    const valueOf = (line) => {
        const value = BigInt(line.value);
        if (value === 0n) return h("span.value.zero", Money.real(line.gross));
        return h(`span.value${value < 0n ? ".neg" : ".pos"}`, Money.real(value, {signed: true}));
    };

    const lineOf = (line, year) => {
        const title = line.name;
        const remove = h("button.icon.danger-text", {type: "button", "data-action": "delete",
            "aria-label": App.t("entry.ui.removal.action", {name: title}), title: App.t("ui.common.delete")});
        remove.innerHTML = Screens.trash;
        remove.addEventListener("click", () => confirmDelete(line));
        const change = h("button.icon", {type: "button", "data-action": "edit",
            "aria-label": `${App.t("entry.ui.edit")} ${title}`, title: App.t("entry.ui.edit")});
        change.innerHTML = Screens.pencil;
        change.addEventListener("click", () => Entry.open(line.transaction, {editing: true, year}));
        const badges = [
            line.planned ? h("span.badge.warning", App.t("statement.ui.show.planned")) : null,
            line.count > 0 ? h("span.badge", `${line.number}/${line.count}`) : null,
        ];
        const row = h("div.line", {"data-line": title},
            h("span.muted", Days.day(line.day)), h("span.muted", line.accounts),
            h("span.description", h("span.top", h("span.strong.path", line.path), badges), h("span.name", title)),
            h("span.amount", valueOf(line)), h("span.actions", change, remove));
        row.addEventListener("click", (event) => {
            if (!event.target.closest("button")) Entry.open(line.transaction, {year});
        });
        return row;
    };

    const table = (found, {month, year}) => {
        const count = found.lines.length;
        const empty = count === 0;
        const counted = App.t(count === 1 ? "statement.ui.foot.one" : "statement.ui.foot.many", {count, month: Days.name(month)});
        return h("div.lines", h("div.table.statement",
            h("div.head", h("span", App.t("entry.ui.date")), h("span", App.t("statement.ui.column.account")),
                h("span", App.t("entry.ui.description")), h("span.amount", App.t("entry.ui.value")),
                h("span.actions", App.t("statement.ui.column.actions"))),
            found.lines.map((line) => lineOf(line, year))),
        empty ? h("p.muted.empty", {"data-empty": ""}, App.t("statement.ui.empty")) : null,
        h("div.foot.caption", h("span", `${counted} · ${App.t("statement.ui.newest_first")}`)));
    };

    const draw = (body, ctx) => {
        const mine = ++asked;
        Screens.load(body, () => App.api("GET", `/ledgers/${ledgerId()}/statement?${query(ctx)}`, {as: "screen.Statement"}), (done) => {
            if (mine !== asked) return;
            if (!done.ok) return App.fill(body, h("p.said", App.said(done.refused)));
            const found = done.value;
            if (found.accounts.length === 0) return App.fill(body, h("p.muted", {"data-empty": ""}, App.t("statement.ui.none")));
            const figures = found.figures ?? null;
            App.fill(body, h("div.statement", modes(ctx),
                figures ? h("div.figures", {"aria-label": App.t("statement.ui.figures")},
                    figure("opening", App.t("statement.ui.opening"), figures.opening),
                    figure("increases", App.t("statement.ui.increases"), figures.increases, {signed: true}),
                    figure("decreases", App.t("statement.ui.decreases"), figures.decreases, {signed: true}),
                    figure("closing", App.t("statement.ui.closing"), figures.closing, {highlight: true}))
                    : h("p.muted.figures", {"data-empty": ""}, App.t("statement.ui.unchecked")),
                accountsOf(found.accounts),
                figures ? table(found, ctx.period) : h("div.lines")));
        });
    };

    const confirmDelete = (line) => {
        const value = BigInt(line.value);
        const amount = value === 0n ? BigInt(line.gross) : (value < 0n ? -value : value);
        const parts = {name: h("strong", `“${line.name}”`), day: Days.day(line.day), amount: h("strong", Money.real(amount))};
        // The odd pieces are the names of the placeholders, two of them in bold.
        const text = h("p", App.t("entry.ui.removal.text").split(/\{(\w+)\}/).map((piece, at) => at % 2 === 1 ? parts[piece] : piece));
        Dialog.open({title: App.t("entry.ui.removal.title"), lines: [text], button: App.t("ui.common.delete"), confirm: async (dialog) => {
            const done = await App.api("DELETE", `/ledgers/${ledgerId()}/transactions/${Protobuf.idText(line.transaction)}`);
            if (!done.ok) return dialog.said(App.said(done.refused));
            dialog.close();
            Toast.show(App.t("entry.ui.removed"));
            Shell.refresh();
        }});
    };

    const launch = async () => {
        const here = App.still();
        const done = await App.api("GET", `/ledgers/${ledgerId()}/accounts`, {as: "screen.Choices"});
        if (!here()) return;
        if (!done.ok) return Toast.show(App.said(done.refused));
        const options = done.value.accounts.map((choice) => ({value: Protobuf.idText(choice.id),
            label: `${"  ".repeat(choice.depth)}${choice.name}`.replace(/^ +/, (spaces) => "\u00a0".repeat(spaces.length))}));
        const day = App.labeled({name: "day", caption: App.t("entry.ui.date"), value: Days.day(Days.today())});
        const amount = App.labeled({name: "amount", caption: App.t("entry.ui.value")});
        amount.querySelector("input").setAttribute("inputmode", "decimal");
        amount.querySelector("input").setAttribute("placeholder", "0,00");
        const description = App.labeled({name: "description", caption: App.t("entry.ui.description")});
        const filter = {options, placeholder: App.t("entry.ui.combo.filter"), none: App.t("entry.ui.combo.none")};
        const from = Combo.create({name: "from", ...filter});
        const to = Combo.create({name: "to", ...filter});
        const side = (caption, combo) => h("div.labeled", {"data-field": combo.dataset.combo}, h("span.caption", caption), combo);
        const form = h("div.form-grid", h("div.pair", day, amount), description,
            h("div.pair", side(App.t("entry.ui.side.from"), from), side(App.t("entry.ui.side.to"), to)));
        Dialog.open({title: App.t("entry.ui.new"), field: form, button: App.t("ui.common.save"), danger: false, confirm: async (dialog) => {
            const serial = Days.parse(day.querySelector("input").value);
            const typed = Money.parse(amount.querySelector("input").value) ?? 0n;
            // The two accounts say which way it goes: an amount with a sign is none, which the server refuses.
            const cents = typed < 0n ? 0n : typed;
            const body = {
                description: description.querySelector("input").value,
                cents,
                day: serial ?? 9_000_000,
                realized: true,
                account: from.value ? Protobuf.idBytes(from.value) : null,
                category: to.value ? Protobuf.idBytes(to.value) : null,
            };
            const written = await App.api("POST", `/ledgers/${ledgerId()}/transactions`, {send: "screen.Launch", body, as: "screen.Launched"});
            if (!written.ok) return dialog.said(App.said(written.refused));
            dialog.close();
            Toast.show(App.t("entry.ui.saved"));
            Shell.refresh();
        }});
    };

    Shell.body("statement", {draw, action: launch});
})();
