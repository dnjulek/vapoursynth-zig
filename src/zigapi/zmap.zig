const std = @import("std");
const math = std.math;

const module = @import("../module.zig");
const vs = module.vapoursynth4;
const vsc = module.vsconstants;
const ZAPI = @import("ZAPI.zig");

/// Reserved VapourSynth frame properties, pairing each property's C key name with its Zig type.
pub const ReservedProp = enum {
    ChromaLocation,
    Range,
    ColorRange,
    FieldBased,
    Matrix,
    Primaries,
    Transfer,
    DurationNum,
    DurationDen,
    Combed,
    Field,
    PictType,
    SARNum,
    SARDen,
    SceneChangeNext,
    SceneChangePrev,

    pub fn key(comptime self: ReservedProp) [:0]const u8 {
        return "_" ++ @tagName(self);
    }

    pub fn ValueType(comptime self: ReservedProp) type {
        return switch (self) {
            .ChromaLocation => vsc.ChromaLocation,
            .Range => vsc.Range,
            .ColorRange => vsc.ColorRange,
            .FieldBased => vsc.FieldBased,
            .Matrix => vsc.MatrixCoefficient,
            .Primaries => vsc.ColorPrimaries,
            .Transfer => vsc.TransferCharacteristics,
            .DurationNum, .DurationDen, .Field, .SARNum, .SARDen => i64,
            .Combed, .SceneChangeNext, .SceneChangePrev => bool,
            .PictType => [:0]const u8,
        };
    }
};

