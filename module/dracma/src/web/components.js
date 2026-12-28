/*
 * What every screen shares, by the rules of the owner (AGENTS.md, "Interface: protótipo e condutores"):
 * - Toast: every action done shows a notice, at the position, for the time and as many at once as Configuração says
 *   (kept on this device, as the desktop keeps them: DURATION_TOAST 1 to 60 s, TOAST_POSITION 1 to 6, TOAST_LIMIT 1 to 5).
 * - Display: the font of the side bar and that of the screens (FONT_SIDE and FONT_SCREENS, 10 to 24 px), which Control and
 *   the wheel change at once, and how fast the wheel scrolls (SCROLL_FACTOR, 1 to 10); kept on this device too.
 * - Money: every amount and every percentage with 2 places (1.234,56, R$ 1.234,56 and 49,50%), and an amount typed.
 * - Days: the days and months the server sends (days since 1970-01-01), as the screens write them.
 * - Combo: every list of choice filters while something is typed.
 * - Dialog: a window over the screen; Cancelar, Escape (which closes first the list open in it) or a click outside closes it.
 */
const Toast = (() => {
    "use strict";
    const settings = {
        DURATION_TOAST: {fallback: 3, range: [1, 60]},
        TOAST_POSITION: {fallback: 6, range: [1, 6]},
        TOAST_LIMIT: {fallback: 3, range: [1, 5]},
        SCROLL_FACTOR: {fallback: 1, range: [1, 10]},
        FONT_SIDE: {fallback: 14, range: [10, 24]},
        FONT_SCREENS: {fallback: 14, range: [10, 24]},
    };

    /** The setting in use: what this device keeps, or the default when it keeps nothing valid. */
    const setting = (name) => {
        const {fallback, range} = settings[name];
        const stored = localStorage.getItem(`dracma.settings.${name}`);
        const number = /^\s*\+?\d+\s*$/.test(stored ?? "") ? Number(stored) : NaN;
        return number >= range[0] && number <= range[1] ? number : fallback;
    };

    /** The stack of notices, where Configuração puts it. */
    const stack = () => {
        let found = document.querySelector(".toasts");
        if (!found) {
            found = App.h("div.toasts", {"aria-live": "polite"});
            document.body.append(found);
        }
        found.className = `toasts pos-${setting("TOAST_POSITION")}`;
        return found;
    };

    /** Shows `text` as a notice: the oldest go beyond the limit; each goes after its time, or when closed. */
    const show = (text) => {
        const box = stack();
        const toast = App.h("div.toast", {role: "status"}, App.h("span.text", text),
            App.h("button.close", {type: "button", "aria-label": App.t("ui.common.close"), on: {click: () => toast.remove()}}, "×"));
        box.append(toast);
        while (box.children.length > setting("TOAST_LIMIT")) box.firstElementChild.remove();
        setTimeout(() => toast.remove(), setting("DURATION_TOAST") * 1000);
    };

    /** The setting `by` away from the one in use, up to the end of its range, kept on this device. */
    const step = (name, by) => {
        const [least, most] = settings[name].range;
        const value = Math.min(Math.max(setting(name) + by, least), most);
        localStorage.setItem(`dracma.settings.${name}`, String(value));
        return value;
    };

    return Object.freeze({show, setting, step});
})();

