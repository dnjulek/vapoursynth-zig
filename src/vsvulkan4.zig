//! https://github.com/vapoursynth/vapoursynth/blob/master/include/VSVulkan4.h
//!
//! VapourSynth R82 (API 4.3) Vulkan GPU API bindings, obtained via
//! `vsapi.getVulkanAPI()`. Self-contained (requires no Vulkan SDK headers):
//! Vulkan dispatchable handles are opaque pointers and non-dispatchable handles
//! are 64-bit typed enums matching `<vulkan/vulkan_core.h>` on both 32- and
//! 64-bit targets.

const builtin = @import("builtin");
const vs = @import("vapoursynth4.zig");

/// Vulkan 1.4 API version required by VapourSynth (`VK_API_VERSION_1_4`).
pub const VS_VULKAN_API_VERSION: u32 = (1 << 22) | (4 << 12);

pub const VK_UUID_SIZE: usize = 16;
pub const VK_LUID_SIZE: usize = 8;

/// Whether holding an import of memory `exportGPUPlane` handed out costs the
/// process that memory a second time (`VS_GPU_IMPORT_CHARGED_AGAIN`).
pub const IMPORT_CHARGED_AGAIN: bool = builtin.os.tag == .windows;

// ---------------------------------------------------------------------------
// Minimal Vulkan C ABI types matching <vulkan/vulkan_core.h>
// ---------------------------------------------------------------------------

pub const VkDeviceSize = u64;
pub const VkDeviceAddress = u64;
pub const VkFlags = u32;
pub const VkBufferUsageFlags = VkFlags;
pub const VkMemoryPropertyFlags = VkFlags;

pub const VkResult = enum(i32) {
    success = 0,
    _,
};

/// Dispatchable Vulkan handles (pointer-sized on all platforms).
pub const VkInstance = ?*opaque {};
pub const VkPhysicalDevice = ?*opaque {};
pub const VkDevice = ?*opaque {};
pub const VkQueue = ?*opaque {};
pub const VkCommandBuffer = ?*opaque {};

/// Non-dispatchable Vulkan handles (always 64-bit in `<vulkan/vulkan_core.h>`).
pub const VkBuffer = enum(u64) { null_handle = 0, _ };
pub const VkDeviceMemory = enum(u64) { null_handle = 0, _ };
pub const VkSemaphore = enum(u64) { null_handle = 0, _ };

pub const VkMemoryRequirements = extern struct {
    size: VkDeviceSize = 0,
    alignment: VkDeviceSize = 0,
    memoryTypeBits: u32 = 0,
};

pub const PFN_vkVoidFunction = ?*const fn () callconv(.c) void;
pub const PFN_vkGetInstanceProcAddr = ?*const fn (VkInstance, [*:0]const u8) callconv(.c) PFN_vkVoidFunction;
pub const PFN_vkDeviceWaitIdle = ?*const fn (VkDevice) callconv(.c) VkResult;
pub const PFN_vkQueueWaitIdle = ?*const fn (VkQueue) callconv(.c) VkResult;
pub const PFN_vkGetSemaphoreCounterValue = ?*const fn (VkDevice, VkSemaphore, *u64) callconv(.c) VkResult;

/// Generic Vulkan function pointer slot for entries whose Vulkan parameter
/// structs are not duplicated here. Cast with `@ptrCast` when calling directly.
pub const PFN_vkGeneric = ?*const anyopaque;

// ---------------------------------------------------------------------------
// VapourSynth Vulkan opaque handles & enums
// ---------------------------------------------------------------------------

pub const GPUTimeline = opaque {};
pub const GPUBuffer = opaque {};
pub const GPUMemory = opaque {};
pub const GPUMemoryReservation = opaque {};
pub const GPUExecPool = opaque {};
pub const GPUExecContext = opaque {};
pub const GPUShader = opaque {};

pub const QueueType = enum(c_int) {
    compute = 0,
    transfer = 1,
};

pub const DrainResult = enum(c_int) {
    /// Wait established completion (and for pool wait, all release callbacks ran).
    drained = 0,
    /// Wait could not be established; submissions may still be running.
    incomplete = 1,
    /// Device was reset or lost; nothing is executing any more.
    device_lost = 2,
    _,

    pub inline fn isSafeToDestroy(self: DrainResult) bool {
        return self == .drained or self == .device_lost;
    }
};

