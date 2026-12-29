/*
 * The shell of an open ledger, after the prototype: the menu on the side (Relatórios, Cadastro, Lançamentos, one group open
 * at a time, then Conflitos, Livro e membros, Administração for an administrator; Configuração and Sair as icons beside the theme), the name of the screen alone in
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
    };
    const groups = [
        {name: "reports", title: App.t("shell.group.reports"), screens: ["home", "evolution", "net_worth"]},
        {name: "records", title: App.t("shell.group.records"), screens: ["chart", "projects", "budget"]},
        {name: "entries", title: App.t("shell.group.entries"), screens: ["statement", "installments", "importing"]},
    ];
    const order = groups.flatMap((group) => group.screens);
    const foot = ["conflicts", "ledger"];
    /** The foot of the session: Administração, after Livro e membros, only for an administrator. */
    const footOf = () => App.session.get()?.admin ? [...foot, "admin"] : foot;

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
            h("span.change", Screens.icon("change", 10)));
        button.addEventListener("click", () => App.go("/livros"));
        return button;
    };

    const menu = (current) => h("nav.menu", groups.map((group) => {
        const open = opened === group.name;
        const head = h("button.group-head", {type: "button", "aria-expanded": String(open), "data-group-head": group.name},
            group.title, h("span.chevron", Screens.icon(open ? "down" : "right", 12)), h("span.count", String(group.screens.length)));
        head.addEventListener("click", () => {
            opened = open ? null : group.name;
            redraw();
        });
        return h("section.group", {"data-group": group.name}, head, open ? h("div.items", group.screens.map((screen) => navItem(screen, current))) : null);
    }));

    const footNav = (current) => h("nav.foot", footOf().map((name) => navItem(name, current)));

    /** The icons beside the theme and of the schemes, of Font Awesome Free (CC BY 4.0), as on the desktop. */
    const marks = {
        settings: "M259.1 73.5C262.1 58.7 275.2 48 290.4 48L350.2 48C365.4 48 378.5 58.7 381.5 73.5L396 143.5C410.1 149.5 423.3 157.2 435.3 166.3L503.1 143.8C517.5 139 533.3 145 540.9 158.2L570.8 210C578.4 223.2 575.7 239.8 564.3 249.9L511 297.3C511.9 304.7 512.3 312.3 512.3 320C512.3 327.7 511.8 335.3 511 342.7L564.4 390.2C575.8 400.3 578.4 417 570.9 430.1L541 481.9C533.4 495 517.6 501.1 503.2 496.3L435.4 473.8C423.3 482.9 410.1 490.5 396.1 496.6L381.7 566.5C378.6 581.4 365.5 592 350.4 592L290.6 592C275.4 592 262.3 581.3 259.3 566.5L244.9 496.6C230.8 490.6 217.7 482.9 205.6 473.8L137.5 496.3C123.1 501.1 107.3 495.1 99.7 481.9L69.8 430.1C62.2 416.9 64.9 400.3 76.3 390.2L129.7 342.7C128.8 335.3 128.4 327.7 128.4 320C128.4 312.3 128.9 304.7 129.7 297.3L76.3 249.8C64.9 239.7 62.3 223 69.8 209.9L99.7 158.1C107.3 144.9 123.1 138.9 137.5 143.7L205.3 166.2C217.4 157.1 230.6 149.5 244.6 143.4L259.1 73.5zM320.3 400C364.5 399.8 400.2 363.9 400 319.7C399.8 275.5 363.9 239.8 319.7 240C275.5 240.2 239.8 276.1 240 320.3C240.2 364.5 276.1 400.2 320.3 400z",
        sign_out: "M569 337C578.4 327.6 578.4 312.4 569 303.1L425 159C418.1 152.1 407.8 150.1 398.8 153.8C389.8 157.5 384 166.3 384 176L384 256L272 256C245.5 256 224 277.5 224 304L224 336C224 362.5 245.5 384 272 384L384 384L384 464C384 473.7 389.8 482.5 398.8 486.2C407.8 489.9 418.1 487.9 425 481L569 337zM224 160C241.7 160 256 145.7 256 128C256 110.3 241.7 96 224 96L160 96C107 96 64 139 64 192L64 448C64 501 107 544 160 544L224 544C241.7 544 256 529.7 256 512C256 494.3 241.7 480 224 480L160 480C142.3 480 128 465.7 128 448L128 192C128 174.3 142.3 160 160 160L224 160z",
        light: "M320 32C328.4 32 336.3 36.4 340.6 43.7L396.1 136.3L500.9 110C509.1 108 517.8 110.4 523.7 116.3C529.6 122.2 532 131 530 139.1L503.7 243.8L596.4 299.3C603.6 303.6 608.1 311.5 608.1 319.9C608.1 328.3 603.7 336.2 596.4 340.5L503.7 396.1L530 500.8C532 509 529.6 517.7 523.7 523.6C517.8 529.5 509 532 500.9 530L396.2 503.7L340.7 596.4C336.4 603.6 328.5 608.1 320.1 608.1C311.7 608.1 303.8 603.7 299.5 596.4L243.9 503.7L139.2 530C131 532 122.4 529.6 116.4 523.7C110.4 517.8 108 509 110 500.8L136.2 396.1L43.6 340.6C36.4 336.2 32 328.4 32 320C32 311.6 36.4 303.7 43.7 299.4L136.3 243.9L110 139.1C108 130.9 110.3 122.3 116.3 116.3C122.3 110.3 131 108 139.2 110L243.9 136.2L299.4 43.6L301.2 41C305.7 35.3 312.6 31.9 320 31.9zM320 176C240.5 176 176 240.5 176 320C176 399.5 240.5 464 320 464C399.5 464 464 399.5 464 320C464 240.5 399.5 176 320 176zM320 416C267 416 224 373 224 320C224 267 267 224 320 224C373 224 416 267 416 320C416 373 373 416 320 416z",
        dark: "M320 64C178.6 64 64 178.6 64 320C64 461.4 178.6 576 320 576C388.8 576 451.3 548.8 497.3 504.6C504.6 497.6 506.7 486.7 502.6 477.5C498.5 468.3 488.9 462.6 478.8 463.4C473.9 463.8 469 464 464 464C362.4 464 280 381.6 280 280C280 207.9 321.5 145.4 382.1 115.2C391.2 110.7 396.4 100.9 395.2 90.8C394 80.7 386.6 72.5 376.7 70.3C358.4 66.2 339.4 64 320 64z",
        system: "M128 96C92.7 96 64 124.7 64 160L64 416C64 451.3 92.7 480 128 480L272 480L256 528L184 528C170.7 528 160 538.7 160 552C160 565.3 170.7 576 184 576L456 576C469.3 576 480 565.3 480 552C480 538.7 469.3 528 456 528L384 528L368 480L512 480C547.3 480 576 451.3 576 416L576 160C576 124.7 547.3 96 512 96L128 96zM160 160L480 160C497.7 160 512 174.3 512 192L512 352C512 369.7 497.7 384 480 384L160 384C142.3 384 128 369.7 128 352L128 192C128 174.3 142.3 160 160 160z",
    };

    const markOf = (choice) => {
        const space = "http://www.w3.org/2000/svg";
        const svg = document.createElementNS(space, "svg");
        svg.setAttribute("viewBox", "0 0 640 640");
        svg.setAttribute("aria-hidden", "true");
        const path = document.createElementNS(space, "path");
        path.setAttribute("d", marks[choice]);
        svg.append(path);
        return svg;
    };

    /** Configuração and Sair, at the end of the row of the theme. */
    const actions = (current) => {
        const label = screens.settings.title;
        const settings = h("a.push", {href: screens.settings.path, "data-link": "", "data-nav": "settings", title: label,
            "aria-label": label, class: current === "settings" ? "current" : "",
            "aria-current": current === "settings" ? "page" : false}, markOf("settings"));
        const leave = App.t("shell.sign_out");
        const out = h("button", {type: "button", title: leave, "aria-label": leave, "data-action": "sign_out"}, markOf("sign_out"));
        out.addEventListener("click", () => App.busy(out, Access.signOut, Access.signOut));
        return [settings, out];
    };

    const schemeChoices = (current) => {
        const choices = ["light", "dark", "system"].map((choice) => [choice, App.t(`shell.scheme.${choice}`)]);
        return h("div.scheme", choices.map(([choice, label]) => {
            const button = h("button", {type: "button", title: label, "aria-label": label, "data-scheme": choice,
                class: App.scheme.get() === choice ? "current" : ""}, markOf(choice));
            button.addEventListener("click", () => {
                App.scheme.set(choice);
                redraw();
            });
            return button;
        }), actions(current));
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

    const side = (current) => h("aside.side", brand(), h("div.nav.wheels", menu(current), h("div.space"), footNav(current)), h("div.footer", closedLine(), schemeChoices(current)));

    /** The tools of the screen, at the top of its content; none when it has none. */
    const tools = (screen) => {
        const spec = screens[screen];
        if (spec.period === "none" && !spec.search && spec.action === null) return null;
        const row = h("div.tools", {"data-tools": screen});
        if (spec.period !== "none") {
            const step = spec.period === "year" ? 12 : 1;
            const previous = h("button", {type: "button", "data-action": "previous", "aria-label": App.t("shell.period.previous")}, "<");
            const next = h("button", {type: "button", "data-action": "next", "aria-label": App.t("shell.period.next")}, ">");
            previous.addEventListener("click", () => movePeriod(-step));
            next.addEventListener("click", () => movePeriod(step));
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
        if (screen === "admin" && !App.session.get()?.admin) return App.go(screens.home.path);
        if (shownScreen !== screen) {
            shownScreen = screen;
            opened = groupOf(screen);
            query = "";
            bodies[screen]?.entered?.();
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
        else App.fill(body, h("p.muted", {"data-coming": ""}, App.t("shell.coming")));
    };

    const redraw = () => {
        if (drawn) draw(drawn.content, drawn.screen);
    };

    /** The body alone, drawn again: the tools (and what is being typed) stay. */
    const refresh = () => {
        const body = drawn?.content.querySelector(".screen[data-body]");
        if (!body) return;
        // What is there stays until the answer comes: nothing flickers.
        fillBody(body, drawn.screen);
    };

    /** Another period: only its text and the body change, so the button keeps the keyboard. */
    const movePeriod = (months) => {
        move(months);
        const row = $(drawn.content).find(".tools[data-tools]");
        row.find(".period .shown").text(periodText(screens[drawn.screen].period));
        // The buttons of the screen in the tools may depend on the period.
        if (bodies[drawn.screen]?.tools) return redraw();
        refresh();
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
                movePeriod(event.key === "ArrowLeft" ? -step : step);
            }
        } else return;
        event.preventDefault();
    });

    return Object.freeze({
        /** The body of a screen: draw(body, {period, search}), for its action action(), and tools({period}) for the buttons of
         * its own in the tools, before the action; entered() is called when the screen is opened from another. */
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
