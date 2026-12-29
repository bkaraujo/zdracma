/*
 * Orçamento, after the prototype, in the shell: the year of the top bar, Receitas orçadas, Despesas orçadas, Resultado
 * orçado and the result realized the year before in cards; under them a grid of the accounts of income and expense by
 * month, with the year's total and what was realized the year before, the groups adding up their accounts, and the result
 * at the foot. A month of an account without subaccounts is edited in its own cell: Enter saves and goes down, Tab to the
 * next month, the arrows move, Control+Enter repeats it in the months after it and Escape gives up. Copiar realizado
 * fills the year with what each account realized the year before; Limpar takes the year out; both ask first.
 * The server computes everything (GET /budget) and decides every change: the screen only draws and sends what is typed.
 */
(() => {
    "use strict";
    const h = App.h;
    /** The months as Jan, Fev: without the dot of the abbreviation. */
    const short = Array.from({length: 12}, (_, index) => App.t(`format.month.short.${index + 1}`))
        .map((month) => month[0].toUpperCase() + month.slice(1).replace(".", ""));

    /** The cell being edited ({year, account, month 0 to 11}), what was typed in it, and why it was refused. */
    const state = {editing: null, typed: null, said: ""};
    let asked = 0;
    const folded = Screens.folding();
    /** The rows last drawn: the accounts without subaccounts in order, and the months of each, to move and to compare. */
    let leaves = [];
    let pending = null;
    App.on("owner", () => {
        asked += 1;
        leave();
        leaves = [];
    });

    const ledgerId = () => App.ledger.get().id;
    const idText = (id) => Protobuf.idText(id);

    const failed = (error) => {
        if (error instanceof App.Offline) Toast.show(App.said({key: "server.unreachable"}));
        else if (!(error instanceof App.Expired)) throw error;
    };

    /** What is typed in a cell as cents: empty is zero; null when it is no amount. */
    const centsOf = (text) => String(text).trim() === "" ? 0n : Money.parse(text);

    /** No cell is being edited, nor waits with what was refused in it. */
    const leave = () => Object.assign(state, {editing: null, typed: null, said: ""});

    const cellAt = (account, month) => leaves.find((leaf) => leaf.id === account)?.months[month] ?? 0n;

    /** Where the cell goes after `move` ([rows, months]); null past the edges. */
    const nextOf = (editing, move) => {
        if (!Array.isArray(move)) return null;
        const row = leaves.findIndex((leaf) => leaf.id === editing.account) + move[0];
        const month = editing.month + move[1];
        if (row < 0 || row >= leaves.length || month < 0 || month > 11) return null;
        return {year: editing.year, account: leaves[row].id, month};
    };

    /** Saves the cell being edited, then moves as `move` says ("repeat" for the months after it too). */
    const confirm = (move) => {
        pending ??= save(move).finally(() => {
            pending = null;
        });
        return pending;
    };

    const save = async (move) => {
        const editing = state.editing;
        if (!editing) return {ok: true, changed: false};
        const input = document.querySelector("[data-editing] input");
        // The cell is out of the screen (hidden by the search, or the year being read again) and nothing refused waits: the
        // month stays as it is; an empty text means zero only in the field.
        if (!input && state.typed === null) return {ok: true, changed: false};
        const typed = input ? input.value : state.typed;
        const cents = centsOf(typed);
        if (cents === null) return refuse(editing, typed, App.t("budget.ui.cell.invalid"));
        const last = move === "repeat" ? 11 : editing.month;
        let changed = false;
        for (let month = editing.month; month <= last; month += 1) changed ||= cellAt(editing.account, month) !== cents;
        if (changed) {
            try {
                const body = {account: Protobuf.idBytes(editing.account), month: editing.month + 1, amount: cents, following: move === "repeat"};
                const done = await App.api("PUT", `/ledgers/${ledgerId()}/budget/${editing.year}/cells`, {send: "screen.BudgetCell", body, as: "screen.Done"});
                if (!done.ok) return refuse(editing, typed, App.said(done.refused));
            } catch (error) {
                failed(error);
                if (error instanceof App.Expired) return {ok: false, changed: false};
                return refuse(editing, typed, App.said({key: "server.unreachable"}));
            }
            Toast.show(App.t("budget.ui.saved"));
        }
        // Another cell, or none, since it was sent (Escape, another year): it stays as it is.
        if (state.editing === editing) Object.assign(state, {editing: nextOf(editing, move), typed: null, said: ""});
        Shell.refresh();
        return {ok: true, changed};
    };

    /** The cell stays with what was typed and why it was refused; left since it was sent, only a notice says it. */
    const refuse = (editing, typed, said) => {
        if (state.editing === editing) Object.assign(state, {typed, said});
        else Toast.show(said);
        Shell.refresh();
        return {ok: false, changed: false};
    };

    const cancel = () => {
        leave();
        Shell.refresh();
    };

    /** Opens the month of an account, saving the one being edited first; a refused one stays. */
    const edit = async (year, account, month) => {
        const now = state.editing;
        if (now && (now.account !== account || now.month !== month)) {
            const done = await confirm(null);
            if (!done.ok) return;
        }
        state.editing = {year, account, month};
        state.typed = null;
        Shell.refresh();
    };

    const keyed = (event) => {
        if (event.altKey) return;
        const moves = {ArrowUp: [-1, 0], ArrowDown: [1, 0], ArrowLeft: [0, -1], ArrowRight: [0, 1]};
        let move;
        if (event.key === "Enter") move = event.ctrlKey ? "repeat" : [event.shiftKey ? -1 : 1, 0];
        else if (event.key === "Tab") move = [0, event.shiftKey ? -1 : 1];
        else if (event.key === "Escape") {
            event.preventDefault();
            return cancel();
        } else move = moves[event.key];
        if (!move) return;
        event.preventDefault();
        confirm(move);
    };

    const cellOf = (year, row, month) => {
        const account = idText(row.id);
        const label = App.t("budget.ui.cell", {account: row.name, month: Days.name(month + 1)});
        const editing = state.editing;
        if (editing && editing.year === year && editing.account === account && editing.month === month) {
            const input = h("input", {value: state.typed ?? Money.format(row.months[month]), inputmode: "decimal", "aria-label": label,
                "aria-invalid": String(state.said !== "")});
            input.addEventListener("keydown", keyed);
            input.addEventListener("blur", () => setTimeout(() => {
                if (input.isConnected && document.activeElement !== input && state.editing === editing) confirm(null);
            }, 0));
            return h("td.cell", {"data-editing": "", class: state.said ? "refused" : ""}, input);
        }
        const button = h("button", {type: "button", "aria-label": label, title: App.t("budget.ui.cell.edit")}, Money.format(row.months[month]));
        button.addEventListener("click", () => edit(year, account, month));
        return h("td.cell.pick", button);
    };

    /** A group adds up its accounts: a click on it says so. */
    const refusedGroup = () => {
        state.said = App.t("budget.ui.group.refused");
        Shell.refresh();
    };

    const rowOf = (year, row) => {
        const whole = (cents, kind = "") => h(`td.cell.amount${kind}`, Money.format(cents));
        const months = Array.from({length: 12}, (_, month) => {
            if (row.kind === "leaf") return cellOf(year, row, month);
            const cell = whole(row.months[month] ?? 0);
            cell.addEventListener("click", refusedGroup);
            return cell;
        });
        return {name: row.name, depth: row.depth, attributes: {"data-row": row.name, class: `line of-${row.kind}${row.depth === 0 ? " strong" : ""}`},
            cells: [...months, whole(row.total), whole(row.before)]};
    };

    const resultOf = (found) => {
        const cells = [...found.result, found.total, found.before].map((cents) => h("td.cell.amount", {class: Screens.toneOf(cents)}, Money.format(cents)));
        return {name: App.t("budget.ui.result"), depth: 0, attributes: {"data-row": App.t("budget.ui.result"), class: "line result strong"}, cells, branch: "leaf"};
    };

    const draw = (body, ctx) => {
        const mine = ++asked;
        const year = ctx.period.year;
        if (state.editing && state.editing.year !== year) leave();
        const params = new URLSearchParams({year: String(year)});
        if (ctx.search.trim() !== "") params.set("search", ctx.search.trim());
        Screens.load(body, () => App.api("GET", `/ledgers/${ledgerId()}/budget?${params}`, {as: "screen.Budget"}), (done) => {
            if (mine !== asked) return;
            if (!done.ok) return App.fill(body, h("p.said", App.said(done.refused)));
            const found = done.value;
            const rows = folded(found.rows, ctx.search.trim() !== "", (row) => ({...rowOf(year, row), source: row}));
            // The keys move over the months in sight: those of the accounts under closed groups are not.
            leaves = rows.map((row) => row.source).filter((row) => row.kind === "leaf")
                .map((row) => ({id: idText(row.id), months: row.months.map((cents) => BigInt(cents))}));
            const grid = Screens.grid({name: "budget", kind: "table.budget", rows: [...rows, resultOf(found)],
                titles: [App.t("budget.ui.column.account"), ...short, App.t("budget.ui.column.total"), App.t("budget.ui.column.before", {year: year - 1})]});
            grid.querySelector("table").setAttribute("aria-label", App.t("budget.ui.table", {year}));
            App.fill(body, h("div.stack.budget",
                Screens.figures(
                    Screens.figure("income", App.t("budget.ui.income.expected"), Money.format(found.income), {tone: "pos"}),
                    Screens.figure("expense", App.t("budget.ui.expense.expected"), Money.format(found.expense), {tone: "neg"}),
                    Screens.figure("result", App.t("budget.ui.result.expected"), Money.format(found.total), {tone: Screens.toneOf(found.total)}),
                    Screens.figure("realized", App.t("budget.ui.expense.realized"), Money.format(found.realized),
                        {note: App.t("budget.ui.realized.share", {share: Money.hundredths(found.realized_share)})})),
                h("p.said.reserved", {role: "alert", title: state.said}, state.said),
                grid));
            const input = body.querySelector("[data-editing] input");
            if (input) {
                input.focus();
                input.select();
            }
        });
    };

    /** Copiar realizado, Limpar and Salvar, in the tools of the screen. */
    const tools = ({period}) => {
        const year = period.year;
        /** Asks first: the whole year is written in place of what it plans. */
        const write = ({method, path, title, line, button, said}) => Dialog.open({title, button, width: 480, line: false, danger: false,
            lines: [[line], [App.t("budget.ui.replaced"), "muted"]],
            confirm: async (dialog) => {
                const done = await App.api(method, `/ledgers/${ledgerId()}/budget/${year}${path}`, {as: "screen.Done"});
                if (!done.ok) return dialog.said(App.said(done.refused));
                dialog.close();
                leave();
                Toast.show(said);
                Shell.refresh();
            }});
        const copy = h("button", {type: "button", "data-action": "copy"}, App.t("budget.ui.copy.year", {year: year - 1}));
        copy.addEventListener("click", () => write({method: "POST", path: "/copy",
            title: App.t("budget.ui.copy.title"), button: App.t("budget.ui.copy"),
            line: App.t("budget.ui.copy.line", {year, before: year - 1}), said: App.t("budget.ui.copied", {year, before: year - 1})}));
        const clear = h("button", {type: "button", "data-action": "clear"}, App.t("budget.ui.clear"));
        clear.addEventListener("click", () => write({method: "DELETE", path: "",
            title: App.t("budget.ui.clear.title"), button: App.t("budget.ui.clear"),
            line: App.t("budget.ui.clear.line", {year}), said: App.t("budget.ui.cleared")}));
        const keep = h("button.primary", {type: "button", "data-action": "save"}, App.t("ui.common.save"));
        keep.addEventListener("click", async () => {
            const done = await confirm(null);
            if (done.ok && !done.changed) Toast.show(App.t("budget.ui.saved"));
        });
        return [copy, clear, keep];
    };

    Shell.body("budget", {draw, tools});
})();
