//! Use cases of the access context: sign in and out, users, the ledgers of the user and who is in each. The forms are
//! checked by `application/access.zig`; who may do what is decided by the directory (the database), whose refusals come back here
//! as `Refusal`. An error of the storage goes up as it is. In the server, where the database does not know the user, the
//! use case is made for one request with its `Actor`, and checks it before anything that touches a ledger: what is done
//! is anchored in that user and that ledger.
//!
//! The interface of `access/use_case/`, for the rest of `access` and for `access.zig`, which gives it out.
const types = @import("application/access/use_case/types.zig");
pub const AccessUseCase = types.AccessUseCase;
pub const IssuedCode = types.IssuedCode;
