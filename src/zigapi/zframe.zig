const module = @import("../module.zig");
const vs = module.vapoursynth4;
const Frame = vs.Frame;
const VideoFormat = vs.VideoFormat;
const ZAPI = @import("ZAPI.zig");

pub const FrameOptions = struct {
    format: ?*const VideoFormat = null,
    width: ?i32 = null,
    height: ?i32 = null,
};

pub const PlaneDimensions = struct {
    width: u32,
    height: u32,
    stride: u32,

    pub fn tuple(self: PlaneDimensions) struct { u32, u32, u32 } {
        return .{ self.width, self.height, self.stride };
    }
};

pub fn ZFrame(comptime FT: type) type {
    const PtrT = switch (@typeInfo(FT)) {
        .optional => |opt| opt.child,
        else => FT,
    };
    comptime {
        const info = @typeInfo(PtrT);
        if (info != .pointer or info.pointer.size != .one or info.pointer.child != Frame) {
            @compileError("ZFrame expects *Frame, *const Frame, ?*Frame, or ?*const Frame, got " ++ @typeName(FT));
        }
    }
    const is_const = @typeInfo(PtrT).pointer.attrs.@"const";

    return struct {
        const Self = @This();
        zapi: *const ZAPI,
        frame: FT,

        inline fn assertWritable() void {
            if (comptime is_const) {
                @compileError("ZFrame: cannot write to a read-only " ++ @typeName(FT));
            }
        }

        pub fn init(zapi: *const ZAPI, frame: FT) Self {
            return .{ .zapi = zapi, .frame = frame };
        }

        pub fn deinit(self: *const Self) void {
            self.zapi.freeFrame(self.frame);
        }

        /// Creates a new frame inheriting properties from `self`, with optional format/width/height overrides.
        pub fn newVideoFrame(self: *const Self, options: FrameOptions) ZFrame(*Frame) {
            const format = options.format orelse self.zapi.getVideoFrameFormat(self.frame);
            const width = options.width orelse self.zapi.getFrameWidth(self.frame, 0);
            const height = options.height orelse self.zapi.getFrameHeight(self.frame, 0);
            return .{
                .zapi = self.zapi,
                .frame = self.zapi.newVideoFrame(format, width, height, self.frame).?,
            };
        }

        /// Same as `newVideoFrame`, zero-copy aliasing planes where `process[p] == false` from `self`.
        pub fn newVideoFrameCopyPlanes(self: *const Self, process: [3]bool) ZFrame(*Frame) {
            const planes = [3]c_int{ 0, 1, 2 };
            var cp_planes = [3]?*const Frame{
                if (process[0]) null else self.frame,
                if (process[1]) null else self.frame,
                if (process[2]) null else self.frame,
            };
            const frame = self.zapi.newVideoFrame2(
                self.zapi.getVideoFrameFormat(self.frame),
                self.zapi.getFrameWidth(self.frame, 0),
                self.zapi.getFrameHeight(self.frame, 0),
                &cp_planes,
                &planes,
                self.frame,
            );
            return .{ .zapi = self.zapi, .frame = frame.? };
        }

        /// Duplicates the frame with copy-on-write plane semantics.
        pub fn copyFrame(self: *const Self) ZFrame(*Frame) {
            return .{ .zapi = self.zapi, .frame = self.zapi.copyFrame(self.frame).? };
        }

        /// Increments the reference count of a frame.
        pub fn addFrameRef(self: *const Self) ZFrame(*const Frame) {
            return .{ .zapi = self.zapi, .frame = self.zapi.addFrameRef(self.frame).? };
        }

        /// Returns a read-only Map to a frame’s properties. Valid as long as the frame lives.
        pub fn getPropertiesRO(self: *const Self) ZAPI.ZMap(*const vs.Map) {
            const map = self.zapi.getFramePropertiesRO(self.frame).?;
            return ZAPI.ZMap(*const vs.Map).init(map, self.zapi);
        }

        /// Returns a read/write Map to a frame’s properties. Valid as long as the frame lives.
        pub fn getPropertiesRW(self: *const Self) ZAPI.ZMap(*vs.Map) {
            assertWritable();
            const map = self.zapi.getFramePropertiesRW(self.frame).?;
            return ZAPI.ZMap(*vs.Map).init(map, self.zapi);
        }

        inline fn planeSlice(self: *const Self, comptime T: type, comptime writable: bool, plane: usize) if (writable) []T else []const T {
            const height: usize = self.getHeight(plane);
            const stride: usize = self.getStride(T, plane);
            const len = height * stride;
            if (comptime writable) {
                assertWritable();
                const ptr: [*]T = @ptrCast(@alignCast(self.zapi.getWritePtr(self.frame, @intCast(plane))));
                return ptr[0..len];
            } else {
                const ptr: [*]const T = @ptrCast(@alignCast(self.zapi.getReadPtr(self.frame, @intCast(plane))));
                return ptr[0..len];
            }
        }

        /// Returns a read-only typed slice for `plane` (`u8` for raw bytes, `u16`/`f32` for typed samples).
        /// CPU-resident frames only (GPU frames have no host pointer).
        pub fn getReadSlice(self: *const Self, comptime T: type, plane: usize) []const T {
            return self.planeSlice(T, false, plane);
        }

        /// Returns all 3 read-only planes of a 3-plane CPU-resident frame.
        pub fn getReadSlices(self: *const Self, comptime T: type) [3][]const T {
            return .{ self.getReadSlice(T, 0), self.getReadSlice(T, 1), self.getReadSlice(T, 2) };
        }

        /// Returns a read-write typed slice for `plane` (`u8` for raw bytes, `u16`/`f32` for typed samples).
        /// CPU-resident frames only (GPU frames have no host pointer).
        pub fn getWriteSlice(self: *const Self, comptime T: type, plane: usize) []T {
            return self.planeSlice(T, true, plane);
        }

        /// Returns all 3 read-write planes of a 3-plane frame.
        pub fn getWriteSlices(self: *const Self, comptime T: type) [3][]T {
            return .{ self.getWriteSlice(T, 0), self.getWriteSlice(T, 1), self.getWriteSlice(T, 2) };
        }

        pub fn getWidth(self: *const Self, plane: usize) u32 {
            return @intCast(self.zapi.getFrameWidth(self.frame, @intCast(plane)));
        }

        pub fn getHeight(self: *const Self, plane: usize) u32 {
            return @intCast(self.zapi.getFrameHeight(self.frame, @intCast(plane)));
        }

        pub fn getWidthSigned(self: *const Self, plane: usize) i32 {
            return self.zapi.getFrameWidth(self.frame, @intCast(plane));
        }

        pub fn getHeightSigned(self: *const Self, plane: usize) i32 {
            return self.zapi.getFrameHeight(self.frame, @intCast(plane));
        }

        /// Stride of `plane` in elements of `T` (`u8` gives byte stride).
        pub fn getStride(self: *const Self, comptime T: type, plane: usize) u32 {
            return @intCast(@divExact(self.zapi.getStride(self.frame, @intCast(plane)), @sizeOf(T)));
        }

        /// Width, height, and `T`-element stride of `plane`.
        pub fn getDimensions(self: *const Self, comptime T: type, plane: usize) PlaneDimensions {
            return .{
                .width = self.getWidth(plane),
                .height = self.getHeight(plane),
                .stride = self.getStride(T, plane),
            };
        }
    };
}
