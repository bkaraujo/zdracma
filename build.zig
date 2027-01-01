const std = @import("std");
const builtin = @import("builtin");

/// The project builds only with the Zig of `~/.local/share/zig/<version>`.
const zig_version = "0.17.1";

/// The programs the build runs, the rules they apply and the tools both import by path from the root
/// (`@import("build/tools/source.zig")`).
const checks_dir = "build/module";
const rules_dir = "build/rules";
const tools_dir = "build/tools";
/// Runs the tests of a binary in parallel processes, each with its share of the files: `--shard=<k>/<n>`.
const test_runner = "build/test_runner.zig";
/// The settings of the checks (`key = value` per line), at the root of the repository.
const conf_file = "build.conf";
/// The code of the build out of the directories above, held only to `of_mutability`.
const loose_sources = [_][]const u8{ "build.zig", test_runner, "build/fontawesome/update.zig", "build/keysyms/update.zig" };
/// Organizes the `@import`s of the sources before the checks and the compilation: `organize_imports.zig` in `checks_dir`.
const organizer_file = "organize_imports.zig";
/// `-Dimports=check` (the CI) only checks that the imports are organized, without rewriting them.
const ImportsMode = enum { organize, check };
/// Overrides `conf_file` for one project: `module/<name>/src/<own_conf_dir>/<conf_file>`.
const own_conf_dir = "build";

/// Project modules under `module/<name>/src/{main,test}`. `dracma` is the only executable; the others are libraries.
/// A project sees the files of each of its `deps` as `<dep>/<path>`; a library comes before the projects that depend on it.
const Project = struct { name: []const u8, executable: bool = false, deps: []const []const u8 = &.{} };
const projects = [_]Project{
    .{ .name = "commons" },
    .{ .name = "dracma", .executable = true, .deps = &.{"commons"} },
};

/// The targets of `zig build cross`: the platforms of the client, where `dracma` has no server.
const cross_targets = [_]std.Target.Query{
    .{ .cpu_arch = .x86_64, .os_tag = .linux },
    .{ .cpu_arch = .x86_64, .os_tag = .windows },
    .{ .cpu_arch = .aarch64, .os_tag = .linux, .abi = .android },
};

/// The targets of `zig build musl`: `dracma` whole (server, standalone and client), linked statically to musl, so
/// that it runs on any Linux of its CPU (glibc or musl), needing nothing of the system.
const musl_targets = [_]std.Target.Query{
    .{ .cpu_arch = .x86_64, .os_tag = .linux, .abi = .musl },
    .{ .cpu_arch = .aarch64, .os_tag = .linux, .abi = .musl },
};

/// The AppImages of `zig build appimage`: the binary of `zig build musl`, with the type2 runtime of the AppImage project for
/// its CPU. The runtime is the one of release `20251108`, checked by its SHA-256: a new one is taken only by changing it here.
const AppImage = struct { query: std.Target.Query, cpu: []const u8, runtime_sha256: []const u8 };
const appimage_targets = [_]AppImage{
    .{ .query = musl_targets[0], .cpu = "x86_64", .runtime_sha256 = "2fca8b443c92510f1483a883f60061ad09b46b978b2631c807cd873a47ec260d" },
    .{ .query = musl_targets[1], .cpu = "aarch64", .runtime_sha256 = "00cbdfcf917cc6c0ff6d3347d59e0ca1f7f45a6df1a428a0d6d8a78664d87444" },
};
/// Where the runtimes are downloaded from, as `runtime-<cpu>`, when `-Dappimage-runtime` gives no directory.
const appimage_runtime_url = "https://github.com/AppImage/type2-runtime/releases/download/20251108";
/// What the AppImage has besides `dracma`: its `.desktop`.
const appimage_dir = "build/appimage";
/// The icon of the app, 256 by 256: the one the desktop client installs (`platform/linux/launcher.zig`).
const app_icon = "module/dracma/src/main/infrastructure/ui/platform/linux/icon.png";

/// The Docker images of `zig build docker`, for each CPU of `musl_targets`: the binary of `zig build musl` under
/// `/opt/dracma` with the messages and the `application.yaml` of the image (`build/docker/<image>.yaml`), and nothing
/// else. Run as the user 65532 (no root), with `/tmp` writable by all as `HOME`; the log goes to the console
/// (`DRACMA_LOG_FILE=-`), for `docker logs`.
const DockerImage = struct { name: []const u8, mode: []const u8, port: ?u16 = null };
const docker_images = [_]DockerImage{
    .{ .name = "server", .mode = "server", .port = 5000 },
    .{ .name = "desktop", .mode = "client" },
};
/// Has the `<image>.yaml` of each of `docker_images`, which becomes the `application.yaml` of the image.
const docker_dir = "build/docker";
/// Where the files go in the image, and its working directory.
const docker_prefix = "/opt/dracma";

/// The messages of the business, outside the sources: `application.yaml` says where they are at run time, and
/// `domain/shared/messages.zig` embeds them at compile time only to check that both languages have the same keys.
const messages_dir = "module/dracma/src/resources";
const messages_source = "domain/shared/messages.zig";
const messages_files = [_][]const u8{ "pt_BR.properties", "en_US.properties" };

/// The web client the server hands to the browser: every file of `web_dir` goes into the binary, as the list of
/// `filter.StaticFile` of `commons/web.zig` that `web_source` imports as `web_files`, each with its tag computed here.
const web_dir = "module/dracma/src/web";
const web_source = "infrastructure/http/server/web_client.zig";
/// The compiler of the sheets of `web_dir` in SCSS or Sass: the program in `checks_dir`, and its code in `commons`.
const sass_file = "sass.zig";
const sass_dir = "module/commons/src/main/lang";
/// The files of `sass_dir` the compiler is made of: a change in any of them changes the tags of the compiled sheets.
const sass_sources = [_][]const u8{
    "css.zig",       "css/properties.zig", "css/rules.zig",       "css/types.zig",      "css/values.zig",
    "scss.zig",      "scss/evaluator.zig", "scss/expression.zig", "scss/functions.zig", "scss/parser.zig",
    "scss/sass.zig", "scss/sheets.zig",    "scss/text.zig",       "scss/types.zig",     "scss/value.zig",
};
/// The tokens of the look, of the web client and of the native interface: `@embedFile("theme.css")` in `theme_source`.
const theme_sheet = "theme.css";
const theme_source = "infrastructure/ui/toolkit/theme.zig";

/// The version the screen Administração shows: `git describe` of the checkout, as `@import("build_version").text` in
/// `version_source`; `desconhecida` where git cannot tell it.
const version_source = "infrastructure/health/process/process.zig";

