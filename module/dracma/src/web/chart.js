/*
 * Plano de contas, after the prototype, in the shell: the tree of the five roots, each account with its type and, for an
 * account of money, its balance at the end of today; at its side Ativos, Passivos and Patrimônio líquido. The groups open
 * and close (Patrimônio líquido and Receitas start closed); the search opens them all. Each row has Nova subconta and,
 * apart from the roots, Editar, Inativar (or Reativar) and Excluir. Nova conta (the action of the screen) asks the name,
 * the type and the group, which lists only the accounts that hold the type.
 * The server computes everything (GET /chart) and decides every change: the screen only draws and sends what is typed.
 */
(() => {
    "use strict";
    const h = App.h;
    const types = [
        ["bank", App.t("chart.ui.type.bank")],
        ["cash", App.t("chart.ui.type.cash")],
        ["credit", App.t("chart.ui.type.credit")],
        ["broker", App.t("chart.ui.type.broker")],
        ["asset", App.t("chart.ui.type.asset")],
        ["liability", App.t("chart.ui.type.liability")],
        ["equity", App.t("chart.ui.type.equity")],
        ["income", App.t("chart.ui.type.income")],
        ["expense", App.t("chart.ui.type.expense")],
    ];
    const shown = {...Object.fromEntries(types), bank: App.t("chart.ui.type.bank.short")};
    const bits = {bank: 0, cash: 1, credit: 2, broker: 3, asset: 4, liability: 5, equity: 6, expense: 7, income: 8};
    const colors = ["#3B82F6", "#22C55E", "#F97316", "#A855F7", "#14B8A6", "#EC4899", "#EAB308", "#EF4444"];
    const icons = {
        add: '<path d="M12 5v14M5 12h14"/>',
        edit: '<path d="M4 20h4L19 9l-4-4L4 16z"/><path d="M14 6l4 4"/>',
        lock: '<rect x="5" y="11" width="14" height="10" rx="2"/><path d="M8 11V7a4 4 0 0 1 8 0v4"/>',
        unlock: '<rect x="5" y="11" width="14" height="10" rx="2"/><path d="M8 11V7a4 4 0 0 1 7.5-2"/>',
    };
    const svg = (paths) => `<svg aria-hidden="true" width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" ` +
        `stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">${paths}</svg>`;

    /** The groups closed, by id; the roots of Patrimônio líquido and Receitas start closed. */
    const closed = new Set();
    let seeded = false;
    let asked = 0;
    /** Every row as last read, for the lists of the dialogs: the search leaves some out of the screen, never out of them. */
    let rows = [];
    App.on("owner", () => {
        asked += 1;
        closed.clear();
        seeded = false;
        rows = [];
    });

    const ledgerId = () => App.ledger.get().id;
    const idOf = (row) => Protobuf.idText(row.id);

    const button = (name, label, paths, call, kind = "") => {
        const made = h(`button.icon${kind}`, {type: "button", "data-action": name, "aria-label": label, title: label.split(" ")[0]});
        made.innerHTML = paths === "trash" ? Screens.trash : svg(icons[paths]);
        made.addEventListener("click", call);
        return made;
    };

    /** The rows whose groups are open, unless there is a search, which shows them all. */
    const visible = (all, searching) => {
        if (searching) return all;
        const result = [];
        const open = [];
        for (const row of all) {
            open.length = row.depth;
            if (open.every((each) => each)) result.push(row);
            open[row.depth] = !closed.has(idOf(row));
        }
        return result;
    };

    const rowOf = (row, searching) => {
        const id = idOf(row);
        const open = searching || !closed.has(id);
        let toggle = h("span.spacer");
        if (row.groups && !searching) {
            toggle = h("button.toggle", {type: "button", "aria-expanded": String(open), "aria-label": App.t(open ? "chart.ui.row.close" : "chart.ui.row.open", {name: row.name})}, open ? "▾" : "▸");
            toggle.addEventListener("click", () => {
                if (open) closed.add(id);
                else closed.delete(id);
                Shell.refresh();
            });
        }
        const dot = row.color > 0 ? h("span.dot") : null;
        if (dot) dot.style.background = colors[(row.color - 1) % colors.length];
        const name = h("span.tree", toggle, dot, h(row.root || row.groups ? "span.strong" : "span", row.name),
            row.inactive ? h("span.badge.quiet", App.t("chart.ui.row.inactive")) : null);
        name.style.paddingLeft = `${row.depth * 22}px`;
        const balance = row.balance === undefined || row.balance === null ? h("span.amount") :
            h(`span.amount${BigInt(row.balance) < 0n ? ".neg" : ""}`, Money.real(row.balance));
        const actions = [button("add", App.t("chart.ui.row.add", {name: row.name}), "add", () => form({parent: id, type: typeUnder(row)}), ".ok-text")];
        if (!row.root) {
            actions.push(button("edit", App.t("chart.ui.row.edit", {name: row.name}), "edit", () => form({edit: row})));
            const padlock = App.t(row.inactive ? "chart.ui.row.reactivate" : "chart.ui.row.inactivate", {name: row.name});
            actions.push(button("freeze", padlock, row.inactive ? "unlock" : "lock", () => freeze(row)));
            actions.push(button("delete", App.t("chart.ui.row.delete", {name: row.name}), "trash", () => remove(row), ".danger-text"));
        }
        return h("div.line", {"data-row": row.name, class: row.inactive ? "inactive" : ""},
            name, h("span.muted", shown[row.type]), balance, h("span.actions", actions));
    };

    /** The type a new account under `row` starts with: its own when it holds it, else the first it holds. */
    const typeUnder = (row) => {
        if ((row.holds >> bits[row.type]) & 1) return row.type;
        return types.map(([type]) => type).find((type) => (row.holds >> bits[type]) & 1) ?? "expense";
    };

    const side = (name, caption, cents, note, kind = "") => h("div.figure", {"data-figure": name},
        h("span.caption", caption), h(`span.value${kind}`, Money.real(cents)), h("span.caption", note));

    const plural = (count, one, many) => App.t(count === 1 ? one : many, {count});

    const draw = (body, ctx) => {
        const mine = ++asked;
        const search = ctx.search.trim();
        const read = (params) => App.api("GET", `/ledgers/${ledgerId()}/chart?${new URLSearchParams({...params, day: String(Days.today())})}`,
            {as: "screen.Chart"});
        const readAll = () => Promise.all(search === "" ? [read({})] : [read({search}), read({})]);
        Screens.load(body, readAll, (answers) => {
            if (mine !== asked) return;
            const failed = answers.find((done) => !done.ok);
            if (failed) return App.fill(body, h("p.said", App.said(failed.refused)));
            const found = answers[0].value;
            rows = answers.at(-1).value.rows;
            if (!seeded) {
                seeded = true;
                found.rows.filter((row) => row.root && (row.type === "equity" || row.type === "income")).forEach((row) => closed.add(idOf(row)));
            }
            const searching = search !== "";
            const assets = found.assets ?? {total: 0, count: 0, inactive: 0};
            const liabilities = found.liabilities ?? {total: 0, count: 0, inactive: 0};
            App.fill(body, h("div.chart",
                h("span.caption.hint", App.t("chart.ui.hint")),
                h("div.chart-columns",
                    h("div.lines", h("div.table.tree",
                        h("div.head", h("span", App.t("chart.ui.column.account")), h("span", App.t("chart.ui.type")),
                            h("span.amount", App.t("chart.ui.column.balance", {day: Days.day(found.day)})), h("span.actions", App.t("chart.ui.column.actions"))),
                        visible(found.rows, searching).map((row) => rowOf(row, searching))),
                    found.rows.length === 0 ? h("p.muted.empty", {"data-empty": ""}, App.t("chart.ui.none")) : null),
                    h("aside.sides",
                        side("assets", App.t("chart.ui.assets"), assets.total, [plural(assets.count, "chart.ui.assets.one", "chart.ui.assets.many"),
                            assets.inactive > 0 ? plural(assets.inactive, "chart.ui.inactive.one", "chart.ui.inactive.many") : null].filter(Boolean).join(", "), ".pos"),
                        side("liabilities", App.t("chart.ui.liabilities"), liabilities.total,
                            plural(liabilities.count, "chart.ui.liabilities.one", "chart.ui.liabilities.many"), ".neg"),
                        side("net", App.t("chart.ui.net"), found.net, App.t("chart.ui.net.note"))))));
        });
    };

    /** The rows of `id` and its subaccounts. */
    const within = (id) => {
        const at = rows.findIndex((row) => idOf(row) === id);
        if (at < 0) return new Set();
        const result = new Set([id]);
        for (let index = at + 1; index < rows.length && rows[index].depth > rows[at].depth; index += 1) result.add(idOf(rows[index]));
        return result;
    };

    const parents = (type, editing) => {
        const out = editing ? within(idOf(editing)) : new Set();
        return rows.filter((row) => (row.holds >> bits[type]) & 1 && !out.has(idOf(row)))
            .map((row) => ({value: idOf(row), label: `${"\u00a0\u00a0".repeat(row.depth)}${row.name}`}));
    };

    /** Nova conta (under `parent`, of `type`) or Editar conta (`edit`). */
    const form = ({parent = null, type = "expense", edit = null} = {}) => {
        let chosen = edit ? edit.type : type;
        let group = edit ? (rows.find((row) => within(idOf(row)).has(idOf(edit)) && row.depth === edit.depth - 1) ?? null) : null;
        group = group ? idOf(group) : parent;
        const name = App.labeled({name: "name", caption: App.t("chart.ui.name"), value: edit ? edit.name : ""});
        name.querySelector("input").setAttribute("placeholder", App.t("chart.ui.name.example"));
        const holder = h("div.labeled", {"data-field": "parent"}, h("span.caption", App.t("chart.ui.parent")));
        const pickParent = () => {
            const options = parents(chosen, edit);
            if (!options.some((option) => option.value === group)) group = null;
            const combo = Combo.create({name: "parent", options, chosen: group, placeholder: App.t("chart.ui.parent.choose"), none: App.t("chart.ui.none"),
                onPick: (value) => {
                    group = value;
                }});
            holder.replaceChildren(h("span.caption", App.t("chart.ui.parent")), combo);
        };
        const kind = Combo.create({name: "type", options: types.map(([value, label]) => ({value, label})), chosen, placeholder: App.t("chart.ui.type.choose"),
            none: App.t("chart.ui.type.none"), onPick: (value) => {
                chosen = value;
                pickParent();
            }});
        pickParent();
        const fields = h("div.form-grid", name, h("div.pair", h("div.labeled", {"data-field": "type"}, h("span.caption", App.t("chart.ui.type")), kind), holder),
            h("span.caption", App.t("chart.ui.parent.hint")));
        Dialog.open({title: App.t(edit ? "chart.ui.edit" : "chart.ui.new"), field: fields, button: App.t("ui.common.save"), danger: false, confirm: async (dialog) => {
            const body = {name: name.querySelector("input").value, type: chosen, parent: group ? Protobuf.idBytes(group) : null};
            const path = edit ? `/ledgers/${ledgerId()}/chart/accounts/${idOf(edit)}` : `/ledgers/${ledgerId()}/chart/accounts`;
            const done = await App.api(edit ? "PUT" : "POST", path, {send: "screen.AccountSpec", body, as: "screen.Done"});
            if (!done.ok) return dialog.said(App.said(done.refused));
            dialog.close();
            if (group) closed.delete(group);
            Toast.show(App.t(edit ? "chart.ui.changed" : "chart.ui.created"));
            Shell.refresh();
        }});
    };

    const freeze = async (row) => {
        try {
            const done = await App.api("PUT", `/ledgers/${ledgerId()}/chart/accounts/${idOf(row)}/inactive`,
                {send: "screen.Inactive", body: {inactive: !row.inactive}, as: "screen.Done"});
            if (!done.ok) return Toast.show(App.said(done.refused));
            Toast.show(App.t(row.inactive ? "chart.ui.reactivated" : "chart.ui.inactivated"));
            Shell.refresh();
        } catch (error) {
            if (error instanceof App.Offline) Toast.show(App.said({key: "server.unreachable"}));
            else if (!(error instanceof App.Expired)) throw error;
        }
    };

    const remove = (row) => {
        let target = null;
        const others = rows.filter((other) => !within(idOf(row)).has(idOf(other)))
            .map((other) => ({value: idOf(other), label: `${"\u00a0\u00a0".repeat(other.depth)}${other.name}`}));
        const move = h("div.labeled.hidden", {"data-field": "rebase"}, h("span.caption", App.t("chart.ui.removal.rebase")),
            Combo.create({name: "rebase", options: others, placeholder: App.t("chart.ui.removal.choose"), none: App.t("chart.ui.none"), onPick: (value) => {
                target = value;
            }}));
        const [before, after] = App.t("chart.ui.removal.text").split("{name}");
        Dialog.open({title: App.t("chart.ui.removal"), lines: [h("p", before, h("strong", `“${row.name}”`), after)], field: move, button: App.t("ui.common.delete"),
            confirm: async (dialog) => {
                const rebase = target ? `?rebase=${target}` : "";
                const done = await App.api("DELETE", `/ledgers/${ledgerId()}/chart/accounts/${idOf(row)}${rebase}`, {as: "screen.Done"});
                if (!done.ok) {
                    if (done.refused.key === "account.rebase.required") move.classList.remove("hidden");
                    return dialog.said(App.said(done.refused));
                }
                dialog.close();
                Toast.show(App.t("chart.ui.removed"));
                Shell.refresh();
            }});
    };

    Shell.body("chart", {draw, action: () => form({})});
})();
