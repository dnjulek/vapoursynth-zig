//! https://github.com/vapoursynth/vapoursynth/blob/master/sdk/invert_example.c

const std = @import("std");
const math = std.math;

const vapoursynth = @import("vapoursynth");
const vs = vapoursynth.vapoursynth4;
const vsc = vapoursynth.vsconstants;
const ZAPI = vapoursynth.ZAPI;
const zon = @import("zon");

// https://ziglang.org/documentation/master/#Choosing-an-Allocator
const allocator = std.heap.c_allocator;

const InvertData = struct {
    node: *vs.Node,
    vi: *const vs.VideoInfo,
    enabled: bool,
};

fn invertGetFrame(n: c_int, activation_reason: vs.ActivationReason, instance_data: ?*anyopaque, frame_data: ?*?*anyopaque, frame_ctx: ?*vs.FrameContext, core: ?*vs.Core, vsapi: ?*const vs.API) callconv(.c) ?*const vs.Frame {
    _ = frame_data;
    const d: *InvertData = @ptrCast(@alignCast(instance_data));
    const zapi = ZAPI.init(vsapi, core, frame_ctx);

    if (activation_reason == .Initial) {
        zapi.requestFrameFilter(n, d.node);
    } else if (activation_reason == .AllFramesReady) {
        const src = zapi.initZFrame(d.node, n);
        defer src.deinit();
        const dst = src.newVideoFrame(.{});

        const src2 = zapi.initZFrameFromVi(d.vi, null);

        const src_prop = src.getPropertiesRO();
        const dst_prop = dst.getPropertiesRW();

        const prop_example: vsc.MatrixCoefficient = src_prop.getReservedProp(.Matrix) orelse .UNSPECIFIED;
        dst_prop.setInt("prop_example", @backingInt(prop_example), .Replace);

        std.debug.assert(src_prop.getReservedProp(.Combed) == null);
        std.debug.assert(src_prop.getReservedProp(.PictType) == null);

        dst_prop.setReservedProp(.Matrix, .BT709);
        dst_prop.setReservedProp(.Primaries, .BT709);
        dst_prop.setReservedProp(.ChromaLocation, .TOP_LEFT);
        dst_prop.setReservedProp(.Range, .LIMITED);
        dst_prop.setReservedProp(.FieldBased, .PROGRESSIVE);
        dst_prop.setReservedProp(.Combed, false);
        dst_prop.setReservedProp(.Field, 1);
        dst_prop.setReservedProp(.SARNum, 1);
        dst_prop.setReservedProp(.SARDen, 1);
        dst_prop.setReservedProp(.DurationNum, 1);
        dst_prop.setReservedProp(.DurationDen, 1);
        dst_prop.setReservedProp(.SceneChangeNext, true);
        dst_prop.setReservedProp(.SceneChangePrev, false);
        dst_prop.setReservedProp(.PictType, "I");
        dst_prop.setReservedProp(.Transfer, .LOG_316);

        std.debug.assert(dst_prop.getReservedProp(.Matrix).? == .BT709);
        std.debug.assert(dst_prop.getReservedProp(.Primaries).? == .BT709);
        std.debug.assert(dst_prop.getReservedProp(.Transfer).? == .LOG_316);
        std.debug.assert(dst_prop.getReservedProp(.ChromaLocation).? == .TOP_LEFT);
        std.debug.assert(dst_prop.getReservedProp(.Range).? == .LIMITED);
        // R4.2+ cores link _ColorRange to _Range (with inverted values)
        std.debug.assert(dst_prop.getReservedProp(.ColorRange).? == .LIMITED);
        std.debug.assert(dst_prop.getReservedProp(.FieldBased).? == .PROGRESSIVE);
        std.debug.assert(dst_prop.getReservedProp(.Combed).? == false);
        std.debug.assert(dst_prop.getReservedProp(.Field).? == 1);
        std.debug.assert(dst_prop.getReservedProp(.SARNum).? == 1);
        std.debug.assert(dst_prop.getReservedProp(.SARDen).? == 1);
        std.debug.assert(dst_prop.getReservedProp(.DurationNum).? == 1);
        std.debug.assert(dst_prop.getReservedProp(.DurationDen).? == 1);
        std.debug.assert(dst_prop.getReservedProp(.SceneChangeNext).? == true);
        std.debug.assert(dst_prop.getReservedProp(.SceneChangePrev).? == false);
        std.debug.assert(std.mem.eql(u8, dst_prop.getReservedProp(.PictType).?, "I"));

        src.newVideoFrameCopyPlanes(.{ true, true, true }).deinit();
        src.newVideoFrame(.{}).deinit();

        const dim = src.getDimensions(u8, 0);
        const dim_t = dim.tuple();
        std.debug.assert(src.getReadSlice(u8, 0).len == dim_t[1] * dim_t[2]);
        std.debug.assert(dim.width == src.getWidth(0) and dim.height == src.getHeight(0) and dim.stride == src.getStride(u8, 0));

        var plane: u32 = 0;
        while (plane < d.vi.format.numPlanes) : (plane += 1) {
            var srcp = src.getReadSlice(u8, plane);
            var dstp = dst.getWriteSlice(u8, plane);

            const w, const h, const stride = src.getDimensions(u8, plane).tuple();

            var y: u32 = 0;
            while (y < h) : (y += 1) {
                var x: u32 = 0;
                while (x < w) : (x += 1) {
                    dstp[x] = if (d.enabled) ~(srcp[x]) else srcp[x];
                }

                dstp = dstp[stride..];
                srcp = srcp[stride..];
            }
        }

        dst_prop.consumeAlpha(src2.frame);

        return dst.frame;
    }

    return null;
}

