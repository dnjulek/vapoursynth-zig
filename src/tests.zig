//! Unit tests for the VapourSynth Zig bindings. Run with `zig build test`.
//!
//! These tests need no VapourSynth runtime — they test the bindings as a library.
//! Coverage is organised after the audit in DEBUG.md:
//!
//!   * `compile-coverage:` forces the compiler to analyse and codegen every
//!     wrapper body. Zig analyses function bodies lazily, so a broken wrapper
//!     (e.g. a missing `.?` on an optional fn pointer, or a wrong return type)
//!     only fails to compile once *called*. Summing `&fn` addresses references
//!     each one, surfacing those errors here instead of in downstream plugins.
//!     This is what catches the section-1 bugs from the audit.
//!   * `abi:` locks the C-ABI facts the audit verified field by field — the
//!     116 `VSAPI` function pointers, the enum gotchas (peIndex == 4), the
//!     preset format id formula, and the extern struct layout.
//!   * `ffi-signature:` regression-guards the section-2 type fixes so the
//!     nullable/writable/bit-field corrections cannot silently regress.
//!   * `helper:` exercises the pure `vshelper` math (muldivRational, ceilN,
//!     bitblt, dimension/format comparisons).

const std = @import("std");
const testing = std.testing;

const vapoursynth = @import("vapoursynth");
const vs = vapoursynth.vapoursynth4;
const vsc = vapoursynth.vsconstants;
const vsh = vapoursynth.vshelper;
const vss = vapoursynth.vsscript4;
const vsvk = vapoursynth.vsvulkan4;
const ZAPI = vapoursynth.ZAPI;

// ---------------------------------------------------------------------------
// compile-coverage
// ---------------------------------------------------------------------------

/// Sum the address of every non-generic, non-inline `fn` declared on `T`.
/// Taking `&f` forces the compiler to fully analyse and codegen each body,
/// turning latent (lazily-analysed) wrapper bugs into hard compile errors.
///
/// Generic functions (comptime/`anytype` params) and `inline` functions have
/// no single runtime address, so they are skipped here and covered explicitly
/// by `touchGenerics` / the `helper:` tests respectively.
fn refFns(comptime T: type) usize {
    var sum: usize = 0;
    inline for (@typeInfo(T).@"struct".decl_names) |decl_name| {
        const f = @field(T, decl_name);
        const FT = @TypeOf(f);
        if (@typeInfo(FT) == .@"fn") {
            const fi = @typeInfo(FT).@"fn";
            if (!fi.is_generic and fi.attrs.@"callconv" != .@"inline") {
                sum +%= @intFromPtr(&f);
            }
        }
    }
    return sum;
}

test "compile-coverage: every non-generic wrapper body analyses" {
    var sum: usize = 0;
    // Writable instantiations compile *all* method bodies (read + write); the
    // read-only instantiations reuse the same generic source, so analysing the
    // writable ones once is enough to catch a broken body.
    sum +%= refFns(ZAPI);
    sum +%= refFns(ZAPI.Plugin(.v4_1));
    sum +%= refFns(ZAPI.Plugin(.v4_3));
    sum +%= refFns(vsh);
    sum +%= refFns(ZAPI.ZMap(*vs.Map));
    sum +%= refFns(ZAPI.ZFrame(*vs.Frame));
    sum +%= @intFromPtr(&touchGenerics);
    try testing.expect(sum != 0);
}

/// Referenced (never called) via `&touchGenerics` above. Instantiates every
/// generic wrapper with concrete types so their bodies are analysed too. The
/// receivers are `undefined` but nothing is executed — only compiled.
fn touchGenerics() void {
    const zapi: *const ZAPI = undefined;

    // ZAPI wrappers that are generic over the map type (`map: anytype`).
    const wmap: *vs.Map = undefined;
    const rmap: *const vs.Map = undefined;
    var ebuf: [16]u8 = undefined;
    _ = zapi.initZMap(wmap);
    _ = zapi.initZMap(rmap);
    _ = zapi.initZMapWithBuf(wmap, &ebuf);

    // ZMap: the writable instantiation exercises every generic getter *and*
    // setter; the const instantiation exercises the read-only path.
    const wz = ZAPI.ZMap(*vs.Map).init(wmap, zapi);
    touchZMapReads(wz);
    touchZMapWrites(wz);
    const rz = ZAPI.ZMap(*const vs.Map).init(rmap, zapi);
    touchZMapReads(rz);

    // ZFrame: writable exercises read + write methods, const exercises reads.
    const wframe: *vs.Frame = undefined;
    const wf = ZAPI.ZFrame(*vs.Frame).init(zapi, wframe);
    touchZFrameReads(wf);
    touchZFrameWrites(wf);
    const rframe: *const vs.Frame = undefined;
    const rf = ZAPI.ZFrame(*const vs.Frame).init(zapi, rframe);
    touchZFrameReads(rf);

    // ZAPI.Plugin(ver).config and function are generic over comptime params.
    const plugin: *vs.Plugin = undefined;
    const papi: *const vs.PLUGINAPI = undefined;
    const reg41 = ZAPI.Plugin(.v4_1).init(plugin, papi);
    reg41.config("id", "ns", "name", .{ .major = 1, .minor = 2, .patch = 3 });
    reg41.function("TestCpu", "clip:vnode;sigma:float[]:opt:empty;", "clip:vnode;", null);
    const reg43 = ZAPI.Plugin(.v4_3).init(plugin, papi);
    reg43.config("id", "ns", "name", .{ .major = 1, .minor = 2, .patch = 3 });
    reg43.function("TestGpu", "clip:vnode:gpu;sigma:float[]:opt:empty;", "clip:vnode:gpu;", null);
}

fn touchZMapReads(z: anytype) void {
    _ = z.get(i32, "k");
    _ = z.get(bool, "k");
    _ = z.get(f32, "k");
    _ = z.get(vsc.MatrixCoefficient, "k");
    _ = z.get([]const i64, "k");
    _ = z.get([]const f64, "k");
    _ = z.get([]const u8, "k");
    _ = z.get([:0]const u8, "k");
    _ = z.get(*vs.Node, "k");
    _ = z.get(*const vs.Frame, "k");
    _ = z.get(*vs.Function, "k");
    _ = z.getAt(u8, "k", 1);
    _ = z.getAt(f64, "k", 1);
    _ = z.getAt(bool, "k", 1);
    inline for (comptime std.meta.tags(ZAPI.ReservedProp)) |prop| {
        _ = z.getReservedProp(prop);
    }
    _ = z.getNode("k");
    _ = z.getNodeVi("k");
    _ = z.getIntArray("k");
    _ = z.getFloatArray("k");
    _ = z.getData("k", 0);
    _ = z.getDataArray("k", testing.allocator);
    _ = z.getDataZ("k", 0);
    _ = z.numElements("k");
    _ = z.dataSize("k", 0);
    _ = z.numKeys();
    _ = z.getError();
    _ = z.getType("k");
    var perr: vs.MapPropertyError = undefined;
    _ = z.getDataTypeHint("k", 0, &perr);
    _ = z.getFrame("k", 0, &perr);
    _ = z.getFunction("k", 0, &perr);
}