pub const ShaderLanguage = enum(c_int) {
    glsl = 0,
};

pub const GPUReleaseFunc = ?*const fn (?*anyopaque) callconv(.c) void;

// ---------------------------------------------------------------------------
// Curated Vulkan dispatch table (VS_VK_FUNCTION_LIST, 122 entries)
// ---------------------------------------------------------------------------

pub const Functions = extern struct {
    // ---- Global (4) ----
    vkEnumerateInstanceVersion: PFN_vkGeneric,
    vkEnumerateInstanceExtensionProperties: PFN_vkGeneric,
    vkEnumerateInstanceLayerProperties: PFN_vkGeneric,
    vkCreateInstance: PFN_vkGeneric,

    // ---- Instance (13) ----
    vkDestroyInstance: PFN_vkGeneric,
    vkEnumeratePhysicalDevices: PFN_vkGeneric,
    vkGetPhysicalDeviceProperties2: PFN_vkGeneric,
    vkGetPhysicalDeviceFeatures2: PFN_vkGeneric,
    vkGetPhysicalDeviceMemoryProperties2: PFN_vkGeneric,
    vkGetPhysicalDeviceQueueFamilyProperties2: PFN_vkGeneric,
    vkGetPhysicalDeviceFormatProperties2: PFN_vkGeneric,
    vkGetPhysicalDeviceImageFormatProperties2: PFN_vkGeneric,
    vkEnumerateDeviceExtensionProperties: PFN_vkGeneric,
    vkCreateDevice: PFN_vkGeneric,
    vkGetDeviceProcAddr: PFN_vkGeneric,
    vkCreateDebugUtilsMessengerEXT: PFN_vkGeneric,
    vkDestroyDebugUtilsMessengerEXT: PFN_vkGeneric,

    // ---- Device (5) ----
    vkDestroyDevice: PFN_vkGeneric,
    vkDeviceWaitIdle: PFN_vkDeviceWaitIdle,
    vkGetDeviceQueue2: PFN_vkGeneric,
    vkQueueSubmit2: PFN_vkGeneric,
    vkQueueWaitIdle: PFN_vkQueueWaitIdle,

    // ---- Memory (6) ----
    vkAllocateMemory: PFN_vkGeneric,
    vkFreeMemory: PFN_vkGeneric,
    vkMapMemory2: PFN_vkGeneric,
    vkUnmapMemory2: PFN_vkGeneric,
    vkFlushMappedMemoryRanges: PFN_vkGeneric,
    vkInvalidateMappedMemoryRanges: PFN_vkGeneric,

    // ---- Buffers (6) ----
    vkCreateBuffer: PFN_vkGeneric,
    vkDestroyBuffer: PFN_vkGeneric,
    vkGetBufferMemoryRequirements2: PFN_vkGeneric,
    vkBindBufferMemory2: PFN_vkGeneric,
    vkGetBufferDeviceAddress: PFN_vkGeneric,
    vkGetDeviceBufferMemoryRequirements: PFN_vkGeneric,

    // ---- Images (8) ----
    vkCreateImage: PFN_vkGeneric,
    vkDestroyImage: PFN_vkGeneric,
    vkGetImageMemoryRequirements2: PFN_vkGeneric,
    vkBindImageMemory2: PFN_vkGeneric,
    vkCreateImageView: PFN_vkGeneric,
    vkDestroyImageView: PFN_vkGeneric,
    vkGetImageSubresourceLayout2: PFN_vkGeneric,
    vkGetDeviceImageMemoryRequirements: PFN_vkGeneric,

    // ---- Samplers (4) ----
    vkCreateSampler: PFN_vkGeneric,
    vkDestroySampler: PFN_vkGeneric,
    vkCreateSamplerYcbcrConversion: PFN_vkGeneric,
    vkDestroySamplerYcbcrConversion: PFN_vkGeneric,

    // ---- Descriptors (12) ----
    vkCreateDescriptorSetLayout: PFN_vkGeneric,
    vkDestroyDescriptorSetLayout: PFN_vkGeneric,
    vkCreateDescriptorPool: PFN_vkGeneric,
    vkDestroyDescriptorPool: PFN_vkGeneric,
    vkResetDescriptorPool: PFN_vkGeneric,
    vkAllocateDescriptorSets: PFN_vkGeneric,
    vkFreeDescriptorSets: PFN_vkGeneric,
    vkUpdateDescriptorSets: PFN_vkGeneric,
    vkCreateDescriptorUpdateTemplate: PFN_vkGeneric,
    vkDestroyDescriptorUpdateTemplate: PFN_vkGeneric,
    vkUpdateDescriptorSetWithTemplate: PFN_vkGeneric,
    vkGetDescriptorSetLayoutSupport: PFN_vkGeneric,

    // ---- Pipelines (10) ----
    vkCreatePipelineLayout: PFN_vkGeneric,
    vkDestroyPipelineLayout: PFN_vkGeneric,
    vkCreateComputePipelines: PFN_vkGeneric,
    vkDestroyPipeline: PFN_vkGeneric,
    vkCreatePipelineCache: PFN_vkGeneric,
    vkDestroyPipelineCache: PFN_vkGeneric,
    vkGetPipelineCacheData: PFN_vkGeneric,
    vkMergePipelineCaches: PFN_vkGeneric,
    vkCreateShaderModule: PFN_vkGeneric,
    vkDestroyShaderModule: PFN_vkGeneric,

    // ---- Command pools and buffers (10) ----
    vkCreateCommandPool: PFN_vkGeneric,
    vkDestroyCommandPool: PFN_vkGeneric,
    vkResetCommandPool: PFN_vkGeneric,
    vkTrimCommandPool: PFN_vkGeneric,
    vkAllocateCommandBuffers: PFN_vkGeneric,
    vkFreeCommandBuffers: PFN_vkGeneric,
    vkBeginCommandBuffer: PFN_vkGeneric,
    vkEndCommandBuffer: PFN_vkGeneric,
    vkResetCommandBuffer: PFN_vkGeneric,
    vkCmdExecuteCommands: PFN_vkGeneric,

    // ---- Command recording (17) ----
    vkCmdBindPipeline: PFN_vkGeneric,
    vkCmdBindDescriptorSets2: PFN_vkGeneric,
    vkCmdPushConstants2: PFN_vkGeneric,
    vkCmdPushDescriptorSet: PFN_vkGeneric,
    vkCmdPushDescriptorSetWithTemplate: PFN_vkGeneric,
    vkCmdDispatch: PFN_vkGeneric,
    vkCmdDispatchBase: PFN_vkGeneric,
    vkCmdDispatchIndirect: PFN_vkGeneric,
    vkCmdPipelineBarrier2: PFN_vkGeneric,
    vkCmdCopyBuffer2: PFN_vkGeneric,
    vkCmdCopyImage2: PFN_vkGeneric,
    vkCmdCopyBufferToImage2: PFN_vkGeneric,
    vkCmdCopyImageToBuffer2: PFN_vkGeneric,
    vkCmdBlitImage2: PFN_vkGeneric,
    vkCmdFillBuffer: PFN_vkGeneric,
    vkCmdUpdateBuffer: PFN_vkGeneric,
    vkCmdClearColorImage: PFN_vkGeneric,

    // ---- Synchronisation (15) ----
    vkCreateSemaphore: PFN_vkGeneric,
    vkDestroySemaphore: PFN_vkGeneric,
    vkWaitSemaphores: PFN_vkGeneric,
    vkSignalSemaphore: PFN_vkGeneric,
    vkGetSemaphoreCounterValue: PFN_vkGetSemaphoreCounterValue,
    vkCreateFence: PFN_vkGeneric,
    vkDestroyFence: PFN_vkGeneric,
    vkResetFences: PFN_vkGeneric,
    vkWaitForFences: PFN_vkGeneric,
    vkGetFenceStatus: PFN_vkGeneric,
    vkCreateEvent: PFN_vkGeneric,
    vkDestroyEvent: PFN_vkGeneric,
    vkCmdSetEvent2: PFN_vkGeneric,
    vkCmdResetEvent2: PFN_vkGeneric,
    vkCmdWaitEvents2: PFN_vkGeneric,

    // ---- Timestamp queries (9) ----
    vkCreateQueryPool: PFN_vkGeneric,
    vkDestroyQueryPool: PFN_vkGeneric,
    vkGetQueryPoolResults: PFN_vkGeneric,
    vkResetQueryPool: PFN_vkGeneric,
    vkCmdResetQueryPool: PFN_vkGeneric,
    vkCmdWriteTimestamp2: PFN_vkGeneric,
    vkCmdCopyQueryPoolResults: PFN_vkGeneric,
    vkCmdBeginQuery: PFN_vkGeneric,
    vkCmdEndQuery: PFN_vkGeneric,

    // ---- Debug labels (3) ----
    vkSetDebugUtilsObjectNameEXT: PFN_vkGeneric,
    vkCmdBeginDebugUtilsLabelEXT: PFN_vkGeneric,
    vkCmdEndDebugUtilsLabelEXT: PFN_vkGeneric,
};

