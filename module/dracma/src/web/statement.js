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

    /** "+ 1.234,56" or "− 1.234,56", as the desktop writes what comes in and goes out. */
    const signed = (cents) => {
        const value = BigInt(cents);
        return `${value < 0n ? "\u2212" : "+"} ${Money.format(value < 0n ? -value : value)}`;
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
        return h("aside.accounts.card", {"aria-label": App.t("statement.ui.accounts")}, Screens.keep("accounts", h("div.scrolls", groups.map(([group, title]) => {
            const members = accounts.filter((account) => account.group === group);
            if (members.length === 0) return null;
            return h("fieldset", {"data-group": group}, h("legend", title), members.map((account) => {
                const id = Protobuf.idText(account.id);
                const box = h("input", {type: "checkbox", checked: account.checked});
                box.addEventListener("change", () => {
                    state.checked = box.checked ? [...checked, id] : checked.filter((other) => other !== id);
                    Shell.refresh();
                });
                return h("label.account", {"data-account": account.name}, box, h("span.cut", {title: account.name}, account.name));
            }));
        }))));
    };

    const valueOf = (line) => h("span.value", {class: Screens.toneOf(line.value)}, signed(line.value));

    const lineOf = (line, year) => {
        const title = line.name;
        const remove = h("button.icon.danger-text", {type: "button", "data-action": "delete",
            "aria-label": App.t("entry.ui.removal.action", {name: title}), title: App.t("ui.common.delete")}, Screens.icon("trash"));
        remove.addEventListener("click", () => confirmDelete(line));
        const change = h("button.icon", {type: "button", "data-action": "edit",
            "aria-label": `${App.t("entry.ui.edit")} ${title}`, title: App.t("entry.ui.edit")}, Screens.icon("edit"));
        change.addEventListener("click", () => Entry.open(line.transaction, {editing: true, year}));
        const badges = [
            line.planned ? h("span.badge.warning", App.t("statement.ui.show.planned")) : null,
            line.count > 0 ? h("span.badge", `${line.number}/${line.count}`) : null,
        ];
        const row = h("div.line", {"data-line": title},
            h("span", Days.day(line.day)), h("span", {title: line.accounts}, line.accounts),
            h("span.description", h("span.top", h("span.strong.path", line.path), badges), h("span.name", title)),
            h("span.amount", valueOf(line)), h("span.actions", change, remove));
        row.addEventListener("click", (event) => {
            if (!event.target.closest("button")) Entry.open(line.transaction, {year});
        });
        return row;
    };

    const table = (found, {month, year}) => {
        const count = found.lines.length;
        const counted = App.t(count === 1 ? "statement.ui.foot.one" : "statement.ui.foot.many", {count, month: Days.name(month)});
        return [count === 0 ? h("p.muted.empty.grow", {"data-empty": ""}, App.t("statement.ui.empty")) : Screens.table("statement",
            [App.t("entry.ui.date"), App.t("statement.ui.column.account"), App.t("entry.ui.description"), [App.t("entry.ui.value"), "amount"],
                [App.t("statement.ui.column.actions"), "amount"]], found.lines.map((line) => lineOf(line, year))),
        h("p.foot.muted", `${counted} · ${App.t("statement.ui.newest_first")}`)];
    };

    const draw = (body, ctx) => {
        const mine = ++asked;
        Screens.load(body, () => App.api("GET", `/ledgers/${ledgerId()}/statement?${query(ctx)}`, {as: "screen.Statement"}), (done) => {
            if (mine !== asked) return;
            if (!done.ok) return App.fill(body, h("p.said", App.said(done.refused)));
            const found = done.value;
            if (found.accounts.length === 0) return App.fill(body, h("p.muted", {"data-empty": ""}, App.t("statement.ui.none")));
            const figures = found.figures ?? null;
            App.fill(body, h("div.statement-screen",
                h("div.statement-side", modes(ctx), accountsOf(found.accounts)),
                h("div.statement-main", figures ? [Screens.figures(
                    Screens.figure("opening", App.t("statement.ui.opening"), Money.format(figures.opening)),
                    Screens.figure("increases", App.t("statement.ui.increases"), signed(figures.increases), {tone: "pos"}),
                    Screens.figure("decreases", App.t("statement.ui.decreases"), signed(figures.decreases), {tone: "neg"}),
                    Screens.figure("closing", App.t("statement.ui.closing"), Money.format(figures.closing), {highlight: true})),
                table(found, ctx.period)] : h("p.muted", {"data-empty": ""}, App.t("statement.ui.unchecked")))));
        });
    };

    const confirmDelete = (line) => {
        const value = BigInt(line.value);
        const amount = value === 0n ? BigInt(line.gross) : (value < 0n ? -value : value);
        Dialog.removeEntry({name: line.name, day: line.day, amount, remove: async (dialog) => {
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
        const typed = (name, value) => h("input", {name, value, autocomplete: "off", spellcheck: "false"});
        const day = App.titled("day", App.t("entry.ui.date"), typed("day", Days.day(Days.today())));
        const amount = App.titled("amount", App.t("entry.ui.value"), Money.field("amount"));
        const plan = App.titled("installments", App.t("entry.ui.installments"), typed("installments", "1"));
        plan.querySelector("input").setAttribute("inputmode", "numeric");
        const description = App.titled("description", App.t("entry.ui.description"), typed("description", ""));
        const filter = {options, placeholder: App.t("entry.ui.choose"), none: App.t("entry.ui.combo.none")};
        const from = Combo.create({name: "from", ...filter});
        const to = Combo.create({name: "to", ...filter});
        const side = (caption, combo) => App.titled(combo.dataset.combo, caption, combo);
        const form = h("div.form-grid", h("div.pair", day, amount, plan), description,
            h("div.pair", side(App.t("entry.ui.side.from"), from), side(App.t("entry.ui.side.to"), to)));
        Dialog.open({title: App.t("entry.ui.new"), field: form, button: App.t("ui.common.save"), danger: false, confirm: async (dialog) => {
            const serial = Days.parse(day.querySelector("input").value);
            const value = Money.parse(amount.querySelector("input").value) ?? 0n;
            const count = plan.querySelector("input").value.trim();
            // The two accounts say which way it goes: an amount with a sign is none, which the server refuses.
            const cents = value < 0n ? 0n : value;
            const body = {
                description: description.querySelector("input").value,
                cents,
                day: serial ?? 9_000_000,
                realized: true,
                // What is no number of installments goes as one too large, which the server refuses.
                installments: /^\d{1,4}$/.test(count) && count > 0 ? Number(count) : 65_535,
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
