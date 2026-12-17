//! https://github.com/vapoursynth/vapoursynth/blob/master/include/VSScript4.h

const vs = @import("vapoursynth4.zig");

/// Supported VSScript API 4 versions.
pub const ApiVersion = enum(c_int) {
    v4_1 = vs.makeVersion(4, 1),
    v4_2 = vs.makeVersion(4, 2),
    v4_3 = vs.makeVersion(4, 3),
    v4_4 = vs.makeVersion(4, 4),

    pub const latest: ApiVersion = .v4_4;

    pub fn minor(self: ApiVersion) c_int {
        return @backingInt(self) & 0xFFFF;
    }

    pub fn atLeast(self: ApiVersion, min: ApiVersion) bool {
        return @backingInt(self) >= @backingInt(min);
    }
};

pub const VSSCRIPT_API_MAJOR: c_int = 4;
pub const VSSCRIPT_API_MINOR: c_int = ApiVersion.latest.minor();
pub const VSSCRIPT_API_VERSION: c_int = @backingInt(ApiVersion.latest);

pub const VSScript = opaque {};

/// Flags passed to the Ex variants (added in VSScript API 4.4).
pub const ScriptGetFlags = packed struct(c_int) {
    /// Return nodes and frames with the residency the script gave them.
    allow_gpu_resident: bool = false,
    _padding: u31 = 0,
};

pub const API = extern struct {
    /// Returns the highest supported VSSCRIPT_API_VERSION
    getAPIVersion: ?*const fn () callconv(.c) c_int,
    /// Convenience function for retrieving a VSAPI pointer without having to use the VapourSynth library.
    /// Pass the minimum `vs.ApiVersion` you need (e.g. `@backingInt(vs.ApiVersion.v4_1)` for pre-R82 cores, or `vs.VAPOURSYNTH_API_VERSION` for 4.3+).
    getVSAPI: ?*const fn (version: c_int) callconv(.c) ?*const vs.API,
    /// Providing a pre-created core is useful for setting core creation flags, log callbacks, preload specific plugins and many other things.
    /// You must create a VSScript object before evaluating a script. Always takes ownership of the core even on failure. Returns NULL on failure.
    /// Pass NULL to have a core automatically created with the default options.
    createScript: ?*const fn (core: ?*vs.Core) callconv(.c) ?*VSScript,
    /// The core is valid as long as the environment exists, return NULL on error
    getCore: ?*const fn (handle: ?*VSScript) callconv(.c) ?*vs.Core,
    /// Evaluates a script passed in the buffer argument. The scriptFilename is only used for display purposes.
    /// in Python it means that the main module won't be unnamed in error messages. Returns 0 on success.
    /// Note that calling any function other than getError() and freeScript() on a VSScript object in the error state will result in undefined behavior.
    evaluateBuffer: ?*const fn (handle: ?*VSScript, buffer: [*:0]const u8, scriptFilename: ?[*:0]const u8) callconv(.c) c_int,
    /// Convenience version of the above function that loads the script from scriptFilename and passes as the buffer to evaluateBuffer
    evaluateFile: ?*const fn (handle: ?*VSScript, scriptFilename: [*:0]const u8) callconv(.c) c_int,
    /// Returns NULL on success, otherwise an error message
    getError: ?*const fn (handle: ?*VSScript) callconv(.c) ?[*:0]const u8,
    /// Returns the script's reported exit code
    getExitCode: ?*const fn (handle: ?*VSScript) callconv(.c) c_int,
    /// Fetches a variable of any VSMap storable type set in a script. It is stored in the key with the same name in dst. Returns 0 on success
    getVariable: ?*const fn (handle: ?*VSScript, name: [*:0]const u8, dst: ?*vs.Map) callconv(.c) c_int,
    /// Sets all keys in the provided VSMap as variables in the script. Returns 0 on success
    setVariables: ?*const fn (handle: ?*VSScript, vars: ?*const vs.Map) callconv(.c) c_int,
    /// The returned nodes must be freed using freeNode() before calling freeScript() since they may depend on data in the VSScript environment.
    /// Returns NULL if no node was set as output in the script. Index 0 is used by default in scripts and other values are rarely used.
    getOutputNode: ?*const fn (handle: ?*VSScript, index: c_int) callconv(.c) ?*vs.Node,
    getOutputAlphaNode: ?*const fn (handle: ?*VSScript, index: c_int) callconv(.c) ?*vs.Node,
    getAltOutputMode: ?*const fn (handle: ?*VSScript, index: c_int) callconv(.c) c_int,
    freeScript: ?*const fn (handle: ?*VSScript) callconv(.c) void,

    /// Set whether or not the working directory is temporarily changed to the same
    /// location as the script file when evaluateFile is called. Off by default.
    evalSetWorkingDir: ?*const fn (handle: ?*VSScript, set_cwd: c_int) callconv(.c) void,

    /// Write a list of set output index values to dst but at most size values.
    /// Always returns the total number of available output index values.
    getAvailableOutputNodes: ?*const fn (handle: ?*VSScript, size: c_int, dst: ?[*]i32) callconv(.c) c_int,

    // Added in VSScript API 4.4
    getOutputNodeEx: ?*const fn (handle: ?*VSScript, index: c_int, flags: ScriptGetFlags) callconv(.c) ?*vs.Node,
    getOutputAlphaNodeEx: ?*const fn (handle: ?*VSScript, index: c_int, flags: ScriptGetFlags) callconv(.c) ?*vs.Node,
    getAvailableOutputNodesEx: ?*const fn (handle: ?*VSScript, size: c_int, dst: ?[*]i32, flags: ScriptGetFlags) callconv(.c) c_int,
    getVariableEx: ?*const fn (handle: ?*VSScript, name: [*:0]const u8, dst: ?*vs.Map, flags: ScriptGetFlags) callconv(.c) c_int,
};

/// Returns the VSScript API table for `version`, or NULL if unsupported.
/// Pass the minimum `ApiVersion` you need (e.g. `@backingInt(ApiVersion.v4_1)` for pre-R82 installs; `VSSCRIPT_API_VERSION` (4.4) requires R82+).
pub extern fn getVSScriptAPI(version: c_int) ?*const API;
/// Added in VSScript API 4.3: returns why getVSScriptAPI() returned NULL, or NULL if it never has.
pub extern fn getVSScriptAPILastError() ?[*:0]const u8;