// ---------------------------------------------------------------------------
// Info / interop structs
// ---------------------------------------------------------------------------

pub const CoreHandles = extern struct {
    instance: VkInstance = null,
    physicalDevice: VkPhysicalDevice = null,
    device: VkDevice = null,
    getInstanceProcAddr: PFN_vkGetInstanceProcAddr = null,
    computeQueueFamily: u32 = 0,
    computeQueueIndex: u32 = 0,
    transferQueueFamily: u32 = 0,
    transferQueueIndex: u32 = 0,
};

pub const PlaneInfo = extern struct {
    buffer: VkBuffer = .null_handle,
    bufferSize: VkDeviceSize = 0,
    readySemaphore: VkSemaphore = .null_handle,
    readyValue: u64 = 0,
};

pub const BufferInfo = extern struct {
    buffer: VkBuffer = .null_handle,
    address: VkDeviceAddress = 0,
    mapped: ?*anyopaque = null,
    size: VkDeviceSize = 0,
    memoryFlags: VkMemoryPropertyFlags = 0,

    pub fn mappedBytes(self: *const BufferInfo) ?[]u8 {
        const ptr: [*]u8 = @ptrCast(self.mapped orelse return null);
        return ptr[0..@intCast(self.size)];
    }
};

pub const MemoryInfo = extern struct {
    memory: VkDeviceMemory = .null_handle,
    offset: VkDeviceSize = 0,
    size: VkDeviceSize = 0,
    mapped: ?*anyopaque = null,
    memoryFlags: VkMemoryPropertyFlags = 0,

    pub fn mappedBytes(self: *const MemoryInfo) ?[]u8 {
        const ptr: [*]u8 = @ptrCast(self.mapped orelse return null);
        return ptr[0..@intCast(self.size)];
    }
};