fn touchZMapWrites(z: anytype) void {
    z.clear();
    z.set("k", true, .Replace);
    z.set("k", @as(i32, 1), .Replace);
    z.set("k", 1.5, .Replace);
    z.set("k", vsc.MatrixCoefficient.BT709, .Replace);
    z.set("k", "abc", .Replace);
    z.set("k", @as([]const i64, &.{ 1, 2 }), .Replace);
    z.set("k", @as([]const f64, &.{ 1.0, 2.0 }), .Replace);
    z.setReservedProp(.ChromaLocation, .LEFT);
    z.setReservedProp(.Range, .LIMITED);
    z.setReservedProp(.ColorRange, .LIMITED);
    z.setReservedProp(.FieldBased, .PROGRESSIVE);
    z.setReservedProp(.Matrix, .BT709);
    z.setReservedProp(.Primaries, .BT709);
    z.setReservedProp(.Transfer, .LINEAR);
    z.setReservedProp(.DurationNum, 1);
    z.setReservedProp(.DurationDen, 1);
    z.setReservedProp(.Combed, false);
    z.setReservedProp(.Field, 1);
    z.setReservedProp(.PictType, "I");
    z.setReservedProp(.SARNum, 1);
    z.setReservedProp(.SARDen, 1);
    z.setReservedProp(.SceneChangeNext, true);
    z.setReservedProp(.SceneChangePrev, false);
    z.deleteReservedProp(.Field);
    z.setInt("k", 1, .Replace);
    z.setFloat("k", 1.0, .Replace);
    z.setIntArray("k", &.{ 1, 2 });
    z.setFloatArray("k", &.{ 1.0, 2.0 });
    z.setData("k", "d", .Utf8, .Replace);
    z.setError("e");
    z.setErrorFmt("{s}", .{"e"});
    z.deleteKey("k");
    _ = z.setEmpty("k", .Int);
    const node: ?*vs.Node = null;
    _ = z.setNode("k", node, .Replace);
    _ = z.consumeNode("k", node, .Replace);
    const frame: ?*const vs.Frame = null;
    _ = z.setFrame("k", frame, .Replace);
    _ = z.consumeFrame("k", frame, .Replace);
    const func: ?*vs.Function = null;
    _ = z.setFunction("k", func, .Replace);
    _ = z.consumeFunction("k", func, .Replace);
    z.setAlpha(frame);
    z.consumeAlpha(frame);
    z.setVideoFormat("k", .GrayS, .Replace);
}

fn touchZFrameReads(z: anytype) void {
    _ = z.getHeight(0);
    _ = z.getWidth(0);
    _ = z.getHeightSigned(0);
    _ = z.getWidthSigned(0);
    _ = z.getStride(u8, 0);
    _ = z.getStride(u16, 0);
    _ = z.getStride(f32, 0);
    _ = z.getDimensions(u8, 0);
    _ = z.getDimensions(u16, 0);
    _ = z.getReadSlice(u8, 0);
    _ = z.getReadSlice(u16, 0);
    _ = z.getReadSlice(f32, 0);
    _ = z.getReadSlices(u8);
    _ = z.getPropertiesRO();
    _ = z.newVideoFrame(.{});
    _ = z.newVideoFrameCopyPlanes(.{ true, false, true });
    _ = z.copyFrame();
    _ = z.addFrameRef();
}

fn touchZFrameWrites(z: anytype) void {
    _ = z.getWriteSlice(u8, 0);
    _ = z.getWriteSlice(u16, 0);
    _ = z.getWriteSlices(u8);
    _ = z.getPropertiesRW();
    z.deinit();
}

// ---------------------------------------------------------------------------
// abi — facts the audit verified against the C headers
// ---------------------------------------------------------------------------

test "abi: VSAPI has exactly 122 function pointers (API 4.3), all nullable" {
    try testing.expectEqual(122, @typeInfo(vs.API).@"struct".field_types.len);
    inline for (@typeInfo(vs.API).@"struct".field_types) |field_type| {
        try testing.expect(@typeInfo(field_type) == .optional);
    }
    if (@sizeOf(*anyopaque) == 8) {
        try testing.expectEqual(976, @sizeOf(vs.API));
        try testing.expectEqual(928, @offsetOf(vs.API, "getCoreInfo2"));
        try testing.expectEqual(936, @offsetOf(vs.API, "createVideoFilterEx"));
        try testing.expectEqual(952, @offsetOf(vs.API, "getVulkanAPI"));
        try testing.expectEqual(968, @offsetOf(vs.API, "getFrameResidency"));
    }
}

test "abi: VSSCRIPTAPI and VSPLUGINAPI shapes" {
    try testing.expectEqual(20, @typeInfo(vss.API).@"struct".field_types.len);
    inline for (@typeInfo(vss.API).@"struct".field_types) |field_type| {
        try testing.expect(@typeInfo(field_type) == .optional);
    }
    if (@sizeOf(*anyopaque) == 8) {
        try testing.expectEqual(160, @sizeOf(vss.API));
        try testing.expectEqual(128, @offsetOf(vss.API, "getOutputNodeEx"));
        try testing.expectEqual(152, @offsetOf(vss.API, "getVariableEx"));
    }
    // getAPIVersion, configPlugin, registerFunction
    try testing.expectEqual(3, @typeInfo(vs.PLUGINAPI).@"struct".field_types.len);
    try testing.expectEqual(4, vss.VSSCRIPT_API_MAJOR);
    try testing.expectEqual(4, vs.VAPOURSYNTH_API_MAJOR);
    try testing.expectEqual(3, vs.VAPOURSYNTH_API_MINOR);
    try testing.expectEqual(4, vss.VSSCRIPT_API_MINOR);
    try testing.expectEqual(vs.makeVersion(4, 3), vs.VAPOURSYNTH_API_VERSION);
    try testing.expectEqual(vs.makeVersion(4, 4), vss.VSSCRIPT_API_VERSION);
    try testing.expect(vs.ApiVersion.v4_3.atLeast(.v4_1));
    try testing.expect(!vs.ApiVersion.v4_1.atLeast(.v4_2));
    try testing.expect(vss.ApiVersion.v4_4.atLeast(.v4_1));
    try testing.expect(!vss.ApiVersion.v4_1.atLeast(.v4_4));
}

