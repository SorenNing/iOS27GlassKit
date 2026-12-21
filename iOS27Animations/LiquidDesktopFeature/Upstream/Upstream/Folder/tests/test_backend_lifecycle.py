"""Backend frame-failure recovery contracts and a real-entry-point macOS fixture.

Run: python3 tests/test_backend_lifecycle.py
Only Darwin runs the Objective-C++ entry-point fixture. Every platform compiles
and executes extracted production surface-mapping and uniform math as host C++.
No Metal GPU, live notify service, network, or third-party Python modules needed.
"""
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
RENDER = ROOT / "backboard/GFBackboardRender.mm"
NATIVE_SKIP = (
    "SKIP: native Objective-C++ execution requires Darwin/macOS Foundation, Metal "
    "and the Apple SDK; Linux cannot execute MacFoundation. "
    "Static contracts and fixture generation still run."
)

# The production implementation is included, never copied or rewritten. NSObject
# doubles deliberately implement only selectors used by ExecuteRender; no GPU is
# created and no Metal protocols with hundreds of unrelated methods are adopted.
NATIVE_FIXTURE = r'''#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <notify.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <vector>
#include "GFFolderIPC.h"
// Import first, then override without a macro-redefinition warning. Diagnostics
// deliberately encounter ENOTDIR; logging failures must not affect rendering.
#undef GF_FOLDER_RENDER_DIAGNOSTIC_PATH
#define GF_FOLDER_RENDER_DIAGNOSTIC_PATH "/dev/null/gf-backend-lifecycle.json"

static const char *gCase = "startup";
static void GFCheck(bool ok, const char *expression, int line) {
    if (!ok) {
        fprintf(stderr, "FAIL [%s] line %d: %s\n", gCase, line, expression);
        exit(1);
    }
}
#define CHECK(x) GFCheck(!!(x), #x, __LINE__)

static uint64_t gPacked[GF_FOLDER_MAX_SLOTS] = {};
static bool gChanged[GF_FOLDER_MAX_SLOTS] = {};
static bool gReadFails[GF_FOLDER_MAX_SLOTS] = {};
static unsigned gReads[GF_FOLDER_MAX_SLOTS] = {};
static unsigned gReadyWrites = 0, gReadyPosts = 0;
static uint32_t GFSlotForToken(int token) {
    CHECK(token > 0 && token <= (int)GF_FOLDER_MAX_SLOTS);
    return (uint32_t)(token - 1);
}
static uint32_t GFMockRegister(const char *name, int *token) {
    const size_t n = strlen(GF_FOLDER_STATE_SLOT_PREFIX);
    CHECK(strncmp(name, GF_FOLDER_STATE_SLOT_PREFIX, n) == 0);
    char *end = nullptr;
    unsigned long slot = strtoul(name + n, &end, 10);
    CHECK(end != name + n && *end == '\0' && slot < GF_FOLDER_MAX_SLOTS);
    *token = (int)slot + 1;
    return NOTIFY_STATUS_OK;
}
static uint32_t GFMockCheck(int token, int *changed) {
    uint32_t slot = GFSlotForToken(token);
    *changed = gChanged[slot] ? 1 : 0;
    gChanged[slot] = false;
    return NOTIFY_STATUS_OK;
}
static uint32_t GFMockGet(int token, uint64_t *state) {
    uint32_t slot = GFSlotForToken(token);
    ++gReads[slot];
    if (gReadFails[slot]) return NOTIFY_STATUS_FAILED;
    *state = gPacked[slot];
    gChanged[slot] = false;
    return NOTIFY_STATUS_OK;
}
static uint32_t GFMockCancel(int token) {
    (void)GFSlotForToken(token);
    return NOTIFY_STATUS_OK;
}
// A rendering frame is a read-only IPC consumer. Catch attempted publication,
// even if a future implementation adds direct notify writes instead of a helper.
static uint32_t GFMockSet(int, uint64_t) { ++gReadyWrites; return NOTIFY_STATUS_OK; }
static uint32_t GFMockPost(const char *) { ++gReadyPosts; return NOTIFY_STATUS_OK; }
#define notify_register_check GFMockRegister
#define notify_check GFMockCheck
#define notify_get_state GFMockGet
#define notify_cancel GFMockCancel
#define notify_set_state GFMockSet
#define notify_post GFMockPost
#include "GFBackboardRender.mm"
#undef notify_register_check
#undef notify_check
#undef notify_get_state
#undef notify_cancel
#undef notify_set_state
#undef notify_post

static unsigned gRenderCalls = 0, gStockCalls = 0, gStopCalls = 0;
static unsigned gShutdownCalls = 0, gTextureReads = 0;
static BOOL gRenderResult = YES;
static bool gClearOnStop = false, gClearInStock = false;
static void *gStockDestination = nullptr;
static void *gStockSource = nullptr, *gStockCommand = nullptr, *gStopCommand = nullptr;
static bool gReplaceSource = false;

@interface GFMockDevice : NSObject
@end
@implementation GFMockDevice
@end

@interface GFMockTexture : NSObject {
@public
    NSUInteger testWidth, testHeight;
    MTLTextureUsage testUsage;
    id<MTLDevice> testDevice;
}
- (NSUInteger)width;
- (NSUInteger)height;
- (MTLTextureUsage)usage;
- (MTLPixelFormat)pixelFormat;
- (id<MTLDevice>)device;
@end
@implementation GFMockTexture
- (NSUInteger)width { ++gTextureReads; return testWidth; }
- (NSUInteger)height { ++gTextureReads; return testHeight; }
- (MTLTextureUsage)usage { ++gTextureReads; return testUsage; }
- (MTLPixelFormat)pixelFormat { ++gTextureReads; return MTLPixelFormatBGRA8Unorm; }
- (id<MTLDevice>)device { ++gTextureReads; return testDevice; }
@end

@interface GFMockCommand : NSObject
@property(nonatomic) MTLCommandBufferStatus status;
@property(nonatomic, strong) id<MTLDevice> device;
@property(nonatomic, strong) NSMutableArray *handlers;
- (void)addCompletedHandler:(MTLCommandBufferHandler)handler;
- (void)finishWithStatus:(MTLCommandBufferStatus)status;
- (NSError *)error;
@end
@implementation GFMockCommand
- (instancetype)init {
    if ((self = [super init])) {
        _status = MTLCommandBufferStatusNotEnqueued;
        _handlers = [NSMutableArray new];
    }
    return self;
}
- (void)addCompletedHandler:(MTLCommandBufferHandler)handler {
    CHECK(handler != nil);
    [_handlers addObject:[handler copy]];
}
- (void)finishWithStatus:(MTLCommandBufferStatus)status {
    self.status = status;
    NSArray *pending = [_handlers copy];
    [_handlers removeAllObjects];
    for (id item in pending) {
        MTLCommandBufferHandler handler = (MTLCommandBufferHandler)item;
        handler((id<MTLCommandBuffer>)self);
    }
}
- (NSError *)error {
    return self.status == MTLCommandBufferStatusError
        ? [NSError errorWithDomain:@"GFMockCommand" code:1 userInfo:nil] : nil;
}
@end

struct GFFilterMemory { uintptr_t padding; uint32_t atom; };
struct GFSurfaceMemory {
    uint8_t head[0x30];
    int32_t bounds[6];
    uint8_t tail[0x18];
    void *texture;
};
struct GFContextMemory { uintptr_t padding; void *command; void *destination; };
struct GFObservation {
    void *command, *source, *destination;
    GFSurfaceRect sourceRect, destinationRect;
    GFFolderGeometryState geometry;
    bool isDark;
};
static std::vector<GFObservation> gObservations;

// Definitions intentionally follow the real implementation/header. No stub or
// reference to the removed process-lifetime disable function is required.
extern "C" BOOL GFTheseusRenderToDestinationWithRects(
    id<MTLDevice> device, id<MTLLibrary> library, id<MTLCommandBuffer> command,
    id<MTLTexture> source, id<MTLTexture> destination,
    const GFSurfaceRect *sourceRect, const GFSurfaceRect *destinationRect,
    const GFFolderGeometryState *geometry, bool isDark, bool, int32_t, int32_t) {
    CHECK(device && !library && command && source && destination);
    CHECK(geometry && geometry->valid);
    GFSurfaceRect sr = sourceRect ? *sourceRect : GFSurfaceRect{0, 0, source.width, source.height};
    GFSurfaceRect dr = destinationRect ? *destinationRect : GFSurfaceRect{0, 0, destination.width, destination.height};
    ++gRenderCalls;
    gObservations.push_back({(__bridge void *)command, (__bridge void *)source,
                             (__bridge void *)destination, sr, dr, *geometry, isDark});
    return gRenderResult;
}
extern "C" BOOL GFTheseusRenderToDestination(
    id<MTLDevice> device, id<MTLLibrary> library, id<MTLCommandBuffer> command,
    id<MTLTexture> source, id<MTLTexture> destination,
    const GFFolderGeometryState *geometry, bool isDark) {
    return GFTheseusRenderToDestinationWithRects(device, library, command, source, destination,
                                                 nullptr, nullptr, geometry, isDark);
}
extern "C" void GFTheseusRendererShutdown(void) { ++gShutdownCalls; }

static bool GFLookup(uint32_t atom, GFBackboardRoute *out) {
    if (atom == 101) { *out = {3, false}; return true; }
    if (atom == 202) { *out = {17, true}; return true; }
    return false;
}
static void GFStock(void *, void *, uintptr_t, void *context, float,
                    void *surface, float scale, uintptr_t, uintptr_t, uintptr_t, uintptr_t) {
    CHECK(scale == 0.0f);
    ++gStockCalls;
    GFContextMemory *memory = (GFContextMemory *)context;
    memory->destination = gStockDestination;
    if (gStockCommand) memory->command = gStockCommand;
    if (gReplaceSource) ((GFSurfaceMemory *)surface)->texture = gStockSource;
    if (gClearInStock) memory->command = nullptr;
}
static void GFStop(void *context) {
    ++gStopCalls;
    if (gStopCommand) ((GFContextMemory *)context)->command = gStopCommand;
    if (gClearOnStop) ((GFContextMemory *)context)->command = nullptr;
}
static void GFSetGeometry(uint32_t slot, float width, bool dark) {
    gPacked[slot] = GFFolderPackGeometryState(width, 80, 12, 2, dark, false);
    gChanged[slot] = true;
}
static void GFAvailable(void) {
    CHECK(gConfigured);
    CHECK(gShutdownCalls == 0);
    CHECK(gReadyWrites == 0 && gReadyPosts == 0);
}
''' 


