/*
 * Protocol Buffers (proto3, binary format) over the table of wire.js, which the server writes at compile time from the
 * same structs it encodes (web_schema.zig). The rules are those of commons/protobuf.zig, so both sides give the same bytes:
 * fields in the order of their numbers; a scalar, text or list that is the default is left out; an optional is written
 * whenever it is set (not null); a nested message and a [N]u8 always; repeated scalars packed. Reading passes over unknown
 * fields, takes repeated scalars packed or not, merges a message that comes twice, keeps the last member of a oneof.
 *
 * In JavaScript: text is a string; bytes a Uint8Array; a 64-bit integer a Number while it is safe, else a BigInt (both are
 * taken on the way out); an enum the name of its value (a number not in the enum stays a number); an optional null when
 * absent; a oneof an object with one key, the member, or null.
 */
const Protobuf = (() => {
    "use strict";
    const VARINT = 0, I64 = 1, LEN = 2, I32 = 5;
    const encoder = new TextEncoder();
    const decoder = new TextDecoder("utf-8", {fatal: true});

    /** The type of a field on the wire: varint, i32, i64 or len. */
    const wireOf = (type) => {
        if (type === "fixed32" || type === "sfixed32" || type === "float") return I32;
        if (type === "fixed64" || type === "sfixed64" || type === "double") return I64;
        if (type === "bytes" || type === "string" || type === "message") return LEN;
        return VARINT;
    };

    const big = (value) => typeof value === "bigint" ? value : BigInt(Math.trunc(Number(value)));

    /** A BigInt that fits a Number goes as one. */
    const small = (value) => value >= BigInt(Number.MIN_SAFE_INTEGER) && value <= BigInt(Number.MAX_SAFE_INTEGER) ? Number(value) : value;

    class Writer {
        constructor() {
            this.bytes = new Uint8Array(64);
            this.length = 0;
        }

        room(more) {
            if (this.length + more <= this.bytes.length) return;
            let size = this.bytes.length * 2;
            while (size < this.length + more) size *= 2;
            const grown = new Uint8Array(size);
            grown.set(this.bytes.subarray(0, this.length));
            this.bytes = grown;
        }

        byte(value) {
            this.room(1);
            this.bytes[this.length++] = value;
        }

        /** An unsigned varint of up to 64 bits, from a BigInt. */
        varint(value) {
            let rest = BigInt.asUintN(64, value);
            while (rest >= 0x80n) {
                this.byte(Number(rest & 0x7fn) | 0x80);
                rest >>= 7n;
            }
            this.byte(Number(rest));
        }

        tag(number, wire) {
            this.varint((BigInt(number) << 3n) | BigInt(wire));
        }

        raw(bytes) {
            this.room(bytes.length);
            this.bytes.set(bytes, this.length);
            this.length += bytes.length;
        }

        little(value, size) {
            let rest = BigInt.asUintN(size * 8, value);
            for (let index = 0; index < size; index++) {
                this.byte(Number(rest & 0xffn));
                rest >>= 8n;
            }
        }

        done() {
            return this.bytes.slice(0, this.length);
        }
    }

    /** The bits of a scalar as a BigInt, and how many bytes when fixed. */
    const scalarBits = (type, value, space, ref) => {
        switch (type) {
            case "bool": return value ? 1n : 0n;
            case "enum": return BigInt(typeof value === "number" ? value : enumNumber(space, ref, value));
            case "sint32": case "sint64": {
                const width = type === "sint32" ? 32 : 64;
                const signed = BigInt.asIntN(width, big(value));
                return BigInt.asUintN(width, (signed << 1n) ^ (signed >> BigInt(width - 1)));
            }
            case "float": {
                const view = new DataView(new ArrayBuffer(4));
                view.setFloat32(0, Number(value), true);
                return BigInt(view.getUint32(0, true));
            }
            case "double": {
                const view = new DataView(new ArrayBuffer(8));
                view.setFloat64(0, Number(value), true);
                return view.getBigUint64(0, true);
            }
            default: return big(value);
        }
    };

    const enumNumber = (space, ref, name) => {
        const number = space[ref].values[name];
        if (number === undefined) throw new Error(`${ref} has no value ${name}`);
        return number;
    };

    const writeBits = (out, wire, bits) => {
        if (wire === VARINT) out.varint(bits);
        else out.little(bits, wire === I32 ? 4 : 8);
    };

    /** One field with its tag. */
    const writeOne = (out, space, field, value) => {
        const [number, , type, , ref] = field;
        if (type === "message") {
            const inner = encodeIn(space, ref, value ?? {});
            out.tag(number, LEN);
            out.varint(BigInt(inner.length));
            out.raw(inner);
            return;
        }
        if (type === "bytes" || type === "string") {
            const bytes = type === "string" ? encoder.encode(value ?? "") : fixedBytes(value, ref);
            out.tag(number, LEN);
            out.varint(BigInt(bytes.length));
            out.raw(bytes);
            return;
        }
        const wire = wireOf(type);
        out.tag(number, wire);
        writeBits(out, wire, scalarBits(type, value, space, ref));
    };

    /** The bytes of a bytes field: a [N]u8 is always N long (zeros when not given). */
    const fixedBytes = (value, size) => {
        if (size === null) return value ?? new Uint8Array(0);
        const bytes = value ?? new Uint8Array(size);
        if (bytes.length !== size) throw new Error(`expected ${size} bytes, got ${bytes.length}`);
        return bytes;
    };

    const enumIsZero = (space, ref, value) => (typeof value === "number" ? value : enumNumber(space, ref, value)) === 0;

    /** Whether a field without presence is left out: the default of its type. */
    const leftOut = (space, field, value) => {
        const [, , type, , ref] = field;
        if (type === "message") return false;
        if (type === "bytes") return ref === null && (value === undefined || value === null || value.length === 0);
        if (type === "string") return value === undefined || value === null || value.length === 0;
        if (value === undefined || value === null) return true;
        if (type === "enum") return enumIsZero(space, ref, value);
        if (type === "bool") return !value;
        if (type === "float" || type === "double") return Number(value) === 0 && !Object.is(Number(value), -0);
        return big(value) === 0n;
    };

    const writeRepeated = (out, space, field, items) => {
        if (!items || items.length === 0) return;
        const [number, , type, , ref] = field;
        if (wireOf(type) === LEN) {
            items.forEach((item) => writeOne(out, space, field, item));
            return;
        }
        const packed = new Writer();
        items.forEach((item) => writeBits(packed, wireOf(type), scalarBits(type, item, space, ref)));
        const bytes = packed.done();
        out.tag(number, LEN);
        out.varint(BigInt(bytes.length));
        out.raw(bytes);
    };

    const writeField = (out, space, field, value) => {
        const mode = field[3];
        if (mode === "repeated") return writeRepeated(out, space, field, value);
        if (mode === "optional") {
            if (value !== undefined && value !== null) writeOne(out, space, field, value);
            return;
        }
        if (!leftOut(space, field, value)) writeOne(out, space, field, value);
    };

    const writeOneof = (out, space, oneof, value) => {
        if (value === undefined || value === null) {
            if (!oneof.optional) throw new Error(`${oneof.oneof} needs a member`);
            return;
        }
        const names = Object.keys(value);
        if (names.length !== 1) throw new Error(`${oneof.oneof} takes one member`);
        const member = oneof.members.find((one) => one[1] === names[0]);
        if (!member) throw new Error(`${oneof.oneof} has no member ${names[0]}`);
        writeOne(out, space, member, value[names[0]]);
    };

    /** The number a oneof is ordered by: its lowest. */
    const numberOf = (entry) => Array.isArray(entry) ? entry[0] : Math.min(...entry.members.map((member) => member[0]));

    const encodeIn = (space, name, value) => {
        const message = space[name];
        if (!message || !message.fields) throw new Error(`no message ${name}`);
        const out = new Writer();
        [...message.fields].sort((a, b) => numberOf(a) - numberOf(b)).forEach((entry) => {
            if (Array.isArray(entry)) writeField(out, space, entry, value[entry[1]]);
            else writeOneof(out, space, entry, value[entry.oneof]);
        });
        return out.done();
    };

    class Reader {
        constructor(bytes) {
            this.bytes = bytes;
            this.at = 0;
        }

        more() {
            return this.at < this.bytes.length;
        }

        byte() {
            if (this.at >= this.bytes.length) throw new Error("truncated");
            return this.bytes[this.at++];
        }

        varint() {
            let value = 0n;
            for (let shift = 0n; shift < 70n; shift += 7n) {
                const byte = this.byte();
                value |= BigInt(byte & 0x7f) << shift;
                if ((byte & 0x80) === 0) return BigInt.asUintN(64, value);
            }
            throw new Error("malformed varint");
        }

        little(size) {
            let value = 0n;
            for (let index = 0; index < size; index++) value |= BigInt(this.byte()) << BigInt(index * 8);
            return value;
        }

        slice(length) {
            if (this.at + length > this.bytes.length) throw new Error("truncated");
            const part = this.bytes.subarray(this.at, this.at + length);
            this.at += length;
            return part;
        }

        skip(wire) {
            if (wire === VARINT) this.varint();
            else if (wire === I64) this.slice(8);
            else if (wire === I32) this.slice(4);
            else if (wire === LEN) this.slice(Number(this.varint()));
            else throw new Error("malformed wire type");
        }
    }

    /** A scalar from its bits. */
    const scalarOf = (space, type, ref, bits) => {
        switch (type) {
            case "bool": return bits !== 0n;
            case "enum": {
                const number = Number(BigInt.asIntN(32, bits));
                const found = Object.entries(space[ref].values).find(([, value]) => value === number);
                return found ? found[0] : number;
            }
            case "int32": case "sfixed32": return Number(BigInt.asIntN(32, bits));
            case "uint32": case "fixed32": return Number(BigInt.asUintN(32, bits));
            case "int64": case "sfixed64": return small(BigInt.asIntN(64, bits));
            case "uint64": case "fixed64": return small(BigInt.asUintN(64, bits));
            case "sint32": case "sint64": {
                const width = type === "sint32" ? 32 : 64;
                const unsigned = BigInt.asUintN(width, bits);
                const value = BigInt.asIntN(width, (unsigned >> 1n) ^ -(unsigned & 1n));
                return width === 32 ? Number(value) : small(value);
            }
            case "float": {
                const view = new DataView(new ArrayBuffer(4));
                view.setUint32(0, Number(bits), true);
                return view.getFloat32(0, true);
            }
            case "double": {
                const view = new DataView(new ArrayBuffer(8));
                view.setBigUint64(0, bits, true);
                return view.getFloat64(0, true);
            }
            default: throw new Error(`no scalar ${type}`);
        }
    };

    const defaultOf = (space, field) => {
        const [, , type, mode, ref] = field;
        if (mode === "repeated") return [];
        if (mode === "optional") return null;
        switch (type) {
            case "bool": return false;
            case "string": return "";
            case "bytes": return new Uint8Array(ref ?? 0);
            case "message": return decodeIn(space, ref, new Uint8Array(0));
            case "enum": return scalarOf(space, "enum", ref, 0n);
            case "float": case "double": return 0;
            default: return 0;
        }
    };

    /** One value of `field` at the reader, which has read its tag of `wire`. */
    const readOne = (space, field, wire, reader, previous) => {
        const [, , type, , ref] = field;
        if (type === "message") {
            if (wire !== LEN) throw new Error("wrong type");
            const part = reader.slice(Number(reader.varint()));
            return decodeIn(space, ref, part, previous);
        }
        if (type === "string" || type === "bytes") {
            if (wire !== LEN) throw new Error("wrong type");
            const part = reader.slice(Number(reader.varint()));
            if (type === "string") return decoder.decode(part);
            if (ref !== null && part.length !== ref) throw new Error("malformed fixed bytes");
            return part.slice();
        }
        if (wire !== wireOf(type)) throw new Error("wrong type");
        const bits = wire === VARINT ? reader.varint() : reader.little(wire === I32 ? 4 : 8);
        return scalarOf(space, type, ref, bits);
    };

    /** The members of a oneof and its plain fields, by number. */
    const byNumber = (message) => {
        const found = new Map();
        message.fields.forEach((entry) => {
            if (Array.isArray(entry)) found.set(entry[0], {field: entry});
            else entry.members.forEach((member) => found.set(member[0], {field: member, oneof: entry}));
        });
        return found;
    };

    const readRepeated = (space, field, wire, reader, list) => {
        const [, , type] = field;
        const scalarWire = wireOf(type);
        if (scalarWire !== LEN && wire === LEN) {
            const packed = new Reader(reader.slice(Number(reader.varint())));
            while (packed.more()) list.push(readOne(space, field, scalarWire, packed));
            return;
        }
        list.push(readOne(space, field, wire, reader));
    };

    const decodeIn = (space, name, bytes, into) => {
        const message = space[name];
        if (!message || !message.fields) throw new Error(`no message ${name}`);
        const value = into ?? {};
        if (!into) {
            message.fields.forEach((entry) => {
                if (Array.isArray(entry)) value[entry[1]] = defaultOf(space, entry);
                else value[entry.oneof] = null;
            });
        }
        const numbers = byNumber(message);
        const reader = new Reader(bytes);
        while (reader.more()) {
            const tag = reader.varint();
            const number = Number(tag >> 3n), wire = Number(tag & 7n);
            if (number === 0) throw new Error("malformed field number");
            const known = numbers.get(number);
            if (!known) {
                reader.skip(wire);
                continue;
            }
            const field = known.field;
            if (known.oneof) {
                const current = value[known.oneof.oneof];
                const same = current && Object.prototype.hasOwnProperty.call(current, field[1]) ? current[field[1]] : undefined;
                value[known.oneof.oneof] = {[field[1]]: readOne(space, field, wire, reader, same)};
            } else if (field[3] === "repeated") {
                readRepeated(space, field, wire, reader, value[field[1]]);
            } else {
                const previous = field[2] === "message" && value[field[1]] ? value[field[1]] : undefined;
                value[field[1]] = readOne(space, field, wire, reader, previous);
            }
        }
        message.fields.forEach((entry) => {
            if (!Array.isArray(entry) && !entry.optional && value[entry.oneof] === null) throw new Error(`missing ${entry.oneof}`);
        });
        return value;
    };

    /** "Space.Name" of Wire, as [space, name]. */
    const split = (type) => {
        const dot = type.indexOf(".");
        const space = Wire[type.slice(0, dot)];
        if (!space) throw new Error(`no namespace in ${type}`);
        return [space, type.slice(dot + 1)];
    };

    /** The 36 characters of an id (8-4-4-4-12 hex), from its 16 bytes, as the paths of the API take it. */
    const idText = (bytes) => {
        const hex = Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("");
        return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`;
    };

    /** The 16 bytes of the text of an id; null when it is not one. */
    const idBytes = (text) => {
        if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(text ?? "")) return null;
        const hex = text.replace(/-/g, "");
        return Uint8Array.from({length: 16}, (_, index) => parseInt(hex.slice(index * 2, index * 2 + 2), 16));
    };

    return Object.freeze({
        /** The bytes of `value` as the message `type` ("access.Credentials"). */
        encode: (type, value) => encodeIn(...split(type), value ?? {}),
        /** The message `type` read from `bytes` (a Uint8Array or ArrayBuffer); throws on bytes that are no such message. */
        decode: (type, bytes) => decodeIn(...split(type), bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes)),
        idText,
        idBytes,
    });
})();