test "abi: API 4.2/4.3 types (CoreInfo2, FilterFlags, NodeResidency, ScriptGetFlags)" {
    try testing.expectEqual(0, @backingInt(vs.NodeResidency.CPU));
    try testing.expectEqual(1, @backingInt(vs.NodeResidency.GPU));
    try testing.expectEqual(@bitSizeOf(c_int), @bitSizeOf(vs.FilterFlags));
    try testing.expectEqual(0, @as(c_int, @bitCast(vs.FilterFlags{})));
    try testing.expectEqual(1, @as(c_int, @bitCast(vs.FilterFlags{ .gpu_output = true })));
    try testing.expectEqual(@bitSizeOf(c_int), @bitSizeOf(vss.ScriptGetFlags));
    try testing.expectEqual(1, @as(c_int, @bitCast(vss.ScriptGetFlags{ .allow_gpu_resident = true })));
    if (@sizeOf(*anyopaque) == 8) {
        try testing.expectEqual(40, @sizeOf(vs.CoreInfo2));
        try testing.expectEqual(16, @offsetOf(vs.CoreInfo2, "creationFlags"));
        try testing.expectEqual(24, @offsetOf(vs.CoreInfo2, "maxFramebufferSize"));
    }
}

test "abi: VSVulkan4 structs and dispatch tables match C headers (64-bit)" {
    try testing.expectEqual(122, @typeInfo(vsvk.Functions).@"struct".field_types.len);
    try testing.expectEqual(44, @typeInfo(vsvk.API).@"struct".field_types.len);
    inline for (@typeInfo(vsvk.API).@"struct".field_types) |field_type| {
        try testing.expect(@typeInfo(field_type) == .optional);
    }
    try testing.expectEqual(0, @backingInt(vsvk.QueueType.compute));
    try testing.expectEqual(1, @backingInt(vsvk.QueueType.transfer));
    try testing.expectEqual(0, @backingInt(vsvk.DrainResult.drained));
    try testing.expectEqual(1, @backingInt(vsvk.DrainResult.incomplete));
    try testing.expectEqual(2, @backingInt(vsvk.DrainResult.device_lost));
    try testing.expect(vsvk.DrainResult.drained.isSafeToDestroy());
    try testing.expect(!vsvk.DrainResult.incomplete.isSafeToDestroy());
    try testing.expect(vsvk.DrainResult.device_lost.isSafeToDestroy());

    if (@sizeOf(*anyopaque) != 8) return error.SkipZigTest;

    try testing.expectEqual(976, @sizeOf(vsvk.Functions));
    try testing.expectEqual(144, @offsetOf(vsvk.Functions, "vkDeviceWaitIdle"));
    try testing.expectEqual(792, @offsetOf(vsvk.Functions, "vkGetSemaphoreCounterValue"));
    try testing.expectEqual(968, @offsetOf(vsvk.Functions, "vkCmdEndDebugUtilsLabelEXT"));

    try testing.expectEqual(48, @sizeOf(vsvk.CoreHandles));
    try testing.expectEqual(32, @offsetOf(vsvk.CoreHandles, "computeQueueFamily"));
    try testing.expectEqual(44, @offsetOf(vsvk.CoreHandles, "transferQueueIndex"));

    try testing.expectEqual(32, @sizeOf(vsvk.PlaneInfo));
    try testing.expectEqual(16, @offsetOf(vsvk.PlaneInfo, "readySemaphore"));
    try testing.expectEqual(24, @offsetOf(vsvk.PlaneInfo, "readyValue"));

    try testing.expectEqual(40, @sizeOf(vsvk.BufferInfo));
    try testing.expectEqual(16, @offsetOf(vsvk.BufferInfo, "mapped"));
    try testing.expectEqual(32, @offsetOf(vsvk.BufferInfo, "memoryFlags"));

    try testing.expectEqual(40, @sizeOf(vsvk.MemoryInfo));
    try testing.expectEqual(24, @offsetOf(vsvk.MemoryInfo, "mapped"));
    try testing.expectEqual(32, @offsetOf(vsvk.MemoryInfo, "memoryFlags"));

    try testing.expectEqual(56, @sizeOf(vsvk.ExportedMemory));
    try testing.expectEqual(16, @offsetOf(vsvk.ExportedMemory, "memoryTypeIndex"));
    try testing.expectEqual(24, @offsetOf(vsvk.ExportedMemory, "offset"));
    try testing.expectEqual(40, @offsetOf(vsvk.ExportedMemory, "handleType"));
    try testing.expectEqual(48, @offsetOf(vsvk.ExportedMemory, "handle"));

    try testing.expectEqual(16, @sizeOf(vsvk.ExportedSemaphore));
    try testing.expectEqual(8, @offsetOf(vsvk.ExportedSemaphore, "handle"));

    try testing.expectEqual(336, @sizeOf(vsvk.CoreInfo));
    try testing.expectEqual(288, @offsetOf(vsvk.CoreInfo, "deviceUUID"));
    try testing.expectEqual(304, @offsetOf(vsvk.CoreInfo, "deviceLUID"));
    try testing.expectEqual(320, @offsetOf(vsvk.CoreInfo, "exportHandleType"));
    try testing.expectEqual(328, @offsetOf(vsvk.CoreInfo, "unifiedMemory"));

    try testing.expectEqual(568, @sizeOf(vsvk.DeviceListEntry));
    try testing.expectEqual(264, @offsetOf(vsvk.DeviceListEntry, "deviceMemory"));
    try testing.expectEqual(276, @offsetOf(vsvk.DeviceListEntry, "unusableReason"));
    try testing.expectEqual(532, @offsetOf(vsvk.DeviceListEntry, "deviceUUID"));
    try testing.expectEqual(560, @offsetOf(vsvk.DeviceListEntry, "deviceLUIDValid"));

    try testing.expectEqual(352, @sizeOf(vsvk.API));
    try testing.expectEqual(64, @offsetOf(vsvk.API, "newGPUVideoFrame"));
    try testing.expectEqual(320, @offsetOf(vsvk.API, "exportGPUPlane"));
    try testing.expectEqual(344, @offsetOf(vsvk.API, "getExportableFrameFilter"));

    try testing.expectEqual(24, @sizeOf(vsvk.VkMemoryRequirements));
}

test "abi: MapPropertyError keeps the swapped Index/Error values" {
    try testing.expectEqual(@as(c_int, 0), @backingInt(vs.MapPropertyError.Success));
    try testing.expectEqual(@as(c_int, 1), @backingInt(vs.MapPropertyError.Unset));
    try testing.expectEqual(@as(c_int, 2), @backingInt(vs.MapPropertyError.Type));
    // the gotcha: index is 4 and error is 3 (not sequential)
    try testing.expectEqual(@as(c_int, 4), @backingInt(vs.MapPropertyError.Index));
    try testing.expectEqual(@as(c_int, 3), @backingInt(vs.MapPropertyError.Error));
}

test "abi: PropertyType values 0..8" {
    try testing.expectEqual(@as(c_int, 0), @backingInt(vs.PropertyType.Unset));
    try testing.expectEqual(@as(c_int, 1), @backingInt(vs.PropertyType.Int));
    try testing.expectEqual(@as(c_int, 2), @backingInt(vs.PropertyType.Float));
    try testing.expectEqual(@as(c_int, 3), @backingInt(vs.PropertyType.Data));
    try testing.expectEqual(@as(c_int, 4), @backingInt(vs.PropertyType.Function));
    try testing.expectEqual(@as(c_int, 5), @backingInt(vs.PropertyType.VideoNode));
    try testing.expectEqual(@as(c_int, 6), @backingInt(vs.PropertyType.AudioNode));
    try testing.expectEqual(@as(c_int, 7), @backingInt(vs.PropertyType.VideoFrame));
    try testing.expectEqual(@as(c_int, 8), @backingInt(vs.PropertyType.AudioFrame));
}

