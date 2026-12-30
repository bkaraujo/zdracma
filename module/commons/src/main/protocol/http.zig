//! HTTP: the server (`http/server.zig`), the client (`http/client.zig`) and the messages both speak (`http/message.zig`).
//! See `protocol/http/AGENTS.md`.
//!
//! This file is the public API, all of it. The three files above are public too, each the interface of its part; their
//! directories and `protocol/http2/` are private, and the build refuses them to `dracma` and to `commons/web` (`layer`).
const client = @import("protocol/http/client.zig");
pub const Call = client.Call;
pub const Client = client.Client;
pub const ClientConfig = client.ClientConfig;
pub const ClientError = client.ClientError;
pub const Protocol = client.Protocol;
pub const Reply = client.Reply;
pub const Spoken = client.Spoken;
const message = @import("protocol/http/message.zig");
pub const Body = message.Body;
pub const Chunked = message.Chunked;
pub const Cookie = message.Cookie;
pub const Entry = message.Entry;
pub const HeaderError = message.HeaderError;
pub const Headers = message.Headers;
pub const MediaType = message.MediaType;
pub const Method = message.Method;
pub const Param = message.Param;
pub const Request = message.Request;
pub const Response = message.Response;
pub const SameSite = message.SameSite;
pub const Status = message.Status;
pub const StreamFn = message.StreamFn;
pub const TargetError = message.TargetError;
pub const splitTarget = message.splitTarget;
const server = @import("protocol/http/server.zig");
pub const Filter = server.Filter;
pub const Handler = server.Handler;
pub const Meter = server.Meter;
pub const Minute = server.Minute;
pub const Next = server.Next;
pub const Report = server.Report;
pub const Server = server.Server;
pub const ServerConfig = server.ServerConfig;
pub const fiber_stack_kb = server.fiber_stack_kb;
pub const report_minutes = server.report_minutes;
const wire = @import("protocol/http/wire/types.zig");
pub const Limits = wire.Limits;
pub const ParseError = wire.ParseError;
