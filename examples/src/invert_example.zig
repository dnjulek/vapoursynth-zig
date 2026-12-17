//! https://github.com/vapoursynth/vapoursynth/blob/master/sdk/invert_example.c

const std = @import("std");
const vapoursynth = @import("vapoursynth");

const math = std.math;
const vs = vapoursynth.vapoursynth4;
const vsc = vapoursynth.vsconstants;
const ZAPI = vapoursynth.ZAPI;
const zon = @import("zon");

// https://ziglang.org/documentation/master/#Choosing-an-Allocator
const allocator = std.heap.c_allocator;

const InvertData = struct {
    node: ?*vs.Node,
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

        const src_prop = src.getPropertiesRO();
        const dst_prop = dst.getPropertiesRW();
        const prop_example: vsc.MatrixCoefficient = src_prop.getReservedProp(.Matrix) orelse .UNSPECIFIED;
        dst_prop.setInt("prop_example", @backingInt(prop_example), .Replace);
        dst_prop.setReservedProp(.ChromaLocation, .TOP_LEFT);
        dst_prop.setReservedProp(.Combed, false);
        dst_prop.setReservedProp(.Transfer, .LOG_316);

        var plane: u32 = 0;
        while (plane < d.vi.format.numPlanes) : (plane += 1) {
            var srcp = src.getReadSlice(u8, plane);
            var dstp = dst.getWriteSlice(u8, plane);

            // getDimensions returns PlaneDimensions (.width, .height, .stride);
            // call .tuple() to destructure into (w, h, stride).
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

fn invertCreate(in: ?*const vs.Map, out: ?*vs.Map, user_data: ?*anyopaque, core: ?*vs.Core, vsapi: ?*const vs.API) callconv(.c) void {
    _ = user_data;
    var d: InvertData = undefined;

    const zapi = ZAPI.init(vsapi, core, null);
    const map_in = zapi.initZMap(in);
    const map_out = zapi.initZMap(out);

    // getNodeVi returns a tuple { *vs.Node, *const vs.VideoInfo }.
    d.node, d.vi = map_in.getNodeVi("clip").?; // since "clip" is not optional, we can use ".?" here.

    if (!d.vi.isConstant() or (d.vi.format.sampleType != .Integer) or (d.vi.format.bitsPerSample != 8)) {
        map_out.setError("Invert: only constant format 8bit integer input supported");
        zapi.freeNode(d.node);
        return;
    }

    // https://ziglang.org/documentation/master/#Optionals
    const enabled = map_in.get(i32, "enabled") orelse 1;

    if ((enabled < 0) or (enabled > 1)) {
        map_out.setError("Invert: enabled must be 0 or 1");
        zapi.freeNode(d.node);
        return;
    }

    d.enabled = enabled == 1;

    const data: *InvertData = allocator.create(InvertData) catch unreachable;
    data.* = d;

    var dep = [_]vs.FilterDependency{
        .{ .source = d.node, .requestPattern = .StrictSpatial },
    };

    zapi.createVideoFilter(out, "Invert", d.vi, invertGetFrame, invertFree, .Parallel, &dep, data);
}

export fn VapourSynthPluginInit2(plugin: *vs.Plugin, vspapi: *const vs.PLUGINAPI) void {
    // Use .v4_1 for wide compatibility with older cores, or .v4_3 for R82+ GPU plugins.
    const reg = ZAPI.Plugin(.v4_1).init(plugin, vspapi);
    reg.config("com.example.zinvert", "zinvert", "VapourSynth Invert Example", zon.version);
    reg.function("Filter", "clip:vnode;enabled:int:opt;prop:data:opt;path:data[]:opt;", "clip:vnode;", invertCreate);
}