pub fn build(b: *std.Build) void {
    if (!std.mem.eql(u8, builtin.zig_version_string, zig_version)) {
        std.debug.panic("Zig {s} required, found {s}: use ~/.local/share/zig/{s}/zig", .{ zig_version, builtin.zig_version_string, zig_version });
    }
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    // Zig's own backend by default on x86_64: it compiles the tests in two thirds of LLVM's time. `-Dllvm=true` for a
    // debugger. Elsewhere LLVM: on aarch64 Zig's own does not finish compiling dracma, and the CI's runner runs out of memory.
    const use_llvm = b.option(bool, "llvm", "Compile with LLVM (default: only where the target is not x86_64)") orelse
        (target.result.cpu.arch != .x86_64);
    const shards = b.option(u32, "test-shards", "Processes that run the tests of a project at once (default: the CPUs)") orelse
        @as(u32, @intCast(std.Thread.getCpuCount() catch 4));
    // Off by default: it compiles the tests of each project a second time, over the instrumented sources, and runs them again.
    const coverage = b.option(bool, "coverage", "Measure the coverage in `test` too, as the CI does (default: false)") orelse false;

    const imports = b.option(ImportsMode, "imports", "organize (default) rewrites the imports of the sources; check only fails when one is not organized") orelse .organize;
    const checked = checks(b, imports);
    const test_step = b.step("test", "Run the tests");
    for (checked.tests) |check| test_step.dependOn(check);

    var libraries: Libraries = .empty;
    for (projects) |project| {
        const sources = sourceModules(b, project, target, optimize);
        addDeps(project, sources, libraries);
        if (!project.executable) libraries.put(b.allocator, project.name, sources) catch @panic("OOM");
        if (project.executable) {
            const exe = b.addExecutable(.{
                .name = project.name,
                .root_module = sources.get("main.zig").?,
                .use_llvm = use_llvm,
            });
            for (checked.run) |check| exe.step.dependOn(check);
            b.installArtifact(exe);
            // Read at run time: see `domain/messages.zig`.
            // Beside the binary, under the same relative path as in the repository, so the one `application.yaml` serves.
            b.installDirectory(.{ .source_dir = b.path(messages_dir), .install_dir = .bin, .install_subdir = messages_dir });
            b.installBinFile("application.yaml", "application.yaml");

            // The installed one, with its `application.yaml` beside it. No variable is set here: that would freeze the whole
            // environment in the cached configuration, and a `DRACMA_CONFIG` of the shell would be lost.
            const run = b.addRunFile(.{ .relative = .{ .base = .install_bin, .sub_path = exe.out_filename } });
            run.step.dependOn(b.getInstallStep());
            run.addPassthruArgs();
            b.step("run", "Run dracma (`-- server|client|standalone`)").dependOn(&run.step);
        }
        addTests(b, project, sources, libraries, checked, test_step, target, optimize, .{
            .use_llvm = use_llvm,
            .shards = @max(shards, 1),
            .coverage = coverage,
            .organized = checked.organized,
        });
    }
    addCross(b, checked, optimize);
    addMusl(b, checked, optimize);
    addAppImage(b, checked, optimize);
    addDocker(b, checked, optimize);
    addBench(b, target, checked.organized);
    addBenchApp(b, target, optimize, use_llvm, checked.organized);
}

/// `zig build bench-app`: the time of the app's frames (screens, theme), in the optimization asked; out of `test` and the CI.
fn addBenchApp(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    use_llvm: bool,
    organized: *std.Build.Step,
) void {
    var libraries: Libraries = .empty;
    for (projects[0..1]) |project| {
        const sources = sourceModules(b, project, target, optimize);
        addDeps(project, sources, libraries);
        libraries.put(b.allocator, project.name, sources) catch @panic("OOM");
    }
    const client: Project = projects[1];
    const sources = sourceModules(b, client, target, optimize);
    addDeps(client, sources, libraries);
    const root = moduleAt(b, b.path("module/dracma/src/bench/app.zig"), target, optimize, true);
    addAll(root, "", sources);
    addDepsTo(root, client, libraries);
    const exe = b.addExecutable(.{ .name = "bench-app", .root_module = root, .use_llvm = use_llvm });
    exe.step.dependOn(organized);
    const run = b.addRunArtifact(exe);
    run.setCwd(b.path("."));
    b.step("bench-app", "Time the app's frames: each screen and each theme").dependOn(&run.step);
}

/// `zig build bench`: the time of a frame of the client's renderer, always in ReleaseSafe; out of `test` and the CI.
fn addBench(b: *std.Build, target: std.Build.ResolvedTarget, organized: *std.Build.Step) void {
    // Only the files of the renderer are compiled: no library nor system one is needed.
    const client: Project = .{ .name = "dracma" };
    const sources = sourceModules(b, client, target, .ReleaseSafe);
    const root = moduleAt(b, b.path("module/dracma/src/bench/frame.zig"), target, .ReleaseSafe, true);
    addAll(root, "", sources);
    const exe = b.addExecutable(.{ .name = "bench", .root_module = root });
    exe.step.dependOn(organized);
    b.step("bench", "Time a whole frame of the client's renderer").dependOn(&b.addRunArtifact(exe).step);
}

/// `zig build cross`: `dracma` for each of `cross_targets`, installed in `zig-out/cross/<target>` so that it is generated.
/// No system library nor libc: what a platform needs of the system it loads at run time.
fn addCross(b: *std.Build, checked: Checks, optimize: std.lang.Optimize) void {
    const step = b.step("cross", "Compile dracma for every client platform");
    for (cross_targets) |query| {
        const target = b.resolveTargetQuery(query);
        const triple = query.zigTriple(b.allocator) catch @panic("OOM");
        var libraries: Libraries = .empty;
        for (projects) |project| {
            const sources = sourceModulesFrom(b, project, null, target, optimize, false);
            addDeps(project, sources, libraries);
            if (!project.executable) {
                libraries.put(b.allocator, project.name, sources) catch @panic("OOM");
                continue;
            }
            const exe = b.addExecutable(.{ .name = project.name, .root_module = sources.get("main.zig").? });
            for (checked.run) |check| exe.step.dependOn(check);
            const dir: std.Build.InstallDir = .{ .custom = b.fmt("cross/{s}", .{triple}) };
            step.dependOn(&b.addInstallArtifact(exe, .{ .dest_dir = .{ .override = dir } }).step);
        }
    }
}

/// `zig build musl`: `dracma` for each of `musl_targets` in `zig-out/musl/<target>`, with the messages and the
/// `application.yaml` beside it as in `zig-out/bin`. musl is linked statically: the binary loads no library (the
/// keyboard is read in Zig, `platform/xkb/`), so a dynamic loader is never needed.
fn addMusl(b: *std.Build, checked: Checks, optimize: std.lang.Optimize) void {
    const step = b.step("musl", "Compile dracma linked statically to musl, for x86_64 and aarch64");
    for (musl_targets) |query| {
        const exe = muslExecutable(b, checked, optimize, query);
        const triple = query.zigTriple(b.allocator) catch @panic("OOM");
        const dir: std.Build.InstallDir = .{ .custom = b.fmt("musl/{s}", .{triple}) };
        step.dependOn(&b.addInstallArtifact(exe, .{ .dest_dir = .{ .override = dir } }).step);
        const messages = b.addInstallDirectory(.{ .source_dir = b.path(messages_dir), .install_dir = dir, .install_subdir = messages_dir });
        step.dependOn(&messages.step);
        step.dependOn(&b.addInstallFileWithDir(b.path("application.yaml"), dir, "application.yaml").step);
    }
}