def fixture_source():
    """Return the complete native fixture without touching production sources."""
    return NATIVE_FIXTURE + NATIVE_CASES

NATIVE_CASES = r'''
struct GFFixture {
    GFMockDevice *__strong device = [GFMockDevice new];
    GFMockDevice *__strong otherDevice = [GFMockDevice new];
    GFMockTexture *__strong source = [GFMockTexture new];
    GFMockTexture *__strong destination = [GFMockTexture new];
    GFMockCommand *__strong command = nil;
    GFFilterMemory filter{};
    GFSurfaceMemory sourceSurface{}, destinationSurface{};
    GFContextMemory context{};
    uint32_t slot;
    bool produceDestination = true;
    explicit GFFixture(uint32_t s = 3) : slot(s) { restore(); }
    void restore() {
        command = [GFMockCommand new];
        command.device = (id<MTLDevice>)device;
        source->testWidth = destination->testWidth = slot == 3 ? 240 : 440;
        source->testHeight = destination->testHeight = 160;
        source->testUsage = MTLTextureUsageShaderRead;
        destination->testUsage = MTLTextureUsageRenderTarget;
        source->testDevice = destination->testDevice = (id<MTLDevice>)device;
        sourceSurface.texture = (__bridge void *)source;
        destinationSurface.texture = (__bridge void *)destination;
        int32_t w = (int32_t)source->testWidth, h = (int32_t)source->testHeight;
        int32_t defBounds[6] = {w, h, 0, 0, w, h};
        memcpy(sourceSurface.bounds, defBounds, sizeof(defBounds));
        memcpy(destinationSurface.bounds, defBounds, sizeof(defBounds));
        context.command = (__bridge void *)command;
        context.destination = nullptr; // stock must bind it on every frame
        filter.atom = slot == 3 ? 101 : 202;
        produceDestination = true;
        gClearOnStop = gClearInStock = gReplaceSource = false;
        gStockSource = gStockCommand = gStopCommand = nullptr;
        gRenderResult = YES;
        gBindings.stopEncoders = GFStop;
    }
    void run() {
        unsigned stockBefore = gStockCalls;
        gStockDestination = produceDestination ? &destinationSurface : nullptr;
        RenderCall call{};
        call.filter = &filter;
        call.context = &context;
        call.surface = &sourceSurface;
        call.opacity = 1.0f;
        call.scale = 1.0f;
        ExecuteRender(call); // actual static production entry point
        CHECK(gStockCalls == stockBefore + 1);
        GFAvailable();
    }
    void expectRender() {
        unsigned before = gRenderCalls, stops = gStopCalls;
        run();
        CHECK(gRenderCalls == before + 1);
        CHECK(gStopCalls == stops + 1);
        const GFObservation &last = gObservations.back();
        CHECK(last.command == (__bridge void *)command);
        CHECK(last.source == (__bridge void *)source);
        CHECK(last.destination == (__bridge void *)destination);
        CHECK(last.geometry.widthPt == (slot == 3 ? 120.0f : 220.0f));
        CHECK(last.geometry.heightPt == 80.0f && last.geometry.screenScale == 2.0f);
        CHECK(last.isDark == (slot == 17));
    }
};

template <typename Mutation>
static void GFFault(const char *name, Mutation mutate,
                    unsigned attemptedRenders = 0, unsigned expectedStops = 0) {
    gCase = name;
    GFFixture fixture;
    unsigned before = gRenderCalls, stops = gStopCalls;
    mutate(fixture);
    fixture.run();
    CHECK(gRenderCalls == before + attemptedRenders);
    CHECK(gStopCalls == stops + expectedStops);
    // Do not configure/reset/shutdown the backend, or change its IPC readiness.
    // Repair only this frame's input. The *immediately next* frame must encode.
    fixture.restore();
    fixture.expectRender();
    printf("PASS transient: %s\n", name);
}

static void GFUnknownUsageAndResourceTiming() {
    gCase = "unknown_usage_and_post_stock_resources";
    GFFixture fixture;
    fixture.source->testUsage = MTLTextureUsageUnknown;
    fixture.expectRender();
    fixture.restore();
    fixture.destination->testUsage = MTLTextureUsageUnknown;
    fixture.expectRender();
    fixture.source->testUsage = MTLTextureUsageUnknown;
    fixture.expectRender();
    fixture.restore();
    GFMockTexture *replacementSource = [GFMockTexture new];
    replacementSource->testWidth = 240; replacementSource->testHeight = 160;
    replacementSource->testUsage = MTLTextureUsageUnknown;
    replacementSource->testDevice = (id<MTLDevice>)fixture.device;
    GFMockCommand *replacementCommand = [GFMockCommand new];
    replacementCommand.device = (id<MTLDevice>)fixture.device;
    gReplaceSource = true;
    gStockSource = (__bridge void *)replacementSource;
    gStockCommand = (__bridge void *)replacementCommand;
    fixture.run();
    CHECK(gObservations.back().source == (__bridge void *)replacementSource);
    CHECK(gObservations.back().command == (__bridge void *)replacementCommand);
    CHECK(fixture.command.handlers.count == 0 && replacementCommand.handlers.count == 1);
    fixture.restore();
    gStopCommand = (__bridge void *)replacementCommand;
    fixture.run();
    CHECK(gObservations.back().command == (__bridge void *)replacementCommand);
    // Stock can also create resources that were nil on entry. It is the
    // post-stock pair, not the preflight snapshot, that defines this frame.
    fixture.restore();
    fixture.sourceSurface.texture = nullptr;
    fixture.context.command = nullptr;
    gReplaceSource = true;
    gStockSource = (__bridge void *)replacementSource;
    gStockCommand = (__bridge void *)replacementCommand;
    unsigned before = gRenderCalls;
    fixture.run();
    CHECK(gRenderCalls == before + 1);
    CHECK(gObservations.back().source == (__bridge void *)replacementSource);
    CHECK(gObservations.back().command == (__bridge void *)replacementCommand);
    // Transition from a pre-stock full source to a post-stock 1px domain.
    // Geometry explicitly describes that LOCAL domain, not the device crop.
    for (NSUInteger width : {1U, 4U, 192U}) {
        fixture.restore();
        gPacked[3] = GFFolderPackGeometryState((float)width, 192, 0.5f, 1, false, false);
        gChanged[3] = true;
        replacementSource->testWidth = fixture.destination->testWidth = width;
        replacementSource->testHeight = fixture.destination->testHeight = 192;
        gReplaceSource = true;
        gStockSource = (__bridge void *)replacementSource;
        gStockCommand = (__bridge void *)replacementCommand;
        before = gRenderCalls;
        fixture.run();
        CHECK(gRenderCalls == before + 1);
        CHECK(gObservations.back().source == (__bridge void *)replacementSource);
        CHECK(gObservations.back().geometry.widthPt == (float)width);
    }
    // Negative controls: degenerate 1px/4px slivers, mismatched pooled surfaces,
    // App Library edge crops, and full-screen framebuffers (including expanded folder
    // 330.7x362.7@3 -> 1293x2856) must all be rejected cleanly.
    gPacked[3] = GFFolderPackGeometryState(64, 64, 14.375f, 3, false, false);
    gChanged[3] = true;
    for (NSUInteger width : {1U, 4U}) {
        fixture.restore();
        fixture.source->testWidth = fixture.destination->testWidth = width;
        fixture.source->testHeight = fixture.destination->testHeight = 192;
        before = gRenderCalls;
        unsigned stops = gStopCalls;
        fixture.run();
        CHECK(gRenderCalls == before && gStopCalls == stops);
    }
    // Blur-margined small folder (245x247 -> 194x194) and expanded zoom (983x1077 -> 887x970)
    // must render via centered source-only crop (never reading destinationTexture).
    {
        fixture.restore();
        fixture.source->testWidth = 245; fixture.source->testHeight = 247;
        fixture.destination->testWidth = 194; fixture.destination->testHeight = 194;
        fixture.destination->testUsage = MTLTextureUsageRenderTarget; // proves destination is NEVER read
        before = gRenderCalls;
        fixture.run();
        CHECK(gRenderCalls == before + 1);
    }
    // Wildly mismatched pooled surface (158x1464 -> 245x247) MUST be rejected.
    {
        fixture.restore();
        fixture.source->testWidth = 158; fixture.source->testHeight = 1464;
        fixture.destination->testWidth = 245; fixture.destination->testHeight = 247;
        before = gRenderCalls;
        fixture.run();
        CHECK(gRenderCalls == before);
    }
    // Full-screen framebuffer (1293x2856) for expanded folder MUST be rejected (prevents whole-screen glass bug).
    {
        fixture.restore();
        gPacked[3] = GFFolderPackGeometryState(330.6875f, 362.6875f, 38.0f, 3, false, false);
        gChanged[3] = true;
        fixture.source->testWidth = 992; fixture.source->testHeight = 1088;
        fixture.destination->testWidth = 1293; fixture.destination->testHeight = 2856;
        fixture.destination->testUsage = MTLTextureUsageShaderRead | MTLTextureUsageRenderTarget;
        before = gRenderCalls;
        fixture.run();
        CHECK(gRenderCalls == before);
        fixture.source->testWidth = 1293; fixture.source->testHeight = 2856;
        before = gRenderCalls;
        fixture.run();
        CHECK(gRenderCalls == before);
    }
    // App Library partial scroll crop (387x510, 510x66) renders smoothly without blinking out.
    {
        fixture.restore();
        gPacked[3] = GFFolderPackGeometryState(170.0f, 170.0f, 23.0f, 3, false, false);
        gChanged[3] = true;
        fixture.source->testWidth = fixture.destination->testWidth = 387;
        fixture.source->testHeight = fixture.destination->testHeight = 510;
        before = gRenderCalls;
        fixture.run();
        CHECK(gRenderCalls == before + 1);
    }
    // Real device folder closing zoom (209x211 for 330.6875x362.6875@3) and opening zoom (959x1051 for 64x64@3).
    {
        fixture.restore();
        gPacked[3] = GFFolderPackGeometryState(330.6875f, 362.6875f, 38.0f, 3, false, false);
        gChanged[3] = true;
        fixture.source->testWidth = fixture.destination->testWidth = 209;
        fixture.source->testHeight = fixture.destination->testHeight = 211;
        before = gRenderCalls;
        fixture.run();
        CHECK(gRenderCalls == before + 1);
    }
    {
        fixture.restore();
        gPacked[3] = GFFolderPackGeometryState(64.0f, 64.0f, 14.375f, 3, false, false);
        gChanged[3] = true;
        fixture.source->testWidth = fixture.destination->testWidth = 959;
        fixture.source->testHeight = fixture.destination->testHeight = 1051;
        before = gRenderCalls;
        fixture.run();
        CHECK(gRenderCalls == before + 1);
    }
    GFSetGeometry(3, 120, false);
    fixture.restore();
    fixture.expectRender();
    puts("PASS thin_local_and_unmapped_device_crop");
    puts("PASS unknown_usage_and_post_stock_resources");
}

static void GFCompletionError() {
    gCase = "command_completion_error";
    GFFixture fixture;
    fixture.expectRender();
    GFMockCommand *failedCommand = fixture.command;
    CHECK(failedCommand.handlers.count == 1);
    [failedCommand finishWithStatus:MTLCommandBufferStatusError];
    CHECK(failedCommand.status == MTLCommandBufferStatusError);
    GFAvailable();
    fixture.restore();
    fixture.expectRender();
    // Keep a genuinely pending handler while a newer command renders first.
    GFMockCommand *lateCommand = fixture.command;
    CHECK(lateCommand.handlers.count == 1);
    fixture.restore();
    fixture.expectRender();
    [lateCommand finishWithStatus:MTLCommandBufferStatusError];
    GFAvailable();
    fixture.restore();
    fixture.expectRender();
    puts("PASS command_completion_error");
}

static void GFSlotsAndRetirement() {
    gCase = "independent_slots_and_retired_geometry";
    GFFixture first(3), second(17);
    unsigned before = gRenderCalls;
    first.sourceSurface.texture = nullptr;
    first.run();
    CHECK(gRenderCalls == before);
    second.expectRender();
    first.restore();
    first.expectRender();
    CHECK(gStateRegistered[3] && gStateRegistered[17]);
    CHECK(gStateTokens[3] != gStateTokens[17]);
    CHECK(gCachedGeometry[3].widthPt == 120.0f);
    CHECK(gCachedGeometry[17].widthPt == 220.0f);

    // Invalidate previously cached geometry through the same notify path that
    // production uses. A retired route is stock-only, not a renderer failure.
    gPacked[3] = 0;
    gChanged[3] = true;
    unsigned reads = gReads[3];
    before = gRenderCalls;
    unsigned stops = gStopCalls, textureReads = gTextureReads;
    first.run();
    CHECK(gRenderCalls == before && gStopCalls == stops);
    CHECK(gTextureReads == textureReads);
    CHECK(gReads[3] == reads + 1 && !gCachedGeometry[3].valid);
    second.expectRender();

    // Cached-invalid geometry must still short-circuit before touching Metal.
    first.sourceSurface.texture = nullptr;
    first.context.command = nullptr;
    first.produceDestination = false;
    before = gRenderCalls;
    stops = gStopCalls;
    reads = gReads[3];
    first.run();
    CHECK(gRenderCalls == before && gStopCalls == stops);
    CHECK(gReads[3] == reads); // unchanged notify state uses cached retirement
    second.expectRender();

    GFSetGeometry(3, 120, false);
    first.restore();
    first.expectRender();
    CHECK(gCachedGeometry[3].valid);
    puts("PASS independent_slots_and_retired_geometry");
}

static void GFStableAtomThemeAndIPCFailure() {
    gCase="stable_atom_live_theme_and_ipc_error";
    GFFixture fixture(3);
    fixture.expectRender();
    GFSetGeometry(3,120,true); // same light.v0 route; shared geometry is dark
    fixture.run();
    CHECK(gObservations.back().isDark);
    CHECK(gObservations.back().geometry.isDark);
    gReadFails[3]=true; gChanged[3]=true;
    unsigned before=gRenderCalls;
    fixture.run();
    CHECK(gRenderCalls==before+1);
    CHECK(gObservations.back().isDark); // failed read cannot blank a live route
    gReadFails[3]=false;
    GFSetGeometry(3,120,false);
    fixture.expectRender();
    puts("PASS stable_atom_live_theme_and_ipc_error");
}
static void GFPooledSurfaceActiveBounds() {
    gCase = "pooled_surface_active_bounds";
    GFFixture fixture(3);
    gPacked[3] = GFFolderPackGeometryState(64, 64, 14.375f, 3, false, false);
    gChanged[3] = true;
    // Real iOS 17.2.1 closing folder on Home Screen: pooled 224x224 backing textures
    // at screen-space worldOrigin (108, 602) carrying active 198x198 pixels at texture (0, 0).
    fixture.source->testWidth = fixture.source->testHeight = 224;
    fixture.destination->testWidth = fixture.destination->testHeight = 224;
    int32_t sb[6] = {224, 224, 108, 602, 198, 198};
    int32_t db[6] = {224, 224, 108, 602, 198, 198};
    memcpy(fixture.sourceSurface.bounds, sb, sizeof(sb));
    memcpy(fixture.destinationSurface.bounds, db, sizeof(db));
    unsigned before = gRenderCalls;
    fixture.run();
    CHECK(gRenderCalls == before + 1);
    CHECK(gSurfaceBoundsOffset.load() == 0x30);
    const GFObservation &obs = gObservations.back();
    CHECK(obs.sourceRect.x == 0 && obs.sourceRect.y == 0 &&
          obs.sourceRect.w == 198 && obs.sourceRect.h == 198);
    CHECK(obs.destinationRect.x == 0 && obs.destinationRect.y == 0 &&
          obs.destinationRect.w == 198 && obs.destinationRect.h == 198);
    // Negative worldOrigin when scrolled partially off the left/top screen edge.
    fixture.restore();
    fixture.source->testWidth = 192; fixture.source->testHeight = 192;
    fixture.destination->testWidth = 192; fixture.destination->testHeight = 192;
    int32_t sbNeg[6] = {192, 192, -64, 602, 128, 192};
    int32_t dbNeg[6] = {192, 192, -64, 602, 128, 192};
    memcpy(fixture.sourceSurface.bounds, sbNeg, sizeof(sbNeg));
    memcpy(fixture.destinationSurface.bounds, dbNeg, sizeof(dbNeg));
    before = gRenderCalls;
    fixture.run();
    CHECK(gRenderCalls == before + 1);
    CHECK(gObservations.back().sourceRect.x == 0 && gObservations.back().sourceRect.y == 0 &&
          gObservations.back().sourceRect.w == 128 && gObservations.back().sourceRect.h == 192);
    CHECK(gObservations.back().destinationRect.x == 0 && gObservations.back().destinationRect.y == 0 &&
          gObservations.back().destinationRect.w == 128 && gObservations.back().destinationRect.h == 192);
    // Exact f_019 close-settle case: src 192x192 -> dst 194x194 at screen origin (108, 602).
    fixture.restore();
    fixture.source->testWidth = fixture.source->testHeight = 192;
    fixture.destination->testWidth = fixture.destination->testHeight = 194;
    int32_t sb2[6] = {192, 192, 108, 602, 192, 192};
    int32_t db2[6] = {194, 194, 108, 602, 194, 194};
    memcpy(fixture.sourceSurface.bounds, sb2, sizeof(sb2));
    memcpy(fixture.destinationSurface.bounds, db2, sizeof(db2));
    before = gRenderCalls;
    fixture.run();
    CHECK(gRenderCalls == before + 1);
    CHECK(gObservations.back().destinationRect.w == 194 && gObservations.back().destinationRect.h == 194);
    GFSetGeometry(3, 120, false);
    puts("PASS pooled_surface_active_bounds");
}
int main() {
    @autoreleasepool {
        GFBackboardRenderBindings bindings{};
        bindings.layout.filterAtomOffset = offsetof(GFFilterMemory, atom);
        bindings.layout.sourceTextureOffset = offsetof(GFSurfaceMemory, texture);
        bindings.layout.destinationTextureOffset = offsetof(GFSurfaceMemory, texture);
        bindings.layout.contextDestinationOffset = offsetof(GFContextMemory, destination);
        bindings.layout.commandBufferOffset = offsetof(GFContextMemory, command);
        bindings.previousRender13 = GFStock;
        bindings.stopEncoders = GFStop;
        bindings.lookupRoute = GFLookup;
        CHECK(GFBackboardRenderConfigure(&bindings)); // only configure call
        GFSetGeometry(3, 120, false);
        GFSetGeometry(17, 220, true);
        GFFixture baseline;
        baseline.expectRender();
        puts("PASS baseline");

        GFFault("nil_source", [](GFFixture &f) { f.sourceSurface.texture = nullptr; });
        GFFault("nil_initial_command", [](GFFixture &f) { f.context.command = nullptr; });
        GFFault("nil_destination_surface", [](GFFixture &f) { f.produceDestination = false; });
        GFFault("nil_destination_texture", [](GFFixture &f) { f.destinationSurface.texture = nullptr; });
        GFFault("width_mismatch", [](GFFixture &f) { f.destination->testWidth = 1024; });
        GFFault("height_mismatch", [](GFFixture &f) { f.destination->testHeight = 1024; });
        GFFault("undersized_dimension", [](GFFixture &f) { f.destination->testWidth = 1; });
        GFFault("usage_mismatch", [](GFFixture &f) { f.destination->testUsage = MTLTextureUsageShaderRead; });
        GFFault("source_usage_mismatch", [](GFFixture &f) { f.source->testUsage = MTLTextureUsageRenderTarget; });
        GFFault("nil_source_after_stock", [](GFFixture &) { gReplaceSource = true; });
        GFFault("nil_destination_device", [](GFFixture &f) { f.destination->testDevice = nil; });
        GFFault("command_device_mismatch", [](GFFixture &f) { f.command.device = (id<MTLDevice>)f.otherDevice; });
        GFFault("command_state_unavailable", [](GFFixture &f) { f.command.status = MTLCommandBufferStatusCommitted; }, 0, 1);
        GFFault("stop_encoder_unavailable", [](GFFixture &) { gBindings.stopEncoders = nullptr; });
        GFFault("device_mismatch", [](GFFixture &f) { f.destination->testDevice = (id<MTLDevice>)f.otherDevice; });
        GFFault("nil_source_device", [](GFFixture &f) { f.source->testDevice = nil; });
        GFFault("nil_command_after_stock", [](GFFixture &) { gClearInStock = true; });
        GFFault("nil_command_after_stop", [](GFFixture &) { gClearOnStop = true; }, 0, 1);
        GFFault("render_returns_NO", [](GFFixture &) { gRenderResult = NO; }, 1, 1);
        GFUnknownUsageAndResourceTiming();
        GFCompletionError();
        GFSlotsAndRetirement();
        GFStableAtomThemeAndIPCFailure();
        GFPooledSurfaceActiveBounds();
        GFAvailable();
        GFBackboardRenderShutdown();
        CHECK(!gConfigured && gShutdownCalls == 1);
        CHECK(gReadyWrites == 0 && gReadyPosts == 0);
        puts("PASS backend lifecycle: ready_writes=0 ready_posts=0");
    }
    return 0;
}
'''

