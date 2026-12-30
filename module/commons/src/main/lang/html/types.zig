//! The types of `lang/html`. The functions are in the other files of the directory; a type names the ones that are its
//! methods, so that `builder.render()` reaches `builder.zig`.
const Allocator = @import("std").mem.Allocator;

const builders = @import("lang/html/builder.zig");
const dialects = @import("lang/html/dialect.zig");
const markup = @import("lang/html/markup.zig");

/// `InvalidName`: a tag or attribute that is not a valid name, or inline code that would close its own element.
pub const Error = error{ OutOfMemory, InvalidName };

/// An attribute; a null value renders a boolean attribute (`disabled`).
pub const Attribute = struct { name: []const u8, value: ?[]const u8 = null };

/// A piece of a page. It does not copy the texts it points to: they have to live until the page is rendered.
pub const Node = union(enum) {
    element: Element,
    text: []const u8,
    fragment: []const Node,
    /// Markup written without escaping: reviewed markup only, never data.
    raw: []const u8,

    /// `tag` and the names of the attributes are written unescaped: `Builder` checks them.
    pub const Element = struct { tag: []const u8, attributes: []const Attribute, children: []const Node };

    pub const into = markup.into;
};

/// The HTML version a page is written for: its doctype and the way the charset is declared.
pub const Dialect = enum {
    html4,
    html5,

    pub const metaCharset = dialects.metaCharset;
    pub const doctype = dialects.doctype;
};

/// The content given to an element, its attributes apart from its children.
pub const Parts = struct { attributes: []const Attribute, children: []const Node };

