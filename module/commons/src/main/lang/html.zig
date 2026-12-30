//! A typed HTML DSL: a `Builder` makes `Node`s, rendering escapes every text and attribute value, and only `raw` is
//! written as it is. Tag and attribute names are written unescaped, so they are checked: at compile time when they are
//! literals (every tag function and attribute below), at run time for `Builder.element` and `Builder.dynamicAttr`, which
//! fail with `error.InvalidName`. Void elements (the union of HTML 4 and 5) have no children and no closing tag.
//!
//! The builder keeps the first failure and goes on with empty nodes, so a page is written without `try` on every node:
//! `b.div(.{ cls("box"), b.text("hi") })`; `Builder.render` reports the failure.
//!
//! This file is the public API; the files of `lang/html/` are private.
const attributes = @import("lang/html/attributes.zig");
pub const action = attributes.action;
/// An attribute with a literal name, checked at compile time.
pub const attr = attributes.attr;
/// `class`
pub const cls = attributes.cls;
/// `data-<suffix>`, HTML 5.
pub const data = attributes.data;
/// A boolean attribute with a literal name.
pub const flag = attributes.flag;
pub const href = attributes.href;
/// `for`
pub const htmlFor = attributes.htmlFor;
pub const id = attributes.id;
/// `type`
pub const kind = attributes.kind;
pub const lang = attributes.lang;
pub const method = attributes.method;
/// `name`
pub const named = attributes.named;
pub const placeholder = attributes.placeholder;
pub const rel = attributes.rel;
pub const src = attributes.src;
/// `title`, the tooltip (the element is `Builder.title`).
pub const tooltip = attributes.tooltip;
/// `value`
pub const valued = attributes.valued;
const names = @import("lang/html/names.zig");
/// Whether a name can be of an attribute: `[A-Za-z_:@][A-Za-z0-9_:.@-]*`.
pub const isAttribute = names.isAttribute;
/// Whether a name can be of a tag: `[A-Za-z][A-Za-z0-9-]*`.
pub const isTag = names.isTag;
const types = @import("lang/html/types.zig");
pub const Attribute = types.Attribute;
pub const Builder = types.Builder;
pub const Dialect = types.Dialect;
pub const Error = types.Error;
pub const Node = types.Node;

/// `disabled`: a control that can't be used and is not submitted.
pub const disabled = attributes.flag("disabled");
/// `required`: a field the form is not submitted without.
pub const required = attributes.flag("required");
/// `checked`: a checkbox or radio button that starts marked.
pub const checked = attributes.flag("checked");
/// `selected`: the `option` that starts chosen.
pub const selected = attributes.flag("selected");
/// `readonly`: a field that can't be changed but is submitted.
pub const readonly = attributes.flag("readonly");
/// `hidden`: an element that is not shown.
pub const hidden = attributes.flag("hidden");