TRANSIENT_CASES = (
    "nil_source", "nil_initial_command", "nil_destination_surface",
    "nil_destination_texture", "width_mismatch", "height_mismatch",
    "undersized_dimension", "usage_mismatch", "source_usage_mismatch", "device_mismatch",
    "nil_destination_device", "command_device_mismatch", "command_state_unavailable",
    "stop_encoder_unavailable", "nil_source_after_stock",
    "nil_source_device", "nil_command_after_stock", "nil_command_after_stop",
    "render_returns_NO",
)


def _without_comments(text):
    return re.sub(r"//[^\n]*|/\*.*?\*/", "", text, flags=re.S)


def _execute_body(source):
    start = re.search(r"static\s+void\s+ExecuteRender\s*\([^)]*\)\s*\{", source)
    if not start:
        raise AssertionError("production ExecuteRender definition missing")
    depth = 1
    pos = start.end()
    end = pos
    while end < len(source) and depth:
        depth += (source[end] == "{") - (source[end] == "}")
        end += 1
    if depth:
        raise AssertionError("unbalanced ExecuteRender body")
    return source[pos:end - 1]


def production_cpu_fixture():
    """Compile production C++ math verbatim; substitute only SIMD POD builtins.

    This is not a Python reimplementation or a string-matching test. The same
    mapping used by ExecuteRender/the real renderer runs against numeric inputs,
    and the production uniform builder verifies shape size/radius/physical scale.
    """
    header = (ROOT / "backboard/GFTheseusClearRenderer.h").read_text()
    renderer = (ROOT / "backboard/GFTheseusClearRenderer.mm").read_text()
    types = header[header.index("typedef struct GFTheseusBlurParams"):
                   header.index("#ifdef __cplusplus", header.index("typedef struct GFTheseusBlurParams"))]
    mapping = header.split("// GF_SURFACE_MAPPING_BEGIN", 1)[1].split("// GF_SURFACE_MAPPING_END", 1)[0]
    constants = renderer[renderer.index("static constexpr float kTintSpectrum"):
                         renderer.index("static constexpr size_t kMaxPooledTextures")]
    math = renderer[renderer.index("void GFTheseusComputeBlurSpec("):
                    renderer.index("BOOL GFTheseusRenderToDestination(")]
    return r'''#include <stdint.h>
#include <stddef.h>
#include <math.h>
#include <string.h>
#include <stdio.h>
#include <stdlib.h>
#include "GFFolderIPC.h"
#include "GFBackboardRouteTable.h"
#include "GFExactCache.h"
struct alignas(8) simd_float2 { float x,y; };
struct alignas(16) simd_float4 { float x,y,z,w; };
static simd_float2 simd_make_float2(float x,float y) { return {x,y}; }
static simd_float4 simd_make_float4(float x,float y,float z,float w) { return {x,y,z,w}; }
#define CHECK(x) do { if (!(x)) { fprintf(stderr,"FAIL CPU line %d: %s\n",__LINE__,#x); exit(1); } } while(0)
''' + types + mapping + constants + math + CPU_CASES


