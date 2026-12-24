/*
 * Entrar, Criar usuário and Escolher livro, after the prototype: the window to themselves. Entrar shows "Servidor fora do
 * ar" while the server does not answer, with Tentar de novo; creating a user comes back to Entrar with its CPF typed.
 * Escolher livro has the invitations to the user, its ledgers (a card each, that opens it) and Novo livro.
 */
(() => {
    "use strict";
    const h = App.h;
    const roleNames = {owner: "Dono", editor: "Editor", reader: "Leitor"};

    /** The first name of a user, for Bem-vindo. */
    const firstName = (name) => name.trim().split(/\s+/)[0] ?? "";

    const trimmed = (text) => text.trim();

    const brand = () => h("div.brand-block", h("img", {src: "/static/favicon.png", alt: ""}),
        h("div", h("div.display", "Dracma"), h("div.muted", "Finanças pessoais")));

    /** The warning while the server does not answer, floating at the top of the window; Tentar de novo reaches it again. */
    const offlinePanel = (onBack) => {
        const retry = h("button", {type: "button", "data-action": "retry"}, "Tentar de novo");
        const panel = h("div.warning-panel.offline.floating.hidden", {"data-panel": "offline", role: "alert"},
            h("div.strong", "Servidor fora do ar"),
            h("div.muted", "O Dracma não conseguiu falar com o servidor"),
            h("div.muted", `${location.host}.`),
            h("div.muted", "Confira a sua conexão e tente de novo."),
            h("div", retry));
        retry.addEventListener("click", () => App.busy(retry, async () => {
            await App.api("GET", "/ledgers");
            panel.classList.add("hidden");
            Toast.show("Conectado ao servidor");
            onBack?.();
        }));
        return panel;
    };

    /** The value of the field `name` in `root`. */
    const valueOf = (root, name) => root.querySelector(`input[name="${name}"]`).value;

    const signIn = (column, offline) => {
        const said = App.saidLine();
        const enter = h("button.primary.wide", {type: "submit", "data-action": "enter"}, "Entrar");
        const create = h("button.link", {type: "button", "data-action": "create"}, "Criar usuário");
        const form = h("form.card", {"data-form": "sign_in", novalidate: true},
            h("h1.heading", "Entrar"),
            App.cpfField({name: "login", caption: "CPF", value: column.dataset.login ?? ""}),
            App.labeled({name: "password", caption: "Senha", type: "password"}),
            said, enter, h("div.row", {class: "end"}, h("div.grow"), create, h("div.grow")));
        const told = App.takeNotice();
        if (told) said.textContent = told;
        form.addEventListener("input", () => {
            said.textContent = "";
        });
        create.addEventListener("click", () => {
            if (!offline.classList.contains("hidden")) return;
            draw(column, "create");
        });
        form.addEventListener("submit", (event) => {
            event.preventDefault();
            if (!offline.classList.contains("hidden")) return;
            App.busy(enter, async () => {
                const answer = await App.api("POST", "/sessions", {send: "access.Credentials", as: "access.Session",
                    body: {login: valueOf(form, "login"), password: valueOf(form, "password")}});
                if (!answer.ok) {
                    said.textContent = App.said(answer.refused);
                    return;
                }
                App.session.set({token: answer.value.token, login: answer.value.login, name: answer.value.name, admin: answer.value.admin});
                App.ledger.clear();
                Toast.show(`Bem-vindo, ${firstName(answer.value.name)}`);
                App.go("/livros");
            }, () => offline.classList.remove("hidden"));
        });
        return form;
    };

    const creating = (column, offline) => {
        const said = App.saidLine();
        const create = h("button.primary", {type: "submit", "data-action": "create"}, "Criar usuário");
        const back = h("button.link", {type: "button", "data-action": "back"}, "Voltar");
        const form = h("form.card", {"data-form": "create_user", novalidate: true},
            h("div", h("h1.heading", "Criar usuário"), h("div.muted", "Cada usuário só vê os livros de que é membro.")),
            App.cpfField({name: "login", caption: "CPF", hint: "Com ou sem pontos e traço."}),
            App.labeled({name: "code", caption: "Código de cadastro", hint: "Peça ao administrador. Vale 24 horas e uma vez só."}),
            App.labeled({name: "name", caption: "Nome"}),
            App.labeled({name: "password", caption: "Senha", hint: "Pelo menos 8 caracteres.", type: "password"}),
            App.labeled({name: "repeat", caption: "Repita a senha", type: "password"}),
            said, h("div.row.end", back, create));
        form.addEventListener("input", () => {
            said.textContent = "";
        });
        back.addEventListener("click", () => draw(column, "sign_in"));
        form.addEventListener("submit", (event) => {
            event.preventDefault();
            if (!offline.classList.contains("hidden")) return;
            App.busy(create, async () => {
                const user = {login: valueOf(form, "login"), code: valueOf(form, "code"), name: valueOf(form, "name"), password: valueOf(form, "password"), repeat: valueOf(form, "repeat")};
                const answer = await App.api("POST", "/users", {send: "access.NewUser", body: user});
                if (!answer.ok) {
                    said.textContent = App.said(answer.refused);
                    return;
                }
                Toast.show(`Usuário ${trimmed(user.name)} criado`);
                column.dataset.login = trimmed(user.login);
                draw(column, "sign_in");
            }, () => offline.classList.remove("hidden"));
        });
        return form;
    };

    /** The column of Entrar: its brand, the warning, and the form of `phase`. */
    const draw = (column, phase) => {
        const offline = column.querySelector("[data-panel=offline]") ?? offlinePanel();
        const form = phase === "create" ? creating(column, offline) : signIn(column, offline);
        column.replaceChildren(brand(), offline, form);
        form.querySelector("input")?.focus();
    };

    App.screen({
        name: "sign_in",
        path: "/entrar",
        draw: (content) => {
            if (App.session.get()) return App.go("/livros", {replace: true});
            const column = h("div.column");
            content.replaceChildren(h("div.access", column));
            draw(column, "sign_in");
        },
    });

    /** Closes the session on the server and here: Entrar again. */
    const signOut = async () => {
        const signed = App.session.get();
        try {
            await App.api("DELETE", "/sessions");
        } catch {
            // Closed here all the same: the server ends it when it goes idle.
        }
        App.session.clear();
        App.ledger.clear();
        Toast.show(`Sessão de ${signed?.login ?? ""} encerrada`);
        App.go("/entrar");
    };

    const header = () => {
        const signed = App.session.get();
        const out = h("button", {type: "button", "data-action": "sign_out"}, "Sair");
        out.addEventListener("click", () => App.busy(out, signOut, signOut));
        return h("header", h("img", {src: "/static/favicon.png", alt: ""}), h("span.strong", "Dracma"), h("div.grow"),
            h("span.muted", {"data-who": ""}, `${signed.name} (${signed.login})`), out);
    };

    /** The invitations waiting for an answer. As in the prototype the card has no line of its own: a refusal is a notice. */
    const invitations = (list, reload) => {
        if (list.length === 0) return null;
        return h("section.card.highlight", {"data-section": "invitations"}, h("div.strong", "Convites para você"),
            list.map((invitation) => {
                const role = roleNames[invitation.role]?.toLowerCase() ?? "";
                const answer = (accept) => async () => {
                    const done = await App.api("POST", `/invitations/${Protobuf.idText(invitation.id)}`, {send: "access.Answer", body: {accept}});
                    if (!done.ok) {
                        Toast.show(App.said(done.refused));
                        return;
                    }
                    Toast.show(accept ? `Convite aceito: ${invitation.ledger}` : "Convite recusado");
                    reload();
                };
                const decline = h("button", {type: "button", "data-action": "decline"}, "Recusar");
                const accept = h("button.primary", {type: "button", "data-action": "accept"}, "Aceitar");
                const offline = () => Toast.show(App.said({key: "server.unreachable"}));
                decline.addEventListener("click", () => App.busy(decline, answer(false), offline));
                accept.addEventListener("click", () => App.busy(accept, answer(true), offline));
                return h("div.row", {"data-invitation": Protobuf.idText(invitation.id)},
                    h("span.grow", `${invitation.from} convidou você para o livro ${invitation.ledger}, como ${role}.`), decline, accept);
            }));
    };

    const offlineSaid = (said) => {
        said.textContent = App.said({key: "server.unreachable"});
    };

    /** Opens `ledger`: the shell shows it. */
    const open = (ledger) => {
        App.ledger.set({id: Protobuf.idText(ledger.id), name: ledger.name, role: ledger.role});
        Toast.show(`Livro ${ledger.name} aberto`);
        App.go("/inicio");
    };

    const ledgers = (list) => h("section", {"data-section": "ledgers"},
        h("div.strong", "Seus livros"),
        list.length === 0 ? h("div.muted", "Você ainda não tem livro. Crie um abaixo, ou aceite um convite.") : null,
        h("div.ledgers", list.map((ledger) => {
            const card = h("div.card.ledger", {tabindex: "0", role: "button", "data-ledger": ledger.name},
                h("div.strong", ledger.name),
                h("div.row", h("span.badge", roleNames[ledger.role] ?? ""),
                    h("span.muted", ledger.members === 1 ? "1 membro" : `${ledger.members} membros`)),
                h("div.open", "Abrir"));
            card.addEventListener("click", () => open(ledger));
            card.addEventListener("keydown", (event) => {
                if (event.key === "Enter" || event.key === " ") {
                    event.preventDefault();
                    open(ledger);
                }
            });
            return card;
        })));

    const novel = (reload) => {
        const said = App.saidLine();
        const create = h("button.primary", {type: "submit", "data-action": "create"}, "Criar livro");
        const form = h("form.card", {"data-section": "new", novalidate: true}, h("div.strong", "Novo livro"),
            h("div.muted", "Você é o dono do livro que cria, e ele começa com as cinco contas raiz."),
            h("div.row.form", App.labeled({name: "name", caption: "Nome do livro"}), create), said);
        form.addEventListener("input", () => {
            said.textContent = "";
        });
        form.addEventListener("submit", (event) => {
            event.preventDefault();
            App.busy(create, async () => {
                const name = trimmed(form.querySelector("input[name=name]").value);
                const done = await App.api("POST", "/ledgers", {send: "access.Name", body: {name}});
                if (!done.ok) {
                    said.textContent = App.said(done.refused);
                    return;
                }
                Toast.show(`Livro ${name} criado`);
                reload();
            }, () => offlineSaid(said));
        });
        return form;
    };

    /** Reads the lists and draws Escolher livro. */
    const choose = async (main) => {
        const reload = () => choose(main);
        let lists;
        try {
            const owned = await App.api("GET", "/ledgers", {as: "access.Ledgers"});
            const invited = await App.api("GET", "/invitations", {as: "access.Invitations"});
            lists = owned.ok && invited.ok ? {ledgers: owned.value.items, invitations: invited.value.items} : null;
        } catch (error) {
            if (error instanceof App.Expired) return;
            lists = null;
        }
        const failed = lists === null ? h("div.said", App.said({key: "storage.unavailable"})) : null;
        App.fill(main, h("h1.heading", "Escolha um livro"), failed,
            invitations(lists?.invitations ?? [], reload), ledgers(lists?.ledgers ?? []), novel(reload));
    };

    App.screen({
        name: "choose",
        path: "/livros",
        needs: "session",
        draw: (content) => {
            App.ledger.clear();
            const main = h("main");
            content.replaceChildren(h("div.chooser", header(), main));
            choose(main);
        },
    });

    window.Access = Object.freeze({signOut, roleNames, firstName});
})();
