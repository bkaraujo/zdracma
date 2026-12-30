/*
 * Administração, after the prototype: only for an administrator of the session (dracma.admin.cpfs), in the menu between
 * Configuração and Sair. The password is typed again (Confirme sua senha) to enter the administrator mode, which lasts
 * its minutes and does not renew with use. In the mode: the warning with Sair do modo administrador, the cards of the
 * health, the requests by minute and the recent warnings filtered by level, read again every 5 s and on Atualizar.
 * The server computes and formats every figure (GET /admin/health); the screen only draws it. All that is the tab Saúde;
 * the other, Manutenção, recalculates the totals by month (POST /admin/totals) and shows the last recalculation.
 */
(() => {
    "use strict";
    const h = App.h;
    const refreshMs = 5000;
    const levels = [{value: "all", label: App.t("admin.ui.level.all")}, {value: "warning", label: App.t("admin.ui.level.warning")}, {value: "failure", label: App.t("admin.ui.level.failure")}];
    const noticeNames = {warning: App.t("admin.ui.level.warning"), failure: App.t("admin.ui.level.failure")};
    const tones = {normal: "", attention: "attention", problem: "problem"};

    /** The mode: unknown until asked; locked, on or expired. */
    const state = {token: null, phase: "unknown", untilMs: 0, until: "", lastsMs: 900_000, report: null, failed: "", level: "all",
        asked: "", code: null, codeSaid: "", pause: "", pauseSaid: "", tab: 0, running: false};
    let timer = null;
    let drawn = null;

    const remaining = (ms) => {
        if (ms < 60_000) return App.t("admin.ui.left.under");
        const minutes = Math.ceil(ms / 60_000);
        return minutes === 1 ? App.t("admin.ui.left.one") : App.t("admin.ui.left.many", {n: minutes});
    };

    const kept = (sudo) => {
        state.lastsMs = Number(sudo.lasts_ms) || state.lastsMs;
        state.pause = String(sudo.reload_pause_s ?? "");
        state.pauseSaid = "";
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
            if (told) Toast.show(App.t("admin.ui.health.updated"));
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
        const field = App.labeled({name: "password", caption: App.t("admin.ui.sudo.password", {login: App.session.get().login}), type: "password"});
        Dialog.open({
            title: App.t("admin.ui.sudo.title"),
            lines: [[App.t("admin.ui.sudo.why", {target: App.t("admin.ui.sudo.target")}), "muted"],
                [App.t("admin.ui.sudo.lasts", {n: Math.round(state.lastsMs / 60_000)}), "muted"]],
            field,
            button: App.t("ui.common.confirm"),
            danger: false,
            width: 460,
            confirm: async (dialog) => {
                const password = field.querySelector("input").value;
                const done = await App.api("POST", "/admin/sudo", {send: "admin.Password", body: {password}, as: "admin.Sudo"});
                if (!done.ok) return dialog.said(App.said(done.refused));
                dialog.close();
                if (!kept(done.value)) return again();
                Toast.show(App.t("admin.ui.mode.entered", {until: state.until}));
                await read();
            },
        });
    };

    const locked = () => {
        const ended = state.phase === "expired";
        const button = h("button.primary", {type: "button", "data-action": "ask"}, App.t("admin.ui.locked.ask"));
        button.addEventListener("click", ask);
        return h("section.card.admin-locked", {"data-locked": ""},
            h("h2.heading.strong", ended ? App.t("admin.ui.expired.title", {until: state.until}) : App.t("admin.ui.locked.title")),
            h("p.muted", ended ? App.t("admin.ui.expired.first") : App.t("admin.ui.locked.first")),
            h("p.muted", ended ? App.t("admin.ui.expired.second") : App.t("admin.ui.locked.second")),
            h("div.row", button));
    };

    const banner = () => {
        const leave = h("button", {type: "button", "data-action": "leave"}, App.t("admin.ui.mode.leave"));
        leave.addEventListener("click", () => App.busy(leave, async () => {
            const done = await App.api("DELETE", "/admin/sudo");
            if (!done.ok) return Toast.show(App.said(done.refused));
            state.phase = "locked";
            state.report = null;
            Toast.show(App.t("admin.ui.mode.left"));
            again();
        }, () => Toast.show(App.said({key: "server.unreachable"}))));
        return h("div.admin-banner", {"data-banner": ""}, h("strong", App.t("admin.ui.mode.title")),
            h("span.grow", App.t("admin.ui.mode.until", {until: state.until, left: remaining(state.untilMs - Date.now())})), leave);
    };

    const tools = () => {
        const refresh = h("button.primary", {type: "button", "data-action": "refresh"}, App.t("admin.ui.refresh"));
        refresh.addEventListener("click", () => App.busy(refresh, () => read({told: true})));
        const updated = state.report?.updated ?? "--:--:--";
        return h("div.admin-tools", h("span.muted", {"data-source": ""}, state.report?.source ?? ""),
            h("span.muted", {"data-updated": ""}, App.t("admin.ui.updated", {time: updated})), refresh);
    };

    const card = (one) => h("section.card.admin-card", {"data-card": one.title},
        h("strong", one.title), h("div.caption", one.note),
        one.lines.map((line) => h("div.admin-line", h("span.muted", line.label),
            h("strong", {class: tones[line.level] ?? "", "data-level": line.level}, line.value))));

    const section = (name, title, why, ...rest) => h("section.panel.admin-section", {"data-section": name},
        h("strong", title), h("span.caption", why), ...rest);

    const minutes = (rows) => section("minutes", App.t("admin.ui.minutes.title"),
        App.t("admin.ui.minutes.text"),
        h("table.lines.admin-minutes",
            h("thead", h("tr", [App.t("admin.ui.minutes.minute"), App.t("admin.ui.minutes.requests"), "2xx", "4xx", "5xx", "p50", "p95", "p99"].map((title) => h("th", {scope: "col"}, title)))),
            h("tbody", rows.map((row) => h("tr", {"data-minute": row.time}, h("th", {scope: "row"}, row.time), h("td", row.total),
                h("td", row.ok), h("td", row.client), h("td", {class: tones[row.level] ?? ""}, row.server),
                h("td", row.p50), h("td", row.p95), h("td", row.p99))))));

    const matches = (level) => state.level === "all" || state.level === level;

    const notices = (list) => {
        const combo = Combo.create({name: "level", options: levels, chosen: state.level, none: App.t("admin.ui.level.none"),
            onPick: (value) => {
                state.level = value;
                again();
            }});
        const shown = list.filter((one) => matches(one.level));
        const body = shown.length === 0 ? h("p.muted.empty", {"data-empty": ""}, App.t("admin.ui.notices.none"))
            : h("table.lines.admin-notices",
                h("thead", h("tr", [App.t("admin.ui.notices.time"), App.t("admin.ui.level.title"), App.t("admin.ui.notices.origin"), App.t("admin.ui.notices.message")].map((title) => h("th", {scope: "col"}, title)))),
                h("tbody", shown.map((one) => h("tr", {"data-notice": one.level}, h("td", one.time),
                    h("td", h(one.level === "warning" ? "span.badge.warning" : "span.badge.failure", noticeNames[one.level] ?? one.level)),
                    h("td.muted", one.origin), h("td.message", one.text)))));
        return section("notices", App.t("admin.ui.notices.title"), App.t("admin.ui.notices.text"),
            h("label.labeled.admin-level", h("span.caption", App.t("admin.ui.level.title")), combo), body);
    };

    /** The code of the last CPF asked: kept while the mode lasts, as the screen is drawn again every few seconds. */
    const signupCard = () => {
        const field = App.cpfField({name: "code-login", caption: App.t("admin.ui.signup.cpf"), value: state.asked});
        const button = h("button.primary", {type: "submit", "data-action": "generate"}, App.t("admin.ui.signup.generate"));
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
                    Toast.show(App.t("admin.ui.signup.generated"));
                }
                again();
            }, () => Toast.show(App.said({key: "server.unreachable"})));
        });
        const made = state.code;
        return h("section.card.admin-signup", {"data-signup": ""},
            h("strong", App.t("admin.ui.signup.title")), h("div.caption", App.t("admin.ui.signup.text")),
            form, said,
            h("div.admin-code", {"aria-live": "polite"}, h("strong.display", {"data-code": ""}, made?.code ?? ""),
                h("span.caption", made ? App.t("admin.ui.signup.note", {login: made.login, until: made.until}) : "")));
    };

    /** The pause between two reloads (F5) of a session, for everyone; what is typed is kept as the screen is drawn again. */
    const pauseCard = () => {
        const field = App.labeled({name: "reload-pause", caption: App.t("admin.ui.reload.seconds"), value: state.pause});
        const button = h("button.primary", {type: "submit", "data-action": "save_pause"}, App.t("ui.common.save"));
        const said = App.saidLine();
        said.textContent = state.pauseSaid;
        const input = field.querySelector("input");
        input.setAttribute("inputmode", "numeric");
        input.addEventListener("input", () => {
            state.pause = input.value;
            state.pauseSaid = said.textContent = "";
        });
        const form = h("form.admin-signup-form", {novalidate: true}, field, button);
        form.addEventListener("submit", (event) => {
            event.preventDefault();
            App.busy(button, async () => {
                const done = await App.api("PUT", "/admin/reload-pause",
                    {send: "admin.PauseTyped", body: {seconds: input.value}, as: "admin.Pause"});
                if (!done.ok && done.refused.key === "admin.sudo.required") {
                    state.phase = "expired";
                } else if (!done.ok) {
                    state.pauseSaid = App.said(done.refused);
                } else {
                    state.pause = String(done.value.seconds);
                    state.pauseSaid = "";
                    Toast.show(App.t("admin.ui.reload.saved", {seconds: state.pause}));
                }
                again();
            }, () => Toast.show(App.said({key: "server.unreachable"})));
        });
        return h("section.card.admin-pause", {"data-pause": ""},
            h("strong", App.t("admin.ui.reload.title")), h("div.caption", App.t("admin.ui.reload.text")), form, said);
    };

    /** Whether the token of the session is still the one of `state`: an answer of another session changes nothing. */
    const mine = (token) => state.token === token;

    const recount = async (dialog) => {
        dialog.close();
        const token = state.token;
        state.running = true;
        again();
        let done = null;
        try {
            done = await App.api("POST", "/admin/totals", {as: "admin.Recount"});
        } catch (error) {
            if (!(error instanceof App.Offline)) throw error;
            Toast.show(App.said({key: "server.unreachable"}));
        } finally {
            if (mine(token)) state.running = false;
        }
        if (!mine(token)) return;
        if (!done) return again();
        if (!done.ok && done.refused.key === "admin.sudo.required") {
            state.phase = "expired";
            state.report = null;
            return again();
        }
        if (!done.ok) {
            Toast.show(App.said(done.refused));
            return again();
        }
        const fixed = Number(done.value.fixed);
        Toast.show(fixed === 0 ? App.t("admin.ui.totals.told.none")
            : fixed === 1 ? App.t("admin.ui.totals.told.one") : App.t("admin.ui.totals.told.many", {n: fixed}));
        // The health brings what it found.
        await read();
    };

    const lastOf = (last) => {
        if (!last) return h("p.muted", {"data-empty": ""}, App.t("admin.ui.totals.none"));
        const line = (name, value, tone = "") => h("div.admin-line", h("span.muted", App.t(`admin.ui.totals.${name}`)), h("strong", {class: tone, "data-total": name}, value));
        return [line("last", last.when), line("ledgers", last.ledgers), line("fixed", last.fixed, last.wrong ? "attention" : ""), line("duration", last.duration),
            h(last.wrong ? "p" : "p.muted", App.t(last.wrong ? "admin.ui.totals.wrong" : "admin.ui.totals.right"))];
    };

    const maintenance = () => {
        const run = h("button.primary", {type: "button", "data-action": "recount"}, App.t(state.running ? "admin.ui.totals.running" : "admin.ui.totals.run"));
        run.disabled = state.running;
        run.addEventListener("click", () => Dialog.open({
            title: App.t("admin.ui.totals.run"),
            lines: [[App.t("admin.ui.totals.confirm.every"), "muted"], [App.t("admin.ui.totals.confirm.waits"), "muted"]],
            button: App.t("admin.ui.totals.confirm"),
            danger: false,
            width: 460,
            line: false,
            confirm: recount,
        }));
        return h("section.card", {"data-totals": ""}, h("strong", App.t("admin.ui.totals.title")), h("p.caption", App.t("admin.ui.totals.text")),
            h("div.row", run), h("div.admin-totals", {"aria-live": "polite"}, state.report ? lastOf(state.report.totals) : null));
    };

    const tabs = () => {
        const names = [App.t("admin.ui.tab.health"), App.t("admin.ui.tab.maintenance")];
        const choose = (chosen) => {
            state.tab = chosen;
            again();
            drawn?.querySelector(`[data-tab="${chosen}"]`)?.focus();
        };
        return h("div.tabs", {role: "tablist"}, names.map((name, index) => {
            const tab = h("button", {type: "button", role: "tab", "data-tab": index, "aria-selected": String(index === state.tab)}, name);
            tab.addEventListener("click", () => choose(index));
            tab.addEventListener("keydown", (event) => {
                const step = {ArrowLeft: -1, ArrowRight: 1}[event.key];
                if (!step || event.altKey || !names[index + step]) return;
                event.preventDefault();
                choose(index + step);
            });
            return tab;
        }));
    };

    /** In the mode: the warning and the tab chosen. */
    const health = () => {
        if (state.tab === 1) return h("div.admin", banner(), tabs(), maintenance());
        const report = state.report;
        return h("div.admin", banner(), tabs(), tools(), signupCard(), pauseCard(),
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
        if (state.token !== token) Object.assign(state, {token, phase: "unknown", report: null, failed: "", level: "all", asked: "", code: null, codeSaid: "", tab: 0, running: false});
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