CPU_CASES = r'''
static GFFolderGeometryState geometry(float w, float h, float r, float scale) {
    return GFFolderUnpackGeometryState(GFFolderPackGeometryState(w,h,r,scale,false,false));
}
int main() {
    static_assert(sizeof(GFTheseusGlassParams)==1152,"production uniform ABI");
    auto full = geometry(64,64,14.375f,3);
    auto expanded = geometry(310,310,38.0f,3);
    auto expandedReal = geometry(330.6875f,362.6875f,38.0f,3);
    auto libraryPod = geometry(170,170,23.0f,3);
    auto one = geometry(1,192,0.5f,1);
    auto four = geometry(4,192,1.5f,1);
    struct Case { const char *name; uint64_t sw,sh,dw,dh; GFFolderGeometryState g; GFTheseusSurfaceStatus want; bool wantCrop; };
    Case cases[] = {
        {"full",192,192,192,192,full,GFTheseusSurfaceLocal,false},
        {"steady_194x194",194,194,194,194,full,GFTheseusSurfaceLocal,false},
        {"steady_245x247",245,247,245,247,full,GFTheseusSurfaceLocal,false},
        {"steady_library_510x510",510,510,510,510,libraryPod,GFTheseusSurfaceLocal,false},
        {"steady_expanded_992x1088",992,1088,992,1088,expandedReal,GFTheseusSurfaceLocal,false},
        {"padded_dst_16px",192,192,224,192,full,GFTheseusSurfaceLocal,false},
        {"device_small_padded_194_to_245x247",194,194,245,247,full,GFTheseusSurfaceLocal,false},
        {"device_library_padded_488_to_510",488,510,510,510,libraryPod,GFTheseusSurfaceLocal,false},
        // 0.1.7 real device blur-margin cases: source > destination -> centered source-only crop!
        {"device_small_crop_245x247_to_194x194",245,247,194,194,full,GFTheseusSurfaceLocal,true},
        {"device_small_crop_146x192_to_128x192",146,192,128,192,full,GFTheseusSurfaceLocal,true},
        {"device_expanded_crop_983x1077_to_887x970",983,1077,887,970,expandedReal,GFTheseusSurfaceLocal,true},
        // 0.1.13 real device shrinking close frames (196..288px) & mixed-axis rounding:
        // render full real shrinking dimensions continuously with no premature 192x192 collapse.
        {"device_close_shrink_284x284",284,284,284,284,full,GFTheseusSurfaceLocal,false},
        {"device_close_shrink_270x270",270,270,270,270,full,GFTheseusSurfaceLocal,false},
        {"device_close_oversized_245x245",245,245,245,245,full,GFTheseusSurfaceLocal,false},
        {"device_close_mixed_245x245_to_244x251",245,245,244,251,full,GFTheseusSurfaceLocal,true},
        {"device_close_mixed_245x247_to_243x250",245,247,243,250,full,GFTheseusSurfaceLocal,true},
        {"device_zoom_mixed_171x172_to_172x171",171,172,172,171,full,GFTheseusSurfaceLocal,true},
        {"device_zoom_mixed_172x171_to_171x172",172,171,171,172,full,GFTheseusSurfaceLocal,true},
        // Open/close zoom & App Library partial scroll frames:
        {"closing_zoom_scale",150,150,150,150,expanded,GFTheseusSurfaceLocal,false},
        {"deep_closing_zoom",93,93,93,93,expanded,GFTheseusSurfaceLocal,false},
        {"device_open_206x208_small",206,208,206,208,full,GFTheseusSurfaceLocal,false},
        {"device_close_settle_201x198_small",201,198,201,198,full,GFTheseusSurfaceLocal,false},
        {"device_close_settle_198x195_small",198,195,198,195,full,GFTheseusSurfaceLocal,false},
        {"device_open_209x211_large",209,211,209,211,expandedReal,GFTheseusSurfaceLocal,false},
        {"device_open_zoom_679x737_small",679,737,679,737,full,GFTheseusSurfaceLocal,false},
        {"device_open_zoom_959x1051_small",959,1051,959,1051,full,GFTheseusSurfaceLocal,false},
        {"device_library_scroll_387x510",387,510,387,510,libraryPod,GFTheseusSurfaceLocal,false},
        {"device_library_scroll_285x423",285,423,285,423,libraryPod,GFTheseusSurfaceLocal,false},
        {"device_library_scroll_510x66",510,66,510,66,libraryPod,GFTheseusSurfaceLocal,false},
        {"device_library_scroll_512x64",512,64,512,64,libraryPod,GFTheseusSurfaceLocal,false},
        {"local_1px",1,192,1,192,one,GFTheseusSurfaceLocal,false},
        {"local_4px",4,192,4,192,four,GFTheseusSurfaceLocal,false},
        // Negative controls: wildly mismatched pooled surfaces, full-screen framebuffers
        // (including expanded folder 1293x2856!), and degenerate 1px/4px/10px slivers.
        {"reject_pooled_245x247_to_64x224",245,247,64,224,full,GFTheseusSurfaceNeedsRegion,false},
        {"reject_pooled_158x1464_to_245x247",158,1464,245,247,full,GFTheseusSurfaceNeedsRegion,false},
        {"reject_pooled_387x423_to_245x247",387,423,245,247,full,GFTheseusSurfaceNeedsRegion,false},
        {"reject_pooled_1250x705_to_1095x769",1250,705,1095,769,full,GFTheseusSurfaceNeedsRegion,false},
        {"reject_fullscreen_expanded_mismatch",992,1088,1293,2856,expandedReal,GFTheseusSurfaceNeedsRegion,false},
        {"reject_fullscreen_expanded_same",1293,2856,1293,2856,expandedReal,GFTheseusSurfaceNeedsRegion,false},
        {"reject_fullscreen_library",421,512,1293,2856,libraryPod,GFTheseusSurfaceNeedsRegion,false},
        {"reject_library_thin_sliver_510x10",510,10,510,10,libraryPod,GFTheseusSurfaceNeedsRegion,false},
        {"reject_device_1px_sliver",1,192,1,192,full,GFTheseusSurfaceNeedsRegion,false},
        {"reject_device_4px_sliver",4,192,4,192,full,GFTheseusSurfaceNeedsRegion,false},
        {"reject_oversized_fullscreen_small",192,192,1179,2556,full,GFTheseusSurfaceNeedsRegion,false},
        {"reject_oversized_1024_dst",192,192,1024,192,full,GFTheseusSurfaceNeedsRegion,false},
        {"reject_unknown_uniform_downscale",1,1,1,1,full,GFTheseusSurfaceNeedsRegion,false},
        {"zero_source",0,192,192,192,full,GFTheseusSurfaceInvalid,false},
        {"zero_destination",192,192,192,0,full,GFTheseusSurfaceInvalid,false},
        {"overflow",UINT64_MAX,192,UINT64_MAX,192,full,GFTheseusSurfaceInvalid,false}
    };
    for (auto &test : cases) {
        GFTheseusSurfaceMapping m{99,99,99,true,9,9,9,9,9,9,true};
        auto got = GFTheseusResolveSurface(test.sw,test.sh,test.dw,test.dh,&test.g,&m);
        CHECK(got==test.want);
        if (got==GFTheseusSurfaceLocal) {
            CHECK(m.cropSource==test.wantCrop);
            float expW = (float)test.dw, expH = (float)test.dh;
            CHECK(m.widthPx==expW && m.heightPx==expH);
            CHECK(m.dstX==0 && m.dstY==0 && m.coversFullDestination);
            GFTheseusGlassParams p;
            GFTheseusBuildClearParams(m.widthPx,m.heightPx,test.g.cornerRadiusPt,
                                     m.pixelsPerPoint,false,false,true,&p);
            float expectedScale = fminf(fmaxf(m.pixelsPerPoint, 0.5f), 4.0f);
            float expectedShortPt = fminf(expW, expH) / expectedScale;
            float expectedRadius = fminf(fmaxf(test.g.cornerRadiusPt, 0.01f), expectedShortPt * 0.5f);
            CHECK(p.viewSize.x==expW && p.viewSize.y==expH);
            CHECK(p.glassScale.x==expectedScale);
            CHECK(fabsf(p.cornerRadius + expectedRadius*expectedScale)<0.0001f);
            CHECK(isfinite(p.glassBlurSigma.x) && p.glassBlurSigma.x>0);
            int32_t dr,cr; float ds,cs;
            GFTheseusComputeBlurSpec(m.pixelsPerPoint,&dr,&ds,&cr,&cs);
            CHECK(dr>=1 && cr>=1 && isfinite(ds) && isfinite(cs));
            float weights[33]; GFTheseusComputeGaussianWeights(dr,ds,weights);
            float sum=weights[0]; for(int i=1;i<=dr;++i) sum+=2*weights[i];
            CHECK(fabsf(sum-1)<0.00001f);
        } else CHECK(m.widthPx==0 && m.heightPx==0 && m.pixelsPerPoint==0 && !m.cropSource && !m.coversFullDestination);
        printf("PASS CPU production surface: %s status=%d crop=%d full=%d\n",test.name,(int)got,(int)m.cropSource,(int)m.coversFullDestination);
    }
    // Explicitly verify 0.1.13/0.1.14 continuous shrinking across the 196..288px band
    // AND exact destination rect filling (no uncovered 1-2px strip when dst > src).
    {
        GFTheseusSurfaceMapping m{};
        CHECK(GFTheseusResolveSurface(284,284,284,284,&full,&m)==GFTheseusSurfaceLocal);
        CHECK(m.widthPx==284.0f && m.heightPx==284.0f && !m.cropSource && m.coversFullDestination);
        CHECK(GFTheseusResolveSurface(245,245,244,251,&full,&m)==GFTheseusSurfaceLocal);
        CHECK(m.widthPx==244.0f && m.heightPx==251.0f && m.cropSource && m.coversFullDestination);
        CHECK(GFTheseusResolveSurface(245,247,245,247,&full,&m)==GFTheseusSurfaceLocal);
        CHECK(m.widthPx==245.0f && m.heightPx==247.0f && !m.cropSource && m.coversFullDestination);
        CHECK(GFTheseusResolveSurface(201,198,201,198,&full,&m)==GFTheseusSurfaceLocal);
        CHECK(m.widthPx==201.0f && m.heightPx==198.0f && !m.cropSource && m.coversFullDestination);
        CHECK(GFTheseusResolveSurface(198,195,198,195,&full,&m)==GFTheseusSurfaceLocal);
        CHECK(m.widthPx==198.0f && m.heightPx==195.0f && !m.cropSource && m.coversFullDestination);
        CHECK(GFTheseusResolveSurface(194,194,194,194,&full,&m)==GFTheseusSurfaceLocal);
        CHECK(m.widthPx==194.0f && m.heightPx==194.0f && !m.cropSource && m.coversFullDestination);
        // Exact f_019 case: src=192x192, dst=194x194 -> fills full 194x194 destination!
        CHECK(GFTheseusResolveSurface(192,192,194,194,&full,&m)==GFTheseusSurfaceLocal);
        CHECK(m.widthPx==194.0f && m.heightPx==194.0f && !m.cropSource && m.coversFullDestination);
        CHECK(GFTheseusResolveSurface(171,172,172,171,&full,&m)==GFTheseusSurfaceLocal);
        CHECK(m.widthPx==172.0f && m.heightPx==171.0f && m.cropSource && m.coversFullDestination);
        // 0.1.14 pooled backing textures with active QuartzCore CA::Bounds sub-rects:
        GFSurfaceRect sr0{0, 0, 192, 192}, dr0{0, 0, 192, 192};
        CHECK(GFTheseusResolveSurfaceRects(256, 256, &sr0, 256, 256, &dr0, &full, &m)==GFTheseusSurfaceLocal);
        CHECK(m.cropSource && m.cropX==0 && m.cropY==0 && m.cropW==192 && m.cropH==192);
        CHECK(m.widthPx==192.0f && m.heightPx==192.0f && m.dstX==0 && m.dstY==0 && !m.coversFullDestination);
        GFSurfaceRect sr1{16, 24, 192, 192}, dr1{8, 12, 194, 194};
        CHECK(GFTheseusResolveSurfaceRects(256, 256, &sr1, 256, 256, &dr1, &full, &m)==GFTheseusSurfaceLocal);
        CHECK(m.cropSource && m.cropX==16 && m.cropY==24 && m.cropW==192 && m.cropH==192);
        CHECK(m.widthPx==194.0f && m.heightPx==194.0f && m.dstX==8 && m.dstY==12 && !m.coversFullDestination);
        // Out-of-bounds active rects must be rejected.
        GFSurfaceRect badRect{200, 0, 100, 192};
        CHECK(GFTheseusResolveSurfaceRects(256, 256, &badRect, 256, 256, &dr0, &full, &m)==GFTheseusSurfaceInvalid);
    }
    auto bad=full; bad.widthPt=NAN;
    CHECK(GFTheseusResolveSurface(192,192,192,192,&bad,nullptr)==GFTheseusSurfaceInvalid);
    bad=full; bad.cornerRadiusPt=INFINITY;
    CHECK(GFTheseusResolveSurface(192,192,192,192,&bad,nullptr)==GFTheseusSurfaceInvalid);
    // Native point geometry can be rounded by fixed16 IPC. A one-pixel-wide
    // shape at @3x still has exactly one local texel; never allocate/stretch 2px.
    auto scaled=geometry(1,192,0.5f,3);
    GFTheseusSurfaceMapping m{};
    CHECK(GFTheseusResolveSurface(3,576,3,576,&scaled,&m)==GFTheseusSurfaceLocal);
    CHECK(m.pixelsPerPoint==3);
    // RouteTable: 2048 route atoms + negative miss lookups + idempotence.
    GFBackboardRouteTable rt;
    for (uint32_t s = 0; s < 512; ++s) {
        for (uint32_t v = 0; v < 4; ++v) {
            uint32_t atom = 10000U + s * 4U + v;
            bool isNew = false;
            CHECK(rt.insert(atom, s, (v & 1U) != 0, &isNew) && isNew);
        }
    }
    for (uint32_t s = 0; s < 512; ++s) {
        for (uint32_t v = 0; v < 4; ++v) {
            uint32_t atom = 10000U + s * 4U + v;
            uint32_t gotSlot = 0; bool gotDark = false;
            CHECK(rt.lookup(atom, &gotSlot, &gotDark));
            CHECK(gotSlot == s && gotDark == ((v & 1U) != 0));
        }
    }
    CHECK(!rt.lookup(0) && !rt.lookup(999999U));
    // ExactCache: -0.0f vs +0.0f distinction, bit-exact uniform equality, LRU eviction.
    {
        GFFolderGeometryState pod{};
        pod.valid = true; pod.widthPt = pod.heightPt = 170; pod.screenScale = 3;
        GFTheseusSurfaceMapping m{};
        CHECK(GFTheseusResolveSurfaceRects(387, 466, nullptr, 387, 466, nullptr, &pod, &m, true, 650, 900)==GFTheseusSurfaceLocal);
        CHECK(m.widthPx==387 && m.heightPx==466 && m.fullWidthPx==510 && m.fullHeightPx==510);
        CHECK(m.clipOffsetX==0 && m.clipOffsetY==0);
        CHECK(GFTheseusResolveSurfaceRects(387, 466, nullptr, 387, 466, nullptr, &pod, &m, true, 0, 0)==GFTheseusSurfaceLocal);
        CHECK(m.clipOffsetX==123 && m.clipOffsetY==44);
        CHECK(GFTheseusResolveSurface(387, 466, 387, 466, &pod, &m)==GFTheseusSurfaceLocal);
        CHECK(m.fullWidthPx==387 && m.fullHeightPx==466);
        pod.widthPt = pod.heightPt = 64;
        CHECK(GFTheseusResolveSurfaceRects(148, 192, nullptr, 148, 192, nullptr, &pod, &m, true, 1000, 400)==GFTheseusSurfaceLocal);
        CHECK(m.fullWidthPx==192 && m.fullHeightPx==192 && m.clipOffsetX==0);
        CHECK(GFTheseusResolveSurfaceRects(171, 172, nullptr, 171, 172, nullptr, &pod, &m, true, 1000, 400)==GFTheseusSurfaceLocal);
        CHECK(m.fullWidthPx==171 && m.fullHeightPx==172);
    }
    GFExactCache<GFRenderUniformKey, GFTheseusGlassParams, 4> ucache;
    unsigned builds = 0;
    auto build = [&](const GFRenderUniformKey &k) {
        ++builds;
        GFTheseusGlassParams p;
        GFTheseusBuildClearParams(k.width, k.height, k.radius, k.scale, k.isDark, k.continuousCapsule, true, &p);
        return p;
    };
    GFRenderUniformKey k0{192, 192, 14.375f, 3, 1.5f, false, false};
    const auto &p0 = ucache.get(k0, build);
    const auto &p0_hit = ucache.get(k0, build);
    CHECK(builds == 1 && memcmp(&p0, &p0_hit, sizeof(p0)) == 0);
    GFRenderUniformKey kPos{192, 192, +0.0f, 3, 1.5f, false, false};
    GFRenderUniformKey kNeg{192, 192, -0.0f, 3, 1.5f, false, false};
    CHECK(!(kPos == kNeg));
    for (int idx = 0; idx < 12; ++idx) {
        GFRenderUniformKey ki{(float)(192 + idx * 8), 192, 14.375f, 3, 1.5f, (idx & 1) != 0, false};
        const auto &cached = ucache.get(ki, build);
        GFTheseusGlassParams direct;
        GFTheseusBuildClearParams(ki.width, ki.height, ki.radius, ki.scale, ki.isDark, ki.continuousCapsule, true, &direct);
        CHECK(memcmp(&cached, &direct, sizeof(direct)) == 0);
    }
    {
        struct CountingKey {
            int id;
            unsigned *compares;
            bool operator==(const CountingKey &other) const {
                ++*compares;
                return id == other.id;
            }
        };
        unsigned compares = 0, calls = 0;
        GFExactCache<CountingKey, int, 2> hot;
        auto load = [&](const CountingKey &key) { ++calls; return key.id * 10; };
        CHECK(hot.get({1, &compares}, load) == 10);
        CHECK(hot.get({2, &compares}, load) == 20);
        CHECK(hot.get({1, &compares}, load) == 10 && calls == 2);
        compares = 0;
        CHECK(hot.get({1, &compares}, load) == 10 && compares == 1 && calls == 2);
        CHECK(hot.get({3, &compares}, load) == 30 && calls == 3);
        CHECK(hot.get({1, &compares}, load) == 10 && calls == 3);
        CHECK(hot.get({2, &compares}, load) == 20 && calls == 4);
        hot.clear();
        CHECK(hot.get({2, &compares}, load) == 20 && calls == 5);
    }
    puts("PASS CPU extracted production mapping/uniforms: positive/negative numeric cases");
    return 0;
}
'''


