/*
 * Componentes, as on the desktop: the pieces the screens are made of, to see them together in each scheme. Nothing here
 * goes to the server.
 */
(() => {
    "use strict";
    const h = App.h;

    const section = (title, ...children) => h("section.card", {"data-gallery": title}, h("h2.heading", title), ...children);

    const draw = (body) => {
        const notice = h("button", {type: "button", "data-action": "toast"}, "Mostrar aviso");
        notice.addEventListener("click", () => Toast.show("Aviso de exemplo"));
        const dialog = h("button", {type: "button", "data-action": "dialog"}, "Abrir diálogo");
        dialog.addEventListener("click", () => Dialog.open({title: "Diálogo de exemplo", lines: [["Cancelar, Escape ou um clique fora fecha."]],
            button: "Fechar", danger: false, confirm: (opened) => opened.close()}));
        const combo = Combo.create({name: "sample", placeholder: "Digite para filtrar",
            options: ["Alimentação", "Moradia", "Transporte", "Saúde", "Educação"].map((label) => ({value: label, label}))});
        App.fill(body, h("div.gallery",
            section("Botões", h("div.row", h("button.primary", {type: "button"}, "Primário"), h("button", {type: "button"}, "Comum"),
                h("button.danger", {type: "button"}, "Excluir"), h("button.dense", {type: "button"}, "Compacto"), h("button.link", {type: "button"}, "Link"))),
            section("Campos", h("div.form-grid", App.labeled({name: "text", caption: "Texto", value: "Mercado"}),
                h("div.labeled", {"data-field": "sample"}, h("span.caption", "Lista com filtro"), combo))),
            section("Selos", h("div.row", h("span.badge", "Total confere"), h("span.badge.warning", "Mês fechado"), h("span.badge.quiet", "PDF"))),
            section("Valores", h("div.row", Money.element(123456), Money.element(-98765), Money.element(4200, {signed: true}),
                h("span", Money.hundredths(4950)))),
            section("Avisos e diálogos", h("div.row", notice, dialog))));
    };

    Shell.body("gallery", {draw});
})();