pub fn ZMap(comptime MT: type) type {
    const PtrT = switch (@typeInfo(MT)) {
        .optional => |opt| opt.child,
        else => MT,
    };
    comptime {
        const info = @typeInfo(PtrT);
        if (info != .pointer or info.pointer.size != .one or info.pointer.child != vs.Map) {
            @compileError("ZMap expects *Map, *const Map, ?*Map, or ?*const Map, got " ++ @typeName(MT));
        }
    }
    const is_const = @typeInfo(PtrT).pointer.attrs.@"const";

    return struct {
        const Self = @This();
        map: MT,
        zapi: *const ZAPI,
        print_buf: ?[]u8 = null,

        inline fn assertWritable() void {
            if (comptime is_const) {
                @compileError("ZMap: cannot mutate a read-only " ++ @typeName(MT));
            }
        }

        pub fn init(map: MT, zapi: *const ZAPI) Self {
            return .{ .map = map, .zapi = zapi };
        }

        /// Initialize ZMap with a scratch buffer for formatted `setErrorFmt`.
        pub fn initWithBuf(map: MT, zapi: *const ZAPI, print_buf: []u8) Self {
            return .{ .map = map, .zapi = zapi, .print_buf = print_buf };
        }

        pub fn free(self: *const Self) void {
            assertWritable();
            self.zapi.freeMap(self.map);
        }

        // ------ Comptime-typed getters & setters ------ //

        /// Retrieve element 0 of `key` as `T`, returning `null` if missing, wrong type, or out of enum range.
        /// Supports `bool`, integers (saturated via `lossyCastInt`), floats, enums, `*vs.Node`,
        /// `*const vs.Frame`, `*vs.Function`, `[]const u8`, `[:0]const u8`, `[]const i64`, `[]const f64`.
        pub fn get(self: *const Self, comptime T: type, key: [:0]const u8) ?T {
            return switch (T) {
                []const i64 => self.getIntArray(key),
                []const f64 => self.getFloatArray(key),
                else => self.getAt(T, key, 0),
            };
        }

        /// Retrieve element `index` of `key` as `T`, returning `null` on error or invalid enum value.
        pub fn getAt(self: *const Self, comptime T: type, key: [:0]const u8, index: usize) ?T {
            const idx: i32 = @intCast(index);
            if (T == *vs.Node) {
                var err: vs.MapPropertyError = undefined;
                const node = self.zapi.mapGetNode(self.map, key, idx, &err);
                return if (err == .Success) node else null;
            }
            if (T == *const vs.Frame) {
                var err: vs.MapPropertyError = undefined;
                const frame = self.zapi.mapGetFrame(self.map, key, idx, &err);
                return if (err == .Success) frame else null;
            }
            if (T == *vs.Function) {
                var err: vs.MapPropertyError = undefined;
                const func = self.zapi.mapGetFunction(self.map, key, idx, &err);
                return if (err == .Success) func else null;
            }
            if (T == []const u8) return self.getData(key, index);
            if (T == [:0]const u8) return self.getDataZ(key, index);

            return switch (@typeInfo(T)) {
                .bool => blk: {
                    var err: vs.MapPropertyError = undefined;
                    const val = self.zapi.mapGetInt(self.map, key, idx, &err) != 0;
                    break :blk if (err == .Success) val else null;
                },
                .int => blk: {
                    var err: vs.MapPropertyError = undefined;
                    const val = lossyCastInt(T, self.zapi.mapGetInt(self.map, key, idx, &err));
                    break :blk if (err == .Success) val else null;
                },
                .float => blk: {
                    var err: vs.MapPropertyError = undefined;
                    const val: T = @floatCast(self.zapi.mapGetFloat(self.map, key, idx, &err));
                    break :blk if (err == .Success) val else null;
                },
                .@"enum" => blk: {
                    const raw = self.getAt(i64, key, index) orelse break :blk null;
                    break :blk std.enums.fromInt(T, raw);
                },
                else => @compileError("ZMap.getAt: unsupported property type " ++ @typeName(T)),
            };
        }

        /// Store `value` under `key` by dispatching on `@TypeOf(value)`.
        /// Supports `bool`, integers, floats, enums, byte/string slices, `[]const i64`, `[]const f64`,
        /// `?*vs.Node`, `?*const vs.Frame`, and `?*vs.Function`.
        pub fn set(self: *const Self, key: [:0]const u8, value: anytype, mode: vs.MapAppendMode) void {
            assertWritable();
            const T = @TypeOf(value);
            if (T == []const i64) {
                self.setIntArray(key, value);
                return;
            }
            if (T == []const f64) {
                self.setFloatArray(key, value);
                return;
            }
            if (T == []const u8 or T == [:0]const u8) {
                self.setData(key, value, .Utf8, mode);
                return;
            }
            if (T == *vs.Node or T == ?*vs.Node) {
                _ = self.setNode(key, value, mode);
                return;
            }
            if (T == *vs.Frame or T == *const vs.Frame or T == ?*vs.Frame or T == ?*const vs.Frame) {
                _ = self.setFrame(key, value, mode);
                return;
            }
            if (T == *vs.Function or T == ?*vs.Function) {
                _ = self.setFunction(key, value, mode);
                return;
            }
            switch (@typeInfo(T)) {
                .bool => self.setInt(key, @intFromBool(value), mode),
                .int, .comptime_int => self.setInt(key, @intCast(value), mode),
                .float, .comptime_float => self.setFloat(key, @floatCast(value), mode),
                .@"enum" => self.setInt(key, @backingInt(value), mode),
                .pointer => |p| {
                    if (p.size == .one and @typeInfo(p.child) == .array and @typeInfo(p.child).array.child == u8) {
                        self.setData(key, value, .Utf8, mode);
                    } else {
                        @compileError("ZMap.set: unsupported pointer type " ++ @typeName(T));
                    }
                },
                else => @compileError("ZMap.set: unsupported property type " ++ @typeName(T)),
            }
        }

        /// Typed getter for a reserved VapourSynth frame property.
        pub fn getReservedProp(self: *const Self, comptime prop: ReservedProp) ?prop.ValueType() {
            return self.get(prop.ValueType(), comptime prop.key());
        }

        /// Typed setter for a reserved VapourSynth frame property (`.Replace` mode).
        pub fn setReservedProp(self: *const Self, comptime prop: ReservedProp, value: prop.ValueType()) void {
            self.set(comptime prop.key(), value, .Replace);
        }

        /// Removes a reserved VapourSynth frame property from the map.
        pub fn deleteReservedProp(self: *const Self, comptime prop: ReservedProp) void {
            self.deleteKey(comptime prop.key());
        }

        // ------ Node, array, data & metadata helpers ------ //

        pub fn getNode(self: *const Self, key: [:0]const u8) ?*vs.Node {
            return self.getAt(*vs.Node, key, 0);
        }

        pub fn getNodeVi(self: *const Self, key: [:0]const u8) ?struct { *vs.Node, *const vs.VideoInfo } {
            const node = self.getNode(key) orelse return null;
            return .{ node, self.zapi.getVideoInfo(node) };
        }

        pub fn getIntArray(self: *const Self, key: [:0]const u8) ?[]const i64 {
            const len = self.numElements(key) orelse return null;
            if (len == 0) return if (self.getType(key) == .Int) &.{} else null;
            var err: vs.MapPropertyError = undefined;
            const arr_ptr = self.zapi.mapGetIntArray(self.map, key, &err);
            return if (err == .Success) arr_ptr.?[0..len] else null;
        }

        pub fn getFloatArray(self: *const Self, key: [:0]const u8) ?[]const f64 {
            const len = self.numElements(key) orelse return null;
            if (len == 0) return if (self.getType(key) == .Float) &.{} else null;
            var err: vs.MapPropertyError = undefined;
            const arr_ptr = self.zapi.mapGetFloatArray(self.map, key, &err);
            return if (err == .Success) arr_ptr.?[0..len] else null;
        }

        pub fn getData(self: *const Self, key: [:0]const u8, index: usize) ?[]const u8 {
            var err: vs.MapPropertyError = undefined;
            const len = self.dataSize(key, index) orelse return null;
            const ptr = self.zapi.mapGetData(self.map, key, @intCast(index), &err);
            return if (err == .Success) ptr.?[0..len] else null;
        }

        /// Allocates an array of slices for all `ptData` elements under `key`.
        /// Caller owns the outer slice; each element slice is borrowed from the `VSMap`
        /// and is valid only while the map lives (copy any strings you keep past `Create`).
        pub fn getDataArray(self: *const Self, key: [:0]const u8, allocator: std.mem.Allocator) ?[][]const u8 {
            const len = self.numElements(key) orelse return null;
            if (len == 0 and self.getType(key) != .Data) return null;
            const arr = allocator.alloc([]const u8, len) catch return null;
            for (0..len) |i| {
                arr[i] = self.getData(key, i) orelse {
                    allocator.free(arr);
                    return null;
                };
            }
            return arr;
        }

        /// `getData` with a guaranteed NUL terminator (`vsapi.cpp` backs `ptData` with `std::string::c_str()`).
        pub fn getDataZ(self: *const Self, key: [:0]const u8, index: usize) ?[:0]const u8 {
            var err: vs.MapPropertyError = undefined;
            const len = self.dataSize(key, index) orelse return null;
            const ptr = self.zapi.mapGetData(self.map, key, @intCast(index), &err);
            return if (err == .Success) ptr.?[0..len :0] else null;
        }

        /// Number of elements for `key`, or `null` if `key` is unset (returns `0` for empty typed arrays).
        pub fn numElements(self: *const Self, key: [:0]const u8) ?u32 {
            const ne = self.zapi.mapNumElements(self.map, key);
            return if (ne < 0) null else @bitCast(ne);
        }

        /// Byte length of `ptData` element `index`, or `null` on error (returns `0` for empty strings).
        pub fn dataSize(self: *const Self, key: [:0]const u8, index: usize) ?u32 {
            var err: vs.MapPropertyError = undefined;
            const len = self.zapi.mapGetDataSize(self.map, key, @intCast(index), &err);
            return if (len < 0 or err != .Success) null else @bitCast(len);
        }

        pub fn numKeys(self: *const Self) i32 {
            return self.zapi.mapNumKeys(self.map);
        }

        pub fn getError(self: *const Self) ?[:0]const u8 {
            return self.zapi.mapGetError(self.map);
        }

        pub fn getType(self: *const Self, key: [:0]const u8) vs.PropertyType {
            return self.zapi.mapGetType(self.map, key);
        }

        pub fn getDataTypeHint(self: *const Self, key: [:0]const u8, index: usize, err: ?*vs.MapPropertyError) vs.DataTypeHint {
            return self.zapi.mapGetDataTypeHint(self.map, key, @intCast(index), err);
        }

        pub fn getFrame(self: *const Self, key: [:0]const u8, index: usize, err: ?*vs.MapPropertyError) ?*const vs.Frame {
            return self.zapi.mapGetFrame(self.map, key, @intCast(index), err);
        }

        pub fn getFunction(self: *const Self, key: [:0]const u8, index: usize, err: ?*vs.MapPropertyError) ?*vs.Function {
            return self.zapi.mapGetFunction(self.map, key, @intCast(index), err);
        }

        pub fn invoke(self: *const Self, plugin: ?*vs.Plugin, name: [:0]const u8) ZAPI.ZMap(*vs.Map) {
            const ret = self.zapi.invoke(plugin, name, self.map);
            return self.zapi.initZMap(ret.?);
        }

        // ------ Mutating operations ------ //

        pub fn clear(self: *const Self) void {
            assertWritable();
            self.zapi.clearMap(self.map);
        }

        pub fn setInt(self: *const Self, key: [:0]const u8, n: i64, mode: vs.MapAppendMode) void {
            assertWritable();
            _ = self.zapi.mapSetInt(self.map, key, n, mode);
        }

        pub fn setFloat(self: *const Self, key: [:0]const u8, n: f64, mode: vs.MapAppendMode) void {
            assertWritable();
            _ = self.zapi.mapSetFloat(self.map, key, n, mode);
        }

        pub fn setIntArray(self: *const Self, key: [:0]const u8, arr: []const i64) void {
            assertWritable();
            _ = self.zapi.mapSetIntArray(self.map, key, arr);
        }

        pub fn setFloatArray(self: *const Self, key: [:0]const u8, arr: []const f64) void {
            assertWritable();
            _ = self.zapi.mapSetFloatArray(self.map, key, arr);
        }

        pub fn setData(self: *const Self, key: [:0]const u8, data: []const u8, dth: vs.DataTypeHint, mode: vs.MapAppendMode) void {
            assertWritable();
            _ = self.zapi.mapSetData(self.map, key, data, dth, mode);
        }

        pub fn setError(self: *const Self, err_msg: [:0]const u8) void {
            assertWritable();
            self.zapi.mapSetError(self.map, err_msg);
        }

        /// Formatted `setError`, truncating cleanly into `print_buf` (set via `initWithBuf`/`initZMapWithBuf`).
        pub fn setErrorFmt(self: *const Self, comptime fmt: []const u8, args: anytype) void {
            assertWritable();
            const buf = self.print_buf orelse @panic("ZMap.setErrorFmt: print_buf is null, use zapi.initZMapWithBuf to initialize ZMap with a buffer.");
            std.debug.assert(buf.len > 0);
            if (buf.len == 1) {
                buf[0] = 0;
                self.zapi.mapSetError(self.map, buf[0..0 :0]);
                return;
            }
            var w: std.Io.Writer = .fixed(buf[0 .. buf.len - 1]);
            w.print(fmt, args) catch {};
            buf[w.end] = 0;
            self.zapi.mapSetError(self.map, buf[0..w.end :0]);
        }

        pub fn deleteKey(self: *const Self, key: [:0]const u8) void {
            assertWritable();
            _ = self.zapi.mapDeleteKey(self.map, key);
        }

        pub fn setEmpty(self: *const Self, key: [:0]const u8, pt: vs.PropertyType) i32 {
            assertWritable();
            return self.zapi.mapSetEmpty(self.map, key, pt);
        }

        pub fn setNode(self: *const Self, key: [:0]const u8, node: ?*vs.Node, mode: vs.MapAppendMode) i32 {
            assertWritable();
            return self.zapi.mapSetNode(self.map, key, node, mode);
        }

        pub fn consumeNode(self: *const Self, key: [:0]const u8, node: ?*vs.Node, mode: vs.MapAppendMode) i32 {
            assertWritable();
            return self.zapi.mapConsumeNode(self.map, key, node, mode);
        }

        pub fn setFrame(self: *const Self, key: [:0]const u8, frame: ?*const vs.Frame, mode: vs.MapAppendMode) i32 {
            assertWritable();
            return self.zapi.mapSetFrame(self.map, key, frame, mode);
        }

        pub fn consumeFrame(self: *const Self, key: [:0]const u8, frame: ?*const vs.Frame, mode: vs.MapAppendMode) i32 {
            assertWritable();
            return self.zapi.mapConsumeFrame(self.map, key, frame, mode);
        }

        pub fn setFunction(self: *const Self, key: [:0]const u8, func: ?*vs.Function, mode: vs.MapAppendMode) i32 {
            assertWritable();
            return self.zapi.mapSetFunction(self.map, key, func, mode);
        }

        pub fn consumeFunction(self: *const Self, key: [:0]const u8, func: ?*vs.Function, mode: vs.MapAppendMode) i32 {
            assertWritable();
            return self.zapi.mapConsumeFunction(self.map, key, func, mode);
        }

        pub fn setAlpha(self: *const Self, frame: ?*const vs.Frame) void {
            _ = self.setFrame("_Alpha", frame, .Replace);
        }

        pub fn consumeAlpha(self: *const Self, frame: ?*const vs.Frame) void {
            _ = self.consumeFrame("_Alpha", frame, .Replace);
        }

        pub fn setVideoFormat(self: *const Self, key: [:0]const u8, n: vs.PresetVideoFormat, mode: vs.MapAppendMode) void {
            self.setInt(key, @backingInt(n), mode);
        }
    };
}

pub fn lossyCastInt(comptime T: type, value: anytype) T {
    if (value >= math.maxInt(T)) {
        return math.maxInt(T);
    } else if (value <= math.minInt(T)) {
        return math.minInt(T);
    } else {
        return @intCast(value);
    }
}
