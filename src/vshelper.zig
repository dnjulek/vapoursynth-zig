//! Standalone VapourSynth helper utilities (plugin IDs, strided plane copy, rational math, alignment).
//! Format/info predicates live directly as methods on `VideoFormat`, `VideoInfo`, `AudioFormat`, and `AudioInfo`.

const std = @import("std");

pub const STD_PLUGIN_ID = "com.vapoursynth.std";
pub const RESIZE_PLUGIN_ID = "com.vapoursynth.resize";
pub const TEXT_PLUGIN_ID = "com.vapoursynth.text";

pub const PluginID = enum {
    Std,
    Resize,
    Text,

    pub fn toString(self: PluginID) [:0]const u8 {
        return switch (self) {
            .Std => STD_PLUGIN_ID,
            .Resize => RESIZE_PLUGIN_ID,
            .Text => TEXT_PLUGIN_ID,
        };
    }
};

pub inline fn bitblt(dstp: anytype, dst_stride: usize, srcp: anytype, src_stride: usize, row_size: usize, height: usize) void {
    if (height == 0) return;
    var srcp8: [*]const u8 = @ptrCast(@alignCast(srcp));
    var dstp8: [*]u8 = @ptrCast(@alignCast(dstp));
    if (src_stride == dst_stride and src_stride == row_size) {
        @memcpy(dstp8[0 .. row_size * height], srcp8[0 .. row_size * height]);
    } else {
        for (0..height) |_| {
            @memcpy(dstp8[0..row_size], srcp8[0..row_size]);
            srcp8 += src_stride;
            dstp8 += dst_stride;
        }
    }
}

/// multiplies and divides a rational number, such as a frame duration, in place and reduces the result
pub inline fn muldivRational(num: *i64, den: *i64, mul: i64, div: i64) void {
    if (den.* == 0) return;
    std.debug.assert(div != 0);

    num.* *= mul;
    den.* *= div;
    var a: i64 = num.*;
    var b: i64 = den.*;

    while (b != 0) {
        const t: i64 = a;
        a = b;
        b = @rem(t, b);
    }

    if (a < 0)
        a = -a;

    num.* = @divTrunc(num.*, a);
    den.* = @divTrunc(den.*, a);
}

/// reduces a rational number in place
pub inline fn reduceRational(num: *i64, den: *i64) void {
    muldivRational(num, den, 1, 1);
}

/// adds two rational numbers in place and reduces the result
pub inline fn addRational(num: *i64, den: *i64, addnum: i64, addden: i64) void {
    if (den.* == 0) return;
    std.debug.assert(addden != 0);

    if (den.* == addden) {
        num.* += addnum;
    } else {
        const scaled_addnum = addnum * den.*;
        num.* *= addden;
        den.* *= addden;
        num.* += scaled_addnum;
        reduceRational(num, den);
    }
}

pub inline fn ceilN(x: usize, n: usize) usize {
    std.debug.assert(n != 0 and (n & (n - 1)) == 0);
    return (x + (n - 1)) & ~(n - 1);
}
