//! The time zone of this device: how far its clock is from UTC at an instant. Read, with no library, from the file the
//! system keeps (`/etc/localtime`, TZif, RFC 8536), or as the variable `TZ` says: a name of the zone database, the path
//! of a file, or a rule (`<-03>3`, `EST5EDT,M3.2.0,M11.1.0`). What can't be read is UTC.
//!
//! The interface of `time/zone/`, read as `time.zone`.
const parsing = @import("time/zone/rule_parser.zig");
pub const parseRule = parsing.parseRule;
const types = @import("time/zone/types.zig");
pub const Error = types.Error;
pub const Rule = types.Rule;
pub const Settings = types.Settings;
pub const Zone = types.Zone;
const zones = @import("time/zone/zone.zig");
pub const load = zones.load;
pub const parse = zones.parse;