const Display = (() => {
    "use strict";
    /** The body text of app.css, in px: at this size nothing is zoomed. */
    const body = 14;
    /** The pixels of a line, where the browser tells the wheel in lines. */
    const line = 40;
    /** The pixels a touchpad moves for each step of the font; a wheel's notch is a step by itself. */
    const swipe = 50;
    let swiped = 0;

    /** The page takes the fonts kept. */
    const apply = () => {
        const root = document.documentElement.style;
        root.setProperty("--side-zoom", String(Toast.setting("FONT_SIDE") / body));
        root.setProperty("--screens-zoom", String(Toast.setting("FONT_SCREENS") / body));
    };

    /** The steps the wheel makes the font grow: up is larger. */
    const steps = (event) => {
        if (event.deltaMode !== 0 || Math.abs(event.deltaY) >= swipe) return -Math.sign(event.deltaY);
        swiped -= event.deltaY;
        const whole = Math.trunc(swiped / swipe);
        swiped -= whole * swipe;
        return whole;
    };

    /** Control and the wheel: the font of what is under the pointer, in place of the zoom of the browser. */
    const resize = (event) => {
        event.preventDefault();
        const by = steps(event);
        if (by === 0) return;
        const name = event.target.closest(".side") ? "FONT_SIDE" : "FONT_SCREENS";
        const value = Toast.step(name, by);
        apply();
        const field = document.querySelector(`.settings input[name=${name}]`);
        if (field) field.value = String(value);
    };

    const scrolls = (style) => style === "auto" || style === "scroll";
    /** Whether `element` still goes `by` pixels that way, of `size` in all, `seen` in sight and `at` gone. */
    const goes = (by, at, seen, size) => by < 0 ? at > 0 : by > 0 && at + seen < size - 1;

    /** What the wheel over `target` scrolls: the nearest part that still goes that way, or the page. */
    const scrolled = (target, x, y) => {
        for (let at = target; at && at !== document.body; at = at.parentElement) {
            const style = getComputedStyle(at);
            if (scrolls(style.overflowY) && goes(y, at.scrollTop, at.clientHeight, at.scrollHeight)) return at;
            if (scrolls(style.overflowX) && goes(x, at.scrollLeft, at.clientWidth, at.scrollWidth)) return at;
        }
        return document.scrollingElement;
    };

    document.addEventListener("wheel", (event) => {
        if (event.ctrlKey) return resize(event);
        const factor = Toast.setting("SCROLL_FACTOR");
        // As the browser does it.
        if (factor === 1 || event.defaultPrevented) return;
        event.preventDefault();
        const unit = factor * (event.deltaMode === 0 ? 1 : event.deltaMode === 1 ? line : window.innerHeight);
        // Shift turns the wheel sideways, where the browser did not already.
        const sideways = event.shiftKey && event.deltaX === 0;
        const x = (sideways ? event.deltaY : event.deltaX) * unit;
        const y = sideways ? 0 : event.deltaY * unit;
        scrolled(event.target, x, y).scrollBy(x, y);
    }, {passive: false});

    apply();
    return Object.freeze({apply});
})();

const Money = (() => {
    "use strict";
    const places = new Intl.NumberFormat("pt-BR", {minimumFractionDigits: 2, maximumFractionDigits: 2});

    /** Cents (a Number or a BigInt) as 1.234,56, with its sign. */
    const format = (cents) => {
        const value = BigInt(cents);
        const negative = value < 0n;
        const whole = (negative ? -value : value) / 100n;
        const rest = ((negative ? -value : value) % 100n).toString().padStart(2, "0");
        const grouped = whole.toString().replace(/\B(?=(\d{3})+(?!\d))/g, ".");
        return `${negative ? "-" : ""}${grouped},${rest}`;
    };

    /** A ratio (0.495) as 49,50%. */
    const percent = (ratio) => `${places.format(Number(ratio) * 100)}%`;

    /** Hundredths of a percent (4950) as 49,50%, with no rounding of its own. */
    const hundredths = (value) => `${format(value)}%`;

    /** Cents as R$ 1.234,56: with − when negative, and + when `signed` and positive. */
    const real = (cents, {signed = false} = {}) => {
        const value = BigInt(cents);
        const sign = value < 0n ? "−" : (signed && value > 0n ? "+" : "");
        return `${sign}${App.t("format.currency.symbol")} ${format(value < 0n ? -value : value)}`;
    };

    /** An amount as the screens show it: in red when negative, in green with its + when `signed` and positive. */
    const element = (cents, {signed = false} = {}) => {
        const value = BigInt(cents);
        if (value < 0n) return App.h("data.money.neg", {value: value.toString()}, format(value));
        if (signed && value > 0n) return App.h("data.money.pos", {value: value.toString()}, `+${format(value)}`);
        return App.h("data.money", {value: value.toString()}, format(value));
    };

    /** The most that goes on the wire (an int64): more goes as it, for the server to refuse, and never wraps around. */
    const most = 2n ** 63n - 1n;

    /**
     * What is typed ("1.234,56", "R$ -1234,5", "1234.56") as cents; null when it is no amount. As on the desktop, a dot
     * alone followed by one or two digits starts the cents; any other divides the thousands.
     */
    const parse = (text) => {
        const plain = String(text).replace(/R\$|\s/g, "");
        const found = /^(-?)(\d{1,3}(?:\.\d{3})+|\d+)(?:,(\d{1,2}))?$/.exec(plain) ?? /^(-?)(\d+)\.(\d{1,2})$/.exec(plain);
        if (!found) return null;
        const cents = BigInt(found[2].replaceAll(".", "")) * 100n + BigInt((found[3] ?? "0").padEnd(2, "0"));
        const kept = cents > most ? most : cents;
        return found[1] ? -kept : kept;
    };

    return Object.freeze({format, percent, hundredths, real, element, parse});
})();

