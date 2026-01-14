const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // Create the root module
    const root_module = b.createModule(.{
        .root_source_file = b.path("src/lib.zig"),
        .target = target,
        .optimize = optimize,
    });

    // Add ghostty-vt dependency (with SIMD disabled to avoid simdutf linking issues)
    if (b.lazyDependency("ghostty", .{
        .simd = false,
    })) |dep| {
        root_module.addImport("ghostty-vt", dep.module("ghostty-vt"));
    }

    // Add zig-msdf dependency
    if (b.lazyDependency("msdf", .{})) |dep| {
        root_module.addImport("msdf", dep.module("msdf"));
    }

    // Link against system libraries
    root_module.linkSystemLibrary("c", .{});

    // Add include path for SDL3 (patched version)
    root_module.addIncludePath(.{ .cwd_relative = "../SDL3-koda/include" });
    root_module.addLibraryPath(.{ .cwd_relative = "../SDL3-koda/build" });
    root_module.linkSystemLibrary("SDL3", .{});

    // Main library
    const lib = b.addLibrary(.{
        .linkage = .static,
        .name = "koda-terminal",
        .root_module = root_module,
    });

    b.installArtifact(lib);

    // Install C header
    const install_header = b.addInstallFileWithDir(
        b.path("include/koda_terminal.h"),
        .header,
        "koda_terminal.h",
    );
    b.getInstallStep().dependOn(&install_header.step);

    // Atlas generation tool
    const atlas_gen_module = b.createModule(.{
        .root_source_file = b.path("src/generate_atlas.zig"),
        .target = target,
        .optimize = optimize,
    });

    // Add zig-msdf dependency to atlas generator
    if (b.lazyDependency("msdf", .{})) |dep| {
        atlas_gen_module.addImport("msdf", dep.module("msdf"));
    }

    const atlas_gen_exe = b.addExecutable(.{
        .name = "generate-atlas",
        .root_module = atlas_gen_module,
    });

    b.installArtifact(atlas_gen_exe);

    // Add run step for atlas generation
    const run_atlas_gen = b.addRunArtifact(atlas_gen_exe);
    if (b.args) |args| {
        run_atlas_gen.addArgs(args);
    }
    const run_atlas_step = b.step("generate-atlas", "Generate MSDF font atlas from TTF");
    run_atlas_step.dependOn(&run_atlas_gen.step);

    // Unit tests
    const test_module = b.createModule(.{
        .root_source_file = b.path("src/lib.zig"),
        .target = target,
        .optimize = optimize,
    });

    // Add ghostty-vt dependency to tests (with SIMD disabled)
    if (b.lazyDependency("ghostty", .{
        .simd = false,
    })) |dep| {
        test_module.addImport("ghostty-vt", dep.module("ghostty-vt"));
    }

    // Add zig-msdf dependency to tests
    if (b.lazyDependency("msdf", .{})) |dep| {
        test_module.addImport("msdf", dep.module("msdf"));
    }

    // Link against system libraries
    test_module.linkSystemLibrary("c", .{});

    // Add SDL3 to tests
    test_module.addIncludePath(.{ .cwd_relative = "../SDL3-koda/include" });
    test_module.addLibraryPath(.{ .cwd_relative = "../SDL3-koda/build" });
    test_module.linkSystemLibrary("SDL3", .{});

    const lib_unit_tests = b.addTest(.{
        .root_module = test_module,
    });

    const run_lib_unit_tests = b.addRunArtifact(lib_unit_tests);
    const test_step = b.step("test", "Run unit tests");
    test_step.dependOn(&run_lib_unit_tests.step);
}
