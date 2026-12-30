/*
 * Configuração, after the prototype, in two tabs: Geral and Sobre (about.js). Geral has Avisos, with how long a notice shows (1 to 60 seconds), where on the window and how
 * many at once; and Exibição, with how fast the wheel scrolls and the fonts of the side bar and of the screens. They are of
 * this device, as on the desktop: the server checks them by the rule of the desktop and gives them back as kept
 * (POST /settings), and this browser keeps them; the screen only draws and sends what is typed.
 */
(() => {
    "use strict";
    const h = App.h;
    const places = [App.t("settings.ui.place.1"), App.t("settings.ui.place.2"), App.t("settings.ui.place.3"), App.t("settings.ui.place.4"), App.t("settings.ui.place.5"), App.t("settings.ui.place.6")];

    /** A group of buttons, one pressed: {label, value} each. */
    const choices = (name, caption, options, chosen) => {
        let value = chosen;
        const buttons = options.map((option) => {
            const button = h("button", {type: "button", "data-choice": option.value, "aria-pressed": String(option.value === value)}, option.label);
            button.addEventListener("click", () => {
                value = option.value;
                buttons.forEach((one, index) => one.setAttribute("aria-pressed", String(options[index].value === value)));
                button.dispatchEvent(new Event("change", {bubbles: true}));
            });
            return button;
        });
        const group = h("div.choices", {role: "group", "aria-label": caption}, buttons);
        const root = h("div.labeled", {"data-field": name}, h("span.tag", caption), group);
        Object.defineProperty(root, "value", {get: () => value});
        return root;
    };

    /** A whole number typed: the setting `setting`, in the field `name`. */
    const number = (name, setting, caption) => {
        const root = App.labeled({name, caption, value: String(Toast.setting(setting))});
        root.querySelector("input").setAttribute("inputmode", "numeric");
        root.querySelector(".caption").className = "tag";
        return root;
    };

    /** The line of what was refused, and Salvar: `typed` gives the settings to keep, as [name, value]. */
    const saving = (typed) => {
        const said = App.saidLine();
        const save = h("button.primary", {type: "button", "data-action": "save"}, App.t("ui.common.save"));
        save.addEventListener("click", () => App.busy(save, async () => {
            const settings = typed().map(([name, value]) => ({name, value}));
            const done = await App.api("POST", "/settings", {send: "access.Settings", body: {settings}, as: "access.Settings"});
            if (!done.ok) {
                said.textContent = App.said(done.refused);
                return;
            }
            said.textContent = "";
            done.value.settings.forEach((setting) => localStorage.setItem(`dracma.settings.${setting.name}`, setting.value));
            Display.apply();
            Toast.show(App.t("settings.ui.saved"));
        }, () => {
            said.textContent = App.said({key: "server.unreachable"});
        }));
        return [said, h("div.row.end", save)];
    };

    /** Enter in a field of `section` is its Salvar. */
    const entered = (section) => {
        App.unsaid(section);
        section.addEventListener("keydown", (event) => {
            if (event.key === "Enter" && event.target.tagName === "INPUT") section.querySelector("[data-action=save]").click();
        });
        return section;
    };

    const notices = () => {
        const seconds = number("seconds", "DURATION_TOAST", App.t("settings.ui.seconds"));
        const place = choices("position", App.t("settings.ui.place"), places.map((label, index) => ({label, value: index + 1})), Toast.setting("TOAST_POSITION"));
        const limit = choices("limit", App.t("settings.ui.limit"), [1, 2, 3, 4, 5].map((n) => ({label: String(n), value: n})), Toast.setting("TOAST_LIMIT"));
        return entered(h("section.card.settings", {"aria-labelledby": "avisos"},
            h("h2.heading#avisos", App.t("settings.ui.title")), h("p.muted", App.t("settings.ui.text")),
            seconds, place, limit, ...saving(() => [["DURATION_TOAST", seconds.querySelector("input").value],
                ["TOAST_POSITION", String(place.value)], ["TOAST_LIMIT", String(limit.value)]])));
    };

    const display = () => {
        const fields = [["SCROLL_FACTOR", App.t("settings.ui.scroll")], ["FONT_SIDE", App.t("settings.ui.font.side")],
            ["FONT_SCREENS", App.t("settings.ui.font.screens")]].map(([name, caption]) => number(name, name, caption));
        return entered(h("section.card.settings", {"aria-labelledby": "exibicao", "data-display": ""},
            h("h2.heading#exibicao", App.t("settings.ui.display.title")), h("p.muted", App.t("settings.ui.display.text")),
            h("div.fields", fields), ...saving(() => fields.map((field) => field.querySelector("input")).map((input) => [input.name, input.value]))));
    };

    /** The tab shown: the screen opens on the first. */
    let shown = 0;

    /** Both tabs stay drawn, so what was typed and not saved stays; only the chosen one shows. */
    const draw = (body) => {
        const panels = [[notices(), display()], [About.card()]].map((cards, index) => h("div.tab-page", {role: "tabpanel", hidden: index !== shown}, cards));
        const names = [App.t("settings.ui.tab.general"), App.t("settings.ui.tab.about")];
        const tabs = names.map((name, index) => h("button", {type: "button", role: "tab", "data-tab": index, "aria-selected": String(index === shown)}, name));
        const choose = (chosen) => {
            shown = chosen;
            tabs.forEach((tab, index) => tab.setAttribute("aria-selected", String(index === shown)));
            panels.forEach((panel, index) => panel.hidden = index !== shown);
        };
        tabs.forEach((tab, index) => {
            tab.addEventListener("click", () => choose(index));
            tab.addEventListener("keydown", (event) => {
                const step = {ArrowLeft: -1, ArrowRight: 1}[event.key];
                if (!step || event.altKey || !tabs[index + step]) return;
                event.preventDefault();
                choose(index + step);
                tabs[index + step].focus();
            });
        });
        App.fill(body, h("div.tabs", {role: "tablist"}, tabs), panels);
    };

    Shell.body("settings", {draw, entered: () => shown = 0});
})();