/// `dracma` linked statically to musl for `query`.
fn muslExecutable(b: *std.Build, checked: Checks, optimize: std.lang.Optimize, query: std.Target.Query) *std.Build.Step.Compile {
    const target = b.resolveTargetQuery(query);
    var libraries: Libraries = .empty;
    for (projects) |project| {
        const sources = sourceModulesFrom(b, project, null, target, optimize, true);
        addDeps(project, sources, libraries);
        if (!project.executable) {
            libraries.put(b.allocator, project.name, sources) catch @panic("OOM");
            continue;
        }
        const exe = b.addExecutable(.{ .name = project.name, .root_module = sources.get("main.zig").?, .linkage = .static });
        for (checked.run) |check| exe.step.dependOn(check);
        return exe;
    }
    @panic("no executable project");
}

/// `zig build appimage`: `zig-out/appimage/dracma-<cpu>.AppImage` for each of `appimage_targets`, from the binary of
/// `zig build musl` (`build/module/appimage.zig`). The AppDir: `usr/bin/` as `zig-out/bin` (`dracma`, its messages and
/// `application.yaml`), `dracma.desktop` and `dracma.png` at the root, and `AppRun` and `.DirIcon` as links to them.
/// The runtime is downloaded from `appimage_runtime_url`, or read from `-Dappimage-runtime=<dir>` (`runtime-<cpu>`);
/// `-Dappimage-cpu=x86_64|aarch64` makes only that one.
fn addAppImage(b: *std.Build, checked: Checks, optimize: std.lang.Optimize) void {
    const step = b.step("appimage", "Package dracma linked statically to musl as an AppImage, for x86_64 and aarch64");
    const runtimes = b.option([]const u8, "appimage-runtime", "Directory with runtime-<cpu> of the AppImage (default: download it)");
    const only = b.option([]const u8, "appimage-cpu", "Make only the AppImage of this CPU: x86_64 or aarch64");
    const packer = b.createModule(.{ .root_source_file = b.path(checks_dir ++ "/appimage.zig"), .target = b.graph.host });
    addAll(packer, "", tools(b));
    const tool = b.addExecutable(.{ .name = "appimage", .root_module = packer });
    tool.step.dependOn(checked.organized);
    for (appimage_targets) |appimage| {
        if (only) |cpu| if (!std.mem.eql(u8, cpu, appimage.cpu)) continue;
        const exe = muslExecutable(b, checked, optimize, appimage.query);
        const dir = b.addWriteFiles();
        _ = dir.addCopyFile(exe.getEmittedBin(), "usr/bin/dracma");
        _ = dir.addCopyFile(b.path("application.yaml"), "usr/bin/application.yaml");
        _ = dir.addCopyDirectory(b.path(messages_dir), "usr/bin/" ++ messages_dir, .{});
        _ = dir.addCopyFile(b.path(appimage_dir ++ "/dracma.desktop"), "dracma.desktop");
        _ = dir.addCopyFile(b.path(app_icon), "dracma.png");

        const pack = b.addRunArtifact(tool);
        pack.addArg(appimage.runtime_sha256);
        if (runtimes) |path| {
            pack.addFileArg(.{ .cwd_relative = b.pathJoin(&.{ path, b.fmt("runtime-{s}", .{appimage.cpu}) }) });
        } else {
            pack.addArg(b.fmt("{s}/runtime-{s}", .{ appimage_runtime_url, appimage.cpu }));
        }
        pack.addDirectoryArg(dir.getDirectory());
        const name = b.fmt("dracma-{s}.AppImage", .{appimage.cpu});
        const output = pack.addOutputFileArg(name);
        pack.addArgs(&.{ "AppRun=usr/bin/dracma", ".DirIcon=dracma.png" });
        step.dependOn(&b.addInstallFileWithDir(output, .{ .custom = "appimage" }, name).step);
    }
}

/// `zig build docker`: `zig-out/docker/dracma-<image>-<cpu>.tar` for each of `docker_images` and each CPU of
/// `musl_targets`, the image `dracma-<image>:latest` that `docker load -i` reads (`build/module/docker.zig`).
/// `-Ddocker-cpu=x86_64|aarch64` makes only those of that CPU.
fn addDocker(b: *std.Build, checked: Checks, optimize: std.lang.Optimize) void {
    const step = b.step("docker", "Package dracma linked statically to musl as Docker images of the server and the desktop");
    const only = b.option([]const u8, "docker-cpu", "Make only the Docker images of this CPU: x86_64 or aarch64");
    const packer = b.createModule(.{ .root_source_file = b.path(checks_dir ++ "/docker.zig"), .target = b.graph.host });
    addAll(packer, "", tools(b));
    const tool = b.addExecutable(.{ .name = "docker", .root_module = packer });
    tool.step.dependOn(checked.organized);
    for (musl_targets) |query| {
        const cpu = @tagName(query.cpu_arch.?);
        if (only) |wanted| if (!std.mem.eql(u8, wanted, cpu)) continue;
        const exe = muslExecutable(b, checked, optimize, query);
        for (docker_images) |image| {
            const dir = b.addWriteFiles();
            _ = dir.addCopyFile(exe.getEmittedBin(), "dracma");
            _ = dir.addCopyFile(b.path(b.fmt("{s}/{s}.yaml", .{ docker_dir, image.name })), "application.yaml");
            _ = dir.addCopyDirectory(b.path(messages_dir), messages_dir, .{});

            const pack = b.addRunArtifact(tool);
            const name = b.fmt("dracma-{s}-{s}.tar", .{ image.name, cpu });
            const output = pack.addOutputFileArg(name);
            pack.addArgs(&.{ b.fmt("dracma-{s}:latest", .{image.name}), cpu });
            pack.addDirectoryArg(dir.getDirectory());
            pack.addArgs(&.{
                docker_prefix,
                "--entrypoint=" ++ docker_prefix ++ "/dracma",
                b.fmt("--cmd={s}", .{image.mode}),
                "--env=HOME=/tmp",
                "--env=DRACMA_LOG_FILE=-",
                "--user=65532:65532",
                "--workdir=" ++ docker_prefix,
                "--dir=/tmp:1777",
            });
            if (image.port) |port| pack.addArg(b.fmt("--port={d}", .{port}));
            step.dependOn(&b.addInstallFileWithDir(output, .{ .custom = "docker" }, name).step);
        }
    }
}

/// How the tests are built and run.
/// `coverage`: `test` also measures the coverage of the project; `coverage-<name>` always does.
/// `organized`: the step that organizes the imports, which every compilation of the sources waits for.
const TestOptions = struct { use_llvm: bool, shards: u32, coverage: bool, organized: *std.Build.Step };

