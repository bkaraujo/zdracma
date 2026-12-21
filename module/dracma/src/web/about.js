/*
 * Sobre, as on the desktop: what the program is, where its data are, its font and icons, and how values are shown.
 */
(() => {
    "use strict";
    const h = App.h;
    const lines = [
        ["Programa", "dracma: finanças pessoais, sem nuvem obrigatória."],
        ["Dados", "O livro fica no servidor do Dracma; este navegador guarda só a sessão e a configuração dos avisos."],
        ["Fonte", "Liberation Sans, licença SIL Open Font License 1.1."],
        ["Ícones", "Font Awesome Free 7.3.1 by Fonticons, Inc. (fontawesome.com), licença CC BY 4.0."],
        ["Valores", "Todo valor tem duas casas decimais; os cálculos são feitos no servidor."],
    ];

    Shell.body("about", {draw: (body) => App.fill(body, h("section.card.about", lines.map(([label, text]) =>
        h("div.about-line", {"data-about": label}, h("span.caption.strong", label), h("span", text)))))});
})();