test "abi: AudioChannels keeps the FFmpeg numbering gaps" {
    // gap between TopBackRight (17) and StereoLeft (29)
    try testing.expectEqual(@as(c_int, 17), @backingInt(vs.AudioChannels.TopBackRight));
    try testing.expectEqual(@as(c_int, 29), @backingInt(vs.AudioChannels.StereoLeft));
    try testing.expectEqual(@as(c_int, 30), @backingInt(vs.AudioChannels.StereoRight));
    try testing.expectEqual(@as(c_int, 33), @backingInt(vs.AudioChannels.SurroundDirectLeft));
    try testing.expectEqual(@as(c_int, 35), @backingInt(vs.AudioChannels.LowFrequency2));
}

test "abi: ColorFamily / SampleType / MediaType / ActivationReason" {
    try testing.expectEqual(@as(c_int, 0), @backingInt(vs.ColorFamily.Undefined));
    try testing.expectEqual(@as(c_int, 1), @backingInt(vs.ColorFamily.Gray));
    try testing.expectEqual(@as(c_int, 2), @backingInt(vs.ColorFamily.RGB));
    try testing.expectEqual(@as(c_int, 3), @backingInt(vs.ColorFamily.YUV));
    try testing.expectEqual(@as(c_int, 0), @backingInt(vs.SampleType.Integer));
    try testing.expectEqual(@as(c_int, 1), @backingInt(vs.SampleType.Float));
    try testing.expectEqual(@as(c_int, 1), @backingInt(vs.MediaType.Video));
    try testing.expectEqual(@as(c_int, 2), @backingInt(vs.MediaType.Audio));
    try testing.expectEqual(@as(c_int, -1), @backingInt(vs.ActivationReason.Error));
}

test "abi: preset format ids follow VS_MAKE_VIDEO_ID" {
    // formula: (cf << 28) | (st << 24) | (bps << 16) | (ssw << 8) | ssh
    try testing.expectEqual(vs.makeVideoID(.Gray, .Integer, 8, 0, 0), @backingInt(vs.PresetVideoFormat.Gray8));
    try testing.expectEqual(vs.makeVideoID(.YUV, .Integer, 8, 1, 1), @backingInt(vs.PresetVideoFormat.YUV420P8));
    try testing.expectEqual(vs.makeVideoID(.YUV, .Float, 32, 0, 0), @backingInt(vs.PresetVideoFormat.YUV444PS));
    try testing.expectEqual(vs.makeVideoID(.YUV, .Integer, 16, 2, 2), @backingInt(vs.PresetVideoFormat.YUV410P16));
    try testing.expectEqual(vs.makeVideoID(.YUV, .Integer, 16, 2, 0), @backingInt(vs.PresetVideoFormat.YUV411P16));
    try testing.expectEqual(vs.makeVideoID(.YUV, .Integer, 16, 0, 1), @backingInt(vs.PresetVideoFormat.YUV440P16));
    try testing.expectEqual(vs.makeVideoID(.YUV, .Float, 16, 2, 2), @backingInt(vs.PresetVideoFormat.YUV410PH));
    try testing.expectEqual(vs.makeVideoID(.YUV, .Float, 32, 2, 2), @backingInt(vs.PresetVideoFormat.YUV410PS));
    try testing.expectEqual(vs.makeVideoID(.YUV, .Float, 16, 2, 0), @backingInt(vs.PresetVideoFormat.YUV411PH));
    try testing.expectEqual(vs.makeVideoID(.YUV, .Float, 32, 2, 0), @backingInt(vs.PresetVideoFormat.YUV411PS));
    try testing.expectEqual(vs.makeVideoID(.YUV, .Float, 16, 0, 1), @backingInt(vs.PresetVideoFormat.YUV440PH));
    try testing.expectEqual(vs.makeVideoID(.YUV, .Float, 32, 0, 1), @backingInt(vs.PresetVideoFormat.YUV440PS));
    try testing.expectEqual(vs.makeVideoID(.RGB, .Integer, 8, 0, 0), @backingInt(vs.PresetVideoFormat.RGB24));
    // concrete bit patterns
    try testing.expectEqual(@as(u32, 0x10080000), @backingInt(vs.PresetVideoFormat.Gray8));
    try testing.expectEqual(@as(u32, 0x20080000), @backingInt(vs.PresetVideoFormat.RGB24));
    try testing.expectEqual(@as(u32, 0), @backingInt(vs.PresetVideoFormat.None));
}

test "abi: makeVersion packs major into the high 16 bits" {
    try testing.expectEqual(@as(c_int, (4 << 16) | 1), vs.makeVersion(4, 1));
    try testing.expectEqual(@as(c_int, (4 << 16) | 0), vs.makeVersion(4, 0));
}

test "abi: extern struct layout matches the C ABI (64-bit)" {
    if (@sizeOf(*anyopaque) != 8) return error.SkipZigTest;

    // VideoFormat: 7 tightly-packed c_int
    try testing.expectEqual(@as(usize, 0), @offsetOf(vs.VideoFormat, "colorFamily"));
    try testing.expectEqual(@as(usize, 4), @offsetOf(vs.VideoFormat, "sampleType"));
    try testing.expectEqual(@as(usize, 8), @offsetOf(vs.VideoFormat, "bitsPerSample"));
    try testing.expectEqual(@as(usize, 24), @offsetOf(vs.VideoFormat, "numPlanes"));
    try testing.expectEqual(@as(usize, 28), @sizeOf(vs.VideoFormat));

    // VideoInfo: VideoFormat, then 8-aligned i64 fps, then the c_int dims
    try testing.expectEqual(@as(usize, 0), @offsetOf(vs.VideoInfo, "format"));
    try testing.expectEqual(@as(usize, 32), @offsetOf(vs.VideoInfo, "fpsNum"));
    try testing.expectEqual(@as(usize, 40), @offsetOf(vs.VideoInfo, "fpsDen"));
    try testing.expectEqual(@as(usize, 48), @offsetOf(vs.VideoInfo, "width"));
    try testing.expectEqual(@as(usize, 56), @offsetOf(vs.VideoInfo, "numFrames"));
    try testing.expectEqual(@as(usize, 64), @sizeOf(vs.VideoInfo));

    // CoreInfo: pointer, then ints, with the i64s 8-aligned
    try testing.expectEqual(@as(usize, 0), @offsetOf(vs.CoreInfo, "versionString"));
    try testing.expectEqual(@as(usize, 8), @offsetOf(vs.CoreInfo, "core"));
    try testing.expectEqual(@as(usize, 24), @offsetOf(vs.CoreInfo, "maxFramebufferSize"));
    try testing.expectEqual(@as(usize, 32), @offsetOf(vs.CoreInfo, "usedFramebufferSize"));
}

