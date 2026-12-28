/*
 * Configuração, after the prototype: Avisos, with how long a notice shows (1 to 60 seconds), where on the window and how
 * many at once. They are of this device, as on the desktop: the server checks them by the rule of the desktop and gives
 * them back as kept (POST /settings), and this browser keeps them; the screen only draws and sends what is typed.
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
            });
            return button;
        });
        const group = h("div.choices", {role: "group", "aria-label": caption}, buttons);
        const root = h("div.labeled", {"data-field": name}, h("span.caption", caption), group);
        Object.defineProperty(root, "value", {get: () => value});
        return root;
    };

    const draw = (body) => {
        const seconds = App.labeled({name: "seconds", caption: App.t("settings.ui.seconds"), value: String(Toast.setting("DURATION_TOAST"))});
        seconds.querySelector("input").setAttribute("inputmode", "numeric");
        const place = choices("position", App.t("settings.ui.place"), places.map((label, index) => ({label, value: index + 1})), Toast.setting("TOAST_POSITION"));
        const limit = choices("limit", App.t("settings.ui.limit"), [1, 2, 3, 4, 5].map((n) => ({label: String(n), value: n})), Toast.setting("TOAST_LIMIT"));
        const said = App.saidLine();
        const save = h("button.primary", {type: "button", "data-action": "save"}, App.t("ui.common.save"));
        save.addEventListener("click", () => App.busy(save, async () => {
            const settings = [["DURATION_TOAST", seconds.querySelector("input").value], ["TOAST_POSITION", String(place.value)],
                ["TOAST_LIMIT", String(limit.value)]].map(([name, value]) => ({name, value}));
            const done = await App.api("POST", "/settings", {send: "access.Settings", body: {settings}, as: "access.Settings"});
            if (!done.ok) {
                said.textContent = App.said(done.refused);
                return;
            }
            said.textContent = "";
            done.value.settings.forEach((setting) => localStorage.setItem(`dracma.settings.${setting.name}`, setting.value));
            Toast.show(App.t("settings.ui.saved"));
        }, () => {
            said.textContent = App.said({key: "server.unreachable"});
        }));
        seconds.querySelector("input").addEventListener("keydown", (event) => {
            if (event.key === "Enter") save.click();
        });
        App.fill(body, h("section.card.settings", {"aria-labelledby": "avisos"},
            h("div", h("h2.heading#avisos", App.t("settings.ui.title")), h("p.muted", App.t("settings.ui.text"))),
            seconds, place, limit, said, h("div.row", save)));
    };

    Shell.body("settings", {draw});
})();
