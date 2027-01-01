//! The preferences: `PreferencesUseCase`, those of the device, kept by its `SettingsStore`; `AccountPreferencesUseCase`,
//! those of the account of the user, kept by its `AccountStore` and asked by the screens through `AccountFacade`.
//!
//! The public API of `preferences` in the application: the files of `application/preferences/` are private, and the
//! build refuses them to the rest of the code (`layer`).
const account = @import("application/preferences/account.zig");
pub const AccountFacade = account.AccountFacade;
pub const AccountStore = account.AccountStore;
const store = @import("application/preferences/store.zig");
pub const SaveFn = store.SaveFn;
pub const SettingsStore = store.SettingsStore;
const use_case = @import("application/preferences/use_case.zig");
pub const AccountPreferencesUseCase = use_case.AccountPreferencesUseCase;
pub const PreferencesUseCase = use_case.PreferencesUseCase;