test "abi: vsconstants reserved-property values (<= API 4.1 range semantics)" {
    // NOTE: VSConstants4.h flips ColorRange under API 4.2 (FULL=1, LIMITED=0).
    // Here the two semantics are separate types: Range (_Range) and ColorRange (_ColorRange).
    try testing.expectEqual(@as(c_int, 1), @backingInt(vsc.Range.FULL));
    try testing.expectEqual(@as(c_int, 0), @backingInt(vsc.Range.LIMITED));
    try testing.expectEqual(@as(c_int, 0), @backingInt(vsc.ColorRange.FULL));
    try testing.expectEqual(@as(c_int, 1), @backingInt(vsc.ColorRange.LIMITED));
    try testing.expectEqual(@as(c_int, 2), @backingInt(vsc.ChromaLocation.TOP_LEFT));
    try testing.expectEqual(@as(c_int, 1), @backingInt(vsc.MatrixCoefficient.BT709));
    try testing.expectEqual(@as(c_int, 9), @backingInt(vsc.MatrixCoefficient.BT2020_NCL));
    try testing.expectEqual(@as(c_int, 16), @backingInt(vsc.TransferCharacteristics.ST2084));
    try testing.expectEqual(@as(c_int, 22), @backingInt(vsc.ColorPrimaries.EBU3213_E));
}

// ---------------------------------------------------------------------------
// ffi-signature — regression guards for the section-2 type fixes
// ---------------------------------------------------------------------------

/// Return the bare `fn(...)` type behind a `?*const fn(...)` struct field.
fn FieldFn(comptime S: type, comptime name: []const u8) type {
    const FieldT = @FieldType(S, name); // ?*const fn(...) ...
    const PtrT = @typeInfo(FieldT).optional.child; // *const fn(...) ...
    return @typeInfo(PtrT).pointer.child; // fn(...) ...
}

fn ReturnOf(comptime FnT: type) type {
    return @typeInfo(FnT).@"fn".return_type.?;
}

test "ffi-signature: getReadPtr / getWritePtr are nullable (C returns NULL on a bad plane)" {
    try testing.expect(ReturnOf(FieldFn(vs.API, "getReadPtr")) == ?[*]const u8);
    try testing.expect(ReturnOf(FieldFn(vs.API, "getWritePtr")) == ?[*]u8);
}

test "ffi-signature: getFrame's errorMsg is a writable buffer" {
    const param_types = @typeInfo(FieldFn(vs.API, "getFrame")).@"fn".param_types;
    try testing.expect(param_types[2].? == ?[*]u8);
}

test "ffi-signature: GetVapourSynthAPI typedef may return NULL" {
    // The audit flagged the typedef (and the matching `extern fn`) as returning a
    // non-optional `*const API` despite documenting a NULL return. We assert the
    // typedef here; the `extern fn` form has the same fixed signature but can't be
    // referenced in a test without linking the VapourSynth shared library.
    const TypedefFn = @typeInfo(@typeInfo(vs.GetVapourSynthAPI).optional.child).pointer.child;
    try testing.expect(ReturnOf(TypedefFn) == ?*const vs.API);
}

test "ffi-signature: FrameDoneCallback's error_msg is optional (NULL on success)" {
    const CbFn = @typeInfo(@typeInfo(vs.FrameDoneCallback).optional.child).pointer.child;
    const param_types = @typeInfo(CbFn).@"fn".param_types;
    try testing.expect(param_types[4].? == ?[*:0]const u8);
}

test "ffi-signature: PresetVideoFormat is non-exhaustive (arbitrary valid ids)" {
    try testing.expect(@typeInfo(vs.PresetVideoFormat).@"enum".mode == .nonexhaustive);
}

test "ffi-signature: CoreCreationFlags is a c_int bit-field" {
    try testing.expect(@typeInfo(vs.CoreCreationFlags) == .@"struct");
    try testing.expectEqual(@bitSizeOf(c_int), @bitSizeOf(vs.CoreCreationFlags));
    // default is no flags
    try testing.expectEqual(@as(c_int, 0), @as(c_int, @bitCast(vs.CoreCreationFlags{})));
    // each flag maps to its C bit value
    try testing.expectEqual(@as(c_int, 1), @as(c_int, @bitCast(vs.CoreCreationFlags{ .enable_graph_inspection = true })));
    try testing.expectEqual(@as(c_int, 2), @as(c_int, @bitCast(vs.CoreCreationFlags{ .disable_auto_loading = true })));
    try testing.expectEqual(@as(c_int, 4), @as(c_int, @bitCast(vs.CoreCreationFlags{ .disable_library_unloading = true })));
    try testing.expectEqual(@as(c_int, 8), @as(c_int, @bitCast(vs.CoreCreationFlags{ .enable_frame_ref_debug = true })));
    // flags combine
    try testing.expectEqual(@as(c_int, 3), @as(c_int, @bitCast(vs.CoreCreationFlags{
        .enable_graph_inspection = true,
        .disable_auto_loading = true,
    })));
}

test "ffi-signature: mapGetFrame returns a const frame (section-1 fix)" {
    // raw API and the ZAPI wrapper agree on ?*const Frame
    try testing.expect(ReturnOf(FieldFn(vs.API, "mapGetFrame")) == ?*const vs.Frame);
    try testing.expect(ReturnOf(@TypeOf(ZAPI.mapGetFrame)) == ?*const vs.Frame);
    try testing.expect(ReturnOf(@TypeOf(ZAPI.ZMap(*vs.Map).getFrame)) == ?*const vs.Frame);
}

// ---------------------------------------------------------------------------
// helper — pure vshelper math
// ---------------------------------------------------------------------------

test "helper: ceilN rounds up to the next power-of-two multiple" {
    try testing.expectEqual(@as(usize, 80), vsh.ceilN(76, 8)); // 76 -> 80 (SIMD pad)
    try testing.expectEqual(@as(usize, 80), vsh.ceilN(80, 8)); // already aligned
    try testing.expectEqual(@as(usize, 0), vsh.ceilN(0, 8));
    try testing.expectEqual(@as(usize, 32), vsh.ceilN(1, 32));
    try testing.expectEqual(@as(usize, 64), vsh.ceilN(33, 32));
}

test "helper: muldivRational scales and reduces in place" {
    var num: i64 = 1;
    var den: i64 = 2;
    vsh.muldivRational(&num, &den, 2, 4); // 1/2 * 2/4 = 2/8 -> 1/4
    try testing.expectEqual(@as(i64, 1), num);
    try testing.expectEqual(@as(i64, 4), den);

    num = 1;
    den = 30000;
    vsh.muldivRational(&num, &den, 1001, 1); // 1001/30000 already reduced
    try testing.expectEqual(@as(i64, 1001), num);
    try testing.expectEqual(@as(i64, 30000), den);

    num = 4;
    den = -8;
    vsh.muldivRational(&num, &den, 1, 1); // 4/-8 -> 1/-2 (gcd taken positive)
    try testing.expectEqual(@as(i64, 1), num);
    try testing.expectEqual(@as(i64, -2), den);

    num = 5;
    den = 0;
    vsh.muldivRational(&num, &den, 7, 3); // den == 0 (variable fps) -> no-op
    try testing.expectEqual(@as(i64, 5), num);
    try testing.expectEqual(@as(i64, 0), den);
}