/// Tests of `module/<name>/src/test/all.zig`, if it exists; they import the project as `<name>`.
/// One binary, run by `options.shards` processes at once, each with its share of the files.
fn addTests(
    b: *std.Build,
    project: Project,
    sources: Modules,
    libraries: Libraries,
    checked: Checks,
    test_step: *std.Build.Step,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    options: TestOptions,
) void {
    const root = b.fmt("module/{s}/src/test/all.zig", .{project.name});
    b.root.access(b.graph.io, root, .{}) catch |err| switch (err) {
        error.FileNotFound => return,
        else => std.debug.panic("{s}: {t}", .{ root, err }),
    };
    const test_module = moduleAt(b, b.path(root), target, optimize, true);
    addAll(test_module, "", sources);
    addDepsTo(test_module, project, libraries);
    const tests = b.addTest(.{
        .name = b.fmt("{s}_tests", .{project.name}),
        .root_module = test_module,
        .use_llvm = options.use_llvm,
        .test_runner = .{ .path = b.path(test_runner), .mode = .server },
    });
    for (checked.run) |check| tests.step.dependOn(check);
    for (0..options.shards) |shard| {
        const run = b.addRunArtifact(tests);
        run.setName(b.fmt("run test {s}_tests {d}/{d}", .{ project.name, shard + 1, options.shards }));
        run.addArg(b.fmt("--shard={d}/{d}", .{ shard, options.shards }));
        // From the root, like the coverage: the drawing tests write their reference images by path.
        run.setCwd(b.path("."));
        test_step.dependOn(&run.step);
    }
    addSamples(b, project, sources, libraries, test_step, target, optimize, options);
    addDatabase(b, project, sources, libraries, target, optimize, options);
    addWeb(b, project, sources, libraries, target, optimize, options);

    const coverage = coverageRun(b, project, libraries, target, optimize, options);
    b.step(b.fmt("coverage-{s}", .{project.name}), b.fmt("Measure the branches the tests of {s} take", .{project.name})).dependOn(&coverage.step);
    if (options.coverage) test_step.dependOn(&coverage.step);
}

/// Tests of `module/<name>/src/test/samples.zig` over the private documents of `docs/sensivel`, only on the machine that
/// has them. Always run: the documents and the passwords are not inputs the cache sees.
fn addSamples(
    b: *std.Build,
    project: Project,
    sources: Modules,
    libraries: Libraries,
    test_step: *std.Build.Step,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    options: TestOptions,
) void {
    const root = b.fmt("module/{s}/src/test/samples.zig", .{project.name});
    for ([_][]const u8{ root, "docs/sensivel" }) |needed| {
        b.root.access(b.graph.io, needed, .{}) catch |err| switch (err) {
            error.FileNotFound => return,
            else => std.debug.panic("{s}: {t}", .{ needed, err }),
        };
    }
    const module = moduleAt(b, b.path(root), target, optimize, true);
    addAll(module, "", sources);
    addDepsTo(module, project, libraries);
    const tests = b.addTest(.{ .name = b.fmt("{s}_samples", .{project.name}), .root_module = module, .use_llvm = options.use_llvm });
    tests.step.dependOn(options.organized);
    const run = b.addRunArtifact(tests);
    // Run again when a document or the passwords change; the cache sees only a digest of the passwords.
    addInputs(run, treeFiles(b, "docs/sensivel"));
    const passwords = b.graph.environ_map.get(passwords_key) orelse "";
    var digest: [std.crypto.hash.sha2.Sha256.digest_length]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(passwords, &digest, .{});
    run.addFileInput(b.addWriteFiles().add("passwords", &std.fmt.bytesToHex(digest, .lower)));
    run.setCwd(b.path("."));
    test_step.dependOn(&run.step);
}

/// `zig build test-database`: the tests of `module/<name>/src/test/database.zig` against a live PostgreSQL, out of `test`
/// (most machines have no server). Always run: the server is not an input the cache sees.
fn addDatabase(
    b: *std.Build,
    project: Project,
    sources: Modules,
    libraries: Libraries,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    options: TestOptions,
) void {
    const root = b.fmt("module/{s}/src/test/database.zig", .{project.name});
    b.root.access(b.graph.io, root, .{}) catch |err| switch (err) {
        error.FileNotFound => return,
        else => std.debug.panic("{s}: {t}", .{ root, err }),
    };
    const module = moduleAt(b, b.path(root), target, optimize, true);
    addAll(module, "", sources);
    addDepsTo(module, project, libraries);
    const tests = b.addTest(.{
        .name = b.fmt("{s}_database", .{project.name}),
        .root_module = module,
        .use_llvm = options.use_llvm,
        .test_runner = .{ .path = b.path(test_runner), .mode = .server },
    });
    tests.step.dependOn(options.organized);
    const run = b.addRunArtifact(tests);
    run.has_side_effects = true;
    b.step("test-database", "Run the tests against a live PostgreSQL (DRACMA_TEST_DB_*)").dependOn(&run.step);
}

/// `zig build test-web`: the tests of `module/<name>/src/test/web.zig`, the web client in a browser driven by WebDriver, out
/// of `test` (most machines have no driver). Always run: the browser is not an input the cache sees.
fn addWeb(
    b: *std.Build,
    project: Project,
    sources: Modules,
    libraries: Libraries,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    options: TestOptions,
) void {
    const root = b.fmt("module/{s}/src/test/web.zig", .{project.name});
    b.root.access(b.graph.io, root, .{}) catch |err| switch (err) {
        error.FileNotFound => return,
        else => std.debug.panic("{s}: {t}", .{ root, err }),
    };
    const module = moduleAt(b, b.path(root), target, optimize, true);
    addAll(module, "", sources);
    addDepsTo(module, project, libraries);
    const tests = b.addTest(.{
        .name = b.fmt("{s}_web", .{project.name}),
        .root_module = module,
        .use_llvm = options.use_llvm,
        .test_runner = .{ .path = b.path(test_runner), .mode = .server },
    });
    tests.step.dependOn(options.organized);
    const run = b.addRunArtifact(tests);
    run.has_side_effects = true;
    b.step("test-web", "Run the web client in a browser (DRACMA_WEBDRIVER, host:port of chromedriver)").dependOn(&run.step);
}

/// Read by `module/<name>/src/test/samples.zig` to open the locked documents.
const passwords_key = "DRACMA_PDF_PASSWORDS";

/// The files under `dir_path`, for a step that reads them by the path of the directory, which the cache does not look
/// into. The build is configured again when a folder changes, so a new file is seen.
fn treeFiles(b: *std.Build, dir_path: []const u8) []const std.Build.LazyPath {
    const io = b.graph.io;
    const dir = b.root.openDir(io, dir_path, .{ .iterate = true }) catch |err| std.debug.panic("{s}: {t}", .{ dir_path, err });
    defer dir.close(io);
    b.dependOnDirectoryContents(b.path(dir_path));

    var result: std.ArrayList(std.Build.LazyPath) = .empty;
    var walker = dir.walk(b.allocator) catch @panic("OOM");
    defer walker.deinit();
    while (walker.next(io) catch |err| std.debug.panic("{s}: {t}", .{ dir_path, err })) |item| {
        const path = b.path(b.fmt("{s}/{s}", .{ dir_path, item.path }));
        switch (item.kind) {
            .directory => b.dependOnDirectoryContents(path),
            .file => result.append(b.allocator, path) catch @panic("OOM"),
            else => {},
        }
    }
    return result.items;
}

fn addInputs(run: *std.Build.Step.Run, files: []const std.Build.LazyPath) void {
    for (files) |file| run.addFileInput(file);
}