class BackendLifecycle(unittest.TestCase):
    def test_cpu_extracted_production_mapping_and_uniforms(self):
        compiler = shutil.which("clang++") or shutil.which("g++")
        self.assertIsNotNone(compiler, "CPU regression needs a host C++17 compiler")
        with tempfile.TemporaryDirectory(prefix="gf-backend-cpu-") as directory:
            source = Path(directory) / "production-math.cpp"
            executable = Path(directory) / "production-math"
            source.write_text(production_cpu_fixture())
            result = subprocess.run([compiler, "-std=c++17", "-O0", "-I", str(ROOT / "src"),
                                     "-I", str(ROOT / "backboard"),
                                     str(source), "-o", str(executable)],
                                    capture_output=True, text=True, timeout=60)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            result = subprocess.run([str(executable)], capture_output=True, text=True, timeout=15)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertIn("positive/negative numeric cases", result.stdout)
            print(result.stdout, end="", flush=True)

    def test_frame_failures_cannot_disable_backend_or_publish_ready(self):
        source = _without_comments(RENDER.read_text())
        self.assertNotIn("GFBackboardDisableAfterRenderFailure", source)
        for forbidden in ("PublishReadyState", "GF_FOLDER_READY_OFF",
                          "GF_FOLDER_BACKBOARD_READY_STATE", "GF_FOLDER_BACKBOARD_READY_NOTIFY",
                          "notify_set_state", "notify_post"):
            self.assertNotIn(forbidden, source, "rendering must not publish readiness")
        body = _execute_body(source)
        self.assertNotRegex(body, r"\bgConfigured\s*=")
        self.assertNotIn("GFBackboardRenderShutdown", body)
        self.assertNotIn("GFTheseusRendererShutdown", body)
        self.assertIn("GFRenderDiagnostic", source)
        self.assertIn("MTLCommandBufferStatusError", body)

    def test_retired_geometry_is_stock_only_before_metal_validation(self):
        body = _execute_body(_without_comments(RENDER.read_text()))
        geometry = re.search(r"ReadFolderGeometry\s*\(\s*route\.slot\s*\)", body)
        self.assertIsNotNone(geometry)
        lookup = body.index("lookupRoute")
        first_object_read = body.index("ReadObjCField")
        self.assertLess(lookup, geometry.start())
        self.assertLess(geometry.start(), first_object_read)
        invalid = re.search(r"if\s*\(\s*!geometry\.valid\s*\)\s*\{([^{}]*)\}", body)
        self.assertIsNotNone(invalid, "retirement must have an explicit stock-return branch")
        self.assertLess(geometry.start(), invalid.start())
        self.assertLess(invalid.end(), first_object_read)
        self.assertRegex(invalid.group(1), r"RunStockPass\s*\(\s*a\s*\)\s*;\s*return\s*;")
        self.assertNotIn("GFRenderDiagnostic", invalid.group(1))

    def test_unknown_usage_and_bounded_scalar_diagnostics(self):
        renderer = (ROOT / "backboard/GFTheseusClearRenderer.mm").read_text()
        backend = RENDER.read_text()
        for field in ("sourceTexture", "destinationTexture"):
            self.assertRegex(renderer, rf"{field}\.usage\s*!=\s*MTLTextureUsageUnknown\s*&&")
        for var in ("srcUsage", "dstUsage"):
            self.assertRegex(backend, rf"{var}\s*!=\s*MTLTextureUsageUnknown\s*&&")
        for name in ("destination-texture-unavailable", "command-after-stock-unavailable",
                     "source-device-unavailable", "texture-device-mismatch", "texture-dimensions",
                     "source-usage", "destination-usage", "stop-encoder-unavailable"):
            self.assertIn('"' + name + '"', backend)
        self.assertNotIn('"texture-compatibility"', backend)
        self.assertIn('@"version": @"0.1.18"', backend)
        self.assertIn("ResolveSurfaceBoundsPair", backend)
        self.assertNotIn("MTLLoadActionClear", renderer)
        self.assertIn("recorded[GF_FOLDER_MAX_SLOTS]", backend)
        self.assertIn("count < limit", backend)
        self.assertIn("? 8 : 64", backend)
        snapshot = backend.split("struct GFRenderSnapshot {", 1)[1].split("};", 1)[0]
        self.assertNotIn("id<", snapshot)
        self.assertNotIn("*", snapshot)
        for field in ("width", "height", "pixelFormat", "usage", "geometry", "time", "slot"):
            self.assertIn('@"' + field + '"', backend)
        self.assertIn("PASS unknown_usage_and_post_stock_resources", fixture_source())

    def test_fixture_generation_and_coverage(self):
        source = fixture_source()
        self.assertEqual(source, fixture_source(), "fixture must be deterministic")
        self.assertEqual(source.count('#include "GFBackboardRender.mm"'), 1)
        self.assertNotRegex(source, r"static\s+void\s+ExecuteRender\s*\(")
        self.assertNotIn("GFBackboardDisableAfterRenderFailure", source)
        self.assertEqual(source.count("CHECK(GFBackboardRenderConfigure(&bindings))"), 1)
        for name in TRANSIENT_CASES:
            self.assertIn('GFFault("' + name + '"', source)
        for marker in ("fixture.restore();\n    fixture.expectRender();",
                       "MTLCommandBufferStatusError", "gPacked[3] = 0;",
                       "GFMockPost", "GFMockSet", "ExecuteRender(call)",
                       "gTextureReads == textureReads"):
            self.assertIn(marker, source)
        with tempfile.TemporaryDirectory(prefix="gf-lifecycle-generation-") as directory:
            path = Path(directory) / "fixture.mm"
            path.write_text(source, encoding="utf-8")
            self.assertEqual(path.read_text(encoding="utf-8"), source)
        for relative in ("src/GFFolderIPC.h", "backboard/GFBackboardRender.h",
                         "backboard/GFTheseusClearRenderer.h"):
            self.assertTrue((ROOT / relative).is_file(), relative)

    @unittest.skipUnless(sys.platform == "darwin", NATIVE_SKIP)
    def test_native_execute_render_recovery(self):
        xcrun = shutil.which("xcrun")
        self.assertIsNotNone(xcrun, "Darwin CI requires Xcode command-line tools; do not silently skip")

        def run(command, timeout):
            try:
                result = subprocess.run(command, capture_output=True, text=True,
                                        timeout=timeout, check=False)
            except (OSError, subprocess.TimeoutExpired) as error:
                self.fail(f"native fixture command failed: {command!r}: {error}")
            self.assertEqual(result.returncode, 0,
                             f"command: {command!r}\nstdout:\n{result.stdout}\nstderr:\n{result.stderr}")
            return result.stdout

        compiler = run([xcrun, "--sdk", "macosx", "--find", "clang++"], 30).strip()
        sdk = run([xcrun, "--sdk", "macosx", "--show-sdk-path"], 30).strip()
        with tempfile.TemporaryDirectory(prefix="gf-backend-lifecycle-") as directory:
            fixture = Path(directory) / "fixture.mm"
            executable = Path(directory) / "fixture"
            fixture.write_text(fixture_source(), encoding="utf-8")
            run([compiler, "-std=c++17", "-fobjc-arc", "-fblocks", "-isysroot", sdk,
                 "-I", str(ROOT / "src"), "-I", str(ROOT / "backboard"),
                 str(fixture), "-framework", "Foundation", "-framework", "Metal",
                 "-o", str(executable)], 120)
            output = run([str(executable)], 30)
        for name in TRANSIENT_CASES:
            self.assertIn(f"PASS transient: {name}\n", output)
        for marker in ("PASS baseline", "PASS command_completion_error",
                       "PASS independent_slots_and_retired_geometry",
                       "PASS backend lifecycle: ready_writes=0 ready_posts=0"):
            self.assertIn(marker, output)
        print(output, end="", flush=True)


if __name__ == "__main__":
    import argparse
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--emit-fixture", type=Path, metavar="PATH",
                        help="write native fixture without compiling/running (also on Linux)")
    options, remaining = parser.parse_known_args()
    if options.emit_fixture:
        options.emit_fixture.write_text(fixture_source(), encoding="utf-8")
        print(f"Emitted native fixture: {options.emit_fixture}")
        print(f"Syntax-check include paths: -I{ROOT / 'src'} -I{ROOT / 'backboard'}")
    else:
        unittest.main(argv=[sys.argv[0], *remaining], verbosity=2)