test "helper: bitblt copies row-by-row honouring strides" {
    // padded source (stride 4) into a tightly-packed destination (stride 3)
    const src = [_]u8{ 1, 2, 3, 99, 4, 5, 6, 99 };
    var dst: [6]u8 = @splat(0);
    vsh.bitblt(&dst, 3, &src, 4, 3, 2);
    try testing.expectEqualSlices(u8, &.{ 1, 2, 3, 4, 5, 6 }, &dst);

    // fast path: stride == row_size on both sides -> single memcpy
    const src2 = [_]u8{ 7, 8, 9, 10 };
    var dst2: [4]u8 = @splat(0);
    vsh.bitblt(&dst2, 2, &src2, 2, 2, 2);
    try testing.expectEqualSlices(u8, &src2, &dst2);

    // height 0 -> no-op
    var dst3: [2]u8 = @splat(42);
    vsh.bitblt(&dst3, 1, &src2, 1, 1, 0);
    try testing.expectEqual(@as(u8, 42), dst3[0]);
}

test "helper: VideoFormat.areValidDimensions respects chroma subsampling" {
    const yuv420 = vs.VideoFormat{ .colorFamily = .YUV, .subSamplingW = 1, .subSamplingH = 1 };
    try testing.expect(yuv420.areValidDimensions(4, 4));
    try testing.expect(!yuv420.areValidDimensions(3, 4)); // odd width
    try testing.expect(!yuv420.areValidDimensions(4, 3)); // odd height

    const yuv444 = vs.VideoFormat{ .colorFamily = .YUV }; // ss 0,0
    try testing.expect(yuv444.areValidDimensions(3, 3));
}

test "helper: video format / info comparison" {
    const a = vs.VideoFormat{
        .colorFamily = .YUV,
        .sampleType = .Integer,
        .bitsPerSample = 8,
        .bytesPerSample = 1,
        .subSamplingW = 1,
        .subSamplingH = 1,
        .numPlanes = 3,
    };
    var b = a;
    try testing.expect(a.isSame(&b));
    b.bitsPerSample = 10;
    try testing.expect(!a.isSame(&b));

    const vi = vs.VideoInfo{ .format = a, .width = 1920, .height = 1080 };
    try testing.expect(vi.isConstant());
    const undef = vs.VideoInfo{ .width = 1920, .height = 1080 }; // Undefined color family
    try testing.expect(!undef.isConstant());
    const zerodim = vs.VideoInfo{ .format = a, .width = 0, .height = 1080 };
    try testing.expect(!zerodim.isConstant());

    var vi2 = vi;
    try testing.expect(vi.isSame(&vi2));
    vi2.height = 720;
    try testing.expect(!vi.isSame(&vi2));
}

test "helper: audio format / info comparison" {
    const a = vs.AudioFormat{
        .sampleType = .Integer,
        .bitsPerSample = 16,
        .bytesPerSample = 2,
        .numChannels = 2,
        .channelLayout = 0b11,
    };
    var b = a;
    try testing.expect(a.isSame(&b));
    b.channelLayout = 0b111;
    try testing.expect(!a.isSame(&b));

    const ai = vs.AudioInfo{ .format = a, .sampleRate = 48000 };
    var ai2 = ai;
    try testing.expect(ai.isSame(&ai2));
    ai2.sampleRate = 44100;
    try testing.expect(!ai.isSame(&ai2));
}

test "helper: PluginID.toString" {
    try testing.expectEqualStrings("com.vapoursynth.std", vsh.PluginID.Std.toString());
    try testing.expectEqualStrings("com.vapoursynth.resize", vsh.PluginID.Resize.toString());
    try testing.expectEqualStrings("com.vapoursynth.text", vsh.PluginID.Text.toString());
}

test "helper: bitblt handles non-u8 pointers on both fast and strided paths" {
    const src = [_]u16{ 0x0102, 0x0304, 0x0506, 0x0708 };
    var dst: [4]u16 = @splat(0);
    // Fast path: row_size == src_stride == dst_stride == 4 bytes (2 u16s per row x 2 rows = 8 bytes).
    vsh.bitblt(&dst, 4, &src, 4, 4, 2);
    try testing.expectEqualSlices(u16, &src, &dst);

    // Strided path: 3 u16s/row source (stride 6), copy 2 u16s/row (4 bytes) into tightly packed dst (stride 4).
    const src_pad = [_]u16{ 10, 20, 999, 30, 40, 999 };
    var dst_tight: [4]u16 = @splat(0);
    vsh.bitblt(&dst_tight, 4, &src_pad, 6, 4, 2);
    try testing.expectEqualSlices(u16, &.{ 10, 20, 30, 40 }, &dst_tight);
}

test "helper: reduceRational, addRational, plane dims" {
    var num: i64 = 24000;
    var den: i64 = 1000;
    vsh.reduceRational(&num, &den);
    try testing.expectEqual(24, num);
    try testing.expectEqual(1, den);

    num = 1;
    den = 6;
    vsh.addRational(&num, &den, 1, 3); // 1/6 + 1/3 = 1/2
    try testing.expectEqual(1, num);
    try testing.expectEqual(2, den);

    const yuv420 = vs.VideoFormat{ .colorFamily = .YUV, .subSamplingW = 1, .subSamplingH = 1 };
    try testing.expectEqual(1920, yuv420.planeWidth(1920, 0));
    try testing.expectEqual(960, yuv420.planeWidth(1920, 1));
    try testing.expectEqual(1080, yuv420.planeHeight(1080, 0));
    try testing.expectEqual(540, yuv420.planeHeight(1080, 1));

    var raw_buf: [8]u8 = @splat(7);
    const bi = vsvk.BufferInfo{ .mapped = &raw_buf, .size = raw_buf.len };
    try testing.expectEqualSlices(u8, &raw_buf, bi.mappedBytes().?);
    const unmapped = vsvk.BufferInfo{ .mapped = null, .size = 8 };
    try testing.expect(unmapped.mappedBytes() == null);
}