/// The coverage check of a project: its tests, built from the sources with every branch instrumented by
/// `build/module/coverage_instrument.zig`, run by `build/module/coverage.zig`, which fails below `coverage` of `build.conf`.
fn coverageRun(
    b: *std.Build,
    project: Project,
    libraries: Libraries,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    options: TestOptions,
) *std.Build.Step.Run {
    const host = b.graph.host;
    const source_dir = b.fmt("module/{s}/src/main", .{project.name});
    const instrumenter = b.addExecutable(.{ .name = "coverage_instrument", .root_module = b.createModule(.{
        .root_source_file = b.path(checks_dir ++ "/coverage_instrument.zig"),
        .target = host,
    }) });
    addAll(instrumenter.root_module, "", tools(b));
    const instrument = b.addRunArtifact(instrumenter);
    instrument.step.dependOn(options.organized);
    instrument.addDirectoryArg(b.path(source_dir));
    // A directory argument is cached by its path, not by what is in it.
    addInputs(instrument, treeFiles(b, source_dir));
    const instrumented = instrument.addOutputDirectoryArg(b.fmt("instrumented-{s}", .{project.name}));

    const probe = moduleAt(b, b.path(tools_dir ++ "/coverage_probe.zig"), target, optimize, true);
    const sources = sourceModulesFrom(b, project, instrumented, target, optimize, true);
    addDeps(project, sources, libraries);
    for (sources.values()) |source| source.addImport("coverage_probe", probe);
    const test_module = moduleAt(b, b.path(b.fmt("module/{s}/src/test/all.zig", .{project.name})), target, optimize, true);
    addAll(test_module, "", sources);
    addDepsTo(test_module, project, libraries);
    const tests = b.addTest(.{
        .name = b.fmt("{s}_coverage_tests", .{project.name}),
        .root_module = test_module,
        .use_llvm = options.use_llvm,
        .test_runner = .{ .path = b.path(test_runner), .mode = .server },
    });

    const checker = b.addExecutable(.{ .name = "coverage", .root_module = b.createModule(.{
        .root_source_file = b.path(checks_dir ++ "/coverage.zig"),
        .target = host,
    }) });
    addAll(checker.root_module, "", tools(b));
    const run = b.addRunArtifact(checker);
    run.addFileArg(b.path(conf_file));
    addOwnConf(b, run, project);
    run.addArg(source_dir);
    run.addFileArg(instrumented.path(b, "branches.tsv"));
    _ = run.addOutputFileArg(b.fmt("hits-{s}", .{project.name}));
    run.addArtifactArg(tests);
    run.addArg(b.fmt("{d}", .{options.shards}));
    run.setCwd(b.path("."));
    return run;
}

/// Makes `run` depend on the settings of the project, if it has them.
fn addOwnConf(b: *std.Build, run: *std.Build.Step.Run, project: Project) void {
    const io = b.graph.io;
    const source_dir = b.fmt("module/{s}/src", .{project.name});
    const own_dir = b.fmt("{s}/{s}", .{ source_dir, own_conf_dir });
    b.root.access(io, own_dir, .{}) catch |err| switch (err) {
        // To see the directory when it is created.
        error.FileNotFound => return b.dependOnDirectoryContents(b.path(source_dir)),
        else => std.debug.panic("{s}: {t}", .{ own_dir, err }),
    };
    b.dependOnDirectoryContents(b.path(own_dir));
    const own = b.fmt("{s}/{s}", .{ own_dir, conf_file });
    b.root.access(io, own, .{}) catch |err| switch (err) {
        error.FileNotFound => return,
        else => std.debug.panic("{s}: {t}", .{ own, err }),
    };
    run.addFileInput(b.path(own));
}

/// Modules by the name others import them with; for the sources of a project, the path from its `src/main`.
const Modules = std.array_hash_map.String(*std.Build.Module);

fn addAll(into: *std.Build.Module, prefix: []const u8, modules: Modules) void {
    const b = into.owner;
    for (modules.keys(), modules.values()) |name, imported| {
        into.addImport(b.fmt("{s}{s}", .{ prefix, name }), imported);
    }
}

/// The modules of a library the other projects see. The private ones stay out, also because the names each module can
/// import go to the compiler in a file it refuses over 10 MiB.
fn publicOf(b: *std.Build, library: Modules) Modules {
    var result: Modules = .empty;
    for (library.keys(), library.values()) |name, module| {
        if (!isPrivate(b, library, name)) result.put(b.allocator, name, module) catch @panic("OOM");
    }
    return result;
}

/// A `<name>/` beside a `<name>.zig` is private to the library: the others see only `<name>.zig`.
fn isPrivate(b: *std.Build, library: Modules, name: []const u8) bool {
    for (name, 0..) |char, at| {
        if (char == '/' and library.contains(b.fmt("{s}.zig", .{name[0..at]}))) return true;
    }
    return false;
}

/// The sources of each library, by the name of its project.
const Libraries = std.array_hash_map.String(Modules);

/// Every file of `sources` sees the files of the libraries `project` depends on.
fn addDeps(project: Project, sources: Modules, libraries: Libraries) void {
    for (sources.values()) |source| addDepsTo(source, project, libraries);
    if (sources.get(web_source)) |web| addWebFiles(web, libraries.get("commons").?);
    if (sources.get(version_source)) |file| addVersion(file);
}

fn addVersion(into: *std.Build.Module) void {
    const b = into.owner;
    const described = switch (b.runFallible(&.{ "git", "describe", "--always", "--dirty", "--tags" }, .{ .stderr_behavior = .ignore })) {
        .success => |out| std.mem.trim(u8, out, " \n\r"),
        else => "",
    };
    const text = if (described.len == 0) "desconhecida" else described;
    const files = b.addWriteFiles();
    const source = b.fmt("//! Generated by `build.zig`: `git describe` of the checkout.\npub const text = \"{f}\";\n", .{std.zig.fmtString(text)});
    const generated = b.createModule(.{
        .root_source_file = files.add("build_version.zig", source),
        .target = into.resolved_target,
        .optimize = into.optimize,
    });
    into.addImport("build_version", generated);
}

/// The program that compiles the sheets, and what the CSS of any of them comes from.
const Sheets = struct { compiler: *std.Build.Step.Compile, inputs: []const std.Build.LazyPath, sources: []const u8 };

fn isSheet(name: []const u8) bool {
    return std.mem.endsWith(u8, name, ".scss") or std.mem.endsWith(u8, name, ".sass");
}

/// Of the files `names` of `web_dir`: the sheets and the code of the compiler, for the tags to change with either.
fn sheetsOf(b: *std.Build, names: []const []const u8) Sheets {
    const io = b.graph.io;
    var paths: std.ArrayList([]const u8) = .empty;
    for (names) |name| {
        if (isSheet(name)) paths.append(b.allocator, b.fmt("{s}/{s}", .{ web_dir, name })) catch @panic("OOM");
    }
    var inputs: std.ArrayList(std.Build.LazyPath) = .empty;
    for (paths.items) |path| inputs.append(b.allocator, b.path(path)) catch @panic("OOM");
    if (paths.items.len > 0) for (sass_sources) |name| paths.append(b.allocator, b.fmt("{s}/{s}", .{ sass_dir, name })) catch @panic("OOM");
    var sources: std.Io.Writer.Allocating = .init(b.allocator);
    for (paths.items) |path| {
        b.dependOnFileContents(b.path(path));
        const dir = b.root.openDir(io, std.fs.path.dirname(path).?, .{}) catch |err| std.debug.panic("{s}: {t}", .{ path, err });
        defer dir.close(io);
        const bytes = dir.readFileAlloc(io, std.fs.path.basename(path), b.allocator, .limited(16 << 20)) catch |err| std.debug.panic("{s}: {t}", .{ path, err });
        sources.writer.print("{s}\x00{s}\x00", .{ path, bytes }) catch @panic("OOM");
    }
    const module = b.createModule(.{ .root_source_file = b.path(checks_dir ++ "/" ++ sass_file), .target = b.graph.host });
    addSass(module);
    return .{ .compiler = b.addExecutable(.{ .name = "sass", .root_module = module }), .inputs = inputs.items, .sources = sources.written() };
}