pub const ExportedMemory = extern struct {
    memoryId: u64 = 0,
    memorySize: VkDeviceSize = 0,
    memoryTypeIndex: u32 = 0,
    offset: VkDeviceSize = 0,
    size: VkDeviceSize = 0,
    handleType: c_int = 0,
    handle: isize = 0,
};

pub const ExportedSemaphore = extern struct {
    handleType: c_int = 0,
    handle: isize = 0,
};

pub const CoreInfo = extern struct {
    deviceName: [256]u8 = @splat(0),
    deviceMemory: i64 = 0,
    budget: i64 = 0,
    allocated: i64 = 0,
    limit: i64 = 0,
    deviceUUID: [VK_UUID_SIZE]u8 = @splat(0),
    deviceLUID: [VK_LUID_SIZE]u8 = @splat(0),
    deviceNodeMask: u32 = 0,
    deviceLUIDValid: c_int = 0,
    exportHandleType: c_int = 0,
    semaphoreExportHandleType: c_int = 0,
    unifiedMemory: c_int = 0,
};

pub const DeviceListEntry = extern struct {
    deviceName: [256]u8 = @splat(0),
    apiVersion: u32 = 0,
    deviceType: c_int = 0,
    deviceMemory: i64 = 0,
    usable: c_int = 0,
    unusableReason: [256]u8 = @splat(0),
    deviceUUID: [VK_UUID_SIZE]u8 = @splat(0),
    deviceLUID: [VK_LUID_SIZE]u8 = @splat(0),
    deviceNodeMask: u32 = 0,
    deviceLUIDValid: c_int = 0,
};