test "plugin: checkArgString matches VapourSynth parseArgString rules and API version cap" {
    const P43 = ZAPI.Plugin(.v4_3);
    const P41 = ZAPI.Plugin(.v4_1);
    // Valid signatures on API 4.3
    try testing.expect(P43.checkArgString("", false) == null);
    try testing.expect(P43.checkArgString("any", false) == null);
    try testing.expect(P43.checkArgString("any", true) == null);
    try testing.expect(P43.checkArgString("clip:vnode:gpu;sigma:float[]:opt:empty;ref:vframe:all:opt;", false) == null);
    try testing.expect(P43.checkArgString("clip:vnode:gpu;", true) == null);
    try testing.expect(P43.checkArgString("a:int;b:float;c:data;d:anode;e:aframe;f:func;", false) == null);

    // API 4.1 accepts CPU signatures, rejects API 4.3 residency modifiers
    try testing.expect(P41.checkArgString("clip:vnode;sigma:float[]:opt;", false) == null);
    try testing.expect(P41.checkArgString("clip:vnode;", true) == null);
    try testing.expect(P41.checkArgString("clip:vnode:gpu;", false) != null);
    try testing.expect(P41.checkArgString("clip:vnode:all;", true) != null);

    // Invalid signatures
    try testing.expect(P43.checkArgString("clip;", false) != null);
    try testing.expect(P43.checkArgString("1bad:int;", false) != null);
    try testing.expect(P43.checkArgString("_bad:int;", false) != null);
    try testing.expect(P43.checkArgString("x:int;x:float;", false) != null);
    try testing.expect(P43.checkArgString("x:str;", false) != null);
    try testing.expect(P43.checkArgString("x:int:empty;", false) != null);
    try testing.expect(P43.checkArgString("x:int:gpu;", false) != null);
    try testing.expect(P43.checkArgString("x:anode:gpu;", false) != null);
    try testing.expect(P43.checkArgString("x:vnode:gpu:all;", false) != null);
    try testing.expect(P43.checkArgString("x:vnode:opt:opt;", false) != null);
    try testing.expect(P43.checkArgString("x:vnode:gup;", false) != null);

    // Mock configPlugin verifies target API version is forwarded
    const Capture = struct {
        var last_api_ver: c_int = 0;
        fn configPlugin(_: [*:0]const u8, _: [*:0]const u8, _: [*:0]const u8, _: c_int, api_ver: c_int, _: c_int, _: ?*vs.Plugin) callconv(.c) c_int {
            last_api_ver = api_ver;
            return 1;
        }
    };
    const vspapi = vs.PLUGINAPI{
        .getAPIVersion = null,
        .configPlugin = Capture.configPlugin,
        .registerFunction = null,
    };
    var dummy_plugin: usize = 0;
    const plugin: *vs.Plugin = @ptrCast(&dummy_plugin);
    P41.init(plugin, &vspapi).config("com.test.cpu", "testcpu", "Test CPU", .{ .major = 1, .minor = 0, .patch = 0 });
    try testing.expectEqual(vs.makeVersion(4, 1), Capture.last_api_ver);
    P43.init(plugin, &vspapi).config("com.test.gpu", "testgpu", "Test GPU", .{ .major = 1, .minor = 0, .patch = 0 });
    try testing.expectEqual(vs.makeVersion(4, 3), Capture.last_api_ver);
}

// ---------------------------------------------------------------------------
// mock-vtable — runtime execution tests for ZMap & ZFrame without VS runtime
// ---------------------------------------------------------------------------

const MockState = struct {
    var last_err: [64]u8 = @splat(0);
    var last_err_len: usize = 0;
    var last_set_int: i64 = 0;
    var last_set_data: [32]u8 = @splat(0);
    var last_set_data_len: usize = 0;

    var empty_str: [1]u8 = .{0};
    var hello_str: [6]u8 = .{ 'h', 'e', 'l', 'l', 'o', 0 };
    var ints_data = [_]i64{ 10, 20, 30 };
    var frame_bytes: [8]u8 align(32) = .{ 1, 2, 3, 4, 5, 6, 7, 8 };

    fn mapNumElements(_: ?*const vs.Map, key: [*:0]const u8) callconv(.c) c_int {
        const k = std.mem.span(key);
        if (std.mem.eql(u8, k, "empty_ints")) return 0;
        if (std.mem.eql(u8, k, "empty_floats")) return 0;
        if (std.mem.eql(u8, k, "ints")) return @intCast(ints_data.len);
        if (std.mem.eql(u8, k, "strs")) return 2;
        return -1;
    }

    fn mapGetType(_: ?*const vs.Map, key: [*:0]const u8) callconv(.c) vs.PropertyType {
        const k = std.mem.span(key);
        if (std.mem.eql(u8, k, "empty_ints") or std.mem.eql(u8, k, "ints")) return .Int;
        if (std.mem.eql(u8, k, "empty_floats")) return .Float;
        if (std.mem.eql(u8, k, "strs")) return .Data;
        return .Unset;
    }

    fn mapGetInt(_: ?*const vs.Map, key: [*:0]const u8, index: c_int, err: ?*vs.MapPropertyError) callconv(.c) i64 {
        const k = std.mem.span(key);
        if (std.mem.eql(u8, k, "big")) {
            err.?.* = .Success;
            return 9999;
        }
        if (std.mem.eql(u8, k, "flag")) {
            err.?.* = .Success;
            return if (index == 0) 1 else 0;
        }
        if (std.mem.eql(u8, k, "_Matrix")) {
            err.?.* = .Success;
            return 1; // BT709
        }
        if (std.mem.eql(u8, k, "bad_enum")) {
            err.?.* = .Success;
            return 999;
        }
        if (std.mem.eql(u8, k, "neg_enum")) {
            err.?.* = .Success;
            return -1;
        }
        if (std.mem.eql(u8, k, "huge_enum")) {
            err.?.* = .Success;
            return @as(i64, std.math.maxInt(u32)) + 5;
        }
        err.?.* = .Unset;
        return 0;
    }

    fn mapGetIntArray(_: ?*const vs.Map, key: [*:0]const u8, err: ?*vs.MapPropertyError) callconv(.c) ?[*]const i64 {
        const k = std.mem.span(key);
        if (std.mem.eql(u8, k, "ints")) {
            err.?.* = .Success;
            return &ints_data;
        }
        err.?.* = .Index;
        return null;
    }

    fn mapGetDataSize(_: ?*const vs.Map, key: [*:0]const u8, index: c_int, err: ?*vs.MapPropertyError) callconv(.c) c_int {
        const k = std.mem.span(key);
        if (std.mem.eql(u8, k, "empty") or (std.mem.eql(u8, k, "strs") and index == 0)) {
            err.?.* = .Success;
            return 0;
        }
        if (std.mem.eql(u8, k, "hello") or (std.mem.eql(u8, k, "strs") and index == 1)) {
            err.?.* = .Success;
            return 5;
        }
        err.?.* = .Unset;
        return -1;
    }

    fn mapGetData(_: ?*const vs.Map, key: [*:0]const u8, index: c_int, err: ?*vs.MapPropertyError) callconv(.c) ?[*]const u8 {
        const k = std.mem.span(key);
        if (std.mem.eql(u8, k, "empty") or (std.mem.eql(u8, k, "strs") and index == 0)) {
            err.?.* = .Success;
            return &empty_str;
        }
        if (std.mem.eql(u8, k, "hello") or (std.mem.eql(u8, k, "strs") and index == 1)) {
            err.?.* = .Success;
            return &hello_str;
        }
        err.?.* = .Unset;
        return null;
    }

    fn mapSetInt(_: ?*vs.Map, _: [*:0]const u8, val: i64, _: vs.MapAppendMode) callconv(.c) c_int {
        last_set_int = val;
        return 0;
    }

    fn mapSetData(_: ?*vs.Map, _: [*:0]const u8, data: [*]const u8, size: c_int, _: vs.DataTypeHint, _: vs.MapAppendMode) callconv(.c) c_int {
        const n: usize = @intCast(size);
        @memcpy(last_set_data[0..n], data[0..n]);
        last_set_data_len = n;
        return 0;
    }

    fn mapSetError(_: ?*vs.Map, msg: [*:0]const u8) callconv(.c) void {
        const s = std.mem.span(msg);
        @memcpy(last_err[0..s.len], s);
        last_err_len = s.len;
    }

    fn getFrameWidth(_: ?*const vs.Frame, _: c_int) callconv(.c) c_int {
        return 2;
    }

    fn getFrameHeight(_: ?*const vs.Frame, _: c_int) callconv(.c) c_int {
        return 2;
    }

    fn getStride(_: ?*const vs.Frame, _: c_int) callconv(.c) isize {
        return 4;
    }

    fn getReadPtr(_: ?*const vs.Frame, _: c_int) callconv(.c) ?[*]const u8 {
        return &frame_bytes;
    }

    fn getWritePtr(_: ?*vs.Frame, _: c_int) callconv(.c) ?[*]u8 {
        return &frame_bytes;
    }
};

