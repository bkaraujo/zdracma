//! Código de cadastro of Administração, after the prototype (client mode): the CPF of who is going to sign up and Gerar
//! código; the code shows once, under the line of what was refused, in a place that is always there.
//!
//! The interface of `screens/admin/signup/`, for the rest of `screens/`.
const signups = @import("infrastructure/ui/screens/admin/signup/signup.zig");
pub const build = signups.build;
pub const settle = signups.settle;
const types = @import("infrastructure/ui/screens/admin/signup/types.zig");
pub const Signup = types.Signup;
