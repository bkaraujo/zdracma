/*
 * Administração, after the prototype: only for an administrator of the session (dracma.admin.cpfs), in the menu between
 * Configuração and Sair. The password is typed again (Confirme sua senha) to enter the administrator mode, which lasts
 * its minutes and does not renew with use. In the mode: the warning with Sair do modo administrador, the cards of the
 * health, the requests by minute and the recent warnings filtered by level, read again every 5 s and on Atualizar.
 * The server computes and formats every figure (GET /admin/health); the screen only draws it.
 */
(() => {
    "use strict";
    const h = App.h;
    const refreshMs = 5000;
    const levels = [{value: "all", label: "Todos"}, {value: "warning", label: "Aviso"}, {value: "failure", label: "Erro"}];
    const noticeNames = {warning: "Aviso", failure: "Erro"};
    const tones = {normal: "", attention: "attention", problem: "problem"};

    /** The mode: unknown until asked; locked, on or expired. */
    const state = {token: null, phase: "unknown", untilMs: 0, until: "", lastsMs: 900_000, report: null, failed: "", level: "all",
        asked: "", code: null, codeSaid: ""};
    let timer = null;
    let drawn = null;

    const remaining = (ms) => {
        const minutes = Math.floor(ms / 60_000);
        if (minutes < 1) return "falta menos de 1 min";
        return minutes === 1 ? "falta 1 min" : `faltam ${minutes} min`;
    };

    const kept = (sudo) => {
        state.lastsMs = Number(sudo.lasts_ms) || state.lastsMs;
        if (Number(sudo.remaining_ms) <= 0) return false;
        state.phase = "on";
        state.untilMs = Date.now() + Number(sudo.remaining_ms);
        state.until = sudo.until;
        return true;
    };

    /** Draws again where the screen is; the timer stops once it is gone. */
    const again = () => {
        if (drawn && document.contains(drawn)) return draw(drawn);
        clearInterval(timer);
        timer = null;
    };

    /** A refused read is a notice, once until it changes: the health reads again by itself. */
    const fail = (text) => {
        if (state.failed !== text) Toast.show(text);
        state.failed = text;
    };

    const read = async ({told = false} = {}) => {
        if (Date.now() >= state.untilMs) {
            state.phase = "expired";
            state.report = null;
            return again();
        }
        let done;
        try {
            done = await App.api("GET", "/admin/health", {as: "admin.Health"});
        } catch (error) {
            if (error instanceof App.Offline) {
                fail(App.said({key: "server.unreachable"}));
                return again();
            }
            throw error;
        }
        if (!done.ok && done.refused.key === "admin.sudo.required") {
            state.phase = "expired";
            state.report = null;
        } else if (!done.ok) {
            fail(App.said(done.refused));
        } else {
            state.failed = "";
            state.report = done.value;
            if (told) Toast.show("Saúde atualizada");
        }
        again();
    };

    const watch = () => {
        if (timer === null) timer = setInterval(() => {
            // While a field of the screen is being typed in, the reading waits for the next turn.
            const typing = drawn?.contains(document.activeElement) && document.activeElement.tagName === "INPUT";
            if (typing) return;
            if (state.phase === "on") read();
            else again();
        }, refreshMs);
    };

    const ask = () => {
        const field = App.labeled({name: "password", caption: `Senha de ${App.session.get().login}`, type: "password"});
        Dialog.open({
            title: "Confirme sua senha",
            lines: [["A Administração mostra a saúde de todo o servidor.", "muted"],
                [`O modo administrador vale ${Math.round(state.lastsMs / 60_000)} minutos e não renova com o uso.`, "muted"]],
            field,
            button: "Confirmar",
            danger: false,
            confirm: async (dialog) => {
                const password = field.querySelector("input").value;
                const done = await App.api("POST", "/admin/sudo", {send: "admin.Password", body: {password}, as: "admin.Sudo"});
                if (!done.ok) return dialog.said(App.said(done.refused));
                dialog.close();
                if (!kept(done.value)) return again();
                Toast.show(`Modo administrador ativo até ${state.until}`);
                await read();
            },
        });
    };

    const locked = () => {
        const ended = state.phase === "expired";
        const button = h("button.primary", {type: "button", "data-action": "ask"}, "Confirmar senha");
        button.addEventListener("click", ask);
        return h("section.card.admin-locked", {"data-locked": ""},
            h("h2.heading", ended ? `O modo administrador terminou às ${state.until}` : "A Administração pede sua senha"),
            h("p.muted", ended ? "Confirme sua senha para voltar a ver a saúde." : "Só administradores veem esta tela, e cada entrada"),
            h("p.muted", ended ? "Os dados não ficam na tela depois que o modo termina." : "no modo administrador pede a senha de novo."),
            h("div.row", button));
    };

    const banner = () => {
        const leave = h("button", {type: "button", "data-action": "leave"}, "Sair do modo administrador");
        leave.addEventListener("click", () => App.busy(leave, async () => {
            const done = await App.api("DELETE", "/admin/sudo");
            if (!done.ok) return Toast.show(App.said(done.refused));
            state.phase = "locked";
            state.report = null;
            Toast.show("Modo administrador encerrado");
            again();
        }, () => Toast.show(App.said({key: "server.unreachable"}))));
        return h("div.admin-banner", {"data-banner": ""}, h("strong", "Modo administrador ativo"),
            h("span.grow", `até ${state.until} · ${remaining(state.untilMs - Date.now())}. Não renova com o uso.`), leave);
    };

    const tools = () => {
        const refresh = h("button.primary", {type: "button", "data-action": "refresh"}, "Atualizar");
        refresh.addEventListener("click", () => App.busy(refresh, () => read({told: true})));
        const updated = state.report?.updated ?? "—";
        return h("div.admin-tools", h("span.muted", {"data-source": ""}, state.report?.source ?? ""), h("div.grow"),
            h("span.muted", {"data-updated": ""}, `Atualizado às ${updated} · atualiza sozinha a cada 5 s`), refresh);
    };

    const card = (one) => h("section.card.admin-card", {"data-card": one.title},
        h("div", h("strong", one.title), h("div.caption", one.note)),
        one.lines.map((line) => h("div.admin-line", h("span.muted", line.label),
            h("strong", {class: tones[line.level] ?? "", "data-level": line.level}, line.value))));

    const section = (name, title, why, ...rest) => h("section.panel.admin-section", {"data-section": name},
        h("div.admin-head", h("strong", title), h("span.caption", why), ...rest));

    const minutes = (rows) => section("minutes", "Requisições por minuto",
        "Os últimos 5 minutos. Latência medida da leitura do pedido até a resposta pronta, em faixas: o valor é o limite da faixa.",
        h("div.scroll-x", h("table.grid",
            h("thead", h("tr", ["Minuto", "Requisições", "2xx", "4xx", "5xx", "p50", "p95", "p99"].map((title) => h("th", {scope: "col"}, title)))),
            h("tbody", rows.map((row) => h("tr", {"data-minute": row.time}, h("th", {scope: "row"}, row.time), h("td", row.total),
                h("td", row.ok), h("td", row.client), h("td", {class: tones[row.level] ?? ""}, row.server),
                h("td", row.p50), h("td", row.p95), h("td", row.p99)))))));

    const matches = (level) => state.level === "all" || state.level === level;

    const notices = (list) => {
        const combo = Combo.create({name: "level", options: levels, chosen: state.level, none: "Nenhum nível com esse nome.",
            onPick: (value) => {
                state.level = value;
                again();
            }});
        const shown = list.filter((one) => matches(one.level));
        const body = shown.length === 0 ? h("p.muted.empty", {"data-empty": ""}, "Nenhum aviso desde que o processo começou.")
            : h("table.grid.admin-notices",
                h("thead", h("tr", ["Hora", "Nível", "Origem", "Mensagem"].map((title) => h("th", {scope: "col"}, title)))),
                h("tbody", shown.map((one) => h("tr", {"data-notice": one.level}, h("td", one.time),
                    h("td", h(one.level === "warning" ? "span.badge.warning" : "span.badge.failure", noticeNames[one.level] ?? one.level)),
                    h("td", one.origin), h("td.message", one.text)))));
        return section("notices", "Avisos recentes", "Os últimos 50 avisos e erros do log, o mais novo em cima. Somem quando o processo reinicia.",
            h("label.labeled.admin-level", h("span.caption", "Nível"), combo), body);
    };

    /** The code of the last CPF asked: kept while the mode lasts, as the screen is drawn again every few seconds. */
    const signupCard = () => {
        const field = App.cpfField({name: "code-login", caption: "CPF de quem vai se cadastrar", value: state.asked});
        const button = h("button.primary", {type: "submit", "data-action": "generate"}, "Gerar código");
        const said = App.saidLine();
        said.textContent = state.codeSaid;
        const input = field.querySelector("input");
        input.addEventListener("input", () => {
            state.asked = input.value;
            state.codeSaid = said.textContent = "";
        });
        const form = h("form.admin-signup-form", {novalidate: true}, field, button);
        form.addEventListener("submit", (event) => {
            event.preventDefault();
            App.busy(button, async () => {
                const done = await App.api("POST", "/admin/signup-codes",
                    {send: "admin.CodeRequest", body: {login: input.value}, as: "admin.Code"});
                if (!done.ok && done.refused.key === "admin.sudo.required") {
                    state.phase = "expired";
                } else if (!done.ok) {
                    state.codeSaid = App.said(done.refused);
                    state.code = null;
                } else {
                    state.code = done.value;
                    state.asked = state.codeSaid = "";
                    Toast.show("Código de cadastro gerado");
                }
                again();
            }, () => Toast.show(App.said({key: "server.unreachable"})));
        });
        const made = state.code;
        return h("section.card.admin-signup", {"data-signup": ""},
            h("div", h("strong", "Código de cadastro"), h("div.caption",
                "Sem o código ninguém cria usuário. Vale 24 horas, uma vez só, para o CPF informado. Gerar outro invalida o anterior.")),
            form, said,
            h("div.admin-code", {"aria-live": "polite"}, h("strong", {"data-code": ""}, made?.code ?? ""),
                h("span.caption", made ? `Para o CPF ${made.login}, vale até amanhã às ${made.until}. Copie agora: não aparece de novo.` : "")));
    };

    const health = () => {

        const report = state.report;
        return h("div.admin", banner(), tools(), signupCard(),
            report ? h("div.admin-cards", report.cards.map(card)) : null,
            report && report.minutes.length > 0 ? minutes(report.minutes) : null,
            report ? notices(report.notices) : null);
    };

    /** On entering: the state of the mode, then the password asked when it is off. */
    const start = async (body) => {
        state.phase = "locked";
        const here = App.still();
        let done;
        try {
            done = await App.api("GET", "/admin/sudo", {as: "admin.Sudo"});
        } catch (error) {
            if (error instanceof App.Offline) return App.fill(body, h("p.said", App.said({key: "server.unreachable"})));
            throw error;
        }
        if (!here()) {
            // Another screen: the password is asked when this one is open again.
            state.phase = "unknown";
            return;
        }
        if (!done.ok) return App.fill(body, h("p.said", App.said(done.refused)));
        if (kept(done.value)) return read();
        draw(body);
        ask();
    };

    const draw = (body) => {
        drawn = body;
        // Another session (Sair, then Entrar) starts from the state of the server again.
        const token = App.session.get()?.token ?? null;
        if (state.token !== token) Object.assign(state, {token, phase: "unknown", report: null, failed: "", level: "all", asked: "", code: null, codeSaid: ""});
        watch();
        if (state.phase === "unknown") return start(body);
        if (state.phase === "on" && Date.now() >= state.untilMs) {
            state.phase = "expired";
            state.report = null;
        }
        // The code leaves the screen with the mode.
        if (state.phase !== "on") Object.assign(state, {asked: "", code: null, codeSaid: ""});
        App.fill(body, state.phase === "on" ? health() : locked());
    };

    Shell.body("admin", {draw});
})();