fn makeMockVsApi() vs.API {
    var api: vs.API = std.mem.zeroes(vs.API);
    api.mapNumElements = &MockState.mapNumElements;
    api.mapGetType = &MockState.mapGetType;
    api.mapGetInt = &MockState.mapGetInt;
    api.mapGetIntArray = &MockState.mapGetIntArray;
    api.mapGetDataSize = &MockState.mapGetDataSize;
    api.mapGetData = &MockState.mapGetData;
    api.mapSetInt = &MockState.mapSetInt;
    api.mapSetData = &MockState.mapSetData;
    api.mapSetError = &MockState.mapSetError;
    api.getFrameWidth = &MockState.getFrameWidth;
    api.getFrameHeight = &MockState.getFrameHeight;
    api.getStride = &MockState.getStride;
    api.getReadPtr = &MockState.getReadPtr;
    api.getWritePtr = &MockState.getWritePtr;
    return api;
}

test "mock-vtable: ZMap empty strings, empty arrays, comptime get/set, and setErrorFmt truncation" {
    const api = makeMockVsApi();
    var dummy_core: u8 = 0;
    var dummy_map: u8 = 0;
    const zapi = ZAPI.init(&api, @ptrCast(&dummy_core), null);
    var err_buf: [8]u8 = undefined;
    const m = zapi.initZMapWithBuf(@as(*vs.Map, @ptrCast(&dummy_map)), &err_buf);

    // Empty string ("") is distinct from unset key (regression for dataSize < 1 bug).
    try testing.expectEqual(0, m.dataSize("empty", 0).?);
    try testing.expectEqualStrings("", m.getData("empty", 0).?);
    try testing.expectEqualStrings("", m.getDataZ("empty", 0).?);
    try testing.expectEqualStrings("hello", m.get([]const u8, "hello").?);
    try testing.expect(m.getData("missing", 0) == null);

    // getDataArray handles empty string elements without panicking.
    const strs = m.getDataArray("strs", testing.allocator).?;
    defer testing.allocator.free(strs);
    try testing.expectEqual(2, strs.len);
    try testing.expectEqualStrings("", strs[0]);
    try testing.expectEqualStrings("hello", strs[1]);

    // Empty typed arrays return empty slice for matching type, null for wrong type.
    try testing.expectEqual(0, m.numElements("empty_ints").?);
    try testing.expectEqual(0, m.getIntArray("empty_ints").?.len);
    try testing.expect(m.getFloatArray("empty_ints") == null);
    try testing.expectEqual(0, m.getFloatArray("empty_floats").?.len);
    try testing.expectEqualSlices(i64, &.{ 10, 20, 30 }, m.get([]const i64, "ints").?);

    // Unified get / getAt / getReservedProp / set with saturation and enum validation.
    try testing.expectEqual(@as(u8, 255), m.get(u8, "big").?);
    try testing.expectEqual(true, m.get(bool, "flag").?);
    try testing.expectEqual(false, m.getAt(bool, "flag", 1).?);
    try testing.expectEqual(vsc.MatrixCoefficient.BT709, m.getReservedProp(.Matrix).?);
    try testing.expect(m.get(vsc.MatrixCoefficient, "bad_enum") == null);
    // Out-of-range integers must return null rather than clamping via lossyCastInt.
    const SmallEnum = enum(u8) { zero = 0, max = 255 };
    try testing.expect(m.get(SmallEnum, "bad_enum") == null);
    try testing.expect(m.get(SmallEnum, "neg_enum") == null);
    try testing.expect(m.get(vs.PresetVideoFormat, "neg_enum") == null);
    try testing.expect(m.get(vs.PresetVideoFormat, "huge_enum") == null);

    m.setReservedProp(.Range, .FULL);
    try testing.expectEqual(1, MockState.last_set_int);

    // setData accepts raw binary slices containing embedded NUL bytes.
    const bin = [_]u8{ 1, 0, 2, 0 };
    m.setData("bin", &bin, .Binary, .Replace);
    try testing.expectEqualSlices(u8, &bin, MockState.last_set_data[0..MockState.last_set_data_len]);

    // setErrorFmt formats normally and truncates cleanly when message exceeds buffer.
    m.setErrorFmt("ok:{d}", .{7});
    try testing.expectEqualStrings("ok:7", MockState.last_err[0..MockState.last_err_len]);
    m.setErrorFmt("long message {d}", .{12345});
    try testing.expectEqualStrings("long me", MockState.last_err[0..MockState.last_err_len]);
}

test "mock-vtable: ZFrame slices and dimensions" {
    const api = makeMockVsApi();
    var dummy_core: u8 = 0;
    var dummy_frame: u8 = 0;
    const zapi = ZAPI.init(&api, @ptrCast(&dummy_core), null);
    const f = ZAPI.ZFrame(*vs.Frame).init(&zapi, @ptrCast(&dummy_frame));

    const dims = f.getDimensions(u8, 0);
    try testing.expectEqual(2, dims.width);
    try testing.expectEqual(2, dims.height);
    try testing.expectEqual(4, dims.stride);
    const w, const h, const s = f.getDimensions(u16, 0).tuple();
    try testing.expectEqual(2, w);
    try testing.expectEqual(2, h);
    try testing.expectEqual(2, s);
    try testing.expectEqual(8, f.getReadSlice(u8, 0).len);
    try testing.expectEqual(4, f.getReadSlice(u16, 0).len);
    try testing.expectEqual(4, f.getWriteSlice(u16, 0).len);
}
