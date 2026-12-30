/*
 * What every screen shares, by the rules of the owner (AGENTS.md, "Interface: protótipo e condutores"):
 * - Toast: every action done shows a notice, at the position, for the time and as many at once as Configuração says
 *   (DURATION_TOAST 1 to 60 s, TOAST_POSITION 1 to 6, TOAST_LIMIT 1 to 5).
 * - Display: the font of the side bar and that of the screens (FONT_SIDE and FONT_SCREENS, 10 to 24 px), which Control and
 *   the wheel change at once, and how fast the wheel scrolls (SCROLL_FACTOR, 1 to 10).
 * - Account: the preferences above and the theme, kept with the account of the user and, for before Entrar, in this browser.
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

    /** Shows `text` as a notice: the oldest go beyond the limit; each goes after its time (the line at its foot shows how
     *  much is left), or when closed. */
    const show = (text) => {
        const box = stack();
        const toast = App.h("div.toast", {role: "status"}, App.h("span.text", text),
            App.h("button.close", {type: "button", "aria-label": App.t("ui.common.close"), on: {click: () => toast.remove()}}, Screens.icon("close", 20)));
        toast.style.setProperty("--time", `${setting("DURATION_TOAST")}s`);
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
        Account.rest(name);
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

const Account = (() => {
    "use strict";
    /** How long the font rests, after Control and the wheel, before it is sent: a turn of the wheel sends once. */
    const rested = 500;
    /** The fonts resting, and the session they were changed in. */
    const resting = new Set();
    let timer = 0;

    const keyOf = (name) => name === "THEME" ? App.scheme.key : `dracma.settings.${name}`;

    /** The preferences as the server gives them come into use, copied in this browser; the others stay as they are. */
    const take = (settings) => {
        settings.forEach(({name, value}) => localStorage.setItem(keyOf(name), value));
        Display.apply();
        App.scheme.apply();
    };

    /** Once signed in: the preferences of the user. When they cannot be read, those of this browser go on. */
    const load = async () => {
        try {
            const done = await App.api("GET", "/settings", {as: "access.Settings"});
            if (done.ok) take(done.value.settings);
        } catch (error) {
            if (!(error instanceof App.Offline)) throw error;
        }
    };

    /** Keeps the preferences `names`, as this browser has them, with the account; a notice says when they were not. */
    const keep = async (names) => {
        const settings = names.map((name) => ({name, value: localStorage.getItem(keyOf(name)) ?? ""}));
        try {
            const done = await App.api("POST", "/settings", {send: "access.Settings", body: {settings}, as: "access.Settings"});
            if (!done.ok) Toast.show(App.said(done.refused));
        } catch (error) {
            if (error instanceof App.Offline) Toast.show(App.said({key: "server.unreachable"}));
            else if (!(error instanceof App.Expired)) throw error;
        }
    };

    /** `keep` of the font `name`, once it rests; nothing without a session, nor in the one of someone else. */
    const rest = (name) => {
        const token = App.session.get()?.token;
        if (!token) return;
        resting.add(name);
        clearTimeout(timer);
        timer = setTimeout(() => {
            const names = [...resting];
            resting.clear();
            if (App.session.get()?.token === token) keep(names);
        }, rested);
    };

    return Object.freeze({take, load, keep, rest});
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

    /** A field of money, at the right, with its symbol: what is typed is read with `parse`. */
    const field = (name, cents = 0n) => {
        const input = App.h("input.money-field", {name, value: real(cents), inputmode: "decimal", autocomplete: "off"});
        input.addEventListener("focus", () => input.select());
        input.addEventListener("blur", () => {
            const typed = input.value.trim() === "" ? 0n : parse(input.value);
            if (typed !== null) input.value = real(typed);
        });
        return input;
    };

    return Object.freeze({format, percent, hundredths, real, element, parse, field});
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

    /** A month {year, month} as Dez/26. */
    const month = ({year, month}) => `${App.t(`widgets.month.short.${month}`)}/${String(year).slice(-2)}`;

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
     * that have what was typed; arrows move, Enter picks, Escape closes. The element has `value` of what is picked. With
     * `inline`, the list is always in sight under the field, which only filters it, and the option picked is marked in it.
     * With `levels`, the options are a tree in its order, each with its `depth`: what is typed keeps the groups over what
     * it finds, and one that is not `pickable` only shows where the others are.
     */
    const create = ({name, options, chosen = null, placeholder = App.t("web.common.combo.placeholder"), none = App.t("web.common.combo.none"), onPick, inline = false,
        levels = false}) => {
        const h = App.h;
        const input = h("input", {name, placeholder, autocomplete: "off", role: "combobox", "aria-expanded": "false", spellcheck: "false"});
        const list = h("div.options.hidden", {role: "listbox"});
        const root = h(`div.combo${inline ? ".inline" : ""}${levels ? ".levels" : ""}`, {"data-combo": name}, input,
            inline ? null : Screens.icon("down", 10), list);
        let picked = options.find((option) => option.value === chosen) ?? null;
        let shown = [];
        let active = 0;
        /** The field was just entered: the click that did it leaves what is in it selected, for the typing to replace. */
        let entered = false;

        const pickable = (option) => option !== undefined && option.pickable !== false;
        /** The nearest option that may be picked from `at` on, a `step` at a time; -1 when none is. */
        const next = (at, step) => {
            while (at >= 0 && at < shown.length && !pickable(shown[at])) at += step;
            return at < shown.length ? at : -1;
        };

        const show = (open) => {
            list.classList.toggle("hidden", !open && !inline);
            input.setAttribute("aria-expanded", String(open || inline));
        };

        const fill = () => {
            const typed = plain(input.value.trim());
            const all = !inline && picked && input.value === picked.label.trim();
            const has = (option) => all || plain(option.label).includes(typed);
            shown = levels ? leveled(options, has) : options.filter(has);
            active = Math.max(next(Math.min(active, Math.max(shown.length - 1, 0)), 1), 0);
            list.replaceChildren(...(shown.length === 0 ? [h("div.none", none)] : shown.map((option, index) =>
                pickable(option)
                    ? h("div.option", {role: "option", class: (inline ? option === picked : index === active) ? "active" : "", "data-value": option.value,
                        on: {mousedown: (event) => event.preventDefault(), click: () => pick(option)}}, option.label)
                    : h("div.option.group", {role: "option", "aria-disabled": "true", on: {mousedown: (event) => event.preventDefault()}}, option.label))));
        };

        /** Brings the option the keyboard is on into sight, moving only the list. */
        const reveal = () => {
            const row = list.children[active];
            if (inline || !row) return;
            if (row.offsetTop < list.scrollTop) list.scrollTop = row.offsetTop;
            const over = row.offsetTop + row.offsetHeight - list.clientHeight;
            if (over > list.scrollTop) list.scrollTop = over;
        };

        const pick = (option) => {
            picked = option;
            if (inline) fill();
            else input.value = option.label.trim();
            show(false);
            root.dispatchEvent(new Event("change", {bubbles: true}));
            onPick?.(option.value);
        };

        input.addEventListener("focus", () => {
            if (!inline) {
                entered = true;
                input.select();
            }
            active = levels ? Math.max(options.indexOf(picked), 0) : 0;
            fill();
            show(true);
            reveal();
        });
        input.addEventListener("click", () => {
            if (entered) input.select();
            entered = false;
        });
        input.addEventListener("input", () => {
            entered = false;
            active = 0;
            fill();
            show(true);
            list.scrollTop = 0;
            reveal();
        });
        // The scroll bar of the list is not a way out of the field.
        list.addEventListener("mousedown", (event) => event.preventDefault());
        input.addEventListener("blur", () => {
            show(false);
            if (!inline) input.value = picked ? picked.label.trim() : "";
        });
        input.addEventListener("keydown", (event) => {
            if (event.key === "ArrowDown" || event.key === "ArrowUp") {
                event.preventDefault();
                const step = event.key === "ArrowDown" ? 1 : -1;
                const to = next(active + step, step);
                if (to >= 0) active = to;
                fill();
                show(true);
                reveal();
            } else if (event.key === "Enter") {
                if (!list.classList.contains("hidden") && pickable(shown[active])) {
                    event.preventDefault();
                    pick(shown[active]);
                }
            } else if (event.key === "Escape" && !inline && !list.classList.contains("hidden")) {
                // The list alone: the dialog it is in takes the next one.
                event.stopPropagation();
                show(false);
            }
        });
        if (inline) {
            fill();
            show(true);
        } else if (picked) input.value = picked.label.trim();
        Object.defineProperty(root, "value", {get: () => picked?.value ?? null});
        root.reset = (value) => {
            picked = options.find((option) => option.value === value) ?? null;
            input.value = picked ? picked.label.trim() : "";
        };
        return root;
    };

    /** The `options` of a tree, in its order, that `has` takes or that are under one it takes, and the groups over them. */
    const leveled = (options, has) => {
        const kept = new Set();
        const over = [];
        for (const option of options) {
            while (over.length > 0 && over.at(-1).option.depth >= option.depth) over.pop();
            over.push({option, found: has(option) || (over.at(-1)?.found ?? false)});
            if (over.at(-1).found) over.forEach((each) => kept.add(each.option));
        }
        return options.filter((option) => kept.has(option));
    };

    /** The accounts of a list of choice the server sent, as the options of one with `levels`. */
    const accounts = (choices) => choices.map((choice) => ({value: Protobuf.idText(choice.id), depth: choice.depth, pickable: choice.pickable,
        label: `${"\u00a0\u00a0".repeat(choice.depth)}${choice.name}`}));

    /**
     * The accounts with no subaccounts of `types` among the `rows` of the chart, as options: `{id, name, depth, path}`, the
     * path with the groups over it.
     */
    const leaves = (rows, types) => {
        const over = [];
        const found = [];
        for (const row of rows) {
            over.length = row.depth;
            over.push(row.name);
            if (!row.groups && types.includes(row.type)) found.push({...row, path: over.join(" › ")});
        }
        return found;
    };

    return Object.freeze({create, plain, leaves, accounts});
})();

const Dialog = (() => {
    "use strict";

    /** The dialogs open: another screen closes them. */
    const opened = new Set();
    App.on("screen", () => opened.forEach((dialog) => dialog.close()));

    /**
     * Opens a dialog, `width` pixels wide: {title, lines, field, button, danger, confirm, width, quiet, line}. `confirm(dialog)` runs on the button (and on Enter in
     * the field); it shows a refusal with dialog.said(text) and closes it with dialog.close(). The button is red unless
     * `danger` is false; Cancelar has no border when `quiet`. With no `line`, or closed while it sends, the refusal is a notice.
     */
    const open = ({title, lines = [], field = null, button, danger = true, confirm, width = 560, quiet = false, line = true}) => {
        const h = App.h;
        const said = App.saidLine();
        const action = h(danger ? "button.danger" : "button.primary", {type: "button", "data-action": "confirm"}, button);
        const cancel = h(quiet ? "button.quiet" : "button", {type: "button", "data-action": "cancel"}, App.t("ui.common.cancel"));
        const box = h("div.dialog", {role: "dialog", "aria-modal": "true"}, h("h2.heading.title", title), h("div.dialog-body",
            lines.map((line) => line instanceof Node ? line : h(line[1] === "muted" ? "p.muted" : "p", line[0])), field), line ? said : null, h("div.row.end", cancel, action));
        box.style.width = `${width}px`;
        App.unsaid(box);
        const scrim = h("div.scrim", box);
        const dialog = {
            close: () => {
                opened.delete(dialog);
                scrim.remove();
                document.removeEventListener("keydown", escape);
            },
            said: (text) => {
                if (line && opened.has(dialog)) said.textContent = text;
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

    /** Excluir lançamento, in its three lines; `remove(dialog)` runs on Excluir. */
    const removeEntry = ({name, day, amount, remove}) => open({title: App.t("entry.ui.removal.title"), width: 460, quiet: true,
        lines: [[App.t("entry.ui.removal.what", {name})], [App.t("entry.ui.removal.when", {day: Days.day(day), amount: Money.format(amount)})],
            [App.t("entry.ui.removal.then")]], button: App.t("ui.common.delete"), confirm: remove});

    return Object.freeze({open, removeEntry});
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

    /** The icons drawn in lines, as the desktop's (widgets/icon.zig): the points of each stroke, in hundredths of the side. */
    const strokes = {
        add: [[50, 26, 50, 74], [26, 50, 74, 50]],
        edit: [[30, 62, 62, 30], [38, 70, 70, 38], [62, 30, 70, 38], [30, 62, 27, 73], [27, 73, 38, 70]],
        lock: [[30, 48, 70, 48, 70, 76, 30, 76, 30, 48], [50, 58, 50, 66], [38, 48, 38, 36, 44, 28, 56, 28, 62, 36, 62, 48]],
        unlock: [[30, 48, 70, 48, 70, 76, 30, 76, 30, 48], [50, 58, 50, 66], [38, 40, 38, 36, 44, 28, 56, 28, 62, 36, 62, 48]],
        trash: [[26, 32, 74, 32], [42, 32, 42, 25, 58, 25, 58, 32], [32, 32, 36, 76, 64, 76, 68, 32], [46, 42, 46, 66], [54, 42, 54, 66]],
        link: [[28, 56, 40, 44, 50, 54, 38, 66, 28, 56], [50, 46, 62, 34, 72, 44, 60, 56, 50, 46], [42, 58, 58, 42]],
        reverse: [[40, 28, 28, 40, 40, 52], [28, 40, 60, 40, 72, 50, 72, 60, 60, 72, 46, 72]],
        close: [[32, 32, 68, 68], [68, 32, 32, 68]],
        down: [[20, 35, 50, 65, 80, 35]],
        right: [[35, 20, 65, 50, 35, 80]],
        change: [[30, 10, 70, 50, 30, 90]],
    };

    /** The icon `name` for a square of `side` pixels: the strokes stay 2 pixels wide. */
    const icon = (name, side = 26) => {
        const space = "http://www.w3.org/2000/svg";
        const svg = document.createElementNS(space, "svg");
        svg.setAttribute("viewBox", `0 0 ${side} ${side}`);
        svg.setAttribute("aria-hidden", "true");
        svg.setAttribute("class", "strokes");
        const path = document.createElementNS(space, "path");
        path.setAttribute("d", strokes[name].map((points) => points.map((at, index) =>
            `${index === 0 ? "M" : index % 2 === 0 ? "L" : " "}${(at * side / 100).toFixed(2)}`).join("")).join(""));
        svg.append(path);
        return svg;
    };

    /** An icon of Font Awesome Free (CC BY 4.0), of the contour `path`, filled with the color of the text. */
    const solid = (path) => {
        const space = "http://www.w3.org/2000/svg";
        const svg = document.createElementNS(space, "svg");
        svg.setAttribute("viewBox", "0 0 640 640");
        svg.setAttribute("aria-hidden", "true");
        const contour = document.createElementNS(space, "path");
        contour.setAttribute("d", path);
        svg.append(contour);
        return svg;
    };

    /** The states of an entry, as the desktop's (screens/status.zig): its icon, its word and its tone. */
    const states = {
        realized: {tone: "ok", word: "entry.ui.realized", path: "M320 576C178.6 576 64 461.4 64 320C64 178.6 178.6 64 320 64C461.4 64 576 178.6 576 320C576 461.4 461.4 576 320 576zM438 209.7C427.3 201.9 412.3 204.3 404.5 215L285.1 379.2L233 327.1C223.6 317.7 208.4 317.7 199.1 327.1C189.8 336.5 189.7 351.7 199.1 361L271.1 433C276.1 438 282.9 440.5 289.9 440C296.9 439.5 303.3 435.9 307.4 430.2L443.3 243.2C451.1 232.5 448.7 217.5 438 209.7z"},
        planned: {tone: "warning", word: "statement.ui.show.planned", path: "M320 64C461.4 64 576 178.6 576 320C576 461.4 461.4 576 320 576C178.6 576 64 461.4 64 320C64 178.6 178.6 64 320 64zM296 184L296 320C296 328 300 335.5 306.7 340L402.7 404C413.7 411.4 428.6 408.4 436 397.3C443.4 386.2 440.4 371.4 429.3 364L344 307.2L344 184C344 170.7 333.3 160 320 160C306.7 160 296 170.7 296 184z"},
    };

    const faceOf = (state) => [solid(state.path), App.h("span", App.t(state.word))];

    /** The state of an entry, as a badge. */
    const status = (realized) => {
        const state = realized ? states.realized : states.planned;
        return App.h(`span.badge.state.${state.tone}`, faceOf(state));
    };

    /** The state of an entry, to choose: `onPick` gets whether it is realized. */
    const statusChoice = (realized, onPick) => {
        const buttons = Object.entries(states).map(([name, state]) => {
            const button = App.h(`button.${state.tone}`, {type: "button", "data-state": name,
                "aria-pressed": String((name === "realized") === realized)}, faceOf(state));
            button.addEventListener("click", () => {
                buttons.forEach((each) => each.setAttribute("aria-pressed", String(each === button)));
                button.dispatchEvent(new Event("change", {bubbles: true}));
                onPick(name === "realized");
            });
            return button;
        });
        return App.h("div.states", {role: "group", "aria-label": App.t("entry.ui.status")}, buttons);
    };

    /** The value of a card in the largest type that fits it: 24, 18, 14 or 12 px. */
    const fitted = new ResizeObserver((entries) => entries.forEach(({target}) => {
        const value = target.querySelector(".value");
        value.classList.remove("medium", "small", "tiny");
        const text = document.createRange();
        text.selectNodeContents(value);
        const fits = () => Math.ceil(text.getBoundingClientRect().width) <= Math.floor(value.getBoundingClientRect().width);
        for (const type of ["medium", "small", "tiny"]) {
            if (fits()) break;
            value.classList.remove("medium", "small");
            value.classList.add(type);
        }
        value.title = fits() ? "" : value.textContent;
    }));

    /** The card of a figure: its caption, the value in large type (tone "pos" or "neg") and a note, when it has one. */
    const figure = (name, caption, value, {tone = "", note = "", highlight = false} = {}) => {
        const card = App.h(`div.figure${highlight ? ".highlight" : ""}`, {"data-figure": name}, App.h("span.caption", caption),
            App.h("span.value", {class: tone}, value), note === "" ? null : App.h("span.caption", note));
        fitted.observe(card);
        return card;
    };

    /** Figures side by side, that wrap when they have no room. */
    const figures = (...cards) => App.h("div.figures-box", App.h("div.figures", {class: ["", "", "two", "three", "four"][cards.length]}, cards));

    /** "pos" or "neg", for the color of an amount; zero has none. */
    const toneOf = (cents) => BigInt(cents) > 0n ? "pos" : BigInt(cents) < 0n ? "neg" : "";

    /** A bar for each of `columns` ({label, value, tone}), as high as the largest; the attributes of each by `attributes`. */
    const bars = (columns, attributes = () => ({})) => {
        const size = (value) => BigInt(value) < 0n ? -BigInt(value) : BigInt(value);
        const top = columns.reduce((most, column) => size(column.value) > most ? size(column.value) : most, 0n);
        return App.h("div.bars", columns.map((column) => {
            const bar = App.h("div.bar", {class: column.tone ?? "", title: Money.format(column.value)});
            bar.style.height = `${top === 0n ? 0 : Number((size(column.value) * 160n) / top)}px`;
            return App.h("div.column", attributes(column), App.h("div.plot", bar), App.h("span.label.caption", column.label));
        }));
    };

    /** Where each list is scrolled, by its name, while its screen is shown: drawn again, it stays there. */
    const places = new Map();
    App.on("screen", () => places.clear());
    App.on("owner", () => places.clear());

    /** Keeps `element` where the list `name` was scrolled; `placed` runs when it has a size, and on each scroll. */
    const keep = (name, element, {end = false, placed = () => {}} = {}) => {
        let ready = false;
        new ResizeObserver(() => {
            if (!element.isConnected || element.clientHeight === 0) return;
            if (!ready) {
                ready = true;
                const place = places.get(name) ?? {left: end ? element.scrollWidth : 0, top: 0};
                element.scrollLeft = place.left;
                element.scrollTop = place.top;
            }
            placed();
        }).observe(element);
        element.addEventListener("scroll", () => {
            if (!ready || !element.isConnected) return;
            places.set(name, {left: element.scrollLeft, top: element.scrollTop});
            placed();
        });
        return element;
    };

    /** A table of `kind`: its titles (a text, or [text, "amount"]) over `rows`, which scroll in the room left. */
    const table = (kind, titles, rows, after = null) => App.h(`div.table.list.${kind}`,
        App.h("div.head", titles.map((title) => Array.isArray(title) ? App.h(`span.${title[1]}`, title[0]) : App.h("span", title))),
        keep(`${kind} table`, App.h("div.rows.scrolls", rows)), after);

    /**
     * Which accounts of a grid are closed, as in the Plano de contas: the groups right under the roots start closed, a
     * click on the name of a group opens and closes it, a search shows every row, and leaving the screen forgets it.
     */
    const folding = () => {
        /** The groups the person changed from how they start, by id. */
        const flipped = new Set();
        App.on("screen", () => flipped.clear());
        App.on("owner", () => flipped.clear());
        /**
         * The rows of the server (in the tree's order, with id and depth) as `made` makes them for the grid, without
         * those under closed groups, each told its branch: "leaf", "open" or "closed".
         */
        return (rows, searching, made) => {
            const result = [];
            let shut = null;
            rows.forEach((row, index) => {
                if (shut !== null && row.depth > shut) return;
                shut = null;
                if (searching || !row.id || !((rows[index + 1]?.depth ?? 0) > row.depth)) return result.push({...made(row), branch: "leaf"});
                const id = Protobuf.idText(row.id);
                const closed = (row.depth === 1) !== flipped.has(id);
                if (closed) shut = row.depth;
                const flip = () => {
                    if (!flipped.delete(id)) flipped.add(id);
                    Shell.refresh();
                };
                result.push({...made(row), branch: closed ? "closed" : "open", flip});
            });
            return result;
        };
    };

    /** The name of a row of a grid: with `branch`, the "+" or "−" of a group (or its room) before it. */
    const nameOf = (row) => {
        const h = App.h;
        const title = h("th", {scope: "row", title: row.name});
        title.style.paddingLeft = `${8 + 16 * (row.depth ?? 0)}px`;
        if (!row.branch) return App.fill(title, row.name), title;
        const group = row.branch !== "leaf";
        const open = row.branch === "open";
        const toggle = group
            ? h("button.toggle", {type: "button", "aria-expanded": String(open), "aria-label": App.t(open ? "chart.ui.row.close" : "chart.ui.row.open", {name: row.name})}, open ? "\u2212" : "+")
            : h("span.spacer");
        App.fill(title, h("span.branch", toggle, h("span.cut", row.name)));
        if (group) {
            title.classList.add("groups");
            title.addEventListener("click", row.flip);
        }
        return title;
    };

    /**
     * The grid of a year: `titles` over the columns, the first the names'. `rows` are {name, depth, strong, attributes,
     * cells}, each cell a td, and of a tree also `branch` and `flip` (`folding`). The names stay in sight; the columns
     * share the room, 104 pixels at least, and go sideways under a bar as thin as the desktop's. With `end`, it opens at
     * its last columns.
     */
    const grid = ({name, kind, titles, rows, end = false}) => {
        const h = App.h;
        const thumb = h("div.thumb");
        const bar = h("div.grid-bar", thumb);
        const names = 220;
        const lines = rows.map((row) => h("tr", {class: row.strong ? "strong" : "", ...row.attributes}, nameOf(row), row.cells));
        const made = h(`table.grid.${kind}`, h("thead", h("tr", titles.map((title) => h("th", {scope: "col"}, title)))), h("tbody", lines));
        made.style.minWidth = `${names + 104 * (titles.length - 1)}px`;
        const scroller = h("div.grid-scroll", made);
        const placed = () => {
            const whole = scroller.scrollWidth - names;
            const seen = scroller.clientWidth - names;
            bar.classList.toggle("hidden", whole <= seen);
            thumb.style.left = `${100 * scroller.scrollLeft / whole}%`;
            thumb.style.width = `${100 * Math.max(seen, 0) / whole}%`;
        };
        const drag = (event) => {
            if (event.buttons !== 1) return;
            const box = bar.getBoundingClientRect();
            const whole = scroller.scrollWidth - names;
            scroller.scrollLeft = (event.clientX - box.left) / box.width * whole - (scroller.clientWidth - names) / 2;
        };
        bar.addEventListener("pointerdown", (event) => {
            bar.setPointerCapture(event.pointerId);
            drag(event);
        });
        bar.addEventListener("pointermove", drag);
        keep(`${name} grid`, scroller, {end, placed});
        return h("div.grid-box", scroller, bar);
    };

    /** The side panel of what a value is made of: its title, with Fechar when `close` is given, and `children`. */
    const detail = (title, close, ...children) => {
        const h = App.h;
        const shut = close ? h("button.quiet.dense", {type: "button", "data-action": "close", on: {click: close}}, App.t("ui.common.close")) : null;
        return h("aside.panel.detail", {"aria-label": App.t("web.common.detail")}, h("div.panel-head", h("h2", {title}, title), shut), children);
    };

    /** A transaction of a value: a click, or Enter, opens its drawer (entry.js), as on the statement. */
    const entryLine = (entry) => {
        const line = App.h("div.line", {"data-entry": entry.description, tabindex: "0"}, App.h("span", Days.day(entry.day)),
            App.h("span", {title: entry.description}, entry.description), App.h("span.amount", Money.format(entry.value)));
        const open = () => Entry.open(entry.transaction, {year: new Date(entry.day * 86_400_000).getUTCFullYear()});
        line.addEventListener("click", open);
        line.addEventListener("keydown", (event) => {
            if (event.key === "Enter") open();
        });
        return line;
    };

    /** The transactions of a value, in its panel. */
    const entries = (list) => list.length === 0 ? App.h("p.muted.empty", App.t("entry.ui.memory.none"))
        : table("entries", [App.t("entry.ui.date"), App.t("entry.ui.description"), [App.t("entry.ui.value"), "amount"]],
            list.map(entryLine));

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

    return Object.freeze({load, icon, solid, status, statusChoice, figure, figures, toneOf, bars, table, grid, folding, keep, detail, entries, csv, save});
})();
