/*
 * The web client: one page whose <main id="content"> shows the screen of the address, drawn here from what the server
 * answers in Protocol Buffers (protobuf.js over wire.js). The server calculates; a screen only shows what it gets and
 * sends what is typed: what the server refuses comes back as a key of messages.js, shown on the form.
 *
 * A screen registers itself with App.screen({name, path, needs, draw}): `path` its address, `needs` "nothing", "session"
 * or "ledger", and draw(content) fills the content. Links with data-link and App.go change the screen without loading
 * the page again. As on the desktop, a screen has no address of its own and there is no way back: the address is "/" (one
 * typed or a link opens its screen once). The session (its token), the ledger open and the screen live in sessionStorage.
 * What a screen keeps between two draws is of the ledger and the user it was made for: it forgets it on App.on("owner").
 */
/** The last error of a script of the page, for whoever looks into a page that did not draw (the tests). */
window.addEventListener("error", (event) => {
    window.lastError = `${event.message} (${event.filename}:${event.lineno})`;
});
window.addEventListener("unhandledrejection", (event) => {
    window.lastError = String(event.reason?.stack ?? event.reason);
});

const App = (() => {
    "use strict";
    const SESSION = "dracma.session";
    const LEDGER = "dracma.ledger";
    const screens = [];
    /** What runs when a screen is drawn ("screen"), and when the ledger open or the session is another, or none
     * ("owner"), and when the server refused a change because the ledger is another ("changed"). */
    const hooks = {screen: [], owner: [], changed: []};
    const on = (event, handler) => hooks[event].push(handler);
    const tell = (event) => hooks[event].forEach((handler) => handler());
    /** What Entrar says once: why the session was closed. */
    let notice = null;

    /**
     * An element: h("tag.class.other#id", {attribute: value, on: {event: handler}}, ...children). A child is a node, a jQuery
     * object, a text, or a list of them; null, undefined and false are left out. A false or null attribute is left out too.
     */
    const h = (selector, attributes, ...children) => {
        if (attributes === null || typeof attributes !== "object" || attributes.jquery || attributes instanceof Node || Array.isArray(attributes)) {
            children.unshift(attributes);
            attributes = {};
        }
        const [, tag, rest] = selector.match(/^([a-z0-9-]*)(.*)$/);
        const element = document.createElement(tag || "div");
        (rest.match(/[.#][^.#]+/g) || []).forEach((part) => {
            if (part[0] === "#") element.id = part.slice(1);
            else element.classList.add(part.slice(1));
        });
        Object.entries(attributes).forEach(([name, value]) => {
            if (name === "on") Object.entries(value).forEach(([event, handler]) => element.addEventListener(event, handler));
            else if (name === "class") String(value).split(/\s+/).filter(Boolean).forEach((one) => element.classList.add(one));
            else if (value === true) element.setAttribute(name, "");
            else if (value !== false && value !== null && value !== undefined) element.setAttribute(name, value);
        });
        append(element, children);
        return element;
    };

    const append = (element, children) => children.flat(Infinity).forEach((child) => {
        if (child === null || child === undefined || child === false) return;
        if (child.jquery) child.each((_, one) => element.append(one));
        else element.append(child instanceof Node ? child : document.createTextNode(String(child)));
    });

    /** Replaces what `element` holds with `children`, taken as `h` takes them (lists flattened, null left out). */
    const fill = (element, ...children) => {
        element.replaceChildren();
        append(element, children);
        return element;
    };

    /** A value kept in sessionStorage as JSON. */
    const kept = (key) => ({
        get: () => {
            try {
                return JSON.parse(sessionStorage.getItem(key) ?? "null");
            } catch {
                return null;
            }
        },
        set: (value) => sessionStorage.setItem(key, JSON.stringify(value)),
        clear: () => sessionStorage.removeItem(key),
    });

    /** As `kept`, telling "owner" when the session or the ledger is not the one it was: nothing a screen keeps of it stays. */
    const watched = (key) => {
        const value = kept(key);
        return {
            get: value.get,
            set: (next) => {
                value.set(next);
                settle();
            },
            clear: () => {
                value.clear();
                settle();
            },
        };
    };
    const session = watched(SESSION);
    const ledger = watched(LEDGER);
    const ownerNow = () => `${session.get()?.token ?? ""} ${ledger.get()?.id ?? ""}`;
    let owner = ownerNow();
    const settle = () => {
        const now = ownerNow();
        if (now === owner) return;
        owner = now;
        tell("owner");
    };

    /** The server did not answer: the screen says it is out of reach. */
    class Offline extends Error {}

    /** The session ended on the server: back to Entrar, which says so. */
    class Expired extends Error {}

    /**
     * What the screen drawn asks of the ledger, by kind (its path without ids nor query), and what the last change says it
     * shows. A change names the paths to the server, which answers each worked out with the change in it: the screen is
     * drawn again with that, and asks nothing. Each answer is taken once, right after the change; later, it is asked for.
     */
    const views = (() => {
        const viewable = /^(\/ledgers\/[^/]+)(\/(?:statement|installments|chart|projects(?:\/[^/]+)?|budget|home|evolution(?:\/detail)?|net-worth(?:\/memory)?|transactions\/[^/]+))(\?.*)?$/;
        /** The most the field takes: what does not fit is asked for after. */
        const LENGTH = 4096;
        const paths = new Map();
        const brought = new Map();
        let ending = 0;
        const clear = () => {
            paths.clear();
            brought.clear();
        };
        on("screen", clear);
        on("owner", clear);
        return {
            /** Notes that the screen asks for `path`; what the change just kept says it shows, when it does. */
            take: (path) => {
                const found = path.match(viewable);
                if (!found) return null;
                paths.set(found[2].replace(/[0-9a-f]{8}-[0-9a-f-]{27}/, "*"), path);
                const bytes = brought.get(path) ?? null;
                brought.delete(path);
                return bytes;
            },
            /** What the screen shows of the ledger `path` is under, as the server reads it. */
            names: (path) => {
                brought.clear();
                const root = path.match(/^\/ledgers\/[^/]+(?=\/)/)?.[0];
                if (!root) return "";
                return [...paths.values()].filter((one) => one.startsWith(`${root}/`)).map((one) => one.slice(root.length))
                    .reduce((all, one) => all.length + one.length + 1 > LENGTH ? all : `${all} ${one}`.trim(), "");
            },
            give: (path, list) => {
                const root = path.match(/^\/ledgers\/[^/]+/)[0];
                const shown = new Set(paths.values());
                list.filter((view) => shown.has(root + view.path)).forEach((view) => brought.set(root + view.path, view.body));
                clearTimeout(ending);
                ending = setTimeout(() => brought.clear(), 1000);
            },
        };
    })();

    /**
     * A call of the API (/api/v1 + path): `send` the type of `body`, `as` the type of the answer, as "access.Session".
     * `shown` false: a read that fills a form and is not on the screen, which a change need not bring again (`views`).
     * Answers {status, ok, value, refused}: `value` the answer when ok, `refused` the Refused of the server otherwise.
     * A 401 ends only the session the call was made in: one that comes late says nothing of the session opened since.
     * A change made on what another person changed tells "changed" to the screen that made it, which is read again.
     */
    const api = async (method, path, {send, body, as, shown = true} = {}) => {
        const reading = method === "GET";
        const known = reading && as && shown ? views.take(path) : null;
        if (known) return {status: 200, ok: true, value: Protobuf.decode(as, known)};
        const headers = {accept: "application/x-protobuf"};
        const named = reading ? "" : views.names(path);
        if (named) headers["x-dracma-views"] = named;
        const signed = session.get();
        const here = still();
        if (signed) headers.authorization = `Bearer ${signed.token}`;
        if (send) headers["content-type"] = "application/x-protobuf";
        let response;
        try {
            response = await fetch(`/api/v1${path}`, {method, headers, body: send ? Protobuf.encode(send, body) : undefined, cache: "no-store"});
        } catch {
            throw new Offline();
        }
        const bytes = new Uint8Array(await response.arrayBuffer());
        if (response.status === 401 && signed) {
            if (session.get()?.token === signed.token) expire();
            throw new Expired();
        }
        if (response.ok) {
            const value = as ? Protobuf.decode(as, bytes) : null;
            if (named && value?.views && here()) views.give(path, value.views);
            return {status: response.status, ok: true, value};
        }
        const refused = refusalOf(bytes, response.status, path);
        if (refused.key === "ledger.changed" && here()) tell("changed");
        return {status: response.status, ok: false, refused};
    };

    /**
     * The refusal in the body. The guard refuses with none: a role that does not allow it, or a ledger the user is not in,
     * or not any more; any other body that is none is the server failing.
     */
    const refusalOf = (bytes, status, path) => {
        if (bytes.length > 0) {
            try {
                return Protobuf.decode("access.Refused", bytes);
            } catch {
                // Not a refusal: below.
            }
        }
        if (bytes.length === 0 && status === 403) return {kind: "rule", key: "access.denied"};
        if (bytes.length === 0 && status === 404 && path.startsWith("/ledgers/")) return {kind: "not_found", key: "access.ledger.gone"};
        return {kind: "rule", key: "server.failed"};
    };

    /** The message of `key` with its `{name}` placeholders filled by `args`; the key when there is no message. */
    const t = (key, args = {}) => (Messages[key] ?? key).replace(/\{(\w+)\}/g, (whole, name) => args[name] ?? whole);

    /** The text of a refusal, in Portuguese; its key when there is none. */
    const said = (refused) => t(refused.key, Object.fromEntries((refused.params ?? []).map((param) => [param.name, param.value])));

    /** The session is no more: Entrar, which says why. */
    const expire = () => {
        session.clear();
        ledger.clear();
        notice = said({key: "access.session.expired"});
        go("/entrar");
    };

    /** What Entrar has to say, once. */
    const takeNotice = () => {
        const told = notice;
        notice = null;
        return told;
    };

    /** Registers a screen. */
    const screen = (spec) => screens.push({needs: "nothing", ...spec});

    const content = () => document.getElementById("content");

    /** The screen shown, kept for a reload; at first the one of the address, when it names one. */
    const SCREEN = "dracma.screen";
    let current = location.pathname !== "/" ? location.pathname : sessionStorage.getItem(SCREEN) ?? "/";

    /** Goes to `path`, drawing its screen. */
    const go = (path) => {
        current = path;
        render();
    };

    /** Where an address leads when its screen needs what is missing. */
    const allowed = (found) => {
        if (found.needs !== "nothing" && !session.get()) return "/entrar";
        if (found.needs === "ledger" && !ledger.get()) return "/livros";
        return null;
    };

    /** How many times a screen was drawn. */
    let draws = 0;

    /** The screen last said open in the console. */
    let opened = null;

    /** Taken before a call, says after it whether the screen is still the same: what it would open is not of another one. */
    const still = () => {
        const mine = draws;
        return () => mine === draws;
    };

    /** Draws the current screen. */
    const render = () => {
        const began = performance.now();
        let path = current.replace(/\/+$/, "") || "/";
        if (path === "/") path = session.get() ? (ledger.get() ? "/inicio" : "/livros") : "/entrar";
        const found = screens.find((one) => one.path === path) ?? screens.find((one) => one.path === "/inicio");
        const elsewhere = allowed(found);
        if (elsewhere) return go(elsewhere);
        current = found.path;
        sessionStorage.setItem(SCREEN, current);
        if (location.pathname !== "/") history.replaceState(null, "", "/");
        draws += 1;
        tell("screen");
        const main = content();
        main.setAttribute("data-screen", found.name);
        found.draw(main);
        // As the log of the desktop says it: once when it opens, not at each draw; one that led elsewhere did not open.
        if (opened === found.name || main.getAttribute("data-screen") !== found.name) return;
        opened = found.name;
        console.debug(`screen ${found.name} opened in ${Math.round((performance.now() - began) * 1000)} us`);
    };

    /** A field of a dialog of the ledger: its caption, in bold, over `control`. */
    const titled = (name, caption, control) => h(control.tagName === "INPUT" ? "label.titled" : "div.titled", {"data-field": name},
        h("span.tag", caption), control);

    /** A field under its caption, with a hint under it. */
    const labeled = ({name, caption, hint, type = "text", value = ""}) => h("label.labeled", {"data-field": name},
        h("span.caption", caption),
        h("input", {name, type, value, autocomplete: type === "password" ? "current-password" : "off", spellcheck: "false"}),
        hint ? h("span.caption.hint", hint) : null);

    /**
     * What is typed in a field of CPF, as the field shows it while it is typed or pasted: its digits, up to 11, with the
     * dots and the dash where they go (`access.typedCpf` of the desktop). Only how it looks: the server checks the CPF.
     */
    const typedCpf = (text) => (text.match(/\d/g) ?? []).slice(0, 11)
        .map((digit, at) => (at === 3 || at === 6 ? "." : at === 9 ? "-" : "") + digit).join("");

    /** A field of CPF: numeric keyboard, and what is typed or pasted shown with its dots and dash. */
    const cpfField = ({name, caption, hint, value = ""}) => {
        const field = labeled({name, caption, hint, value});
        const input = field.querySelector("input");
        input.setAttribute("inputmode", "numeric");
        input.addEventListener("input", () => {
            const typed = typedCpf(input.value);
            if (typed !== input.value) input.value = typed;
        });
        return field;
    };

    /**
     * The line of what was refused, under a form: always there, empty until something is refused, so it moves nothing
     * when it shows. One line: a longer text is cut with an ellipsis and goes whole in its title.
     */
    const saidLine = () => {
        const line = h("div.said.reserved", {role: "alert"});
        new MutationObserver(() => {
            line.title = line.textContent;
        }).observe(line, {childList: true, characterData: true, subtree: true});
        return line;
    };

    /** Empties the lines of refusal in `part` once the person types or picks something there; `then` runs with it. */
    const unsaid = (part, then) => ["input", "change"].forEach((type) => part.addEventListener(type, () => {
        part.querySelectorAll(".said.reserved").forEach((line) => line.textContent = "");
        then?.();
    }));

    /** Runs `call` for a button: busy while it runs, and the server out of reach said by `offline`. */
    const busy = async (button, call, offline) => {
        if (button.disabled) return;
        button.disabled = true;
        try {
            await call();
        } catch (error) {
            if (error instanceof Offline) offline?.();
            else if (!(error instanceof Expired)) throw error;
        } finally {
            button.disabled = false;
        }
    };

    /** The scheme of colors: light, dark or the system's, kept in this browser and with the account of the user (Account). */
    const scheme = {
        key: "dracma.scheme",
        get: () => localStorage.getItem("dracma.scheme") ?? "system",
        set: (choice) => {
            localStorage.setItem("dracma.scheme", choice);
            scheme.apply();
        },
        apply: () => {
            const choice = scheme.get();
            const dark = choice === "dark" || (choice === "system" && matchMedia("(prefers-color-scheme: dark)").matches);
            document.documentElement.setAttribute("data-scheme", dark ? "dark" : "light");
        },
    };

    /**
     * The page loaded with a session open is a reload (F5): the server says first whether its pause since the last one is
     * over. Until it is, the page only counts the seconds left, and asks nothing else; then it goes on by itself.
     */
    const reload = async () => {
        let done;
        try {
            done = await api("POST", "/reloads");
        } catch (error) {
            // The session that ended is already on Entrar; without the server, the screen says so.
            if (error instanceof Expired) return;
            if (!(error instanceof Offline)) throw error;
        }
        if (done?.refused?.key !== "shell.reload.wait") return render();
        let seconds = Number(done.refused.params.find((param) => param.name === "seconds").value);
        const line = h("p.muted.reload-wait", {role: "status"});
        fill(content(), line);
        for (; seconds > 0; seconds -= 1) {
            line.textContent = t("shell.reload.wait", {seconds});
            await new Promise((resolve) => setTimeout(resolve, 1000));
        }
        return reload();
    };

    // Not jQuery's ready: with the scripts deferred, it can run before the last of them has registered its screens.
    // DOMContentLoaded comes once every deferred script has run.
    const start = () => {
        scheme.apply();
        matchMedia("(prefers-color-scheme: dark)").addEventListener("change", scheme.apply);
        $(document).on("click", "a[data-link]", (event) => {
            if (event.ctrlKey || event.metaKey || event.shiftKey || event.button !== 0) return;
            event.preventDefault();
            go(event.currentTarget.getAttribute("href"));
        });
        if (session.get()) reload();
        else render();
    };
    // A deferred script runs while readyState is still "interactive", before DOMContentLoaded.
    if (document.readyState === "complete") start();
    else document.addEventListener("DOMContentLoaded", start);

    return Object.freeze({h, fill, api, t, said, session, ledger, on, still, screen, go, render, titled, labeled, cpfField, saidLine, unsaid, busy, scheme, takeNotice, Offline, Expired});
})();