// ---------------------------------------------------------------------------
// VSVULKANAPI (44 function pointers, lockstep with VSVulkan4.h)
// ---------------------------------------------------------------------------

pub const API = extern struct {
    // ---- Device selection and information (4) ----
    enumerateVulkanDevices: ?*const fn (entries: ?[*]DeviceListEntry, maxEntries: c_int, errorMessage: ?[*]u8, errorMessageSize: c_int) callconv(.c) c_int,
    setVulkanDevice: ?*const fn (core: ?*vs.Core, deviceIndex: c_int, errorMessage: ?[*]u8, errorMessageSize: c_int) callconv(.c) c_int,
    getVulkanCoreInfo: ?*const fn (core: ?*vs.Core, info: *CoreInfo, errorMessage: ?[*]u8, errorMessageSize: c_int) callconv(.c) c_int,
    setMaxVRAMUse: ?*const fn (bytes: i64, core: ?*vs.Core) callconv(.c) i64,

    // ---- Calling Vulkan on the core's device (4) ----
    getVulkanHandles: ?*const fn (core: ?*vs.Core, handles: *CoreHandles, errorMessage: ?[*]u8, errorMessageSize: c_int) callconv(.c) c_int,
    getVulkanFunctions: ?*const fn (core: ?*vs.Core, errorMessage: ?[*]u8, errorMessageSize: c_int) callconv(.c) ?*const Functions,
    lockVulkanQueue: ?*const fn (core: ?*vs.Core, queue: QueueType) callconv(.c) void,
    unlockVulkanQueue: ?*const fn (core: ?*vs.Core, queue: QueueType) callconv(.c) void,

    // ---- GPU resident frames (3) ----
    newGPUVideoFrame: ?*const fn (format: *const vs.VideoFormat, width: c_int, height: c_int, propSrc: ?*const vs.Frame, core: ?*vs.Core) callconv(.c) ?*vs.Frame,
    getGPUPlane: ?*const fn (frame: ?*const vs.Frame, plane: c_int, info: *PlaneInfo) callconv(.c) c_int,
    setGPUPlaneProducer: ?*const fn (frame: ?*const vs.Frame, plane: c_int, timeline: ?*GPUTimeline, value: u64) callconv(.c) void,

    // ---- Timelines (5) ----
    createGPUTimeline: ?*const fn (core: ?*vs.Core, errorMessage: ?[*]u8, errorMessageSize: c_int) callconv(.c) ?*GPUTimeline,
    freeGPUTimeline: ?*const fn (timeline: ?*GPUTimeline) callconv(.c) void,
    addGPUTimelineRef: ?*const fn (timeline: ?*GPUTimeline) callconv(.c) void,
    getGPUTimelineSemaphore: ?*const fn (timeline: ?*GPUTimeline) callconv(.c) VkSemaphore,
    gpuTimelineWaitValue: ?*const fn (timeline: ?*GPUTimeline, value: u64, errorMessage: ?[*]u8, errorMessageSize: c_int) callconv(.c) DrainResult,

    // ---- Memory from the core's pool (7) ----
    createGPUBuffer: ?*const fn (core: ?*vs.Core, size: VkDeviceSize, usage: VkBufferUsageFlags, requiredFlags: VkMemoryPropertyFlags, preferredFlags: VkMemoryPropertyFlags, info: *BufferInfo, errorMessage: ?[*]u8, errorMessageSize: c_int) callconv(.c) ?*GPUBuffer,
    destroyGPUBuffer: ?*const fn (buffer: ?*GPUBuffer) callconv(.c) void,
    allocateGPUMemory: ?*const fn (core: ?*vs.Core, requirements: *const VkMemoryRequirements, requiredFlags: VkMemoryPropertyFlags, preferredFlags: VkMemoryPropertyFlags, info: *MemoryInfo, errorMessage: ?[*]u8, errorMessageSize: c_int) callconv(.c) ?*GPUMemory,
    freeGPUMemory: ?*const fn (memory: ?*GPUMemory) callconv(.c) void,
    reserveGPUMemory: ?*const fn (core: ?*vs.Core, bytes: i64, errorMessage: ?[*]u8, errorMessageSize: c_int) callconv(.c) ?*GPUMemoryReservation,
    updateGPUMemoryReservation: ?*const fn (reservation: ?*GPUMemoryReservation, bytes: i64) callconv(.c) void,
    releaseGPUMemoryReservation: ?*const fn (reservation: ?*GPUMemoryReservation) callconv(.c) void,

    // ---- Shader compilation (3) ----
    compileGPUShader: ?*const fn (core: ?*vs.Core, language: ShaderLanguage, source: [*:0]const u8, errorLog: ?[*]u8, errorLogSize: c_int) callconv(.c) ?*GPUShader,
    getGPUShaderCode: ?*const fn (shader: ?*const GPUShader, sizeInBytes: *usize) callconv(.c) ?[*]const u32,
    freeGPUShader: ?*const fn (shader: ?*GPUShader) callconv(.c) void,

    // ---- Exec pools (5) ----
    createGPUExecPool: ?*const fn (core: ?*vs.Core, queue: QueueType, errorMessage: ?[*]u8, errorMessageSize: c_int) callconv(.c) ?*GPUExecPool,
    freeGPUExecPool: ?*const fn (pool: ?*GPUExecPool) callconv(.c) void,
    gpuExecPoolWaitIdle: ?*const fn (pool: ?*GPUExecPool, errorMessage: ?[*]u8, errorMessageSize: c_int) callconv(.c) DrainResult,
    gpuExecWaitValue: ?*const fn (pool: ?*GPUExecPool, value: u64, errorMessage: ?[*]u8, errorMessageSize: c_int) callconv(.c) DrainResult,
    gpuExecPoolTimeline: ?*const fn (pool: ?*GPUExecPool) callconv(.c) ?*GPUTimeline,

    // ---- Recording contexts (9) ----
    gpuExecAcquire: ?*const fn (pool: ?*GPUExecPool, errorMessage: ?[*]u8, errorMessageSize: c_int) callconv(.c) ?*GPUExecContext,
    gpuExecCommandBuffer: ?*const fn (context: ?*GPUExecContext) callconv(.c) VkCommandBuffer,
    gpuExecReadsFrame: ?*const fn (context: ?*GPUExecContext, frame: ?*const vs.Frame) callconv(.c) void,
    gpuExecWritesPlane: ?*const fn (context: ?*GPUExecContext, frame: ?*vs.Frame, plane: c_int) callconv(.c) void,
    gpuExecUsesBuffer: ?*const fn (context: ?*GPUExecContext, buffer: ?*GPUBuffer) callconv(.c) void,
    gpuExecUsesMemory: ?*const fn (context: ?*GPUExecContext, memory: ?*GPUMemory) callconv(.c) void,
    gpuExecRetain: ?*const fn (context: ?*GPUExecContext, release: GPUReleaseFunc, object: ?*anyopaque, bytes: VkDeviceSize) callconv(.c) void,
    gpuExecSubmit: ?*const fn (context: ?*GPUExecContext, signaledValue: ?*u64, errorMessage: ?[*]u8, errorMessageSize: c_int) callconv(.c) c_int,
    gpuExecAbandon: ?*const fn (context: ?*GPUExecContext) callconv(.c) void,

    // ---- Sharing frames with other APIs (4) ----
    exportGPUPlane: ?*const fn (frame: ?*const vs.Frame, plane: c_int, out: *ExportedMemory, errorMessage: ?[*]u8, errorMessageSize: c_int) callconv(.c) c_int,
    exportGPUSemaphore: ?*const fn (core: ?*vs.Core, semaphore: VkSemaphore, out: *ExportedSemaphore, errorMessage: ?[*]u8, errorMessageSize: c_int) callconv(.c) c_int,
    waitGPUFrame: ?*const fn (frame: ?*const vs.Frame, errorMessage: ?[*]u8, errorMessageSize: c_int) callconv(.c) c_int,
    getExportableFrameFilter: ?*const fn (n: c_int, node: ?*vs.Node, frameCtx: ?*vs.FrameContext, errorMessage: ?[*]u8, errorMessageSize: c_int) callconv(.c) ?*const vs.Frame,
};