/// The compiler of `commons`, which `build/module/sass.zig` runs, for the machine that builds.
fn addSass(into: *std.Build.Module) void {
    const b = into.owner;
    const sources = sourceModules(b, projects[0], b.graph.host, .Debug);
    into.addImport(sass_dir ++ "/scss.zig", sources.get("lang/scss.zig").?);
}

/// The font of the native interface, which the web client draws with too.
const web_fonts_dir = "module/dracma/src/main/infrastructure/ui/gfx/font";
const web_fonts = [_][]const u8{ "LiberationSans-Regular.ttf", "LiberationSans-Bold.ttf" };

/// `@import("web_files")` in `web_source`: a generated file whose `files` lists the files of `web_dir`, sorted by name, the
/// fonts of the native interface and `messages.js`, each embedded and with the first half of its SHA-256 as the tag. The
/// tags and `messages.js` are made here because the compiler takes most of a minute to do it at compile time.
fn addWebFiles(into: *std.Build.Module, commons: Modules) void {
    const b = into.owner;
    const io = b.graph.io;
    const dir = b.root.openDir(io, web_dir, .{ .iterate = true }) catch |err| std.debug.panic("{s}: {t}", .{ web_dir, err });
    defer dir.close(io);
    b.dependOnDirectoryContents(b.path(web_dir));

    var names: std.ArrayList([]const u8) = .empty;
    var walker = dir.walk(b.allocator) catch @panic("OOM");
    defer walker.deinit();
    while (walker.next(io) catch |err| std.debug.panic("{s}: {t}", .{ web_dir, err })) |item| {
        if (item.kind == .directory) b.dependOnDirectoryContents(b.path(b.fmt("{s}/{s}", .{ web_dir, item.path })));
        if (item.kind == .file) names.append(b.allocator, b.dupe(item.path)) catch @panic("OOM");
    }
    std.mem.sort([]const u8, names.items, {}, lessThan);

    const files = b.addWriteFiles();
    const sheets = sheetsOf(b, names.items);
    var source: std.Io.Writer.Allocating = .init(b.allocator);
    const out = &source.writer;
    out.writeAll("//! Generated by `build.zig` from `" ++ web_dir ++ "`.\n" ++
        "const web = @import(\"commons/web.zig\");\n\npub const files = [_]web.filter.StaticFile{\n") catch @panic("OOM");
    for (names.items) |name| {
        if (isSheet(name)) {
            // One only others use has no CSS of its own.
            if (std.fs.path.basename(name)[0] == '_') continue;
            const made = b.fmt("{s}.css", .{name[0 .. name.len - ".scss".len]});
            for (names.items) |other| if (std.mem.eql(u8, other, made)) std.debug.panic("{s}: both {s} and {s}", .{ web_dir, name, made });
            const run = b.addRunArtifact(sheets.compiler);
            run.addDirectoryArg(b.path(web_dir));
            run.addArg(name);
            _ = files.addCopyFile(run.addOutputFileArg(std.fs.path.basename(made)), made);
            addInputs(run, sheets.inputs);
            // The CSS isn't made yet: the tag is that of all it comes from.
            writeWebFile(out, made, sheets.sources) catch @panic("OOM");
            continue;
        }
        // The tag is computed here: without this a changed file would keep the tag of the one before.
        b.dependOnFileContents(b.path(b.fmt("{s}/{s}", .{ web_dir, name })));
        const bytes = dir.readFileAlloc(io, name, b.allocator, .limited(64 << 20)) catch |err| std.debug.panic("{s}/{s}: {t}", .{ web_dir, name, err });
        _ = files.addCopyFile(b.path(b.fmt("{s}/{s}", .{ web_dir, name })), name);
        writeWebFile(out, name, bytes) catch @panic("OOM");
    }
    const messages = messagesScript(b);
    const fonts = b.root.openDir(io, web_fonts_dir, .{}) catch |err| std.debug.panic("{s}: {t}", .{ web_fonts_dir, err });
    defer fonts.close(io);
    for (web_fonts) |name| {
        const path = b.fmt("{s}/{s}", .{ web_fonts_dir, name });
        b.dependOnFileContents(b.path(path));
        const bytes = fonts.readFileAlloc(io, name, b.allocator, .limited(4 << 20)) catch |err| std.debug.panic("{s}: {t}", .{ path, err });
        _ = files.addCopyFile(b.path(path), name);
        writeWebFile(out, name, bytes) catch @panic("OOM");
    }
    _ = files.add("messages.js", messages);
    writeWebFile(out, "messages.js", messages) catch @panic("OOM");
    out.writeAll("};\n") catch @panic("OOM");
    const generated = b.createModule(.{
        .root_source_file = files.add("web_files.zig", source.written()),
        .target = into.resolved_target,
        .optimize = into.optimize,
    });
    generated.addImport("commons/web.zig", commons.get("web.zig").?);
    into.addImport("web_files", generated);
}

fn lessThan(_: void, left: []const u8, right: []const u8) bool {
    return std.mem.order(u8, left, right) == .lt;
}

/// The entry of the file `name` in the list of `web_files`.
fn writeWebFile(out: *std.Io.Writer, name: []const u8, bytes: []const u8) std.Io.Writer.Error!void {
    var digest: [std.crypto.hash.sha2.Sha256.digest_length]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(bytes, &digest, .{});
    try out.print("    .{{ .name = \"{f}\", .bytes = @embedFile(\"{f}\"), .etag = \"\\\"{x}\\\"\" }},\n", .{
        std.zig.fmtString(name), std.zig.fmtString(name), digest[0 .. digest.len / 2],
    });
}

/// `messages.js`: the messages of the business in Portuguese as `const Messages = {key: text, ...}`, for the web client.
fn messagesScript(b: *std.Build) []const u8 {
    const io = b.graph.io;
    const name = messages_files[0];
    const path = messages_dir ++ "/" ++ name;
    b.dependOnFileContents(b.path(path));
    const dir = b.root.openDir(io, messages_dir, .{}) catch |err| std.debug.panic("{s}: {t}", .{ messages_dir, err });
    defer dir.close(io);
    const text = dir.readFileAlloc(io, name, b.allocator, .limited(1 << 20)) catch |err| std.debug.panic("{s}: {t}", .{ path, err });
    var script: std.Io.Writer.Allocating = .init(b.allocator);
    writeMessages(&script.writer, text) catch @panic("OOM");
    return script.written();
}