fn invertFree(instance_data: ?*anyopaque, core: ?*vs.Core, vsapi: ?*const vs.API) callconv(.c) void {
    _ = core;
    const d: *InvertData = @ptrCast(@alignCast(instance_data));
    vsapi.?.freeNode.?(d.node);
    allocator.destroy(d);
}

const name = "Invert";

fn invertCreate(in: ?*const vs.Map, out: ?*vs.Map, _: ?*anyopaque, core: ?*vs.Core, vsapi: ?*const vs.API) callconv(.c) void {
    var d: InvertData = undefined;

    var print_buf: [512]u8 = @splat(0); // buffer for setErrorFmt
    const zapi = ZAPI.init(vsapi, core, null);
    const map_in = zapi.initZMap(in);
    const map_out = zapi.initZMapWithBuf(out, &print_buf);

    // getNodeVi returns a tuple { *vs.Node, *const vs.VideoInfo }.
    d.node, d.vi = map_in.getNodeVi("clip").?; // since "clip" is not optional, we can use ".?" here.

    if (!d.vi.isConstant() or (d.vi.format.sampleType != .Integer) or (d.vi.format.bitsPerSample != 8)) {
        map_out.setError("Invert: only constant format 8bit integer input supported");
        zapi.freeNode(d.node);
        return;
    }

    if (!d.vi.format.areValidDimensions(d.vi.width, d.vi.height)) {
        map_out.setError("Invert: dimensions not valid for the subsampling");
        zapi.freeNode(d.node);
        return;
    }

    // https://ziglang.org/documentation/master/#Optionals
    const enabled = map_in.get(i32, "enabled") orelse 1;

    if ((enabled < 0) or (enabled > 1)) {
        map_out.setErrorFmt("{s}: enabled must be {} or {}", .{ name, 0, 1 });
        zapi.freeNode(d.node);
        return;
    }

    d.enabled = enabled == 1;

    // Element slices are borrowed from `map_in` (valid only during `invertCreate`).
    const path = map_in.getDataArray("path", allocator).?;
    defer allocator.free(path);

    std.debug.print("path_0: {s}\n", .{path[0]});
    std.debug.print("path_1: {s}\n", .{path[1]});
    std.debug.print("path_2: {s}\n", .{path[2]});

    const prop = map_in.getData("prop", 0) orelse "empty";
    std.debug.print("prop in: {s}\n", .{prop});

    {
        const scratch = zapi.createZMap();
        defer scratch.free();
        scratch.setIntArray("ints", &.{ 1, 2, 3 });
        scratch.setFloatArray("floats", &.{ 1.5, 2.5 });
        std.debug.assert(scratch.numKeys() == 2);
        std.debug.assert(scratch.getType("ints") == .Int);
        const ints = scratch.getIntArray("ints").?;
        std.debug.assert(ints.len == 3 and ints[2] == 3);
        const floats = scratch.getFloatArray("floats").?;
        std.debug.assert(floats.len == 2 and floats[1] == 2.5);
        std.debug.assert(scratch.get(i64, "ints").? == 1);
        std.debug.assert(scratch.get(f64, "floats").? == 1.5);
        std.debug.assert(scratch.get(bool, "ints").? == true);
    }

    const data: *InvertData = allocator.create(InvertData) catch unreachable;
    data.* = d;

    var dep = [_]vs.FilterDependency{
        .{ .source = d.node, .requestPattern = .StrictSpatial },
    };

    zapi.createVideoFilter(out, name, d.vi, invertGetFrame, invertFree, .Parallel, &dep, data);
}

export fn VapourSynthPluginInit2(plugin: *vs.Plugin, vspapi: *const vs.PLUGINAPI) void {
    const reg = ZAPI.Plugin(.v4_1).init(plugin, vspapi);
    reg.config("com.example.zinvert", "zinvert", "VapourSynth Invert Example", zon.version);
    reg.function("Filter", "clip:vnode;enabled:int:opt;prop:data:opt;path:data[]:opt;", "clip:vnode;", invertCreate);
}
