/*
 * Componentes, as on the desktop: the pieces the screens are made of, to see them together in each scheme. Nothing here
 * goes to the server.
 */
(() => {
    "use strict";
    const h = App.h;

    const section = (title, ...children) => h("section.card", {"data-gallery": title}, h("h2.heading", title), ...children);

    const draw = (body) => {
        const notice = h("button", {type: "button", "data-action": "toast"}, App.t("gallery.toast.show"));
        notice.addEventListener("click", () => Toast.show(App.t("gallery.toast.text")));
        const dialog = h("button", {type: "button", "data-action": "dialog"}, App.t("gallery.dialog.open"));
        dialog.addEventListener("click", () => Dialog.open({title: App.t("gallery.dialog.title"), lines: [[App.t("gallery.dialog.text")]],
            button: App.t("ui.common.close"), danger: false, confirm: (opened) => opened.close()}));
        const combo = Combo.create({name: "sample", placeholder: App.t("widgets.dropdown.filter"),
            options: ["food", "housing", "transport", "health", "education"].map((name) => App.t(`shell.sample.${name}`))
                .map((label) => ({value: label, label}))});
        App.fill(body, h("div.gallery",
            section(App.t("gallery.buttons"), h("div.row", h("button.primary", {type: "button"}, App.t("gallery.button.primary")), h("button", {type: "button"}, App.t("gallery.button.plain")),
                h("button.danger", {type: "button"}, App.t("ui.common.delete")), h("button.dense", {type: "button"}, App.t("gallery.button.dense")), h("button.link", {type: "button"}, App.t("gallery.button.link")))),
            section(App.t("gallery.tab.fields"), h("div.form-grid", App.labeled({name: "text", caption: App.t("gallery.text"), value: App.t("gallery.text.sample")}),
                h("div.labeled", {"data-field": "sample"}, h("span.caption", App.t("gallery.combo")), combo))),
            section(App.t("gallery.badges"), h("div.row", h("span.badge", App.t("gallery.badge.match")), h("span.badge.warning", App.t("gallery.badge.closed")), h("span.badge.quiet", "PDF"))),
            section(App.t("gallery.values"), h("div.row", Money.element(123456), Money.element(-98765), Money.element(4200, {signed: true}),
                h("span", Money.hundredths(4950)))),
            section(App.t("gallery.notices"), h("div.row", notice, dialog))));
    };

    Shell.body("gallery", {draw});
})();