fn writeMessages(out: *std.Io.Writer, text: []const u8) std.Io.Writer.Error!void {
    try out.writeAll("\"use strict\";\n// Generated by `build.zig` from the messages of the business.\nconst Messages = Object.freeze({\n");
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t\r");
        if (line.len == 0 or line[0] == '#' or line[0] == '!') continue;
        const equals = std.mem.indexOfScalar(u8, line, '=') orelse std.debug.panic("a message without `=`: {s}", .{line});
        try out.writeAll("    ");
        try writeQuoted(out, std.mem.trim(u8, line[0..equals], " \t"));
        try out.writeAll(": ");
        try writeQuoted(out, std.mem.trim(u8, line[equals + 1 ..], " \t"));
        try out.writeAll(",\n");
    }
    try out.writeAll("});\n");
}

/// `text` as a JavaScript string literal.
fn writeQuoted(out: *std.Io.Writer, text: []const u8) std.Io.Writer.Error!void {
    try out.writeByte('"');
    for (text) |char| switch (char) {
        '"' => try out.writeAll("\\\""),
        '\\' => try out.writeAll("\\\\"),
        '<' => try out.writeAll("\\u003c"),
        0...0x1f => try out.print("\\u{x:0>4}", .{char}),
        else => try out.writeByte(char),
    };
    try out.writeByte('"');
}

fn addDepsTo(into: *std.Build.Module, project: Project, libraries: Libraries) void {
    for (project.deps) |dep| addAll(into, into.owner.fmt("{s}/", .{dep}), publicOf(into.owner, libraries.get(dep).?));
}

/// `organized`: the organizer of the imports, which the checks, their tests and every compilation of the sources wait for.
const Checks = struct { run: []const *std.Build.Step, tests: []const *std.Build.Step, organized: *std.Build.Step };

/// The files of `tools_dir`, as modules for the machine that compiles, named by their path and each importing the others.
/// libc for `coverage_probe.zig`, which writes with it.
fn tools(b: *std.Build) Modules {
    return directoryModules(b, tools_dir, .empty);
}

/// The files of `rules_dir`, the same way, each also importing the `tools`.
fn rules(b: *std.Build, shared: Modules) Modules {
    return directoryModules(b, rules_dir, shared);
}

/// The `.zig` files of `dir_path` as modules named by their path, each importing the others and all of `base`.
fn directoryModules(b: *std.Build, dir_path: []const u8, base: Modules) Modules {
    const io = b.graph.io;
    const dir = b.root.openDir(io, dir_path, .{ .iterate = true }) catch |err| std.debug.panic("{s}: {t}", .{ dir_path, err });
    defer dir.close(io);
    b.dependOnDirectoryContents(b.path(dir_path));

    var result: Modules = .empty;
    var items = dir.iterate();
    while (items.next(io) catch |err| std.debug.panic("{s}: {t}", .{ dir_path, err })) |item| {
        if (!std.mem.endsWith(u8, item.name, ".zig")) continue;
        const source = b.path(b.fmt("{s}/{s}", .{ dir_path, item.name }));
        const created = b.createModule(.{ .root_source_file = source, .target = b.graph.host, .link_libc = true });
        result.put(b.allocator, b.fmt("{s}/{s}", .{ dir_path, item.name }), created) catch @panic("OOM");
    }
    for (result.values()) |importer| {
        addAll(importer, "", base);
        for (result.keys(), result.values()) |name, imported| {
            if (importer != imported) importer.addImport(name, imported);
        }
    }
    return result;
}

/// Every `build/module/build.<name>.zig` is a group of rules, run before compiling as `<name> <build.conf> <module>/src/main...`:
/// it runs the rules of `build/rules` it lists over each file, once, and a non-zero exit fails the build.
/// `zig build <name>` runs it alone. The other files of `build/module`, the rules and the tools are only built for
/// their tests, or run by the coverage check.
fn checks(b: *std.Build, imports: ImportsMode) Checks {
    const io = b.graph.io;
    const shared = tools(b);
    const ruleset = rules(b, shared);
    const dir = b.root.openDir(io, checks_dir, .{ .iterate = true }) catch |err| std.debug.panic("{s}: {t}", .{ checks_dir, err });
    defer dir.close(io);
    b.dependOnDirectoryContents(b.path(checks_dir));

    var run: std.ArrayList(*std.Build.Step) = .empty;
    var tests: std.ArrayList(*std.Build.Step) = .empty;
    // A directory argument is cached by its path, not by what is in it: each check depends on the files.
    var sources: std.ArrayList(std.Build.LazyPath) = .empty;
    for (projects) |project| {
        sources.appendSlice(b.allocator, treeFiles(b, b.fmt("module/{s}/src/main", .{project.name}))) catch @panic("OOM");
    }
    const build_sources = std.mem.concat(b.allocator, std.Build.LazyPath, &.{
        treeFiles(b, checks_dir), treeFiles(b, rules_dir), treeFiles(b, tools_dir),
    }) catch @panic("OOM");
    for ([_]Modules{ shared, ruleset }) |library| {
        for (library.values()) |module| {
            tests.append(b.allocator, &b.addRunArtifact(b.addTest(.{ .root_module = module })).step) catch @panic("OOM");
        }
    }
    var organizer: ?*std.Build.Module = null;
    var items = dir.iterate();
    while (items.next(io) catch |err| std.debug.panic("{s}: {t}", .{ checks_dir, err })) |item| {
        if (!std.mem.endsWith(u8, item.name, ".zig")) continue;
        // Built for the machine that compiles, not for the target.
        const source = b.path(b.fmt("{s}/{s}", .{ checks_dir, item.name }));
        const checker = b.createModule(.{ .root_source_file = source, .target = b.graph.host, .link_libc = true });
        addAll(checker, "", shared);
        addAll(checker, "", ruleset);
        if (std.mem.eql(u8, item.name, sass_file)) addSass(checker);
        tests.append(b.allocator, &b.addRunArtifact(b.addTest(.{ .root_module = checker })).step) catch @panic("OOM");
        if (std.mem.eql(u8, item.name, organizer_file)) organizer = checker;
        if (!std.mem.startsWith(u8, item.name, "build.")) continue;
        const name = b.dupe(item.name["build.".len .. item.name.len - ".zig".len]);
        const check = b.addRunArtifact(b.addExecutable(.{ .name = name, .root_module = checker }));
        const mutability = std.mem.eql(u8, name, "of_mutability");
        // It follows the types into Zig's `std`.
        if (mutability) check.addPrefixedDirectoryArg("--std=", .zig_lib);
        check.addFileArg(b.path(conf_file));
        // Only the application's own code: not the tests, the build tools or the dependencies.
        for (projects) |project| {
            check.addDirectoryArg(b.path(b.fmt("module/{s}/src/main", .{project.name})));
            addOwnConf(b, check, project);
        }
        addInputs(check, sources.items);
        // `code_paths` also reads the documents of the features and the web client.
        if (std.mem.eql(u8, name, "of_business")) {
            addInputs(check, treeFiles(b, "docs/features"));
            addInputs(check, treeFiles(b, web_dir));
        }
        if (mutability) addEverySource(b, check, build_sources);
        // The imports of the build itself are held to the same rule, and only to it: its code has other limits.
        if (std.mem.eql(u8, name, "of_architecture")) {
            check.addArg("--");
            check.addDirectoryArg(b.path(checks_dir));
            check.addDirectoryArg(b.path(rules_dir));
            check.addDirectoryArg(b.path(tools_dir));
            addInputs(check, build_sources);
        }
        b.step(name, b.fmt("Run the {s} check", .{name})).dependOn(&check.step);
        run.append(b.allocator, &check.step) catch @panic("OOM");
    }
    const organized = organizeImports(b, organizer orelse std.debug.panic("{s}/{s} not found", .{ checks_dir, organizer_file }), imports);
    // The checks and the tests of the build read the sources the organizer may rewrite: they wait for it.
    for (run.items) |step| step.dependOn(organized);
    for (tests.items) |step| step.dependOn(organized);
    return .{ .run = run.items, .tests = tests.items, .organized = organized };
}

