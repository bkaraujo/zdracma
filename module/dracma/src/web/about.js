/*
 * Sobre, a tab of Configuração (settings.js), as on the desktop: what the program is, where its data are, its font and icons, and how values are shown.
 */
const About = (() => {
    "use strict";
    const h = App.h;
    const lines = [
        [App.t("about.program"), App.t("about.program.text")],
        [App.t("about.data"), App.t("about.data.web")],
        [App.t("about.font"), App.t("about.font.text")],
        [App.t("about.icons"), App.t("about.icons.text")],
        [App.t("about.values"), App.t("about.values.web")],
    ];

    return Object.freeze({
        card: () => h("section.card.about", lines.map(([label, text]) =>
            h("div.about-line", {"data-about": label}, h("span.tag", label), h("span", text)))),
    });
})();
