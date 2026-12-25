/*
 * Importação, after the prototype, in the shell: the steps Arquivo, Revisão and Importado. Arquivo takes the file of the
 * bank (and the password of the PDF, when it asks); Revisão shows what it is, the account it goes into, whether its
 * lines add up to the total it declares, and each line with its description, its category (suggested by a rule or by
 * the history, or chosen) and whether it is imported; the foot says how many go, their total and why Importar can't go
 * yet. Nothing is written before Importar. Buscar shows only the lines with what is typed, as on the desktop.
 * The server reads the file and computes the review with every choice made (POST /import/review), and writes the lines
 * chosen (POST /import/confirm): the screen only draws what comes and sends what is chosen.
 */
(() => {
    "use strict";
    const h = App.h;
    const issuers = {btg: App.t("importing.ui.issuer.btg"), sicoob: App.t("importing.ui.issuer.sicoob"),
        santander: App.t("importing.ui.issuer.santander"), flash: App.t("importing.ui.issuer.flash")};
    const situations = {new: [App.t("importing.ui.situation.new"), "ok"], duplicate: [App.t("importing.ui.situation.duplicate"), "quiet"],
        closed: [App.t("importing.ui.situation.closed"), "quiet"]};
    const sources = {rule: App.t("importing.ui.source.rule"), history: App.t("importing.ui.source.history"),
        chosen: App.t("importing.ui.source.chosen")};

    /** The file (name and bytes), the review the server gave, what was chosen of each line and how it ended. */
    const colors = ["#3B82F6", "#22C55E", "#F97316", "#A855F7", "#14B8A6", "#EC4899", "#EAB308", "#EF4444"];
    const state = {name: "", bytes: null, password: "", review: null, account: null, choices: new Map(), accept: false,
        changing: new Set(), done: null, said: ""};
    let asked = 0;
    let shown = null;
    let search = "";
    /** The accounts that may be a category, as Lançar offers them. */
    let categories = null;

    const ledgerId = () => App.ledger.get().id;

    const failed = (error) => {
        if (error instanceof App.Offline) Toast.show(App.said({key: "server.unreachable"}));
        else if (!(error instanceof App.Expired)) throw error;
    };

    /** The refusal said; "Linha 3: …" when it was of one line. */
    const saidOf = (refused) => {
        const line = refused.params?.find((param) => param.name === "line");
        return line ? App.t("importing.ui.line_refused", {line: line.value, message: App.said(refused)}) : App.said(refused);
    };

    const reset = () => {
        // The answer of a review still on its way is of the file left.
        asked += 1;
        Object.assign(state, {name: "", bytes: null, password: "", review: null, account: null, accept: false, done: null, said: ""});
        state.choices.clear();
        state.changing.clear();
        render();
    };
    App.on("owner", () => {
        categories = null;
        reset();
    });

    /** What is sent: the file, the account, every choice made. */
    const file = () => ({
        bytes: state.bytes ?? new Uint8Array(0),
        password: state.password,
        account: state.account ? Protobuf.idBytes(state.account) : null,
        choices: [...state.choices.entries()].map(([index, choice]) => ({index, include: choice.include,
            category: choice.category ? Protobuf.idBytes(choice.category) : null, description: choice.description})),
        accept_difference: state.accept,
    });

    /** The review again, with what is chosen now; an answer older than the last asked is left. */
    const review = async () => {
        const mine = ++asked;
        let done;
        try {
            done = await App.api("POST", `/ledgers/${ledgerId()}/import/review`, {send: "import.ImportFile", body: file(), as: "import.ImportReview"});
        } catch (error) {
            failed(error);
            return;
        }
        if (mine !== asked) return;
        if (!done.ok) {
            if (state.review) Toast.show(saidOf(done.refused));
            else state.said = saidOf(done.refused);
        } else {
            state.review = done.value;
            state.account = Protobuf.idText(done.value.account);
            state.said = "";
        }
        render();
    };

    const choiceOf = (line) => {
        if (!state.choices.has(line.index)) state.choices.set(line.index, {include: line.include, category: null, description: ""});
        return state.choices.get(line.index);
    };

    const choose = (line, change) => {
        Object.assign(choiceOf(line), change);
        review();
    };

    const importLines = async () => {
        const sent = state.review;
        const bytes = state.bytes;
        const account_id = state.account;
        const done = await App.api("POST", `/ledgers/${ledgerId()}/import/confirm`, {send: "import.ImportFile", body: file(), as: "screen.Done"});
        if (!done.ok) {
            Toast.show(saidOf(done.refused));
            // Another person changed the ledger: the lines are reviewed again against what it is now.
            if (done.refused.key === "ledger.changed" && state.review === sent) await review();
            return;
        }
        Toast.show(App.t(sent.count === 1 ? "importing.ui.imported.one" : "importing.ui.imported.many", {count: sent.count}));
        // Left meanwhile, for another file or another ledger: the lines are written, and there is nothing to show here.
        if (state.review === null || state.bytes !== bytes) return;
        const account = sent.accounts.find((one) => Protobuf.idText(one.id) === account_id);
        state.done = {count: sent.count, account: account?.name ?? ""};
        render();
    };

    const steps = (at) => h("ol.steps", {"data-steps": ""}, ["file", "review", "done"].map((name, index) =>
        h("li", {class: index === at ? "current" : (index < at ? "past" : "")}, h("span.number", index < at ? "✓" : String(index + 1)), h("span", App.t(`importing.ui.${name}`)))));

    const accepted = () => h("p.muted.caption", {"data-accepted": ""}, App.t("importing.ui.accepted"));

    /** Arquivo: the file and its password, and Ler arquivo. */
    const chooseFile = () => {
        const input = h("input", {type: "file", name: "file", accept: ".pdf,.csv"});
        const password = App.labeled({name: "password", caption: App.t("importing.ui.password"), type: "password"});
        const said = App.saidLine();
        said.textContent = state.said;
        const read = h("button.primary", {type: "button", "data-action": "read"}, App.t("importing.ui.read"));
        read.addEventListener("click", () => App.busy(read, async () => {
            const picked = input.files[0];
            // Refused here: past what the server takes, it closes the connection and the refusal is lost.
            if (picked && picked.size > 10 * 1024 * 1024) {
                said.textContent = state.said = App.said({key: "import.file.too_large"});
                return;
            }
            state.name = picked?.name ?? "";
            state.bytes = picked ? new Uint8Array(await picked.arrayBuffer()) : null;
            state.password = password.querySelector("input").value;
            state.account = null;
            state.choices.clear();
            await review();
        }, () => Toast.show(App.said({key: "server.unreachable"}))));
        return h("section.card.import-file", {"data-step": "file"}, h("h2.heading", App.t("importing.ui.file")),
            h("label.labeled", {"data-field": "file"}, h("span.caption", App.t("importing.ui.file.label")), input), password, said, h("div.row.end", read));
    };

    /** "Santander · Fatura de cartão · final 4821 · 08/11/2026 a 07/12/2026". */
    const describe = (found) => App.t(found.digits ? "importing.ui.described.digits" : "importing.ui.described", {issuer: issuers[found.issuer],
        what: App.t(found.kind === "invoice" ? "importing.ui.invoice" : "importing.ui.statement"), digits: found.digits,
        from: Days.day(found.from), to: Days.day(found.to)});

    const head = (found) => {
        const change = h("button", {type: "button", "data-action": "change_file"}, App.t("importing.ui.change_file"));
        change.addEventListener("click", reset);
        const kind = /\.csv$/i.test(state.name) ? "CSV" : "PDF";
        return h("div.card.file-card", {"data-file": ""}, h("span.badge.quiet", kind),
            h("div.names", h("span.strong", state.name), h("span.caption", {"data-describe": ""}, describe(found))), change);
    };

    const destination = (found) => h("div.card", {"data-destination": ""}, h("span.caption", App.t("importing.ui.destination")),
        h("div.row", found.accounts.map((account) => {
            const id = Protobuf.idText(account.id);
            const button = h(id === state.account ? "button.primary.dense" : "button.dense", {type: "button", "data-account": account.name}, account.name);
            button.addEventListener("click", () => {
                state.account = id;
                review();
            });
            return button;
        })));

    const total = (found) => {
        const accept = h("input", {type: "checkbox", name: "accept"});
        accept.checked = state.accept;
        accept.addEventListener("change", () => {
            state.accept = accept.checked;
        });
        return h("div.card", {"data-total": ""},
            h(found.matches ? "span.badge" : "span.badge.warning", App.t(found.matches ? "importing.ui.matches" : "importing.ui.differs")),
            h("span.caption", App.t("importing.ui.totals", {declared: Money.real(found.declared), total: Money.real(found.total)})),
            found.matches ? null : h("label.check", accept, App.t("importing.ui.accept")),
            h("span.caption.muted", App.t("importing.ui.note")));
    };

    /** The category of a line: the list to choose from, or what it goes into and why, with Trocar. */
    const categoryCell = (line) => {
        const fresh = line.status === "new";
        if (fresh && (!line.category || state.changing.has(line.index))) {
            const combo = Combo.create({name: `category-${line.index}`, options: categories, placeholder: App.t("importing.ui.choose"),
                none: App.t("chart.ui.none"), chosen: line.category ? Protobuf.idText(line.category) : null, onPick: (value) => {
                    state.changing.delete(line.index);
                    choose(line, {category: value});
                }});
            combo.querySelector("input").setAttribute("aria-label", App.t("importing.ui.category_of", {name: line.name}));
            return combo;
        }
        if (!line.category) return h("span.muted", "—");
        const dot = h("span.dot");
        // The number of the group of the category, zero for none: the colors are the screens'.
        if (line.color > 0) dot.style.background = colors[(line.color - 1) % colors.length];
        const change = fresh ? h("button.link", {type: "button", "data-action": "change_category"}, App.t("importing.ui.category.change")) : null;
        change?.addEventListener("click", () => {
            state.changing.add(line.index);
            render();
            document.querySelector(`[data-combo="category-${line.index}"] input`)?.focus();
        });
        return h("span.category", dot, h("span", line.category_name), sources[line.source] ? h("span.caption", sources[line.source]) : null, change);
    };

    const row = (line) => {
        const fresh = line.status === "new";
        const check = h("input", {type: "checkbox", "aria-label": App.t("importing.ui.import_line", {name: line.name}), disabled: !fresh});
        check.checked = line.include;
        check.addEventListener("change", () => choose(line, {include: check.checked}));
        const description = h("input", {name: `description-${line.index}`, placeholder: App.t("importing.ui.description.optional"), value: line.description,
            disabled: !fresh, "aria-label": App.t("importing.ui.description_of", {name: line.name})});
        description.addEventListener("change", () => choose(line, {description: description.value}));
        const [situation, tone] = situations[line.status];
        return h("tr", {"data-line": line.index, class: fresh ? "" : "off"},
            h("td", check), h("td", Days.day(line.day)), h("td.name", line.name), h("td", description), h("td", categoryCell(line)),
            h("td", h(`span.badge.${tone}`, situation)), h("td.amount", Money.element(line.amount, {signed: true})));
    };

    const table = (found) => {
        const typed = Combo.plain(search.trim());
        const lines = found.lines.filter((line) => typed === "" || Combo.plain(`${line.name} ${line.description}`).includes(typed));
        return h("section.panel", h("div.scroll-x", h("table.grid.import-lines",
            h("thead", h("tr", h("th", {scope: "col"}, ""), ["day", "name", "description", "category", "situation", "amount"].map((column) =>
                h("th", {scope: "col"}, App.t(`importing.ui.${column}`))))),
            h("tbody", lines.length === 0 ? h("tr", h("td.muted", {colspan: 7}, App.t("importing.ui.lines.none"))) : lines.map(row)))));
    };

    const foot = (found) => {
        const cancel = h("button", {type: "button", "data-action": "cancel"}, App.t("ui.common.cancel"));
        cancel.addEventListener("click", reset);
        const go = h("button.primary", {type: "button", "data-action": "import", disabled: found.warning !== ""}, App.t("importing.ui.import_lines", {count: found.count}));
        go.addEventListener("click", () => App.busy(go, importLines, () => Toast.show(App.said({key: "server.unreachable"}))));
        const strong = {"{count}": h("strong", String(found.count)), "{total}": h("strong", Money.real(found.chosen_total))};
        const going = App.t("importing.ui.foot", {seen: found.duplicates}).split(/(\{\w+\})/).map((part) => strong[part] ?? part);
        return h("div.import-foot", {"data-foot": ""},
            h("div.names", h("span", {"data-count": ""}, going),
            found.warning ? h("span.warning-text", {"data-warning": ""}, found.warning) : null),
            h("div.row", cancel, go));
    };

    const imported = () => {
        const again = h("button.primary", {type: "button", "data-action": "again"}, App.t("importing.ui.again"));
        again.addEventListener("click", reset);
        return h("section.card", {"data-step": "done"}, h("h2.heading", App.t("importing.ui.done")),
            h("p", App.t("importing.ui.written", {account: state.done.account, count: state.done.count})), h("div.row", again));
    };

    const render = () => {
        if (!shown || !document.contains(shown)) return;
        if (state.done) return App.fill(shown, h("div.importing", steps(2), imported()));
        const found = state.review;
        if (!found) return App.fill(shown, h("div.importing", steps(0), chooseFile(), accepted()));
        App.fill(shown, h("div.importing", steps(1), head(found), h("div.import-setup", destination(found), total(found)),
            table(found), foot(found), accepted()));
    };

    const draw = (body, view) => {
        shown = body;
        search = view.search;
        if (categories) return render();
        const here = App.still();
        Screens.load(body, () => App.api("GET", `/ledgers/${ledgerId()}/accounts`, {as: "screen.Choices"}), (done) => {
            if (!here()) return;
            if (!done.ok) return App.fill(body, h("p.said", App.said(done.refused)));
            categories = done.value.accounts.map((choice) => ({value: Protobuf.idText(choice.id), label: choice.name}));
            render();
        });
    };

    Shell.body("importing", {draw});
})();
