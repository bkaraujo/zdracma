/*
 * The drawer of an entry, over Extrato, Parcelamentos, Evolução and Patrimônio, as the desktop's: at its top the title, Editar and Excluir
 * (Salvar and Cancelar while editing); then Data, Valor, Situação, Parcelas and the year whose lines show; the lines
 * (Pernas), each with Vincular, Estornar and Excluir; the reversals and refunds (Estornos), each with Excluir; and the
 * note (Anotação). The server computes everything (GET /transactions/{id}): the drawer only draws what comes and sends
 * what is typed, and what the server refuses is said as it comes.
 */
const Entry = (() => {
    "use strict";
    const h = App.h;

    /** The drawer open; another screen closes it. */
    let current = null;
    App.on("screen", () => current?.close());

    const two = (number) => String(number).padStart(2, "0");
    const centsText = (cents) => Money.format(cents);
    const idText = (id) => id === null || id === undefined ? "" : Protobuf.idText(id);

    /** The lines as they are edited, from what was read. */
    const draftOf = (entry) => ({
        title: entry.title,
        note: entry.note,
        realized: entry.realized,
        rows: entry.lines.map((line, source) => ({
            source, line, locked: line.locked, year: new Date(line.day * 86_400_000).getUTCFullYear(),
            day: Days.day(line.day), installment: line.installment === 0 ? "" : String(line.installment),
            from: idText(line.from), to: idText(line.to), memo: line.memo, item: idText(line.item), value: centsText(line.cents),
        })),
    });

    /** What an edit is made over: the same when another change of the ledger left the entry as it was. */
    const likeness = (entry) => JSON.stringify([entry.title, entry.note, entry.realized, entry.day, entry.lines, entry.undoings],
        (_, value) => typeof value === "bigint" ? String(value) : value);

    /** A day of `year` in the month of the entry and its day, or the last there is. */
    const dayIn = (entry, year) => {
        const bought = new Date(entry.day * 86_400_000);
        const month = bought.getUTCMonth();
        const last = new Date(Date.UTC(year, month + 1, 0)).getUTCDate();
        return `${two(Math.min(bought.getUTCDate(), last))}/${two(month + 1)}/${year}`;
    };

    const open = (transaction, {editing = false, year: shown = new Date().getFullYear()} = {}) => {
        current?.close();
        const path = `/ledgers/${App.ledger.get().id}/transactions/${Protobuf.idText(transaction)}`;
        const said = App.saidLine();
        const head = h("div.drawer-head");
        const body = h("div.drawer-body");
        const panel = h("aside.drawer", {role: "dialog", "aria-modal": "true", "data-drawer": "", tabindex: "-1"}, head, h("div.drawer-scroll", said, body));
        const scrim = h("div.scrim.drawer-scrim", panel);
        /** What was read, the edit of it (null while only shown) and the year whose lines show. */
        let entry = null;
        let draft = null;
        let year = shown;

        const close = () => {
            if (current !== drawer) return;
            current = null;
            scrim.remove();
            document.removeEventListener("keydown", keys);
        };
        const drawer = {close};
        const shut = h("button.icon", {type: "button", "data-action": "close", "aria-label": App.t("ui.common.close")}, Screens.icon("close"));
        shut.addEventListener("click", close);
        // Before anything is read: what can't be read is closed too.
        App.fill(head, shut);

        /** Escape closes it and Tab stays in it, unless a dialog is over it. */
        const keys = (event) => {
            if (document.querySelector(".scrim:not(.drawer-scrim)")) return;
            if (event.key === "Escape") return close();
            if (event.key !== "Tab") return;
            const parts = [...panel.querySelectorAll("input, button, select, textarea")].filter((one) => !one.disabled && one.offsetParent !== null);
            if (parts.length === 0) return;
            const at = parts.indexOf(document.activeElement);
            const next = event.shiftKey ? (at <= 0 ? parts.length - 1 : at - 1) : (at < 0 || at === parts.length - 1 ? 0 : at + 1);
            parts[next].focus();
            event.preventDefault();
        };

        const read = async () => {
            const done = await App.api("GET", path, {as: "entry.Entry"});
            if (current !== drawer) return false;
            if (!done.ok) {
                said.textContent = App.said(done.refused);
                return false;
            }
            entry = done.value;
            if (!entry.years.some((each) => each.year === year) && entry.years.length > 0) year = entry.years[0].year;
            return true;
        };

        /**
         * The ledger changed since the entry was read: it is read again, for the next try to go over it. The edit stays
         * when the entry is still the one it was made over.
         */
        const again = async () => {
            const before = likeness(entry);
            if (!await read()) return;
            if (likeness(entry) !== before) draft = null;
            draw();
        };

        /**
         * Sends a change; kept, `notice` says so, and the drawer and the screen under it are read again. Kept but not
         * read again, the drawer leaves the edit all the same.
         */
        const send = async (method, at, message, value, notice) => {
            const done = await App.api(method, at, {send: message, body: value, as: "screen.Launched"});
            if (!done.ok) {
                said.textContent = App.said(done.refused);
                if (done.refused.key === "ledger.changed") await again();
                return false;
            }
            said.textContent = "";
            draft = null;
            Toast.show(App.t(notice));
            Shell.refresh();
            try {
                await read();
            } finally {
                draw();
            }
            return true;
        };

        const save = () => send("PUT", path, "entry.EntryEdit", {
            version: entry.version, title: draft.title, note: draft.note, realized: draft.realized,
            lines: draft.rows.map((row) => ({
                source: row.source,
                from: row.from ? Protobuf.idBytes(row.from) : null,
                to: row.to ? Protobuf.idBytes(row.to) : null,
                day: Days.parse(row.day) ?? 9_000_000,
                installment: /^\s*\d{1,4}\s*$/.test(row.installment) ? Number(row.installment) : 0,
                memo: row.memo,
                item: row.item ? Protobuf.idBytes(row.item) : null,
                cents: Money.parse(row.value) ?? 0n,
            })),
        }, "entry.ui.saved");

        const reverse = (undo, number, notice) => send("POST", `${path}/reversals`, "entry.EntryReversal",
            {version: entry.version, undo, number, day: Days.today()}, notice);

        const edit = () => {
            said.textContent = "";
            draft = draftOf(entry);
            draw();
        };

        const remove = () => {
            Dialog.removeEntry({name: entry.title, day: entry.day, amount: entry.value, remove: async (dialog) => {
                const done = await App.api("DELETE", path);
                if (!done.ok) return dialog.said(App.said(done.refused));
                dialog.close();
                close();
                Toast.show(App.t("entry.ui.removed"));
                Shell.refresh();
            }});
        };

        const button = (action, text, run, kind = "") => {
            const made = h(`button${kind}`, {type: "button", "data-action": action}, text);
            made.addEventListener("click", () => App.busy(made, run, () => {
                said.textContent = App.said({key: "server.unreachable"});
            }));
            return made;
        };

        /** A button that is an icon, named by its `label`. */
        const tool = (action, icon, label, run, kind = "") => {
            const made = button(action, null, run, `.icon${kind}`);
            made.setAttribute("aria-label", label);
            made.title = label;
            made.append(Screens.icon(icon));
            return made;
        };

        const typed = (name, value, set, attributes = {}) => {
            const input = h("input", {name, value, autocomplete: "off", spellcheck: "false", "aria-label": attributes.label ?? name, ...attributes});
            input.addEventListener("input", () => set(input.value));
            return input;
        };

        const header = () => {
            const title = draft
                ? typed("title", draft.title, (value) => draft.title = value, {placeholder: App.t("entry.ui.title.hint")})
                : h("h2.heading.title", entry.title);
            const actions = draft
                ? [button("save", App.t("ui.common.save"), save, ".primary"), button("cancel", App.t("ui.common.cancel"), () => {
                    draft = null;
                    said.textContent = "";
                    Toast.show(App.t("entry.ui.discarded"));
                    draw();
                })]
                : [button("edit", App.t("entry.ui.edit"), edit, ".primary"), button("delete", App.t("ui.common.delete"), remove, ".danger")];
            App.fill(head, shut, title, h("div.row", actions));
        };

        const fact = (name, caption, ...value) => h("div.figure", {"data-fact": name}, h("span.caption", caption), value);

        const yearLabel = (each) => {
            const nouns = entry.installments > 1 ? ["installment", "installments"] : ["leg", "legs"];
            const noun = App.t(`entry.ui.year.${nouns[each.count === 1 ? 0 : 1]}`);
            return `${each.year} · ${each.count} ${noun} · ${Money.format(each.cents)}`;
        };

        const facts = () => {
            const mark = h("input", {type: "checkbox", name: "realized", checked: draft ? draft.realized : entry.realized, disabled: !draft});
            mark.addEventListener("change", () => draft.realized = mark.checked);
            const years = Combo.create({name: "year", options: entry.years.map((each) => ({value: String(each.year), label: yearLabel(each)})),
                chosen: String(year), none: App.t("entry.ui.year.none"), onPick: (value) => {
                    year = Number(value);
                    draw();
                }});
            years.querySelector("input").setAttribute("aria-label", App.t("entry.ui.year"));
            const only = entry.years.find((each) => each.year === year);
            return h("div.figures.facts",
                fact("day", App.t("entry.ui.date"), h("span.strong", Days.day(entry.day))),
                fact("value", App.t("entry.ui.value"), h("span.strong", Money.format(entry.value))),
                fact("status", App.t("entry.ui.status"), h("label.check", mark, h("span", App.t("entry.ui.realized")))),
                fact("plan", App.t("entry.ui.installments"), h("span.strong", String(entry.installments))),
                fact("year", App.t("entry.ui.year"), entry.years.length > 1 ? years : h("span.strong", only ? yearLabel(only) : "—")));
        };

        const titles = () => h("div.head", [App.t("entry.ui.leg.day"), App.t("entry.ui.leg.installment"), App.t("entry.ui.kind.outgoing"),
            App.t("entry.ui.kind.incoming"), App.t("entry.ui.leg.item"), App.t("entry.ui.leg.project"), App.t("entry.ui.value"),
            App.t("entry.ui.leg.actions")].map((title, at) => h(at === 6 ? "span.amount" : "span", title)));

        const cells = (line) => [
            h("span", Days.day(line.day)), h("span", line.installment === 0 ? "—" : String(line.installment)),
            h("span", line.from_name), h("span", line.to_name), h("span.muted", line.memo === "" ? "—" : line.memo),
            h("span.muted", line.item_name), h("span.amount.strong", Money.format(line.cents)),
        ];

        const shownLine = (line, index) => h("div.line", {"data-leg": String(index)}, cells(line), h("span.actions",
            line.locked ? null : tool("link", "link", App.t("entry.ui.legs.link"), () => {
                edit();
                body.querySelector(`[data-leg="${index}"] [data-combo=item] input`)?.focus();
            }),
            line.reversible ? tool("reverse", "reverse", App.t("entry.ui.legs.reverse"),
                () => reverse(false, line.installment, "entry.ui.reversal.saved")) : null,
            line.locked ? null : tool("delete", "trash", App.t("ui.common.delete"), () => {
                edit();
                draft.rows.splice(index, 1);
                Toast.show(App.t("entry.ui.legs.dropped"));
                draw();
            }, ".danger-text")));

        const choose = (name, label, list, chosen, set, none) => {
            const options = list.map((choice) => ({value: Protobuf.idText(choice.id),
                label: `${"  ".repeat(choice.depth)}${choice.name}`.replace(/^ +/, (spaces) => "\u00a0".repeat(spaces.length))}));
            if (none) options.unshift({value: "", label: "—"});
            const combo = Combo.create({name, options, chosen, placeholder: App.t("entry.ui.choose"), none: App.t("entry.ui.choose.none"),
                onPick: set});
            combo.querySelector("input").setAttribute("aria-label", label);
            return combo;
        };

        const amount = (row) => {
            const input = Money.field("value", Money.parse(row.value) ?? 0n);
            input.setAttribute("aria-label", App.t("entry.ui.value"));
            input.addEventListener("input", () => row.value = input.value);
            return input;
        };

        const editedLine = (row, index) => {
            const attributes = {"data-leg": String(index)};
            if (row.locked) {
                return h("div.line", attributes, cells(row.line), h("span.caption", App.t("entry.ui.legs.closed")));
            }
            // Paid at once, every line is of the day of the purchase.
            const day = typed("day", row.day, (value) => {
                row.day = value;
                if (entry.installments > 1) return;
                draft.rows.filter((other) => !other.locked).forEach((other) => other.day = value);
                body.querySelectorAll("input[name=day]").forEach((input) => input.value = value);
            }, {label: App.t("entry.ui.leg.day")});
            const drop = tool("delete", "trash", App.t("ui.common.delete"), () => {
                draft.rows.splice(index, 1);
                Toast.show(App.t("entry.ui.legs.dropped"));
                draw();
            }, ".danger-text");
            return h("div.line", attributes, day,
                typed("installment", row.installment, (value) => row.installment = value, {label: App.t("entry.ui.leg.installment"), placeholder: "—"}),
                choose("from", App.t("entry.ui.kind.outgoing"), entry.accounts, row.from, (value) => row.from = value),
                choose("to", App.t("entry.ui.kind.incoming"), entry.accounts, row.to, (value) => row.to = value),
                typed("memo", row.memo, (value) => row.memo = value, {label: App.t("entry.ui.leg.item"), placeholder: "—"}),
                choose("item", App.t("entry.ui.leg.project"), entry.items, row.item, (value) => row.item = value, true),
                amount(row),
                h("span.actions", drop));
        };

        const legs = () => {
            const add = draft ? button("add", App.t("entry.ui.legs.add"), () => {
                draft.rows.push({source: null, locked: false, year, day: dayIn(entry, year), installment: "", from: "", to: "", memo: "",
                    item: "", value: ""});
                Toast.show(App.t("entry.ui.legs.added"));
                draw();
            }, ".dense") : null;
            const lines = draft
                ? draft.rows.map((row, index) => row.year === year ? editedLine(row, index) : null)
                : entry.lines.map((line, index) => new Date(line.day * 86_400_000).getUTCFullYear() === year ? shownLine(line, index) : null);
            return h("section.card.legs", h("div.panel-head", h("h2.strong", App.t("entry.ui.legs")), add),
                h(`div.table.legs-table${draft ? ".editing" : ""}`, titles(), lines));
        };

        const undoings = () => h("section.card.undoings", h("h2.strong", App.t("entry.ui.reversals")),
            entry.undoings.length === 0 ? h("p.muted.empty", App.t("entry.ui.reversals.none")) : h("div.table.legs-table.undone",
                entry.undoings.map((line, index) => h("div.line", {"data-undoing": String(index)},
                    h("span", App.t(line.refund ? "entry.ui.refund" : "entry.ui.reversal")), cells(line),
                    h("span.actions", tool("undo", "trash", App.t("ui.common.delete"),
                        () => reverse(true, index, "entry.ui.reversal.removed"), ".danger-text"))))));

        const note = () => h("section.card.note", h("h2.strong", App.t("entry.ui.annotation")), draft
            ? typed("note", draft.note, (value) => draft.note = value, {label: App.t("entry.ui.annotation"), placeholder: App.t("entry.ui.annotation.hint")})
            : h(entry.note === "" ? "p.muted" : "p", entry.note === "" ? App.t("entry.ui.annotation.none") : entry.note));

        const draw = () => {
            header();
            App.fill(body, facts(), legs(), undoings(), note());
        };

        current = drawer;
        scrim.addEventListener("mousedown", (event) => {
            if (event.target === scrim) close();
        });
        document.addEventListener("keydown", keys);
        document.body.append(scrim);
        read().then((found) => {
            if (!found) return;
            if (editing) draft = draftOf(entry);
            draw();
            panel.focus();
        }).catch((error) => {
            if (error instanceof App.Offline) said.textContent = App.said({key: "server.unreachable"});
            else if (!(error instanceof App.Expired)) throw error;
        });
    };

    return Object.freeze({open});
})();
