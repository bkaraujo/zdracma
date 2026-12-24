/*
 * Projetos, after the prototype, in the shell: at the left the projects by group, one group open at a time (a sanfona),
 * each with how far it went, then the archived ones; at the right the project chosen: Previsto, Consumido and Saldo, what
 * it spent by group of Despesas and its items. Arquivar (which asks first) leaves it read only and out of the main list;
 * Reabrir brings it back. Novo projeto (the action of the screen), Novo grupo, Editar projeto and Novo item ask in a dialog.
 * The server computes everything (GET /projects and /projects/{id}) and decides every change.
 */
(() => {
    "use strict";
    const h = App.h;
    const colors = ["#3B82F6", "#22C55E", "#F97316", "#A855F7", "#14B8A6", "#EC4899", "#EAB308", "#EF4444"];

    const fresh = {chosen: null, opened: undefined, archivedOpen: false, search: "", confirming: false, focus: false};
    const state = {...fresh};
    let asked = 0;
    let list = null;
    App.on("owner", () => {
        asked += 1;
        Object.assign(state, fresh);
        list = null;
    });

    const ledgerId = () => App.ledger.get().id;
    const idText = (id) => Protobuf.idText(id);
    const plural = (count, one, many) => `${count} ${count === 1 ? one : many}`;

    const bar = (progress) => {
        const fill = h("span.fill");
        fill.style.width = `${Math.min(Number(progress), 10_000) / 100}%`;
        return h("span.track", fill);
    };

    const dot = (color) => {
        const made = h("span.dot");
        if (color > 0) made.style.background = colors[(color - 1) % colors.length];
        return made;
    };

    const failed = (error) => {
        if (error instanceof App.Offline) Toast.show(App.said({key: "server.unreachable"}));
        else if (!(error instanceof App.Expired)) throw error;
    };

    const pick = (id) => {
        state.chosen = id;
        state.confirming = false;
        Shell.refresh();
    };

    const sideOf = (found) => {
        const search = h("input", {name: "project_search", placeholder: "Buscar projeto", "aria-label": "Buscar projeto", value: state.search});
        let typing = null;
        search.addEventListener("input", () => {
            state.search = search.value;
            clearTimeout(typing);
            typing = setTimeout(() => {
                state.focus = true;
                Shell.refresh();
            }, 250);
        });
        const searching = state.search.trim() !== "";
        if (state.opened === undefined) state.opened = found.groups[0] ? (found.groups[0].id ? idText(found.groups[0].id) : "") : null;
        const groups = found.groups.map((group) => {
            const key = group.id ? idText(group.id) : "";
            const open = searching || state.opened === key;
            const head = h("button.group-head", {type: "button", "aria-expanded": String(open), "data-project-group": group.name},
                group.name, h("span.count", plural(group.projects.length, "projeto", "projetos")));
            head.addEventListener("click", () => {
                state.opened = open ? null : key;
                Shell.refresh();
            });
            return h("section.group", head, open ? h("div.items", group.projects.map((project) => {
                const card = h("button.project", {type: "button", "data-project": project.name, "aria-pressed": String(state.chosen === idText(project.id)),
                    class: state.chosen === idText(project.id) ? "current" : ""},
                    h("span.row", h("span.strong.grow", project.name), h("span.caption", Money.hundredths(project.progress))), bar(project.progress));
                card.addEventListener("click", () => pick(idText(project.id)));
                return card;
            })) : null);
        });
        const archivedOpen = state.archivedOpen || (searching && found.archived.length > 0);
        const archivedHead = h("button.group-head.muted", {type: "button", "aria-expanded": String(archivedOpen), "data-archived-head": ""},
            "Arquivados", h("span.count", String(found.archived.length)));
        archivedHead.addEventListener("click", () => {
            state.archivedOpen = !archivedOpen;
            Shell.refresh();
        });
        const archived = archivedOpen ? h("div.items", found.archived.map((project) => {
            const card = h("button.project.archived", {type: "button", "data-project": project.name, class: state.chosen === idText(project.id) ? "current" : ""},
                h("span", project.name), h("span.caption", `${project.group} · arquivado em ${Days.day(project.on)}`));
            card.addEventListener("click", () => pick(idText(project.id)));
            return card;
        })) : null;
        const none = found.groups.length === 0 && found.archived.length === 0;
        return h("aside.projects", {"aria-label": "Projetos"}, h("div.find", search),
            none ? h("span.caption", {"data-empty": ""}, "Nenhum projeto com esse nome.") : null, groups, archivedHead, archived);
    };

    const figure = (name, caption, value, extra, kind = "") => h("div.figure", {"data-figure": name},
        h("span.caption", caption), h(`span.value${kind}`, value), extra);

    const detailOf = (project) => {
        const open = project.archived === undefined || project.archived === null;
        const buttons = open ? [
            h("button", {type: "button", "data-action": "archive"}, "Arquivar"),
            h("button", {type: "button", "data-action": "edit"}, "Editar projeto"),
            h("button.primary", {type: "button", "data-action": "item"}, "Novo item"),
        ] : [h("button", {type: "button", "data-action": "reopen"}, "Reabrir projeto")];
        buttons.forEach((button) => button.addEventListener("click", () => ({
            archive: () => {
                state.confirming = true;
                Shell.refresh();
            },
            edit: () => projectForm(project),
            item: () => itemForm(project),
            reopen: () => archive(project, false),
        })[button.dataset.action]()));
        const balance = BigInt(project.balance);
        const confirm = state.confirming && open ? h("div.confirm", {role: "alertdialog", "aria-label": "Arquivar projeto"},
            h("span.strong", `Arquivar ${project.name}?`),
            h("span.muted", `O projeto sai da lista principal e fica somente leitura, com saldo final de ${Money.real(balance)}. Você pode reabrir depois.`),
            h("div.row.end", (() => {
                const cancel = h("button", {type: "button", "data-action": "cancel_archive"}, "Cancelar");
                cancel.addEventListener("click", () => {
                    state.confirming = false;
                    Shell.refresh();
                });
                return cancel;
            })(), (() => {
                const go = h("button.primary", {type: "button", "data-action": "confirm_archive"}, "Arquivar");
                go.addEventListener("click", () => archive(project, true));
                return go;
            })())) : null;
        const spends = h("section.panel", h("div.panel-head", h("h2", "Por grupo de despesa")), h("div.table.spends",
            h("div.head", h("span", "Grupo"), h("span.amount", "Previsto"), h("span.amount", "Consumido"), h("span.amount", "Saldo"), h("span", "Andamento")),
            project.spends.map((spend) => h("div.line", {"data-spend": spend.name}, h("span.tree", dot(spend.color), spend.name),
                h("span.amount", Money.real(spend.expected)), h("span.amount", Money.real(spend.used)), h("span.amount.strong", Money.real(spend.balance)),
                h("span.progress", bar(spend.progress), h("span.caption", Money.hundredths(spend.progress)))))));
        const items = h("section.panel", h("div.panel-head", h("h2", "Itens do projeto")), h("div.table.items",
            h("div.head", h("span", "Descrição"), h("span", "Categoria"), h("span.amount", "Esperado"), h("span.amount", "Utilizado"), h("span.center", "Lançamentos")),
            project.items.map((item) => h("div.line", {"data-item": item.description}, h("span.strong", item.description),
                h("span.tree", dot(item.color), item.category), h("span.amount", Money.real(item.expected)),
                h(`span.amount${BigInt(item.used) === 0n ? ".muted" : ""}`, Money.real(item.used)),
                h("span.center", h(`span.badge${item.entries > 0 ? "" : ".quiet"}`, item.entries > 0 ? `${item.entries} lanç.` : "nenhum")))),
            h("div.line.total", h("span.strong", "Total"), h("span"), h("span.amount.strong", Money.real(project.expected)),
                h("span.amount.strong", Money.real(project.used)), h("span"))));
        return h("section.project-detail", {"data-chosen": project.name},
            h("div.row", h("div.grow", h("span.caption", `Grupo ${project.group_name}`), h("h2.heading", project.name)), buttons),
            open ? null : h("div.archived-note", {role: "status"}, h("strong", `Arquivado em ${Days.day(project.archived)}.`),
                " Somente leitura: itens e lançamentos ligados a este projeto não podem ser alterados. Fora da lista principal."),
            confirm,
            h("div.figures.three",
                figure("expected", "Previsto", Money.real(project.expected), h("span.caption", plural(project.items.length, "item", "itens"))),
                figure("used", "Consumido", Money.real(project.used), bar(project.progress), ".neg"),
                figure("balance", "Saldo", Money.real(balance), h("span.caption", `${plural(project.touched, "item", "itens")} com lançamentos`), balance < 0n ? ".neg" : ".pos")),
            spends, items);
    };

    const draw = (body) => {
        const mine = ++asked;
        const params = new URLSearchParams();
        if (state.search.trim() !== "") params.set("search", state.search.trim());
        Screens.load(body, async () => {
            const found = await App.api("GET", `/ledgers/${ledgerId()}/projects?${params}`, {as: "screen.Projects"});
            if (!found.ok || mine !== asked) return {found};
            list = found.value;
            const all = [...found.value.groups.flatMap((group) => group.projects), ...found.value.archived].map((project) => idText(project.id));
            if (!all.includes(state.chosen)) state.chosen = all[0] ?? null;
            if (state.chosen === null) return {found};
            const chosen = await App.api("GET", `/ledgers/${ledgerId()}/projects/${state.chosen}`, {as: "screen.Project"});
            return {found, chosen};
        }, ({found, chosen}) => {
            if (mine !== asked) return;
            if (!found.ok) return App.fill(body, h("p.said", App.said(found.refused)));
            const newGroup = h("button", {type: "button", "data-action": "new_group"}, "Novo grupo");
            newGroup.addEventListener("click", groupForm);
            const right = !chosen ? h("p.muted", {"data-empty": ""}, "Nenhum projeto ainda: comece por Novo projeto.")
                : chosen.ok ? detailOf(chosen.value) : h("p.said", App.said(chosen.refused));
            App.fill(body, h("div.projects-screen", h("div.row.end", newGroup), h("div.projects-columns", sideOf(found.value), right)));
            if (state.focus) {
                state.focus = false;
                const again = body.querySelector("input[name=project_search]");
                again.focus();
                again.setSelectionRange(again.value.length, again.value.length);
            }
        });
    };

    const send = async (dialog, method, path, type, body, notice) => {
        const done = await App.api(method, `/ledgers/${ledgerId()}${path}`, {send: type, body, as: "screen.Done"});
        if (!done.ok) return dialog.said(App.said(done.refused));
        dialog.close();
        Toast.show(notice);
        return done.value;
    };

    const groupChoices = () => [{value: "", label: "Sem grupo"}, ...(list?.choices ?? []).map((group) => ({value: idText(group.id), label: group.name}))];

    const projectForm = (project = null) => {
        let group = project?.group ? idText(project.group) : "";
        const name = App.labeled({name: "name", caption: "Nome", value: project ? project.name : ""});
        const combo = Combo.create({name: "group", options: groupChoices(), chosen: group, placeholder: "Escolha o grupo", none: "Nenhum grupo com esse nome.",
            onPick: (value) => {
                group = value;
            }});
        const fields = h("div.form-grid", name, h("div.labeled", {"data-field": "group"}, h("span.caption", "Grupo"), combo));
        Dialog.open({title: project ? "Editar projeto" : "Novo projeto", field: fields, button: "Salvar", danger: false, confirm: async (dialog) => {
            const body = {name: name.querySelector("input").value, group: group ? Protobuf.idBytes(group) : null};
            const done = await send(dialog, project ? "PUT" : "POST", project ? `/projects/${idText(project.id)}` : "/projects", "screen.ProjectSpec", body, "Projeto salvo");
            if (!done) return;
            state.chosen = idText(done.id);
            state.opened = group;
            Shell.refresh();
        }});
    };

    const groupForm = () => {
        const name = App.labeled({name: "name", caption: "Nome"});
        Dialog.open({title: "Novo grupo", field: name, button: "Salvar", danger: false, confirm: async (dialog) => {
            if (await send(dialog, "POST", "/project-groups", "screen.GroupSpec", {name: name.querySelector("input").value}, "Grupo salvo")) Shell.refresh();
        }});
    };

    /** "1.234,56" as cents; 0 when it is no amount. */
    const centsOf = (text) => {
        const found = /^\s*(\d{1,3}(?:\.?\d{3})*)(?:,(\d{1,2}))?\s*$/.exec(text);
        if (!found) return 0n;
        return BigInt(found[1].replaceAll(".", "")) * 100n + BigInt((found[2] ?? "0").padEnd(2, "0"));
    };

    const itemForm = async (project) => {
        const here = App.still();
        let accounts;
        try {
            accounts = await App.api("GET", `/ledgers/${ledgerId()}/accounts`, {as: "screen.Choices"});
        } catch (error) {
            return failed(error);
        }
        if (!here()) return;
        if (!accounts.ok) return Toast.show(App.said(accounts.refused));
        let account = null;
        const options = accounts.value.accounts.map((choice) => ({value: idText(choice.id), label: `${"\u00a0\u00a0".repeat(choice.depth)}${choice.name}`}));
        const description = App.labeled({name: "description", caption: "Descrição"});
        const expected = App.labeled({name: "expected", caption: "Esperado"});
        expected.querySelector("input").setAttribute("inputmode", "decimal");
        const combo = Combo.create({name: "category", options, placeholder: "Escolha a categoria", none: "Nenhuma conta com esse nome.", onPick: (value) => {
            account = value;
        }});
        const fields = h("div.form-grid", description, h("div.pair", h("div.labeled", {"data-field": "category"}, h("span.caption", "Categoria"), combo), expected));
        Dialog.open({title: "Novo item", field: fields, button: "Salvar", danger: false, confirm: async (dialog) => {
            const body = {description: description.querySelector("input").value, account: account ? Protobuf.idBytes(account) : null,
                expected: centsOf(expected.querySelector("input").value)};
            if (await send(dialog, "POST", `/projects/${idText(project.id)}/items`, "screen.ItemSpec", body, "Item salvo")) Shell.refresh();
        }});
    };

    const archive = async (project, archived) => {
        try {
            const done = await App.api("PUT", `/ledgers/${ledgerId()}/projects/${idText(project.id)}/archived`,
                {send: "screen.Archive", body: {archived, day: Days.today()}, as: "screen.Done"});
            if (!done.ok) return Toast.show(App.said(done.refused));
            state.confirming = false;
            if (archived) state.archivedOpen = true;
            Toast.show(archived ? "Projeto arquivado" : "Projeto reaberto");
            Shell.refresh();
        } catch (error) {
            failed(error);
        }
    };

    Shell.body("projects", {draw, action: () => projectForm()});
})();
