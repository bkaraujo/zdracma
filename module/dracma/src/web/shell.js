/*
 * The shell of an open ledger, after the prototype: the menu on the side (Relatórios, Cadastro, Lançamentos, one group open
 * at a time, then Conflitos, Livro e membros, Configuração, Administração for an administrator, Sair, Sobre and Componentes), the name of the screen alone in
 * the middle of the top bar, and under it the tools of the screen (period, search and action) and the screen itself.
 * Alt+Up and Alt+Down go through the screens of the menu; Alt+Left and Alt+Right move the period.
 * The names, the order and the tools are those of the desktop (navigation_test.zig), checked by the web's own test.
 */
const Shell = (() => {
    "use strict";
    const h = App.h;

    /** Each screen: its name, title, address, and its tools (period none, month or year; search; the label of its action). */
    const screens = {
        home: {title: App.t("shell.screen.home"), path: "/inicio", period: "none", search: false, action: null},
        evolution: {title: App.t("shell.screen.evolution"), path: "/evolucao", period: "year", search: true, action: null},
        net_worth: {title: App.t("shell.screen.net_worth"), path: "/patrimonio", period: "year", search: true, action: null},
        chart: {title: App.t("shell.screen.chart"), path: "/plano-de-contas", period: "none", search: true, action: App.t("shell.action.chart")},
        projects: {title: App.t("shell.screen.projects"), path: "/projetos", period: "none", search: false, action: App.t("shell.action.projects")},
        budget: {title: App.t("shell.screen.budget"), path: "/orcamento", period: "year", search: true, action: null},
        statement: {title: App.t("shell.screen.statement"), path: "/extrato", period: "month", search: true, action: App.t("shell.action.statement")},
        installments: {title: App.t("shell.screen.installments"), path: "/parcelamentos", period: "month", search: true, action: null},
        importing: {title: App.t("shell.screen.importing"), path: "/importacao", period: "none", search: true, action: null},
        conflicts: {title: App.t("shell.screen.conflicts"), path: "/conflitos", period: "none", search: true, action: null},
        ledger: {title: App.t("shell.screen.ledger"), path: "/livro", period: "none", search: false, action: null},
        settings: {title: App.t("shell.screen.settings"), path: "/configuracao", period: "none", search: false, action: null},
        admin: {title: App.t("shell.screen.admin"), path: "/administracao", period: "none", search: false, action: null},
        about: {title: App.t("shell.screen.about"), path: "/sobre", period: "none", search: false, action: null},
        gallery: {title: App.t("shell.screen.gallery"), path: "/componentes", period: "none", search: false, action: null},
    };
    const groups = [
        {name: "reports", title: App.t("shell.group.reports"), screens: ["home", "evolution", "net_worth"]},
        {name: "records", title: App.t("shell.group.records"), screens: ["chart", "projects", "budget"]},
        {name: "entries", title: App.t("shell.group.entries"), screens: ["statement", "installments", "importing"]},
    ];
    const order = groups.flatMap((group) => group.screens);
    const foot = ["conflicts", "ledger", "settings", "sign_out", "about", "gallery"];
    /** The foot of the session: Administração, after Configuração, only for an administrator. */
    const footOf = () => App.session.get()?.admin ? foot.flatMap((name) => name === "settings" ? [name, "admin"] : [name]) : foot;

    const today = new Date();
    /** The period the screens show: a month, or its year. */
    const period = {year: today.getFullYear(), month: today.getMonth() + 1};
    /** The group open, or null; it follows the screen shown. */
    let opened = "reports";
    let shownScreen = null;
    /** What is typed in Buscar, for the screen shown; it starts empty on each screen. */
    let query = "";
    let typing = null;
    /** What draws the body of each screen; none, the screen still to come. */
    const bodies = {};

    const groupOf = (screen) => groups.find((group) => group.screens.includes(screen))?.name ?? null;

    const periodText = (kind) => kind === "year" ? `${period.year}` : App.t("shell.period.month", {month: App.t(`format.month.${period.month}`), year: period.year});

    const move = (months) => {
        const index = period.year * 12 + (period.month - 1) + months;
        period.year = Math.floor(index / 12);
        period.month = (index % 12) + 1;
    };

    const navItem = (screen, current) => h("a.nav-item", {href: screens[screen].path, "data-link": "", "data-nav": screen,
        class: screen === current ? "current" : "", "aria-current": screen === current ? "page" : false}, screens[screen].title);

    const brand = () => {
        const ledger = App.ledger.get();
        const signed = App.session.get();
        const button = h("button.brand", {type: "button", "data-action": "choose", title: App.t("shell.change_ledger")},
            h("img", {src: "/static/favicon.png", alt: ""}),
            h("span.names", h("span.title", "dracma"), h("span.caption", {"data-signed": ""}, App.t("shell.signed", {ledger: ledger.name, user: Access.firstName(signed.name)}))),
            h("span.change", "›"));
        button.addEventListener("click", () => App.go("/livros"));
        return button;
    };

    const menu = (current) => h("nav.menu", groups.map((group) => {
        const open = opened === group.name;
        const head = h("button.group-head", {type: "button", "aria-expanded": String(open), "data-group-head": group.name},
            group.title, h("span.count", String(group.screens.length)));
        head.addEventListener("click", () => {
            opened = open ? null : group.name;
            redraw();
        });
        return h("section.group", {"data-group": group.name}, head, open ? h("div.items", group.screens.map((screen) => navItem(screen, current))) : null);
    }));

    const footNav = (current) => h("nav.foot", footOf().map((name) => {
        if (name !== "sign_out") return navItem(name, current);
        const out = h("button.nav-item", {type: "button", "data-action": "sign_out"}, App.t("shell.sign_out"));
        out.addEventListener("click", () => App.busy(out, Access.signOut, Access.signOut));
        return out;
    }));

    const schemeChoices = () => {
        const choices = [["light", App.t("shell.scheme.light"), "☀"], ["dark", App.t("shell.scheme.dark"), "☾"], ["system", App.t("shell.scheme.system"), "▭"]];
        return h("div.scheme", choices.map(([choice, label, mark]) => {
            const button = h("button", {type: "button", title: label, "aria-label": label, "data-scheme": choice,
                class: App.scheme.get() === choice ? "current" : ""}, mark);
            button.addEventListener("click", () => {
                App.scheme.set(choice);
                redraw();
            });
            return button;
        }));
    };

    /** "Fechada até 11/2026", or that no month is closed; read from the server each time the shell is drawn. */
    let closedText = "";
    const closedLine = () => {
        const line = h("span.caption.muted", {"data-closed": ""}, closedText);
        App.api("GET", `/ledgers/${App.ledger.get().id}/closed`, {as: "screen.Closed"}).then((done) => {
            if (!done.ok) return;
            const month = String(done.value.month).padStart(2, "0");
            closedText = done.value.month ? App.t("shell.closed", {month, year: done.value.year}) : App.t("shell.closed.none");
            line.textContent = closedText;
        }, () => {});
        return line;
    };

    const side = (current) => h("aside.side", brand(), menu(current), h("div.space"), footNav(current), h("div.footer", closedLine(), schemeChoices()));

    /** The tools of the screen, at the top of its content; none when it has none. */
    const tools = (screen) => {
        const spec = screens[screen];
        if (spec.period === "none" && !spec.search && spec.action === null) return null;
        const row = h("div.tools", {"data-tools": screen});
        if (spec.period !== "none") {
            const step = spec.period === "year" ? 12 : 1;
            const previous = h("button", {type: "button", "data-action": "previous", "aria-label": App.t("shell.period.previous")}, "<");
            const next = h("button", {type: "button", "data-action": "next", "aria-label": App.t("shell.period.next")}, ">");
            previous.addEventListener("click", () => {
                move(-step);
                redraw();
            });
            next.addEventListener("click", () => {
                move(step);
                redraw();
            });
            row.append(h("div.period", {"data-period": spec.period}, previous, h("span.shown", periodText(spec.period)), next));
        }
        row.append(h("div.grow"));
        if (spec.search) {
            const input = h("input", {type: "search", name: "search", placeholder: App.t("shell.search.placeholder"), "aria-label": App.t("shell.search"), value: query});
            input.addEventListener("input", () => {
                query = input.value;
                clearTimeout(typing);
                typing = setTimeout(refresh, 250);
            });
            row.append(h("div.find", input));
        }
        const extra = bodies[screen]?.tools;
        if (extra) row.append(...extra({period: {...period}}));
        if (spec.action !== null) {
            const ready = bodies[screen]?.action;
            const action = h("button.primary", {type: "button", "data-action": "screen_action", disabled: !ready}, spec.action);
            if (ready) action.addEventListener("click", () => App.busy(action, ready, () => Toast.show(App.said({key: "server.unreachable"}))));
            row.append(action);
        }
        return row;
    };

    let drawn = null;

    /** Another ledger, or user: the search starts empty. */
    App.on("owner", () => {
        clearTimeout(typing);
        shownScreen = null;
        query = "";
        closedText = "";
    });

    /** What the screen shows is of before the change of another person: read again. */
    App.on("changed", () => refresh());

    /** Draws the shell around `screen` in `content`. */
    const draw = (content, screen) => {
        if (screen === "admin" && !App.session.get()?.admin) return App.go(screens.home.path, {replace: true});
        if (shownScreen !== screen) {
            shownScreen = screen;
            opened = groupOf(screen);
            query = "";
        }
        drawn = {content, screen};
        const body = h("div.screen", {"data-body": screen});
        content.replaceChildren(h("div.shell", side(screen), h("div.main",
            h("header.bar", h("h1.title", screens[screen].title)),
            h("div.content", tools(screen), body))));
        fillBody(body, screen);
    };

    /** The body of `screen`: what the screen draws, with the period and the search. */
    const fillBody = (body, screen) => {
        const draws = bodies[screen]?.draw;
        if (draws) draws(body, {period: {...period}, search: query});
        else body.append(h("p.muted", {"data-coming": ""}, App.t("shell.coming")));
    };

    const redraw = () => {
        if (drawn) draw(drawn.content, drawn.screen);
    };

    /** The body alone, drawn again: the tools (and what is being typed) stay. */
    const refresh = () => {
        const body = drawn?.content.querySelector(".screen[data-body]");
        if (!body) return;
        body.replaceChildren();
        fillBody(body, drawn.screen);
    };

    Object.entries(screens).forEach(([name, spec]) => App.screen({name, path: spec.path, needs: "ledger", draw: (content) => draw(content, name)}));

    document.addEventListener("keydown", (event) => {
        if (!event.altKey || !drawn || !document.contains(drawn.content.querySelector(".shell"))) return;
        // As on the desktop: with a dialog open the arrows do nothing, and they are never the browser's back and forward.
        const sideways = event.key === "ArrowLeft" || event.key === "ArrowRight";
        if (document.querySelector(".scrim")) {
            if (sideways || event.key === "ArrowUp" || event.key === "ArrowDown") event.preventDefault();
            return;
        }
        const spec = screens[drawn.screen];
        const at = order.indexOf(drawn.screen);
        const step = spec.period === "year" ? 12 : 1;
        if (event.key === "ArrowUp" && at > 0) App.go(screens[order[at - 1]].path);
        else if (event.key === "ArrowDown" && at >= 0 && at + 1 < order.length) App.go(screens[order[at + 1]].path);
        else if (sideways) {
            if (spec.period !== "none") {
                move(event.key === "ArrowLeft" ? -step : step);
                redraw();
            }
        } else return;
        event.preventDefault();
    });

    return Object.freeze({
        /** The body of a screen: draw(body, {period, search}), for its action action(), and tools({period}) for the buttons of
         * its own in the tools, before the action. */
        body: (screen, spec) => {
            bodies[screen] = spec;
        },
        redraw,
        refresh,
        screens,
        groups,
        order,
    });
})();
