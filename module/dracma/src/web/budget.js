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
    const colors = ["#3B82F6", "#22C55E", "#F97316", "#A855F7", "#14B8A6", "#EC4899", "#EAB308", "#EF4444"];
    const short = ["Jan", "Fev", "Mar", "Abr", "Mai", "Jun", "Jul", "Ago", "Set", "Out", "Nov", "Dez"];

    /** The cell being edited ({year, account, month 0 to 11}), what was typed in it, and why it was refused. */
    const state = {editing: null, typed: null, said: ""};
    let asked = 0;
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
        if (cents === null) return refuse(editing, typed, "Valor inválido: use números como 1.234,56.");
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
            Toast.show("Orçamento salvo");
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
        const label = `${row.name}, ${Days.name(month + 1)}`;
        const editing = state.editing;
        if (editing && editing.year === year && editing.account === account && editing.month === month) {
            const input = h("input", {value: state.typed ?? Money.format(row.months[month]), inputmode: "decimal", "aria-label": label,
                "aria-invalid": String(state.said !== "")});
            input.addEventListener("keydown", keyed);
            input.addEventListener("blur", () => setTimeout(() => {
                if (input.isConnected && document.activeElement !== input && state.editing === editing) confirm(null);
            }, 0));
            return h("span.cell", {"data-editing": "", class: state.said ? "refused" : ""}, input);
        }
        const button = h("button.cell", {type: "button", "aria-label": label, title: "Clique para editar"}, Money.format(row.months[month]));
        button.addEventListener("click", () => edit(year, account, month));
        return h("span.cell", button);
    };

    const dot = (row) => {
        const made = h("span.dot");
        if (row.color > 0) made.style.background = colors[(row.color - 1) % colors.length];
        else made.classList.add("income");
        return made;
    };

    const rowOf = (year, row, depth) => {
        const name = h("span.name", row.kind === "group" ? dot(row) : null, h(row.kind === "group" ? "strong" : "span", row.name));
        name.style.paddingLeft = `${12 + depth * 16}px`;
        if (row.kind === "title") return h("div.line.title", {"data-row": row.name}, h("span.name", row.name.toUpperCase()));
        const months = row.months.map((cents, month) => row.kind === "leaf" ? cellOf(year, row, month) : h("span.amount", Money.format(cents)));
        return h(`div.line.${row.kind}`, {"data-row": row.name}, name, months,
            h("span.amount.strong", Money.format(row.total)), h("span.amount.muted", Money.format(row.before)));
    };

    const card = (name, caption, cents, note, kind = "") => h("div.figure", {"data-figure": name},
        h("span.caption", caption), h(`span.value${kind}`, Money.real(cents)), h("span.caption", note));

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
            leaves = found.rows.filter((row) => row.kind === "leaf").map((row) => ({id: idText(row.id), months: row.months.map((cents) => BigInt(cents))}));
            const total = BigInt(found.total);
            let expense = false;
            const rows = found.rows.map((row) => {
                if (row.kind === "title") expense = true;
                return rowOf(year, row, Math.max(0, row.depth - (expense ? 1 : 0)));
            });
            const tone = total < 0n ? ".neg" : ".pos";
            App.fill(body, h("div.budget",
                h("div.figures.four",
                    card("income", "Receitas orçadas", found.income, `média de ${Money.real(found.income_average)} por mês`, ".pos"),
                    card("expense", "Despesas orçadas", found.expense, `média de ${Money.real(found.expense_average)} por mês`, ".neg"),
                    card("result", "Resultado orçado", found.total, `${Money.hundredths(found.percent)} da receita`, tone),
                    card("before", `Resultado realizado em ${year - 1}`, found.before, "referência para o ano novo")),
                h("p.caption.hint", "Valores por mês em R$. Nas contas-pai, a soma das filhas. Só contas sem subcontas recebem valor: " +
                    "clique no mês para editar na própria célula. Enter confirma e desce, Tab vai ao mês seguinte, as setas andam, " +
                    "Ctrl+Enter repete nos meses seguintes e Esc desfaz."),
                h("p.said.reserved", {role: "alert", title: state.said}, state.said),
                h("div.grid-scroll", h("div.table.budget", {role: "table", "aria-label": `Orçamento de ${year}`},
                    h("div.head", h("span", "Conta"), short.map((month) => h("span.amount", month)), h("span.amount", `Total ${year}`),
                        h("span.amount", `Realizado ${year - 1}`)),
                    rows,
                    h(`div.line.result${tone}`, {"data-row": "Resultado"}, h("span.name.strong", "Resultado"),
                        found.result.map((cents) => h("span.amount", Money.format(cents))),
                        h("span.amount", Money.format(found.total)), h("span.amount.muted", Money.format(found.before)))))));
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
        const write = ({method, path, title, line, button, said}) => Dialog.open({title, lines: [[line], ["O orçamento que o ano tem hoje é substituído.", "muted"]], button,
            confirm: async (dialog) => {
                const done = await App.api(method, `/ledgers/${ledgerId()}/budget/${year}${path}`, {as: "screen.Done"});
                if (!done.ok) return dialog.said(App.said(done.refused));
                dialog.close();
                leave();
                Toast.show(said);
                Shell.refresh();
            }});
        const copy = h("button", {type: "button", "data-action": "copy"}, `Copiar realizado de ${year - 1}`);
        copy.addEventListener("click", () => write({method: "POST", path: "/copy", title: "Copiar realizado", button: "Copiar",
            line: `O orçamento de ${year} passa a ser o realizado de ${year - 1}, mês a mês.`, said: `Realizado de ${year - 1} copiado para ${year}`}));
        const clear = h("button", {type: "button", "data-action": "clear"}, "Limpar");
        clear.addEventListener("click", () => write({method: "DELETE", path: "", title: "Limpar orçamento", button: "Limpar",
            line: `Todos os valores de ${year} serão apagados.`, said: "Orçamento limpo"}));
        const keep = h("button.primary", {type: "button", "data-action": "save"}, "Salvar");
        keep.addEventListener("click", async () => {
            const done = await confirm(null);
            if (done.ok && !done.changed) Toast.show("Orçamento salvo");
        });
        return [copy, clear, keep];
    };

    Shell.body("budget", {draw, tools});
})();
