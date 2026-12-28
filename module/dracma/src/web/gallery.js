/*
 * Componentes, as on the desktop: the pieces the screens are made of, to see them together in each scheme. Nothing here
 * goes to the server.
 */
(() => {
    "use strict";
    const h = App.h;

    const section = (title, ...children) => h("section.card", {"data-gallery": title}, h("h2.heading", title), ...children);

    /** The tab shown. */
    let page = "fields";

    const draw = (body) => {
        const notice = h("button", {type: "button", "data-action": "toast"}, App.t("gallery.toast.show"));
        notice.addEventListener("click", () => Toast.show(App.t("gallery.toast.text")));
        const dialog = h("button", {type: "button", "data-action": "dialog"}, App.t("gallery.dialog.open"));
        dialog.addEventListener("click", () => Dialog.open({title: App.t("gallery.dialog.title"), lines: [[App.t("gallery.dialog.text")]],
            button: App.t("ui.common.close"), danger: false, confirm: (opened) => opened.close()}));
        const combo = Combo.create({name: "sample", placeholder: App.t("widgets.dropdown.filter"),
            options: ["food", "housing", "transport", "health", "education"].map((name) => App.t(`shell.sample.${name}`))
                .map((label) => ({value: label, label}))});
        const fields = [
            section(App.t("gallery.buttons"), h("div.row", h("button.primary", {type: "button"}, App.t("gallery.button.primary")), h("button", {type: "button"}, App.t("gallery.button.plain")),
                h("button.danger", {type: "button"}, App.t("ui.common.delete")), h("button.dense", {type: "button"}, App.t("gallery.button.dense")), h("button.link", {type: "button"}, App.t("gallery.button.link")))),
            section(App.t("gallery.tab.fields"), h("div.form-grid", App.labeled({name: "text", caption: App.t("gallery.text"), value: App.t("gallery.text.sample")}),
                h("div.labeled", {"data-field": "sample"}, h("span.caption", App.t("gallery.combo")), combo))),
            section(App.t("gallery.badges"), h("div.row", h("span.badge", App.t("gallery.badge.match")), h("span.badge.warning", App.t("gallery.badge.closed")), h("span.badge.quiet", "PDF"))),
            section(App.t("gallery.values"), h("div.row", Money.element(123456), Money.element(-98765), Money.element(4200, {signed: true}),
                h("span", Money.hundredths(4950)))),
            section(App.t("gallery.notices"), h("div.row", notice, dialog))];
        const pages = {fields: () => fields, list, table, finances};
        const tabs = h("div.row", {role: "tablist"}, Object.keys(pages).map((name) => {
            const tab = h(name === page ? "button.primary" : "button", {type: "button", role: "tab", "aria-selected": String(name === page), "data-tab": name},
                App.t(`gallery.tab.${name}`));
            tab.addEventListener("click", () => {
                page = name;
                Shell.refresh();
            });
            return tab;
        }));
        App.fill(body, h("div.gallery", tabs, pages[page]()));
    };

    /** The list: a thousand items that scroll. */
    const list = () => h("div.sample-scroll", {"data-gallery": "list"}, Array.from({length: 1000}, (_, index) => h("div", App.t("gallery.item", {number: index + 1}))));

    /** The table: a thousand made-up entries; a click chooses one. */
    const table = () => {
        const rows = h("tbody", Array.from({length: 1000}, (_, index) => {
            const row = h("tr", h("td", `${String(index % 28 + 1).padStart(2, "0")}/12/2026`), h("td", App.t("gallery.entry")),
                h("td.amount", Money.element(index * 7919 % 20000 - 10000, {signed: true})));
            row.addEventListener("click", () => {
                rows.querySelector(".chosen")?.classList.remove("chosen");
                row.classList.add("chosen");
            });
            return row;
        }));
        return h("div.sample-scroll", {"data-gallery": "table"}, h("table.grid", h("thead", h("tr",
            ["date", "description", "value"].map((column) => h("th", {scope: "col"}, App.t(`widgets.column.${column}`))))), rows));
    };

    /** A bar of `part` of `whole`, with its name before it. */
    const measured = (name, part, whole) => {
        const fill = h("span.fill");
        fill.style.width = `${Math.min(100, Math.round(part * 100 / whole))}%`;
        return h("div.row", h("span.sample-name", name), h("span.track.grow", fill), Money.element(part), h("span.muted", "/"), Money.element(whole));
    };

    /** The money pieces, with made-up numbers: an amount, a date, budgets and the flow of six months. */
    const finances = () => {
        const months = Array.from({length: 6}, (_, index) => App.t(`widgets.month.short.${index + 7}`));
        const balance = [120000, -45000, 80000, 210000, -15000, 95000];
        const income = [850000, 850000, 910000, 850000, 870000, 1240000];
        const spending = [730000, 895000, 830000, 640000, 885000, 1145000];
        return section(App.t("gallery.tab.finances"),
            h("div.form-grid", App.labeled({name: "amount", caption: App.t("entry.ui.value"), value: Money.format(-12345)}),
                App.labeled({name: "date", caption: App.t("entry.ui.date"), type: "date", value: "2026-12-15"})),
            measured(App.t("entry.ui.demo.food"), 61000, 120000), measured(App.t("entry.ui.demo.transport"), 41500, 50000),
            measured(App.t("entry.ui.demo.leisure"), 38000, 30000),
            h("table.grid", h("thead", h("tr", h("th", {scope: "col"}, ""), months.map((month) => h("th.amount", {scope: "col"}, month)))),
                h("tbody", [["entry.ui.demo.income", income], ["entry.ui.demo.expense", spending], [null, balance]].map(([key, values]) =>
                    h("tr", h("th", {scope: "row"}, key ? App.t(key) : App.t("widgets.column.total")), values.map((cents) => h("td.amount", Money.element(cents))))))));
    };

    Shell.body("gallery", {draw});
})();