const Days = (() => {
    "use strict";
    const short = (month) => App.t(`widgets.month.short.${month}`).toLowerCase();
    const two = (number) => String(number).padStart(2, "0");
    const of = (serial) => new Date(Number(serial) * 86_400_000);

    /** The day as 19/12/2026. */
    const day = (serial) => {
        const date = of(serial);
        return `${two(date.getUTCDate())}/${two(date.getUTCMonth() + 1)}/${date.getUTCFullYear()}`;
    };

    /** The day as 17 dez. */
    const dayMonth = (serial) => {
        const date = of(serial);
        return `${date.getUTCDate()} ${short(date.getUTCMonth() + 1)}`;
    };

    /** A month {year, month} as dez/26, or as ago/2027 when `full`. */
    const month = ({year, month}, {full = false} = {}) => `${short(month)}/${full ? year : String(year).slice(-2)}`;

    /** The name of a month, 1 to 12. */
    const name = (month) => App.t(`format.month.${month}`);

    /** 19/12/2026 as days since 1970-01-01; null when it is no day. */
    const parse = (text) => {
        const found = /^\s*(\d{1,2})\/(\d{1,2})\/(\d{4})\s*$/.exec(text);
        if (!found) return null;
        const [day, month, year] = [Number(found[1]), Number(found[2]), Number(found[3])];
        const time = Date.UTC(year, month - 1, day);
        const back = new Date(time);
        if (back.getUTCDate() !== day || back.getUTCMonth() !== month - 1) return null;
        return Math.round(time / 86_400_000);
    };

    /** Today, as days since 1970-01-01 of this device's day. */
    const today = () => {
        const now = new Date();
        return Math.round(Date.UTC(now.getFullYear(), now.getMonth(), now.getDate()) / 86_400_000);
    };

    return Object.freeze({day, dayMonth, month, name, parse, today});
})();

const Combo = (() => {
    "use strict";

    /** A text with no accents and in lower case, to compare what is typed. */
    const plain = (text) => text.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase();

    /**
     * A list of choice: {name, options: [{value, label}], chosen, placeholder, none, onPick}. Typing filters the options
     * that have what was typed; arrows move, Enter picks, Escape closes. The element has `value` of what is picked.
     */
    const create = ({name, options, chosen = null, placeholder = App.t("web.common.combo.placeholder"), none = App.t("web.common.combo.none"), onPick}) => {
        const h = App.h;
        const input = h("input", {name, placeholder, autocomplete: "off", role: "combobox", "aria-expanded": "false", spellcheck: "false"});
        const list = h("div.options.hidden", {role: "listbox"});
        const root = h("div.combo", {"data-combo": name}, input, list);
        let picked = options.find((option) => option.value === chosen) ?? null;
        let shown = [];
        let active = 0;

        const show = (open) => {
            list.classList.toggle("hidden", !open);
            input.setAttribute("aria-expanded", String(open));
        };

        const fill = () => {
            const typed = plain(input.value.trim());
            const all = picked && input.value === picked.label;
            shown = options.filter((option) => all || plain(option.label).includes(typed));
            active = Math.min(active, Math.max(shown.length - 1, 0));
            list.replaceChildren(...(shown.length === 0 ? [h("div.none", none)] : shown.map((option, index) =>
                h("div.option", {role: "option", class: index === active ? "active" : "", "data-value": option.value,
                    on: {mousedown: (event) => event.preventDefault(), click: () => pick(option)}}, option.label))));
        };

        const pick = (option) => {
            picked = option;
            input.value = option.label;
            show(false);
            onPick?.(option.value);
        };

        input.addEventListener("focus", () => {
            active = 0;
            fill();
            show(true);
        });
        input.addEventListener("input", () => {
            active = 0;
            fill();
            show(true);
        });
        input.addEventListener("blur", () => {
            show(false);
            input.value = picked ? picked.label : "";
        });
        input.addEventListener("keydown", (event) => {
            if (event.key === "ArrowDown" || event.key === "ArrowUp") {
                event.preventDefault();
                active = Math.max(0, Math.min(shown.length - 1, active + (event.key === "ArrowDown" ? 1 : -1)));
                fill();
                show(true);
            } else if (event.key === "Enter") {
                if (!list.classList.contains("hidden") && shown[active]) {
                    event.preventDefault();
                    pick(shown[active]);
                }
            } else if (event.key === "Escape" && !list.classList.contains("hidden")) {
                // The list alone: the dialog it is in takes the next one.
                event.stopPropagation();
                show(false);
            }
        });
        if (picked) input.value = picked.label;
        Object.defineProperty(root, "value", {get: () => picked?.value ?? null});
        root.reset = (value) => {
            picked = options.find((option) => option.value === value) ?? null;
            input.value = picked ? picked.label : "";
        };
        return root;
    };

    return Object.freeze({create, plain});
})();

