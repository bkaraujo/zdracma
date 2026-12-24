/*
 * Livro e membros, after the prototype, in the shell: the role of the user and what it may do; Livro, its name saved by
 * who writes; Membros, a row each with Tirar do livro (the owner, for the others) or Sair do livro (the user, unless the
 * owner); and, for the owner, Convidar with the invitations that wait, and Apagar livro, whose dialog asks the name.
 */
(() => {
    "use strict";
    const h = App.h;
    const says = {
        owner: "deste livro: pode convidar, tirar membros e apagar o livro.",
        editor: "deste livro: lê e grava, mas não muda quem está nele.",
        reader: "deste livro: só lê.",
    };
    const invitable = ["editor", "reader"];

    const section = (name, title, text, ...rest) => h("section.card", {"data-section": name},
        h("div.strong", title), h("div.muted", text), rest);

    const offline = (said) => () => {
        said.textContent = App.said({key: "server.unreachable"});
    };

    const two = (number) => String(number).padStart(2, "0");

    /** The CPF just invited, as the invitations show it: only the middle six digits (`access.maskedCpf` of the desktop). */
    const masked = (text) => {
        const digits = (text.match(/\d/g) ?? []).join("");
        return digits.length === 11 ? `***.${digits.slice(3, 6)}.${digits.slice(6, 9)}-**` : text;
    };

    /** The day of `serial` (days since 1970-01-01) as 19/12/2026. */
    const day = (serial) => {
        const date = new Date(serial * 86_400_000);
        return `${two(date.getUTCDate())}/${two(date.getUTCMonth() + 1)}/${date.getUTCFullYear()}`;
    };

    const naming = (ledger) => {
        const writes = ledger.role === "owner" || ledger.role === "editor";
        const said = App.saidLine();
        const field = App.labeled({name: "name", caption: "Nome do livro", value: ledger.name});
        const input = field.querySelector("input");
        input.readOnly = !writes;
        const save = writes ? h("button.primary", {type: "submit", "data-action": "save"}, "Salvar") : null;
        const form = h("form.row.form", {novalidate: true}, field, save);
        form.addEventListener("input", () => {
            said.textContent = "";
        });
        form.addEventListener("submit", (event) => {
            event.preventDefault();
            if (!writes) return;
            App.busy(save, async () => {
                const name = input.value.trim();
                const done = await App.api("PATCH", `/ledgers/${ledger.id}`, {send: "access.Name", body: {name}});
                if (!done.ok) {
                    said.textContent = App.said(done.refused);
                    return;
                }
                if (App.ledger.get()?.id === ledger.id) App.ledger.set({...ledger, name});
                Toast.show("Nome do livro salvo");
                Shell.redraw();
            }, offline(said));
        });
        return section("ledger", "Livro", "Tudo o que está neste livro só aparece para os membros dele.", form, said);
    };

    const table = (titles, lines) => h("div.table.four", h("div.head", titles.map((title, index) =>
        h(index + 1 === titles.length ? "span.actions" : "span", title))), lines);

    const membersOf = (ledger, list) => {
        const owner = ledger.role === "owner";
        return section("members", "Membros", "Dono convida e tira membros. Editor lê e grava. Leitor só lê.",
            table(["Nome", "CPF", "Papel", "Ações"], list.map((member) => {
                const role = member.me ? ledger.role : member.role;
                let action = null;
                if (owner && !member.me && role !== "owner") {
                    action = h("button.dense", {type: "button", "data-action": "remove"}, "Tirar do livro");
                    action.addEventListener("click", () => confirmRemove(ledger, member));
                }
                if (member.me && role !== "owner") {
                    action = h("button.dense", {type: "button", "data-action": "leave"}, "Sair do livro");
                    action.addEventListener("click", () => confirmLeave(ledger, member));
                }
                return h("div.line", {"data-member": member.login},
                    h("span", member.me ? `${member.name} (você)` : member.name), h("span", member.login),
                    h("span", Access.roleNames[role] ?? ""), h("span.actions", action));
            })));
    };

    const confirmRemove = (ledger, member) => Dialog.open({
        title: `Tirar ${member.name} do livro?`,
        lines: [[`${member.name} deixa de ver o livro ${ledger.name} na hora.`], ["Para voltar, precisa de um convite novo.", "muted"]],
        button: "Tirar do livro",
        confirm: async (dialog) => {
            const done = await App.api("DELETE", `/ledgers/${ledger.id}/members/${Protobuf.idText(member.user)}`);
            if (!done.ok) return dialog.said(App.said(done.refused));
            dialog.close();
            Toast.show("Membro tirado do livro");
            Shell.redraw();
        },
    });

    const confirmLeave = (ledger, member) => Dialog.open({
        title: `Sair do livro ${ledger.name}?`,
        lines: [["Você deixa de ver este livro."], ["Para voltar, precisa de um convite novo do dono.", "muted"]],
        button: "Sair do livro",
        confirm: async (dialog) => {
            const done = await App.api("DELETE", `/ledgers/${ledger.id}/members/${Protobuf.idText(member.user)}`);
            if (!done.ok) return dialog.said(App.said(done.refused));
            dialog.close();
            Toast.show("Você saiu do livro");
            App.go("/livros");
        },
    });

    const confirmDelete = (ledger) => {
        const field = App.labeled({name: "typed", caption: "Digite o nome do livro para confirmar"});
        Dialog.open({
            title: `Apagar o livro ${ledger.name}?`,
            lines: [["Contas, lançamentos, orçamento, projetos e regras do livro somem"], ["para todos os membros. Não dá para desfazer.", "muted"]],
            field,
            button: "Apagar livro",
            confirm: async (dialog) => {
                const typed = field.querySelector("input").value;
                const done = await App.api("DELETE", `/ledgers/${ledger.id}`, {send: "access.Removal", body: {name: ledger.name, typed}});
                if (!done.ok) return dialog.said(App.said(done.refused));
                dialog.close();
                Toast.show("Livro apagado");
                App.go("/livros");
            },
        });
    };

    const inviting = (ledger, pending) => {
        const said = App.saidLine();
        const field = App.cpfField({name: "login", caption: "CPF de quem você convida"});
        const roles = Combo.create({
            name: "role",
            options: invitable.map((role) => ({value: role, label: Access.roleNames[role]})),
            chosen: "reader",
            none: "Nenhum papel com esse nome.",
            onPick: () => {
                said.textContent = "";
            },
        });
        const send = h("button.primary", {type: "submit", "data-action": "send"}, "Convidar");
        const form = h("form.row.form", {novalidate: true}, field,
            h("label.labeled", {"data-field": "role"}, h("span.caption", "Papel"), roles), send);
        form.addEventListener("input", () => {
            said.textContent = "";
        });
        form.addEventListener("submit", (event) => {
            event.preventDefault();
            App.busy(send, async () => {
                const login = field.querySelector("input").value.trim();
                const role = roles.value ?? "none";
                const done = await App.api("POST", `/ledgers/${ledger.id}/invitations`, {send: "access.Invite", body: {login, role}});
                if (!done.ok) {
                    said.textContent = App.said(done.refused);
                    return;
                }
                Toast.show(`Convite enviado para ${masked(login)}`);
                Shell.redraw();
            }, offline(said));
        });
        const why = "O convite aparece para a pessoa na próxima vez que ela entrar. Ela só passa a ver o livro depois de aceitar.";
        return section("invite", "Convidar", why, form, said, pendingOf(ledger, pending, said));
    };

    const pendingOf = (ledger, list, said) => h("div", {"data-section": "pending"}, h("div.strong", "Convites pendentes"),
        list.length === 0 ? h("div.muted", "Nenhum convite esperando resposta.") :
            table(["CPF", "Papel", "Enviado em", "Ações"], list.map((pending) => {
                const revoke = h("button.dense", {type: "button", "data-action": "revoke"}, "Cancelar convite");
                revoke.addEventListener("click", () => App.busy(revoke, async () => {
                    const done = await App.api("DELETE", `/ledgers/${ledger.id}/invitations/${Protobuf.idText(pending.id)}`);
                    if (!done.ok) {
                        said.textContent = App.said(done.refused);
                        return;
                    }
                    Toast.show(`Convite para ${pending.login} cancelado`);
                    Shell.redraw();
                }, offline(said)));
                return h("div.line", {"data-pending": pending.login}, h("span", pending.login),
                    h("span", Access.roleNames[pending.role] ?? ""), h("span", day(pending.sent)), h("span.actions", revoke));
            })));

    const removal = (ledger) => {
        const ask = h("button.danger", {type: "button", "data-action": "ask"}, "Apagar livro…");
        ask.addEventListener("click", () => confirmDelete(ledger));
        return section("delete", "Apagar livro", "Apaga o livro e tudo o que há nele, para todos os membros. Não dá para desfazer.", h("div", ask));
    };

    const draw = async (body) => {
        const ledger = App.ledger.get();
        const narrow = h("div.narrow");
        body.replaceChildren(narrow);
        let members = [], pending = [], failed = false;
        try {
            const read = await App.api("GET", `/ledgers/${ledger.id}/members`, {as: "access.Members"});
            members = read.ok ? read.value.items : [];
            failed = !read.ok;
            if (ledger.role === "owner") {
                const waiting = await App.api("GET", `/ledgers/${ledger.id}/invitations`, {as: "access.Pendings"});
                pending = waiting.ok ? waiting.value.items : [];
                failed = failed || !waiting.ok;
            }
        } catch (error) {
            if (error instanceof App.Expired) return;
            failed = true;
        }
        App.fill(narrow,
            h("div.row", {"data-section": "role"}, h("span.muted", "Você é"), h("span.badge", Access.roleNames[ledger.role] ?? ""), h("span.muted", says[ledger.role] ?? "")),
            failed ? h("div.said", App.said({key: "storage.unavailable"})) : null,
            naming(ledger), membersOf(ledger, members),
            ledger.role === "owner" ? [inviting(ledger, pending), removal(ledger)] : null);
    };

    Shell.body("ledger", {draw});
})();
