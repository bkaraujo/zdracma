/*
 * Projetos, after the prototype, in the shell: at the left the projects by group, one group open at a time (a sanfona),
 * each with how far it went, then the archived ones; at the right the project chosen: Previsto, Consumido and Saldo, what
 * it spent by group of Despesas and its items. Arquivar (which asks in a dialog) leaves it read only and out of the main list;
 * Reabrir brings it back. A click on an item edits it. Novo projeto (the action of the screen), Novo grupo, Editar projeto and Novo item ask in a dialog.
 * The server computes everything (GET /projects and /projects/{id}) and decides every change.
 */
(() => {
    "use strict";
    const h = App.h;
    const fresh = {chosen: null, opened: null, archivedOpen: false, search: "", focus: false};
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
    const plural = (count, one, many) => App.t(count === 1 ? one : many, {count});

    const bar = (progress) => {
        const fill = h("span.fill");
        fill.style.width = `${Math.min(Number(progress), 10_000) / 100}%`;
        return h("span.track", fill);
    };

    const failed = (error) => {
        if (error instanceof App.Offline) Toast.show(App.said({key: "server.unreachable"}));
        else if (!(error instanceof App.Expired)) throw error;
    };

    const pick = (id) => {
        state.chosen = id;
        Shell.refresh();
    };

    const sideOf = (found) => {
        const search = h("input", {name: "project_search", placeholder: App.t("projects.ui.search.short"), "aria-label": App.t("projects.ui.search"), value: state.search});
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
        // Every group has its line, even one without projects; those without a group come after, under no line.
        const inside = new Map(found.groups.map((group) => [group.id ? idText(group.id) : "", group.projects]));
        const groups = [...found.choices.map((group) => ({...group, projects: inside.get(idText(group.id)) ?? []})), {projects: inside.get("") ?? []}].map((group) => {
            const key = group.id ? idText(group.id) : "";
            const open = key === "" || searching || state.opened === key;
            const head = h("button.group-head", {type: "button", "aria-expanded": String(open), "data-project-group": group.name},
                h("span.cut", group.name), h("span.count", String(group.projects.length)));
            head.addEventListener("click", () => {
                state.opened = open ? null : key;
                Shell.refresh();
            });
            return h("section.group", key === "" ? null : head, open ? h("div.items", group.projects.map((project) => {
                const card = h("button.project", {type: "button", "data-project": project.name, "aria-pressed": String(state.chosen === idText(project.id)),
                    class: state.chosen === idText(project.id) ? "current" : ""},
                    h("span.row", h("span.grow.cut", {title: project.name}, project.name), h("span.caption", Money.hundredths(project.progress))), bar(project.progress));
                card.addEventListener("click", () => pick(idText(project.id)));
                return card;
            })) : null);
        });
        const archivedOpen = state.archivedOpen || (searching && found.archived.length > 0);
        const archivedHead = h("button.group-head.muted", {type: "button", "aria-expanded": String(archivedOpen), "data-archived-head": ""},
            App.t("projects.ui.archived"), h("span.count", String(found.archived.length)));
        archivedHead.addEventListener("click", () => {
            state.archivedOpen = !archivedOpen;
            Shell.refresh();
        });
        const archived = archivedOpen ? h("div.items", found.archived.map((project) => {
            const card = h("button.project.archived", {type: "button", "data-project": project.name, "aria-pressed": String(state.chosen === idText(project.id)), class: state.chosen === idText(project.id) ? "current" : ""},
                h("span", project.name), h("span.caption", App.t("projects.ui.archived_on", {group: project.group, day: Days.day(project.on)})));
            card.addEventListener("click", () => pick(idText(project.id)));
            return card;
        })) : null;
        const none = found.groups.length === 0 && found.archived.length === 0;
        const newGroup = h("button.dense", {type: "button", "data-action": "new_group"}, App.t("projects.ui.group.new"));
        newGroup.addEventListener("click", groupForm);
        return h("aside.projects.card", {"aria-label": App.t("projects.ui.list")},
            h("div.row", h("span.strong.grow", App.t("projects.ui.groups")), newGroup), h("div.find", search),
            none ? h("span.muted", {"data-empty": ""}, App.t("projects.ui.none")) : null,
            Screens.keep("projects", h("div.lists.wheels", h("div.groups", groups.slice(0, -1)), inside.has("") ? groups.at(-1) : null, h("div.group.shelf", archivedHead, archived))));
    };

    const detailOf = (project) => {
        const open = project.archived === undefined || project.archived === null;
        const buttons = open ? [
            h("button", {type: "button", "data-action": "archive"}, App.t("projects.ui.archive")),
            h("button", {type: "button", "data-action": "edit"}, App.t("projects.ui.edit")),
            h("button.primary", {type: "button", "data-action": "item"}, App.t("projects.ui.item.new")),
        ] : [h("button", {type: "button", "data-action": "reopen"}, App.t("projects.ui.reopen"))];
        buttons.forEach((button) => button.addEventListener("click", () => ({
            archive: () => confirmArchive(project),
            edit: () => projectForm(project),
            item: () => itemForm(project),
            reopen: () => archive(project, false),
        })[button.dataset.action]()));
        const spends = Screens.table("spends", [App.t("projects.ui.group"), [App.t("projects.ui.expected"), "amount"], [App.t("projects.ui.used"), "amount"],
            [App.t("projects.ui.balance"), "amount"], [App.t("projects.ui.progress"), "amount"]],
        project.spends.map((spend) => h("div.line", {"data-spend": spend.name}, h("span", {title: spend.name}, spend.name),
            h("span.amount", Money.format(spend.expected)), h("span.amount", Money.format(spend.used)), h("span.amount", {class: BigInt(spend.balance) < 0n ? "neg" : ""}, Money.format(spend.balance)),
            h("span.amount", Money.hundredths(spend.progress)))));
        const items = Screens.table("items", [App.t("projects.ui.item.description"), App.t("projects.ui.item.category"), [App.t("projects.ui.item.expected"), "amount"],
            [App.t("projects.ui.item.used"), "amount"], [App.t("projects.ui.item.entries"), "amount"]],
        project.items.map((item) => h("div.line", {"data-item": item.description, class: open ? "editable" : "", on: {click: () => open && itemForm(project, item)}},
            open ? h("button.link", {type: "button", "data-action": "edit_item"}, item.description) : h("span", item.description),
            h("span", {title: item.category}, item.category.split(" · ").at(-1)), h("span.amount", Money.format(item.expected)),
            h("span.amount", {class: BigInt(item.used) > BigInt(item.expected) ? "neg" : ""}, Money.format(item.used)),
            h("span.amount", String(item.entries)))),
        h("div.line.total", h("span", App.t("projects.ui.total")), h("span"), h("span.amount", Money.format(project.expected)),
            h("span.amount", Money.format(project.used)), h("span.amount", String(project.transactions))));
        return h("section.project-detail", {"data-chosen": project.name},
            h("div.project-head", h("div.names", h("span.caption", project.group ? App.t("projects.ui.group.named", {name: project.group_name}) : project.group_name), h("h2.title.cut", {title: project.name}, project.name)), buttons),
            open ? null : h("div.archived-note.muted", {role: "status"}, App.t("projects.ui.banner.lines")),
            Screens.figures(
                Screens.figure("expected", App.t("projects.ui.expected"), Money.format(project.expected),
                    {note: plural(project.items.length, "projects.ui.items.one", "projects.ui.items.many")}),
                Screens.figure("used", App.t("projects.ui.used"), Money.format(project.used), {note: App.t("projects.ui.share", {share: Money.hundredths(project.progress)})}),
                Screens.figure("balance", App.t("projects.ui.balance"), Money.format(project.balance),
                    {note: plural(project.touched, "projects.ui.touched.one", "projects.ui.touched.many")})),
            h("div.listed", h("p.strong", App.t("projects.ui.spends")), spends), h("div.listed", h("p.strong", App.t("projects.ui.items")), items));
    };

    const draw = (body) => {
        const mine = ++asked;
        const params = new URLSearchParams();
        if (state.search.trim() !== "") params.set("search", state.search.trim());
        Screens.load(body, async () => {
            const found = await App.api("GET", `/ledgers/${ledgerId()}/projects?${params}`, {as: "screen.Projects"});
            if (!found.ok || mine !== asked) return {found};
            list = found.value;
            // The first open one by name, when none is chosen: its group opens with it.
            const open = found.value.groups.flatMap((group) => group.projects.map((project) => ({id: idText(project.id), name: project.name, group})));
            const all = [...open.map((project) => project.id), ...found.value.archived.map((project) => idText(project.id))];
            if (params.size === 0 && !all.includes(state.chosen)) {
                const first = open.sort((one, other) => one.name.localeCompare(other.name, "pt-BR"))[0];
                state.chosen = first?.id ?? null;
                if (first?.group.id) state.opened = idText(first.group.id);
            }
            if (state.chosen === null) return {found};
            const chosen = await App.api("GET", `/ledgers/${ledgerId()}/projects/${state.chosen}`, {as: "screen.Project"});
            return {found, chosen};
        }, ({found, chosen}) => {
            if (mine !== asked) return;
            if (!found.ok) return App.fill(body, h("p.said", App.said(found.refused)));
            const right = !chosen ? h("p.muted", {"data-empty": ""}, App.t("projects.ui.none_open"))
                : chosen.ok ? detailOf(chosen.value) : h("p.said", App.said(chosen.refused));
            App.fill(body, h("div.projects-columns", sideOf(found.value), right));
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

    const groupChoices = () => [{value: "", label: App.t("projects.ui.group.none")}, ...(list?.choices ?? []).map((group) => ({value: idText(group.id), label: group.name}))];

    const confirmArchive = (project) => {
        const lines = [[App.t("projects.ui.archive.first"), "muted"],
            [App.t("projects.ui.archive.second", {balance: Money.format(project.balance)}), "muted"]];
        Dialog.open({title: App.t("projects.ui.archive.title", {name: project.name}), width: 480, line: false, lines, button: App.t("projects.ui.archive"), danger: false, confirm: async (dialog) => {
            await archive(project, true);
            dialog.close();
        }});
    };

    /** The groups to choose, as a row of buttons; `pick` gets the one pressed. */
    const groupButtons = (chosen, pick) => {
        const row = h("div.choices", {role: "group", "aria-label": App.t("projects.ui.group")});
        const fill = (current) => App.fill(row, groupChoices().map((choice) => h("button", {type: "button", "data-group-choice": choice.label,
            "aria-pressed": String(choice.value === current), class: choice.value === current ? "current" : "", on: {click: () => {
                pick(choice.value);
                fill(choice.value);
            }}}, choice.label)));
        fill(chosen);
        return row;
    };

    const typed = (name, value, placeholder) => h("input", {name, value, placeholder, autocomplete: "off", spellcheck: "false"});

    const projectForm = (project = null) => {
        let group = project ? (project.group ? idText(project.group) : "") : (state.opened ?? "");
        const name = App.titled("name", App.t("projects.ui.name"), typed("name", project ? project.name : "", App.t("projects.ui.name.example")));
        const choices = groupButtons(group, (value) => {
            group = value;
        });
        const fields = h("div.form-grid", name, App.titled("group", App.t("projects.ui.group"), choices));
        Dialog.open({title: App.t(project ? "projects.ui.edit" : "projects.ui.new"), width: 520, field: fields, button: App.t("ui.common.save"), danger: false, confirm: async (dialog) => {
            const body = {name: name.querySelector("input").value, group: group ? Protobuf.idBytes(group) : null};
            const done = await send(dialog, project ? "PUT" : "POST", project ? `/projects/${idText(project.id)}` : "/projects", "screen.ProjectSpec", body, App.t("projects.ui.saved"));
            if (!done) return;
            state.chosen = idText(done.id);
            state.opened = group;
            Shell.refresh();
        }});
    };

    const groupForm = () => {
        const name = h("div.form-grid", App.titled("name", App.t("projects.ui.name"), typed("name", "", App.t("projects.ui.group.example"))));
        Dialog.open({title: App.t("projects.ui.group.new"), width: 440, field: name, button: App.t("ui.common.save"), danger: false, confirm: async (dialog) => {
            if (await send(dialog, "POST", "/project-groups", "screen.GroupSpec", {name: name.querySelector("input").value}, App.t("projects.ui.group.saved"))) Shell.refresh();
        }});
    };

    const itemForm = async (project, item = null) => {
        const here = App.still();
        let accounts;
        try {
            accounts = await App.api("GET", `/ledgers/${ledgerId()}/chart`, {as: "screen.Chart", shown: false});
        } catch (error) {
            return failed(error);
        }
        if (!here()) return;
        if (!accounts.ok) return Toast.show(App.said(accounts.refused));
        let account = item ? idText(item.account) : null;
        const options = Combo.leaves(accounts.value.rows, ["expense"])
            .map((row) => ({value: idText(row.id), label: `${"\u00a0".repeat(4 * row.depth)}${row.name}`}));
        const description = App.titled("description", App.t("projects.ui.item.description"),
            typed("description", item ? item.description : "", App.t("projects.ui.item.example")));
        const expected = App.titled("expected", App.t("projects.ui.item.expected"), Money.field("expected", item ? BigInt(item.expected) : 0n));
        const combo = Combo.create({name: "category", options, chosen: account, placeholder: App.t("entry.ui.filter"), none: App.t("entry.ui.filter.none"), inline: true, onPick: (value) => {
            account = value;
        }});
        const fields = h("div.form-grid", description, App.titled("category", App.t("projects.ui.item.category"), combo), expected);
        Dialog.open({title: App.t(item ? "projects.ui.item.edit" : "projects.ui.item.new"), width: 520, field: fields, button: App.t("ui.common.save"), danger: false, confirm: async (dialog) => {
            const body = {description: description.querySelector("input").value, account: account ? Protobuf.idBytes(account) : null,
                expected: Money.parse(expected.querySelector("input").value) ?? 0n};
            const path = `/projects/${idText(project.id)}/items${item ? `/${idText(item.id)}` : ""}`;
            if (await send(dialog, item ? "PUT" : "POST", path, "screen.ItemSpec", body, App.t("projects.ui.item.saved"))) Shell.refresh();
        }});
    };

    const archive = async (project, archived) => {
        try {
            const done = await App.api("PUT", `/ledgers/${ledgerId()}/projects/${idText(project.id)}/archived`,
                {send: "screen.Archive", body: {archived, day: Days.today()}, as: "screen.Done"});
            if (!done.ok) return Toast.show(App.said(done.refused));
            if (archived) state.archivedOpen = true;
            Toast.show(App.t(archived ? "projects.ui.archive.done" : "projects.ui.reopen.done"));
            Shell.refresh();
        } catch (error) {
            failed(error);
        }
    };

    Shell.body("projects", {draw, action: () => projectForm()});
})();