const Dialog = (() => {
    "use strict";

    /** The dialogs open: another screen closes them. */
    const opened = new Set();
    App.on("screen", () => opened.forEach((dialog) => dialog.close()));

    /**
     * Opens a dialog: {title, lines, field, button, danger, confirm}. `confirm(dialog)` runs on the button (and on Enter in
     * the field); it shows a refusal with dialog.said(text) and closes it with dialog.close(). The button is red unless
     * `danger` is false. Closed while it sends, the dialog has no line to say it in: the refusal is a notice.
     */
    const open = ({title, lines = [], field = null, button, danger = true, confirm}) => {
        const h = App.h;
        const said = App.saidLine();
        const action = h(danger ? "button.danger" : "button.primary", {type: "button", "data-action": "confirm"}, button);
        const cancel = h("button", {type: "button", "data-action": "cancel"}, App.t("ui.common.cancel"));
        const box = h("div.dialog", {role: "dialog", "aria-modal": "true"}, h("h2.heading", title),
            lines.map((line) => line instanceof Node ? line : h(line[1] === "muted" ? "p.muted" : "p", line[0])), field, said, h("div.row.end", cancel, action));
        const scrim = h("div.scrim", box);
        const dialog = {
            close: () => {
                opened.delete(dialog);
                scrim.remove();
                document.removeEventListener("keydown", escape);
            },
            said: (text) => {
                if (opened.has(dialog)) said.textContent = text;
                else Toast.show(text);
            },
            root: box,
        };
        const escape = (event) => {
            if (event.key === "Escape") dialog.close();
            if (event.key === "Tab") keep(event);
        };
        /** Tab stays inside the dialog. */
        const keep = (event) => {
            const parts = [...box.querySelectorAll("input, button, select, textarea, a[href]")].filter((one) => !one.disabled && one.offsetParent !== null);
            if (parts.length === 0) return;
            const at = parts.indexOf(document.activeElement);
            const next = event.shiftKey ? (at <= 0 ? parts.length - 1 : at - 1) : (at < 0 || at === parts.length - 1 ? 0 : at + 1);
            parts[next].focus();
            event.preventDefault();
        };
        const run = () => App.busy(action, () => confirm(dialog), () => dialog.said(App.said({key: "server.unreachable"})));
        scrim.addEventListener("mousedown", (event) => {
            if (event.target === scrim) dialog.close();
        });
        cancel.addEventListener("click", dialog.close);
        action.addEventListener("click", run);
        field?.querySelectorAll("input:not([role=combobox])").forEach((input) => input.addEventListener("keydown", (event) => {
            if (event.key === "Enter") run();
        }));
        document.addEventListener("keydown", escape);
        opened.add(dialog);
        document.body.append(scrim);
        (field?.querySelector("input") ?? action).focus();
        return dialog;
    };

    return Object.freeze({open});
})();

const Screens = (() => {
    "use strict";

    /**
     * Fills `body` with what the server computes: `ask()` is the call, `show(done)` draws its answer. While it comes, the
     * body says so; the server out of reach is said in it.
     */
    const load = async (body, ask, show) => {
        if (body.childElementCount === 0) App.fill(body, App.h("p.muted.loading", App.t("widgets.loading")));
        let done;
        try {
            done = await ask();
        } catch (error) {
            if (error instanceof App.Offline) return App.fill(body, App.h("p.said", App.said({key: "server.unreachable"})));
            if (error instanceof App.Expired) return;
            throw error;
        }
        show(done);
    };

    /** The trash can of Excluir, as the prototype draws it. */
    const trash = '<svg aria-hidden="true" width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" ' +
        'stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M4 7h16M10 11v6M14 11v6M6 7l1 13h10l1-13M9 7V4h6v3"/></svg>';

    /** The pencil of Editar, drawn as the trash can. */
    const pencil = '<svg aria-hidden="true" width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" ' +
        'stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M4 20h4L19 9l-4-4L4 16v4zM13 7l4 4"/></svg>';

    /**
     * A field of a CSV: quoted when it has what divides fields or lines. A spreadsheet runs a text that starts as a formula;
     * an apostrophe makes it a text again. An amount ("-1.234,56") is no formula.
     */
    const field = (value) => {
        const text = String(value);
        const safe = /^[=+\-@\t\r]/.test(text) && !/^-[\d.]+,\d\d$/.test(text) ? `'${text}` : text;
        return /[";\r\n]/.test(safe) ? `"${safe.replaceAll('"', '""')}"` : safe;
    };

    const csv = (rows) => rows.map((row) => row.map(field).join(";")).join("\n");

    /** Saves `rows` as the file `name`, a CSV (UTF-8, with the mark that spreadsheets read as such). */
    const save = (name, rows) => {
        const link = App.h("a", {href: URL.createObjectURL(new Blob(["\ufeff", csv(rows)], {type: "text/csv;charset=utf-8"})), download: name});
        document.body.append(link);
        link.click();
        link.remove();
        setTimeout(() => URL.revokeObjectURL(link.href), 1000);
    };

    return Object.freeze({load, trash, pencil, csv, save});
})();