/// Gives `check` also the tests and the benches of the projects and the build itself: a `var` is held to the same rule everywhere.
fn addEverySource(b: *std.Build, check: *std.Build.Step.Run, build_sources: []const std.Build.LazyPath) void {
    for (projects) |project| {
        for ([_][]const u8{ "test", "bench" }) |kind| {
            const dir = b.fmt("module/{s}/src/{s}", .{ project.name, kind });
            b.root.access(b.graph.io, dir, .{}) catch |err| switch (err) {
                error.FileNotFound => continue,
                else => std.debug.panic("{s}: {t}", .{ dir, err }),
            };
            check.addDirectoryArg(b.path(dir));
            addInputs(check, treeFiles(b, dir));
        }
    }
    addInputs(check, build_sources);
    for ([_][]const u8{ checks_dir, rules_dir, tools_dir }) |dir| check.addDirectoryArg(b.path(dir));
    for (loose_sources) |file| check.addFileArg(b.path(file));
}

/// `build/module/organize_imports.zig` over the sources of every project (`src/main`, `src/test`, `src/bench`) and of
/// the build (`build/module`, `build/rules`, `build/tools`): it puts the opening imports in order and moves into a
/// function an import only it uses (`AGENTS.md`). It rewrites the files; with `-Dimports=check` it only fails.
/// `zig build imports` runs it alone.
fn organizeImports(b: *std.Build, module: *std.Build.Module, imports: ImportsMode) *std.Build.Step {
    const io = b.graph.io;
    const run = b.addRunArtifact(b.addExecutable(.{ .name = "organize_imports", .root_module = module }));
    if (imports == .check) run.addArg("--check");
    run.addFileArg(b.path(conf_file));
    var dirs: std.ArrayList([]const u8) = .empty;
    for (projects) |project| {
        for ([_][]const u8{ "main", "test", "bench" }) |kind| {
            const dir = b.fmt("module/{s}/src/{s}", .{ project.name, kind });
            b.root.access(io, dir, .{}) catch |err| switch (err) {
                error.FileNotFound => continue,
                else => std.debug.panic("{s}: {t}", .{ dir, err }),
            };
            dirs.append(b.allocator, dir) catch @panic("OOM");
        }
        addOwnConf(b, run, project);
    }
    dirs.appendSlice(b.allocator, &.{ checks_dir, rules_dir, tools_dir }) catch @panic("OOM");
    for (dirs.items) |dir| {
        run.addDirectoryArg(b.path(dir));
        // A directory argument is cached by its path, not by what is in it.
        addInputs(run, treeFiles(b, dir));
    }
    b.step("imports", "Organize the imports of the sources").dependOn(&run.step);
    return &run.step;
}

/// One module per file of `module/<name>/src/main`, named by its path from there, each importing all the others:
/// `@import("ui/ui.zig")` is the same from any file of the project.
fn sourceModules(b: *std.Build, project: Project, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize) Modules {
    return sourceModulesFrom(b, project, null, target, optimize, true);
}

/// `sourceModules` reading the files from `root` when given: the instrumented copy of the project, which has the same files.
fn sourceModulesFrom(
    b: *std.Build,
    project: Project,
    root: ?std.Build.LazyPath,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    native: bool,
) Modules {
    const io = b.graph.io;
    const source_dir = b.fmt("module/{s}/src/main", .{project.name});
    var result: Modules = .empty;

    const dir = b.root.openDir(io, source_dir, .{ .iterate = true }) catch |err| std.debug.panic("{s}: {t}", .{ source_dir, err });
    defer dir.close(io);
    b.dependOnDirectoryContents(b.path(source_dir));

    var walker = dir.walk(b.allocator) catch @panic("OOM");
    defer walker.deinit();
    while (walker.next(io) catch |err| std.debug.panic("{s}: {t}", .{ source_dir, err })) |item| {
        if (item.kind == .directory) {
            b.dependOnDirectoryContents(b.path(b.fmt("{s}/{s}", .{ source_dir, item.path })));
        } else if (std.mem.endsWith(u8, item.path, ".zig")) {
            const name = b.dupe(item.path);
            const file = if (root) |from| from.path(b, name) else b.path(b.fmt("{s}/{s}", .{ source_dir, name }));
            const created = moduleAt(b, file, target, optimize, native);
            if (std.mem.eql(u8, name, messages_source)) addMessages(b, created);
            if (std.mem.eql(u8, name, theme_source)) created.addAnonymousImport(theme_sheet, .{ .root_source_file = b.path(web_dir ++ "/" ++ theme_sheet) });
            result.put(b.allocator, name, created) catch @panic("OOM");
        }
    }

    for (result.keys(), result.values()) |importer_name, importer| {
        for (result.keys(), result.values()) |name, imported| {
            if (importer != imported and sees(b, result, importer_name, name)) importer.addImport(name, imported);
        }
    }
    return result;
}

/// Whether the file `importer` of a project may import `name`. The folder of a context of `domain/` or `application/`
/// (the outermost `P/` beside a `P.zig`) is seen only by its files and by `P.zig`, and in `infrastructure/`, which has
/// folders inside folders, so is each of them; the tests see them all. It also keeps the list of names each module can
/// import under the 10 MiB the compiler refuses (`publicOf`).
fn sees(b: *std.Build, project: Modules, importer: []const u8, name: []const u8) bool {
    const nested = std.mem.startsWith(u8, name, "infrastructure/");
    if (!nested and !std.mem.startsWith(u8, name, "domain/") and !std.mem.startsWith(u8, name, "application/")) return true;
    for (name, 0..) |char, at| {
        if (char != '/') continue;
        const interface = b.fmt("{s}.zig", .{name[0..at]});
        if (!project.contains(interface)) continue;
        const inside = std.mem.eql(u8, importer, interface) or std.mem.startsWith(u8, importer, name[0 .. at + 1]);
        if (!inside) return false;
        if (!nested) return true;
    }
    return true;
}

/// `@embedFile("pt_BR.properties")` in the module that checks the messages: the files are outside its directory.
fn addMessages(b: *std.Build, module: *std.Build.Module) void {
    inline for (messages_files) |file| {
        module.addAnonymousImport(file, .{ .root_source_file = b.path(messages_dir ++ "/" ++ file) });
    }
}

/// No system library and no Zig package. Not `native`, a module of `cross`: no libc.
fn moduleAt(
    b: *std.Build,
    root: std.Build.LazyPath,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    native: bool,
) *std.Build.Module {
    const result = b.createModule(.{
        .root_source_file = root,
        .target = target,
        .optimize = optimize,
        .link_libc = native,
    });
    return result;
}
