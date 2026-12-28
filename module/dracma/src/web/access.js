/*
 * Entrar, Criar usuário and Escolher livro, after the prototype: the window to themselves. Entrar shows "Servidor fora do
 * ar" while the server does not answer, with Tentar de novo; creating a user comes back to Entrar with its CPF typed.
 * Escolher livro has the invitations to the user, its ledgers (a card each, that opens it) and Novo livro.
 */
(() => {
    "use strict";
    const h = App.h;
    const roleNames = {owner: App.t("access.ui.role.owner"), editor: App.t("access.ui.role.editor"), reader: App.t("access.ui.role.reader")};

    /** The first name of a user, for Bem-vindo. */
    const firstName = (name) => name.trim().split(/\s+/)[0] ?? "";

    const trimmed = (text) => text.trim();

    const brand = () => h("div.brand-block", h("img", {src: "/static/favicon.png", alt: ""}),
        h("div", h("div.display", "Dracma"), h("div.muted", App.t("access.ui.tagline"))));

    /** The warning while the server does not answer, floating at the top of the window; Tentar de novo reaches it again. */
    const offlinePanel = (onBack) => {
        const retry = h("button", {type: "button", "data-action": "retry"}, App.t("access.ui.retry"));
        const panel = h("div.warning-panel.offline.floating.hidden", {"data-panel": "offline", role: "alert"},
            h("div.strong", App.t("access.ui.offline.title")),
            h("div.muted", App.t("access.ui.offline.why")),
            h("div.muted", `${location.host}.`),
            h("div.muted", App.t("access.ui.offline.how")),
            h("div", retry));
        retry.addEventListener("click", () => App.busy(retry, async () => {
            await App.api("GET", "/ledgers");
            panel.classList.add("hidden");
            Toast.show(App.t("access.ui.offline.over"));
            onBack?.();
        }));
        return panel;
    };

    /** The value of the field `name` in `root`. */
    const valueOf = (root, name) => root.querySelector(`input[name="${name}"]`).value;

    const signIn = (column, offline) => {
        const said = App.saidLine();
        const enter = h("button.primary.wide", {type: "submit", "data-action": "enter"}, App.t("access.ui.enter"));
        const create = h("button.link", {type: "button", "data-action": "create"}, App.t("access.ui.user.create"));
        const form = h("form.card", {"data-form": "sign_in", novalidate: true},
            h("h1.heading", App.t("access.ui.enter")),
            App.cpfField({name: "login", caption: App.t("access.ui.cpf"), value: column.dataset.login ?? ""}),
            App.labeled({name: "password", caption: App.t("access.ui.password"), type: "password"}),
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
                Toast.show(App.t("access.ui.welcome", {name: firstName(answer.value.name)}));
                App.go("/livros");
            }, () => offline.classList.remove("hidden"));
        });
        return form;
    };

    const creating = (column, offline) => {
        const said = App.saidLine();
        const create = h("button.primary", {type: "submit", "data-action": "create"}, App.t("access.ui.user.create"));
        const back = h("button.link", {type: "button", "data-action": "back"}, App.t("ui.common.back"));
        const form = h("form.card", {"data-form": "create_user", novalidate: true},
            h("div", h("h1.heading", App.t("access.ui.user.create")), h("div.muted", App.t("access.ui.user.text"))),
            App.cpfField({name: "login", caption: App.t("access.ui.cpf"), hint: App.t("access.ui.user.cpf.hint")}),
            App.labeled({name: "code", caption: App.t("access.ui.user.code"), hint: App.t("access.ui.user.code.hint")}),
            App.labeled({name: "name", caption: App.t("access.ui.user.name")}),
            App.labeled({name: "password", caption: App.t("access.ui.password"), hint: App.t("access.ui.user.password.hint"), type: "password"}),
            App.labeled({name: "repeat", caption: App.t("access.ui.user.repeat"), type: "password"}),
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
                Toast.show(App.t("access.ui.user.created", {name: trimmed(user.name)}));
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
            if (App.session.get()) return App.go("/livros");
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
        Toast.show(App.t("access.ui.signed_out", {login: signed?.login ?? ""}));
        App.go("/entrar");
    };

    const header = () => {
        const signed = App.session.get();
        const out = h("button", {type: "button", "data-action": "sign_out"}, App.t("access.ui.sign_out"));
        out.addEventListener("click", () => App.busy(out, signOut, signOut));
        return h("header", h("img", {src: "/static/favicon.png", alt: ""}), h("span.strong", "Dracma"), h("div.grow"),
            h("span.muted", {"data-who": ""}, `${signed.name} (${signed.login})`), out);
    };

    /** The invitations waiting for an answer. As in the prototype the card has no line of its own: a refusal is a notice. */
    const invitations = (list, reload) => {
        if (list.length === 0) return null;
        return h("section.card.highlight", {"data-section": "invitations"}, h("div.strong", App.t("access.ui.invitation.title")),
            list.map((invitation) => {
                const role = roleNames[invitation.role]?.toLowerCase() ?? "";
                const answer = (accept) => async () => {
                    const done = await App.api("POST", `/invitations/${Protobuf.idText(invitation.id)}`, {send: "access.Answer", body: {accept}});
                    if (!done.ok) {
                        Toast.show(App.said(done.refused));
                        return;
                    }
                    Toast.show(accept ? App.t("access.ui.invitation.accepted", {ledger: invitation.ledger}) : App.t("access.ui.invitation.declined"));
                    reload();
                };
                const decline = h("button", {type: "button", "data-action": "decline"}, App.t("access.ui.invitation.decline"));
                const accept = h("button.primary", {type: "button", "data-action": "accept"}, App.t("access.ui.invitation.accept"));
                const offline = () => Toast.show(App.said({key: "server.unreachable"}));
                decline.addEventListener("click", () => App.busy(decline, answer(false), offline));
                accept.addEventListener("click", () => App.busy(accept, answer(true), offline));
                return h("div.row", {"data-invitation": Protobuf.idText(invitation.id)},
                    h("span.grow", App.t("access.ui.invitation.text", {from: invitation.from, ledger: invitation.ledger, role})), decline, accept);
            }));
    };

    const offlineSaid = (said) => {
        said.textContent = App.said({key: "server.unreachable"});
    };

    /** Opens `ledger`: the shell shows it. */
    const open = (ledger) => {
        App.ledger.set({id: Protobuf.idText(ledger.id), name: ledger.name, role: ledger.role});
        Toast.show(App.t("access.ui.ledger.opened", {name: ledger.name}));
        App.go("/inicio");
    };

    const ledgers = (list) => h("section", {"data-section": "ledgers"},
        h("div.strong", App.t("access.ui.choose.ledgers")),
        list.length === 0 ? h("div.muted", App.t("access.ui.choose.none")) : null,
        list.length === 0 ? null : h("div.ledgers", list.map((ledger) => {
            const card = h("div.card.ledger", {tabindex: "0", role: "button", "data-ledger": ledger.name},
                h("div.strong", ledger.name),
                h("div.row", h("span.badge", roleNames[ledger.role] ?? ""),
                    h("span.muted", ledger.members === 1 ? App.t("access.ui.choose.members.one") : App.t("access.ui.choose.members.many", {n: ledger.members}))),
                h("div.open", App.t("access.ui.choose.open")));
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
        const create = h("button.primary", {type: "submit", "data-action": "create"}, App.t("access.ui.ledger.create"));
        const form = h("form.card", {"data-section": "new", novalidate: true}, h("div.strong", App.t("access.ui.ledger.new")),
            h("div.muted", App.t("access.ui.ledger.new.text")),
            h("div.row.form", App.labeled({name: "name", caption: App.t("access.ui.ledger.name")}), create), said);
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
                Toast.show(App.t("access.ui.ledger.created", {name}));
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
        App.fill(main, h("h1.heading", App.t("access.ui.choose.title")), failed,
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
