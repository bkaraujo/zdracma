//! The messages of the API of access between the client and the server, in Protocol Buffers (`commons/protobuf.zig`):
//! what the screens of access send and read. The server and the client both import it; neither imports the other.
//! Ids travel as their 16 bytes; a date as days since 1970-01-01.
//!
//! The interface of `wire/access_wire/`, read as `wire.access`.
const access_wire = @import("infrastructure/http/wire/access_wire/access_wire.zig");
pub const invitationFrom = access_wire.invitationFrom;
pub const invitationOf = access_wire.invitationOf;
pub const ledgerFrom = access_wire.ledgerFrom;
pub const ledgerOf = access_wire.ledgerOf;
pub const memberFrom = access_wire.memberFrom;
pub const memberOf = access_wire.memberOf;
pub const pendingFrom = access_wire.pendingFrom;
pub const pendingOf = access_wire.pendingOf;
pub const settingsFrom = access_wire.settingsFrom;
pub const settingsOf = access_wire.settingsOf;
const types = @import("infrastructure/http/wire/access_wire/types.zig");
pub const Answer = types.Answer;
pub const Credentials = types.Credentials;
pub const Error = types.Error;
pub const Invitation = types.Invitation;
pub const Invitations = types.Invitations;
pub const Invite = types.Invite;
pub const Kind = types.Kind;
pub const Ledger = types.Ledger;
pub const Ledgers = types.Ledgers;
pub const Member = types.Member;
pub const Members = types.Members;
pub const Name = types.Name;
pub const NewUser = types.NewUser;
pub const Param = types.Param;
pub const Pending = types.Pending;
pub const Pendings = types.Pendings;
pub const Refused = types.Refused;
pub const Removal = types.Removal;
pub const Role = types.Role;
pub const Session = types.Session;
pub const Setting = types.Setting;
pub const Settings = types.Settings;
