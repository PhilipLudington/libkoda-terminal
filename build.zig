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

    // Unit tests
    const test_module = b.createModule(.{
        .root_source_file = b.path("src/lib.zig"),
        .target = target,
        .optimize = optimize,
    });

    const lib_unit_tests = b.addTest(.{
        .root_module = test_module,
    });

    const run_lib_unit_tests = b.addRunArtifact(lib_unit_tests);
    const test_step = b.step("test", "Run unit tests");
    test_step.dependOn(&run_lib_unit_tests.step);
}