/// Makes the nodes of a page, in the memory of `allocator`: it frees none of them, so that should be an arena.
pub const Builder = struct {
    allocator: Allocator,
    /// The first failure; later nodes are empty.
    failed: ?Error = null,

    pub const init = builders.init;
    pub const document = builders.document;
    pub const render = builders.render;
    pub const concat = builders.concat;
    pub const text = builders.text;
    pub const raw = builders.raw;
    pub const scriptText = builders.scriptText;
    pub const styleText = builders.styleText;
    pub const fragment = builders.fragment;
    pub const each = builders.each;
    pub const when = builders.when;
    pub const element = builders.element;
    pub const dynamicAttr = builders.dynamicAttr;
    pub const record = builders.record;

    pub const a = builders.tagFn("a").call;
    pub const abbr = builders.tagFn("abbr").call;
    pub const acronym = builders.tagFn("acronym").call;
    pub const address = builders.tagFn("address").call;
    pub const area = builders.tagFn("area").call;
    pub const article = builders.tagFn("article").call;
    pub const aside = builders.tagFn("aside").call;
    pub const audio = builders.tagFn("audio").call;
    pub const b = builders.tagFn("b").call;
    pub const base = builders.tagFn("base").call;
    pub const bdo = builders.tagFn("bdo").call;
    pub const big = builders.tagFn("big").call;
    pub const blockquote = builders.tagFn("blockquote").call;
    pub const body = builders.tagFn("body").call;
    pub const br = builders.tagFn("br").call;
    pub const button = builders.tagFn("button").call;
    pub const canvas = builders.tagFn("canvas").call;
    pub const caption = builders.tagFn("caption").call;
    pub const cite = builders.tagFn("cite").call;
    pub const code = builders.tagFn("code").call;
    pub const col = builders.tagFn("col").call;
    pub const colgroup = builders.tagFn("colgroup").call;
    pub const dd = builders.tagFn("dd").call;
    pub const del = builders.tagFn("del").call;
    pub const details = builders.tagFn("details").call;
    pub const dfn = builders.tagFn("dfn").call;
    pub const dialog = builders.tagFn("dialog").call;
    pub const div = builders.tagFn("div").call;
    pub const dl = builders.tagFn("dl").call;
    pub const dt = builders.tagFn("dt").call;
    pub const em = builders.tagFn("em").call;
    pub const embed = builders.tagFn("embed").call;
    pub const fieldset = builders.tagFn("fieldset").call;
    pub const figcaption = builders.tagFn("figcaption").call;
    pub const figure = builders.tagFn("figure").call;
    pub const footer = builders.tagFn("footer").call;
    pub const form = builders.tagFn("form").call;
    pub const h1 = builders.tagFn("h1").call;
    pub const h2 = builders.tagFn("h2").call;
    pub const h3 = builders.tagFn("h3").call;
    pub const h4 = builders.tagFn("h4").call;
    pub const h5 = builders.tagFn("h5").call;
    pub const h6 = builders.tagFn("h6").call;
    pub const head = builders.tagFn("head").call;
    pub const header = builders.tagFn("header").call;
    pub const hr = builders.tagFn("hr").call;
    pub const html = builders.tagFn("html").call;
    pub const i = builders.tagFn("i").call;
    pub const iframe = builders.tagFn("iframe").call;
    pub const img = builders.tagFn("img").call;
    pub const input = builders.tagFn("input").call;
    pub const ins = builders.tagFn("ins").call;
    pub const kbd = builders.tagFn("kbd").call;
    pub const label = builders.tagFn("label").call;
    pub const legend = builders.tagFn("legend").call;
    pub const li = builders.tagFn("li").call;
    pub const link = builders.tagFn("link").call;
    pub const main = builders.tagFn("main").call;
    pub const map = builders.tagFn("map").call;
    pub const mark = builders.tagFn("mark").call;
    pub const menu = builders.tagFn("menu").call;
    pub const meta = builders.tagFn("meta").call;
    pub const meter = builders.tagFn("meter").call;
    pub const nav = builders.tagFn("nav").call;
    pub const noscript = builders.tagFn("noscript").call;
    pub const object = builders.tagFn("object").call;
    pub const ol = builders.tagFn("ol").call;
    pub const optgroup = builders.tagFn("optgroup").call;
    pub const option = builders.tagFn("option").call;
    pub const output = builders.tagFn("output").call;
    pub const p = builders.tagFn("p").call;
    pub const param = builders.tagFn("param").call;
    pub const picture = builders.tagFn("picture").call;
    pub const pre = builders.tagFn("pre").call;
    pub const progress = builders.tagFn("progress").call;
    pub const q = builders.tagFn("q").call;
    pub const rp = builders.tagFn("rp").call;
    pub const rt = builders.tagFn("rt").call;
    pub const ruby = builders.tagFn("ruby").call;
    pub const s = builders.tagFn("s").call;
    pub const samp = builders.tagFn("samp").call;
    pub const script = builders.tagFn("script").call;
    pub const section = builders.tagFn("section").call;
    pub const select = builders.tagFn("select").call;
    pub const slot = builders.tagFn("slot").call;
    pub const small = builders.tagFn("small").call;
    pub const source = builders.tagFn("source").call;
    pub const span = builders.tagFn("span").call;
    pub const strong = builders.tagFn("strong").call;
    pub const style = builders.tagFn("style").call;
    pub const sub = builders.tagFn("sub").call;
    pub const summary = builders.tagFn("summary").call;
    pub const sup = builders.tagFn("sup").call;
    pub const table = builders.tagFn("table").call;
    pub const tbody = builders.tagFn("tbody").call;
    pub const td = builders.tagFn("td").call;
    pub const template = builders.tagFn("template").call;
    pub const textarea = builders.tagFn("textarea").call;
    pub const tfoot = builders.tagFn("tfoot").call;
    pub const th = builders.tagFn("th").call;
    pub const thead = builders.tagFn("thead").call;
    pub const time = builders.tagFn("time").call;
    pub const title = builders.tagFn("title").call;
    pub const tr = builders.tagFn("tr").call;
    pub const track = builders.tagFn("track").call;
    pub const tt = builders.tagFn("tt").call;
    pub const u = builders.tagFn("u").call;
    pub const ul = builders.tagFn("ul").call;
    pub const @"var" = builders.tagFn("var").call;
    pub const video = builders.tagFn("video").call;
    pub const wbr = builders.tagFn("wbr").call;
};
