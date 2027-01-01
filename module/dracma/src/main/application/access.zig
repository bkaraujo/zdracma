//! Who uses the app and in which ledger: the roles, what the screens of access show, and what a form checks before it
//! asks the database. Who sees and writes what is decided by the database (row-level security); this only refuses
//! what need not go there. `reload` is the pause between two reloads of a session; `signup_code`, the one-use code of
//! Criar usuário. `AccessUseCase` has the use cases, over the port `directory` of where the users and the ledgers are; the
//! screens ask through `AccessFacade`.
//!
//! The public API of `access`: the files of `application/access/` are private, and the build refuses them to the rest
//! of the code (`layer`).
const cpf = @import("application/access/cpf.zig");
pub const cpfDigits = cpf.cpfDigits;
pub const maskedCpf = cpf.maskedCpf;
pub const shownCpf = cpf.shownCpf;
pub const signInText = cpf.signInText;
pub const typedCpf = cpf.typedCpf;
pub const validCpf = cpf.validCpf;
pub const validCpfText = cpf.validCpfText;
pub const validLogin = cpf.validLogin;
pub const directory = @import("application/access/directory.zig");
const facade = @import("application/access/facade.zig");
pub const AccessFacade = facade.AccessFacade;
pub const Reach = facade.Reach;
pub const Removal = facade.Removal;
pub const SignedIn = facade.SignedIn;
const form = @import("application/access/form.zig");
pub const checkInvite = form.checkInvite;
pub const checkLedgerName = form.checkLedgerName;
pub const checkNewUser = form.checkNewUser;
pub const checkRemoval = form.checkRemoval;
pub const checkSignIn = form.checkSignIn;
pub const firstName = form.firstName;
pub const trimmed = form.trimmed;
pub const reload = @import("application/access/reload.zig");
pub const signup_code = @import("application/access/signup_code.zig");
const types = @import("application/access/types.zig");
pub const Actor = types.Actor;
pub const Invitation = types.Invitation;
pub const Ledger = types.Ledger;
pub const Member = types.Member;
pub const Need = types.Need;
pub const NewUser = types.NewUser;
pub const Pending = types.Pending;
pub const Role = types.Role;
pub const Shown = types.Shown;
pub const User = types.User;
pub const cpf_len = types.cpf_len;
pub const cpf_shown_len = types.cpf_shown_len;
pub const initial_admin_cpf = types.initial_admin_cpf;
pub const invitable = types.invitable;
pub const ledger_name = types.ledger_name;
pub const ledger_name_max = types.ledger_name_max;
pub const legacy_ledger = types.legacy_ledger;
pub const login_max = types.login_max;
pub const name_max = types.name_max;
pub const password_length = types.password_length;
pub const password_min = types.password_min;
pub const test_cpf = types.test_cpf;
pub const user_name = types.user_name;
const use_case = @import("application/access/use_case.zig");
pub const AccessUseCase = use_case.AccessUseCase;
pub const IssuedCode = use_case.IssuedCode;
