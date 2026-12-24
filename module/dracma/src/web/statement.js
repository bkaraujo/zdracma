/*
 * Extrato, after the prototype, in the shell: what is counted (Realizado, Realizado + planejado, Planejado), the figures
 * of the month (Saldo inicial, Entradas, Saídas, Saldo final), the accounts with a statement by group, each with its box,
 * and the lines of the month, newest first, with Excluir. Lançar (the action of the screen) writes a new one: from the
 * account it leaves (Sai de) to the one it enters (Entra em).
 * The server computes everything (GET /statement and /accounts): the screen only draws what comes and sends what is
 * typed, and what the server refuses is said as it comes.
 */
(() => {
    "use strict";
    const h = App.h;
    const shows = [["realized", "Realizado"], ["both", "Realizado + planejado"], ["planned", "Planejado"]];
    const groups = [["bank", "Banco"], ["credit", "Cartão de crédito"], ["broker", "Corretora"]];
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

    const modes = (ctx) => h("div.modes", {role: "group", "aria-label": "Situação"}, shows.map(([show, label]) => {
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
        return h("aside.accounts", {"aria-label": "Contas do extrato"}, groups.map(([group, title]) => {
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
        }), h("span.caption.count", `${checked.length} de ${accounts.length} contas no extrato`));
    };

    const valueOf = (line) => {
        const value = BigInt(line.value);
        if (value === 0n) return h("span.value.zero", Money.real(line.gross));
        return h(`span.value${value < 0n ? ".neg" : ".pos"}`, Money.real(value, {signed: true}));
    };

    const lineOf = (line) => {
        const title = line.name;
        const remove = h("button.icon.danger-text", {type: "button", "data-action": "delete", "aria-label": `Excluir ${title}`, title: "Excluir"});
        remove.innerHTML = Screens.trash;
        remove.addEventListener("click", () => confirmDelete(line));
        const badges = [
            line.planned ? h("span.badge.warning", "Planejado") : null,
            line.count > 0 ? h("span.badge", `${line.number}/${line.count}`) : null,
        ];
        return h("div.line", {"data-line": title},
            h("span.muted", Days.day(line.day)), h("span.muted", line.accounts),
            h("span.description", h("span.top", h("span.strong.path", line.path), badges), h("span.name", title)),
            h("span.amount", valueOf(line)), h("span.actions", remove));
    };

    const table = (found, month) => {
        const empty = found.lines.length === 0;
        return h("div.lines", h("div.table.statement",
            h("div.head", h("span", "Data"), h("span", "Conta"), h("span", "Descrição"), h("span.amount", "Valor"), h("span.actions", "Ações")),
            found.lines.map(lineOf)),
        empty ? h("p.muted.empty", {"data-empty": ""}, "Nenhum lançamento nas contas marcadas.") : null,
        h("div.foot.caption", h("span", `${found.lines.length} ${found.lines.length === 1 ? "lançamento" : "lançamentos"} em ${Days.name(month)} · mais recentes primeiro`)));
    };

    const draw = (body, ctx) => {
        const mine = ++asked;
        Screens.load(body, () => App.api("GET", `/ledgers/${ledgerId()}/statement?${query(ctx)}`, {as: "screen.Statement"}), (done) => {
            if (mine !== asked) return;
            if (!done.ok) return App.fill(body, h("p.said", App.said(done.refused)));
            const found = done.value;
            if (found.accounts.length === 0) return App.fill(body, h("p.muted", {"data-empty": ""}, "Nenhuma conta com extrato"));
            const figures = found.figures ?? null;
            App.fill(body, h("div.statement", modes(ctx),
                figures ? h("div.figures", {"aria-label": "Resumo do período"},
                    figure("opening", "Saldo inicial", figures.opening),
                    figure("increases", "Entradas", figures.increases, {signed: true}),
                    figure("decreases", "Saídas", figures.decreases, {signed: true}),
                    figure("closing", "Saldo final", figures.closing, {highlight: true}))
                    : h("p.muted.figures", {"data-empty": ""}, "Marque ao menos uma conta para ver o extrato."),
                accountsOf(found.accounts),
                figures ? table(found, ctx.period.month) : h("div.lines")));
        });
    };

    const confirmDelete = (line) => {
        const value = BigInt(line.value);
        const amount = value === 0n ? BigInt(line.gross) : (value < 0n ? -value : value);
        const text = h("p", "O lançamento ", h("strong", `“${line.name}”`), `, de ${Days.day(line.day)}, no valor de `,
            h("strong", Money.real(amount)), ", será excluído com todas as suas linhas.");
        Dialog.open({title: "Excluir lançamento", lines: [text], button: "Excluir", confirm: async (dialog) => {
            const done = await App.api("DELETE", `/ledgers/${ledgerId()}/transactions/${Protobuf.idText(line.transaction)}`);
            if (!done.ok) return dialog.said(App.said(done.refused));
            dialog.close();
            Toast.show("Lançamento excluído");
            Shell.refresh();
        }});
    };

    /** "1.234,56" as cents; null when it is no amount. */
    const centsOf = (text) => {
        const found = /^\s*(\d{1,3}(?:\.?\d{3})*)(?:,(\d{1,2}))?\s*$/.exec(text);
        if (!found) return null;
        return BigInt(found[1].replaceAll(".", "")) * 100n + BigInt((found[2] ?? "0").padEnd(2, "0"));
    };

    const launch = async () => {
        const here = App.still();
        const done = await App.api("GET", `/ledgers/${ledgerId()}/accounts`, {as: "screen.Choices"});
        if (!here()) return;
        if (!done.ok) return Toast.show(App.said(done.refused));
        const options = done.value.accounts.map((choice) => ({value: Protobuf.idText(choice.id),
            label: `${"  ".repeat(choice.depth)}${choice.name}`.replace(/^ +/, (spaces) => "\u00a0".repeat(spaces.length))}));
        const day = App.labeled({name: "day", caption: "Data", value: Days.day(Days.today())});
        const amount = App.labeled({name: "amount", caption: "Valor"});
        amount.querySelector("input").setAttribute("inputmode", "decimal");
        amount.querySelector("input").setAttribute("placeholder", "0,00");
        const description = App.labeled({name: "description", caption: "Descrição"});
        const from = Combo.create({name: "from", options, placeholder: "Digite para filtrar", none: "Nenhuma conta com esse nome."});
        const to = Combo.create({name: "to", options, placeholder: "Digite para filtrar", none: "Nenhuma conta com esse nome."});
        const side = (caption, combo) => h("div.labeled", {"data-field": combo.dataset.combo}, h("span.caption", caption), combo);
        const form = h("div.form-grid", h("div.pair", day, amount), description, h("div.pair", side("Sai de", from), side("Entra em", to)));
        Dialog.open({title: "Novo lançamento", field: form, button: "Salvar", danger: false, confirm: async (dialog) => {
            const serial = Days.parse(day.querySelector("input").value);
            const cents = centsOf(amount.querySelector("input").value) ?? 0n;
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
            Toast.show("Lançamento salvo");
            Shell.refresh();
        }});
    };

    Shell.body("statement", {draw, action: launch});
})();
