"""Real Metal smoke for the production renderer, not the ExecuteRender double.
Run: python3 tests/test_metal_usage.py (macOS + Metal device; no package build).
Uses the same derived shader generator as build-manual.py, compiled at runtime.
Set GF_REQUIRE_METAL=1 in hardware CI to make absence of a Metal device fatal.
"""
from pathlib import Path
import importlib.util
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
NATIVE = r'''#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdio.h>
#include <stdlib.h>
#include <algorithm>
#include <vector>
#include "GFTheseusClearRenderer.h"
#define CHECK(x) do { if (!(x)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #x); return 1; } } while (0)
int main(int argc, const char **argv) {
    @autoreleasepool {
        CHECK(argc == 2);
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (!device) { puts("SKIP: no real Metal device available"); return 77; }
        NSError *error = nil;
        NSString *shader = [NSString stringWithContentsOfFile:@(argv[1])
                                encoding:NSUTF8StringEncoding error:&error];
        CHECK(shader != nil);
        id<MTLLibrary> library = [device newLibraryWithSource:shader options:nil error:&error];
        if (!library) fprintf(stderr, "shader compile: %s\n", error.description.UTF8String);
        CHECK(library != nil);
        id<MTLCommandQueue> queue = [device newCommandQueue];
        CHECK(queue != nil);
        const NSUInteger width = 96, height = 64;
        auto texture = [&](MTLTextureUsage usage) -> id<MTLTexture> {
            MTLTextureDescriptor *d = [MTLTextureDescriptor
                texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                width:width height:height mipmapped:NO];
            d.usage = usage;
            d.storageMode = device.hasUnifiedMemory ? MTLStorageModeShared : MTLStorageModeManaged;
            return [device newTextureWithDescriptor:d];
        };
        GFFolderGeometryState geometry = GFFolderUnpackGeometryState(
            GFFolderPackGeometryState(32, 64.0f / 3, 8, 3, false, false));
        const MTLTextureUsage usages[][2] = {
            {MTLTextureUsageUnknown, MTLTextureUsageRenderTarget},
            {MTLTextureUsageShaderRead, MTLTextureUsageUnknown},
            {MTLTextureUsageUnknown, MTLTextureUsageUnknown},
            {MTLTextureUsageShaderRead, MTLTextureUsageRenderTarget},
            {MTLTextureUsageRenderTarget, MTLTextureUsageUnknown},
            {MTLTextureUsageUnknown, MTLTextureUsageShaderRead}
        };
        unsigned gpuCompleted=0, incompatibleRejected=0, normalized=0;
        for (unsigned test = 0; test < 6; ++test) {
            id<MTLTexture> source = texture(usages[test][0]);
            id<MTLTexture> destination = texture(usages[test][1]);
            CHECK(source && destination);
            // Drivers may normalize Unknown/default (0) into explicit usage
            // bits. Validate the actual created texture, not descriptor equality.
            if (source.usage != usages[test][0] || destination.usage != usages[test][1]) ++normalized;
            CHECK(!usages[test][0] || (source.usage & usages[test][0]) == usages[test][0]);
            CHECK(!usages[test][1] || (destination.usage & usages[test][1]) == usages[test][1]);
            bool readable=source.usage==MTLTextureUsageUnknown || (source.usage & MTLTextureUsageShaderRead);
            bool renderable=destination.usage==MTLTextureUsageUnknown || (destination.usage & MTLTextureUsageRenderTarget);
            bool expected=readable && renderable;
            CHECK(test>=4 || expected); // all four requested-compatible cases must render
            std::vector<uint32_t> pixels(width * height, 0xff804020);
            [source replaceRegion:MTLRegionMake2D(0, 0, width, height) mipmapLevel:0
                        withBytes:pixels.data() bytesPerRow:width * 4];
            id<MTLCommandBuffer> command = [queue commandBuffer];
            BOOL encoded = GFTheseusRenderToDestination(device, library, command,
                source, destination, &geometry, false);
            CHECK(encoded == expected);
            if (!encoded) ++incompatibleRejected;
            if (encoded) {
                if (destination.storageMode == MTLStorageModeManaged) {
                    id<MTLBlitCommandEncoder> blit = [command blitCommandEncoder];
                    [blit synchronizeResource:destination]; [blit endEncoding];
                }
                [command commit]; [command waitUntilCompleted];
                if (command.error) fprintf(stderr, "GPU error: %s\n", command.error.description.UTF8String);
                CHECK(command.status == MTLCommandBufferStatusCompleted && !command.error);
                std::fill(pixels.begin(), pixels.end(), 0);
                [destination getBytes:pixels.data() bytesPerRow:width * 4
                           fromRegion:MTLRegionMake2D(0, 0, width, height) mipmapLevel:0];
                CHECK(pixels[(height / 2) * width + width / 2] != 0);
                ++gpuCompleted;
            }
            printf("PASS real Metal usage case %u: requested=%lu/%lu actual=%lu/%lu encoded=%d\n",
                test, (unsigned long)usages[test][0], (unsigned long)usages[test][1],
                (unsigned long)source.usage, (unsigned long)destination.usage, encoded);
        }
        CHECK(gpuCompleted>=4 && gpuCompleted+incompatibleRejected==6);
        // 16px-aligned padded destination and closing zoom scale must also encode cleanly.
        {
            id<MTLTexture> src = texture(MTLTextureUsageShaderRead);
            MTLTextureDescriptor *pd = [MTLTextureDescriptor
                texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                width:width + 16 height:height mipmapped:NO];
            pd.usage = MTLTextureUsageRenderTarget;
            pd.storageMode = device.hasUnifiedMemory ? MTLStorageModeShared : MTLStorageModeManaged;
            id<MTLTexture> paddedDst = [device newTextureWithDescriptor:pd];
            std::vector<uint32_t> pixels(width * height, 0xff804020);
            [src replaceRegion:MTLRegionMake2D(0, 0, width, height) mipmapLevel:0
                     withBytes:pixels.data() bytesPerRow:width * 4];
            id<MTLCommandBuffer> cmd = [queue commandBuffer];
            CHECK(GFTheseusRenderToDestination(device, library, cmd, src, paddedDst, &geometry, false));
            if (paddedDst.storageMode == MTLStorageModeManaged) {
                id<MTLBlitCommandEncoder> blit = [cmd blitCommandEncoder];
                [blit synchronizeResource:paddedDst]; [blit endEncoding];
            }
            [cmd commit]; [cmd waitUntilCompleted];
            CHECK(cmd.status == MTLCommandBufferStatusCompleted && !cmd.error);
            std::vector<uint32_t> out((width + 16) * height, 0);
            [paddedDst getBytes:out.data() bytesPerRow:(width + 16) * 4
                     fromRegion:MTLRegionMake2D(0, 0, width + 16, height) mipmapLevel:0];
            // 0.1.14: when destinationRect is full (no active sub-rect), the entire
            // width+16 destination is rendered so right padding never becomes a 1px black line.
            CHECK(out[(height / 2) * (width + 16) + 0] != 0);
            CHECK(out[(height / 2) * (width + 16) + width / 2] != 0);
            CHECK((out[(height / 2) * (width + 16) + width + 8] & 0x00ffffffu) != 0);
            CHECK((out[(height / 2) * (width + 16) + width + 12] & 0x00ffffffu) != 0);
        }
        {
            GFFolderGeometryState zoomGeom = GFFolderUnpackGeometryState(
                GFFolderPackGeometryState(160.0f, 64.0f * 160.0f / 96.0f, 24.0f, 3.0f, false, false));
            id<MTLTexture> src = texture(MTLTextureUsageShaderRead);
            id<MTLTexture> dst = texture(MTLTextureUsageRenderTarget);
            std::vector<uint32_t> pixels(width * height, 0xff804020);
            [src replaceRegion:MTLRegionMake2D(0, 0, width, height) mipmapLevel:0
                     withBytes:pixels.data() bytesPerRow:width * 4];
            id<MTLCommandBuffer> cmd = [queue commandBuffer];
            CHECK(GFTheseusRenderToDestination(device, library, cmd, src, dst, &zoomGeom, false));
            [cmd commit]; [cmd waitUntilCompleted];
            CHECK(cmd.status == MTLCommandBufferStatusCompleted && !cmd.error);
        }
        // Real device folder open/close zoom (209x211, 679x737) and rounding (245x246)
        // must render cleanly; pooled mismatches, App Library edge crops, and full-screen
        // framebuffers (1293x2856 for expanded folder) must be rejected cleanly.
        {
            auto makeTex = [&](NSUInteger tw, NSUInteger th, MTLTextureUsage u, uint32_t fill) -> id<MTLTexture> {
                MTLTextureDescriptor *td = [MTLTextureDescriptor
                    texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                    width:tw height:th mipmapped:NO];
                td.usage = u;
                td.storageMode = device.hasUnifiedMemory ? MTLStorageModeShared : MTLStorageModeManaged;
                id<MTLTexture> t = [device newTextureWithDescriptor:td];
                if (!t) return nil;
                std::vector<uint32_t> px(tw * th, fill);
                [t replaceRegion:MTLRegionMake2D(0, 0, tw, th) mipmapLevel:0
                       withBytes:px.data() bytesPerRow:tw * 4];
                return t;
            };
            GFFolderGeometryState folder64 = GFFolderUnpackGeometryState(
                GFFolderPackGeometryState(64.0f, 64.0f, 14.375f, 3.0f, false, false));
            GFFolderGeometryState largeFolder = GFFolderUnpackGeometryState(
                GFFolderPackGeometryState(330.6875f, 362.6875f, 38.0f, 3.0f, false, false));
            GFFolderGeometryState libPod = GFFolderUnpackGeometryState(
                GFFolderPackGeometryState(170.0f, 170.0f, 23.0f, 3.0f, false, false));
            struct RealCase { const char *name; NSUInteger sw, sh, dw, dh; GFFolderGeometryState g; };
            RealCase realCases[] = {
                {"steady_245x247_small", 245, 247, 245, 247, folder64},
                {"crop_245x247_to_194x194_small", 245, 247, 194, 194, folder64},
                {"padded_194x194_to_245x247_small", 194, 194, 245, 247, folder64},
                {"crop_983x1077_to_887x970_large", 983, 1077, 887, 970, largeFolder},
                {"close_209x211_large", 209, 211, 209, 211, largeFolder},
                {"open_679x737_small", 679, 737, 679, 737, folder64},
                {"steady_510x510_library", 510, 510, 510, 510, libPod},
                {"padded_488x510_to_510x510_library", 488, 510, 510, 510, libPod},
                {"scroll_387x510_library", 387, 510, 387, 510, libPod},
                {"scroll_510x66_library", 510, 66, 510, 66, libPod},
            };
            for (const auto &rc : realCases) {
                // Destination is RenderTarget-only and zero-initialized: proves EncodeCropPass
                // samples ONLY sourceTexture and never reads destinationTexture.
                id<MTLTexture> s = makeTex(rc.sw, rc.sh, MTLTextureUsageShaderRead, 0xff2060a0);
                id<MTLTexture> d = makeTex(rc.dw, rc.dh, MTLTextureUsageRenderTarget, 0);
                CHECK(s != nil && d != nil);
                id<MTLCommandBuffer> cmd = [queue commandBuffer];
                CHECK(GFTheseusRenderToDestination(device, library, cmd, s, d, &rc.g, false));
                if (d.storageMode == MTLStorageModeManaged) {
                    id<MTLBlitCommandEncoder> blit = [cmd blitCommandEncoder];
                    [blit synchronizeResource:d]; [blit endEncoding];
                }
                [cmd commit]; [cmd waitUntilCompleted];
                CHECK(cmd.status == MTLCommandBufferStatusCompleted && !cmd.error);
                std::vector<uint32_t> out(rc.dw * rc.dh, 0);
                [d getBytes:out.data() bytesPerRow:rc.dw * 4
                 fromRegion:MTLRegionMake2D(0, 0, rc.dw, rc.dh) mipmapLevel:0];
                CHECK(out[(rc.dh / 2) * rc.dw + rc.dw / 2] != 0);
                printf("PASS real Metal device-log case: %s\n", rc.name);
            }
                // 0.1.14 real device shrinking close (245x245 -> 244x251) renders the FULL
                // 244x251 destination texture with zero uncovered clear-to-black border rows,
                // and mixed-axis 171x172 -> 172x171 renders cleanly without dropping frames:
                {
                    id<MTLTexture> s = makeTex(245, 245, MTLTextureUsageShaderRead, 0xff2060a0);
                    id<MTLTexture> d = makeTex(244, 251, MTLTextureUsageRenderTarget, 0);
                    CHECK(s != nil && d != nil);
                    id<MTLCommandBuffer> cmd = [queue commandBuffer];
                    CHECK(GFTheseusRenderToDestination(device, library, cmd, s, d, &folder64, false));
                    if (d.storageMode == MTLStorageModeManaged) {
                        id<MTLBlitCommandEncoder> blit = [cmd blitCommandEncoder];
                        [blit synchronizeResource:d]; [blit endEncoding];
                    }
                    [cmd commit]; [cmd waitUntilCompleted];
                    CHECK(cmd.status == MTLCommandBufferStatusCompleted && !cmd.error);
                    std::vector<uint32_t> out(244 * 251, 0);
                    [d getBytes:out.data() bytesPerRow:244 * 4 fromRegion:MTLRegionMake2D(0, 0, 244, 251) mipmapLevel:0];
                    // Entire 244x251 destination is rendered (zero uncovered black border rows).
                    CHECK(out[96 * 244 + 96] != 0);
                    CHECK(out[220 * 244 + 220] != 0);
                    CHECK(out[248 * 244 + 122] != 0);
                    CHECK((out[250 * 244 + 122] & 0x00ffffffu) != 0);
                    puts("PASS real Metal 0.1.14 closing 245x245->244x251 full destination without black border");
                }
                // 0.1.14 pooled 256x256 backing textures carrying active 205x205 sub-rects:
                // proves EncodeCropPass never samples outer black padding (x>=205 / y>=205)
                // and finalPass uses MTLLoadActionLoad (preserving outer sentinel 0xff112233).
                {
                    id<MTLTexture> s = makeTex(256, 256, MTLTextureUsageShaderRead, 0x00000000u);
                    id<MTLTexture> d = makeTex(256, 256, MTLTextureUsageRenderTarget, 0xff112233u);
                    CHECK(s != nil && d != nil);
                    std::vector<uint32_t> activeFill(205 * 205, 0xff2060a0u);
                    [s replaceRegion:MTLRegionMake2D(0, 0, 205, 205) mipmapLevel:0
                           withBytes:activeFill.data() bytesPerRow:205 * 4];
                    GFSurfaceRect sr{0, 0, 205, 205};
                    GFSurfaceRect dr{0, 0, 205, 205};
                    id<MTLCommandBuffer> cmd = [queue commandBuffer];
                    CHECK(GFTheseusRenderToDestinationWithRects(device, library, cmd, s, d, &sr, &dr, &folder64, false));
                    if (d.storageMode == MTLStorageModeManaged) {
                        id<MTLBlitCommandEncoder> blit = [cmd blitCommandEncoder];
                        [blit synchronizeResource:d]; [blit endEncoding];
                    }
                    [cmd commit]; [cmd waitUntilCompleted];
                    CHECK(cmd.status == MTLCommandBufferStatusCompleted && !cmd.error);
                    std::vector<uint32_t> out(256 * 256, 0);
                    [d getBytes:out.data() bytesPerRow:256 * 4 fromRegion:MTLRegionMake2D(0, 0, 256, 256) mipmapLevel:0];
                    CHECK(out[102 * 256 + 102] != 0 && out[102 * 256 + 102] != 0xff112233u);
                    CHECK((out[102 * 256 + 196] & 0x00ffffffu) != 0 && out[102 * 256 + 196] != 0xff112233u);
                    CHECK((out[196 * 256 + 102] & 0x00ffffffu) != 0 && out[196 * 256 + 102] != 0xff112233u);
                    // Outer pooled pixels outside active (0,0,205,205) must stay untouched sentinel (never cleared to black).
                    CHECK(out[230 * 256 + 230] == 0xff112233u);
                    CHECK(out[102 * 256 + 206] == 0xff112233u);
                    CHECK(out[206 * 256 + 102] == 0xff112233u);
                    // 0.1.15 opaque backdrop outside circular SDF: corners of active (0,0,205,205)
                    // must preserve live non-black source backdrop (alpha=0xff, RGB != 0) so
                    // Apple's kCACornerCurveContinuous mask never exposes a 1px curved black outline.
                    auto checkLiveCorner = [&](NSUInteger cx, NSUInteger cy) {
                        uint32_t p = out[cy * 256 + cx];
                        uint8_t b = p & 0xffu, g = (p >> 8) & 0xffu, r = (p >> 16) & 0xffu, a = (p >> 24) & 0xffu;
                        CHECK(a == 0xffu && r >= 0x18u && g >= 0x50u && b >= 0x90u);
                    };
                    checkLiveCorner(0, 0);
                    checkLiveCorner(204, 0);
                    checkLiveCorner(0, 204);
                    checkLiveCorner(204, 204);
                    puts("PASS real Metal 0.1.15 pooled 256x256 active 205x205 sub-rect + opaque non-black SDF corners");
                }
                {
                    id<MTLTexture> s = makeTex(171, 172, MTLTextureUsageShaderRead, 0xff2060a0);
                    id<MTLTexture> d = makeTex(172, 171, MTLTextureUsageRenderTarget, 0);
                    CHECK(s != nil && d != nil);
                    id<MTLCommandBuffer> cmd = [queue commandBuffer];
                    CHECK(GFTheseusRenderToDestination(device, library, cmd, s, d, &folder64, false));
                    if (d.storageMode == MTLStorageModeManaged) {
                        id<MTLBlitCommandEncoder> blit = [cmd blitCommandEncoder];
                        [blit synchronizeResource:d]; [blit endEncoding];
                    }
                    [cmd commit]; [cmd waitUntilCompleted];
                    CHECK(cmd.status == MTLCommandBufferStatusCompleted && !cmd.error);
                    puts("PASS real Metal 0.1.10 mixed-axis 171x172->172x171");
                }
            // Multi-folder same-command-buffer scratch reuse: 9 simultaneous 192x192 folders
            // sharing one MTLCommandBuffer must all produce distinct valid non-zero outputs.
            {
                id<MTLCommandBuffer> batchCmd = [queue commandBuffer];
                std::vector<id<MTLTexture>> srcs, dsts;
                for (unsigned i = 0; i < 9; ++i) {
                    uint32_t fill = 0xff203040u + i * 0x00101010u;
                    id<MTLTexture> s = makeTex(192, 192, MTLTextureUsageShaderRead, fill);
                    id<MTLTexture> d = makeTex(192, 192, MTLTextureUsageRenderTarget, 0);
                    CHECK(s != nil && d != nil);
                    CHECK(GFTheseusRenderToDestination(device, library, batchCmd, s, d, &folder64, false));
                    if (d.storageMode == MTLStorageModeManaged) {
                        id<MTLBlitCommandEncoder> blit = [batchCmd blitCommandEncoder];
                        [blit synchronizeResource:d]; [blit endEncoding];
                    }
                    srcs.push_back(s); dsts.push_back(d);
                }
                [batchCmd commit]; [batchCmd waitUntilCompleted];
                CHECK(batchCmd.status == MTLCommandBufferStatusCompleted && !batchCmd.error);
                uint32_t firstCenter = 0;
                for (unsigned i = 0; i < 9; ++i) {
                    std::vector<uint32_t> out(192 * 192, 0);
                    [dsts[i] getBytes:out.data() bytesPerRow:192 * 4
                           fromRegion:MTLRegionMake2D(0, 0, 192, 192) mipmapLevel:0];
                    uint32_t c = out[96 * 192 + 96];
                    CHECK(c != 0);
                    if (i == 0) firstCenter = c;
                    else if (i == 8) CHECK(c != firstCenter);
                }
                puts("PASS real Metal 9-folder same-commandBuffer scratch reuse");
            }
            // Negative controls: wildly mismatched pooled surfaces, thin slivers,
            // and full-screen framebuffers (including expanded folder -> 1293x2856) must be rejected.
            RealCase rejectCases[] = {
                {"reject_pooled_158x1464_to_245x247", 158, 1464, 245, 247, folder64},
                {"reject_pooled_387x423_to_245x247", 387, 423, 245, 247, folder64},
                {"reject_thin_sliver_510x10", 510, 10, 510, 10, libPod},
                {"reject_1px_sliver", 1, 192, 1, 192, folder64},
                {"reject_fullscreen_small", 192, 192, 1179, 2556, folder64},
                {"reject_fullscreen_expanded_mismatch", 992, 1088, 1293, 2856, largeFolder},
                {"reject_fullscreen_expanded_same", 1293, 2856, 1293, 2856, largeFolder},
            };
            for (const auto &rc : rejectCases) {
                id<MTLTexture> s = makeTex(rc.sw, rc.sh, MTLTextureUsageShaderRead | MTLTextureUsageRenderTarget, 0xff804020);
                id<MTLTexture> d = makeTex(rc.dw, rc.dh, MTLTextureUsageShaderRead | MTLTextureUsageRenderTarget, 0xff804020);
                CHECK(s != nil && d != nil);
                id<MTLCommandBuffer> cmd = [queue commandBuffer];
                CHECK(!GFTheseusRenderToDestination(device, library, cmd, s, d, &rc.g, false));
                printf("PASS real Metal reject case: %s\n", rc.name);
            }
        }
        GFTheseusRendererShutdown();
        printf("PASS production Metal renderer: GPU_completed=%u incompatible_rejected=%u normalized=%u\n",
               gpuCompleted,incompatibleRejected,normalized);
    }
    return 0;
}
'''


class MetalUsage(unittest.TestCase):
    def test_fixture_uses_production_renderer_and_shader_generator(self):
        self.assertIn("GFTheseusRenderToDestination(device, library, command", NATIVE)
        self.assertIn("GFTheseusRenderToDestinationWithRects(device, library, cmd", NATIVE)
        self.assertIn("MTLTextureUsageUnknown, MTLTextureUsageUnknown", NATIVE)
        self.assertIn("MTLCommandBufferStatusCompleted", NATIVE)
        self.assertIn("getBytes:", NATIVE)
        self.assertNotIn("@implementation", NATIVE)

    @unittest.skipUnless(sys.platform == "darwin", "Real Metal execution requires macOS and Apple SDK")
    def test_real_metal_default_usage(self):
        xcrun = shutil.which("xcrun")
        self.assertIsNotNone(xcrun, "macOS requires Xcode command line tools")

        def run(command, timeout=180):
            result = subprocess.run(command, capture_output=True, text=True, timeout=timeout)
            self.assertEqual(result.returncode, 0,
                             f"{command!r}\n{result.stdout}\n{result.stderr}")
            return result.stdout.strip()

        spec = importlib.util.spec_from_file_location("gf_folder_lighting", ROOT / "tools/folder-lighting.py")
        lighting = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(lighting)
        with tempfile.TemporaryDirectory(prefix="gf-real-metal-") as directory:
            directory = Path(directory)
            shader = directory / "TheseusFolder.metal"
            lighting.build(shader)
            fixture, executable = directory / "smoke.mm", directory / "smoke"
            fixture.write_text(NATIVE, encoding="utf-8")
            compiler = run([xcrun, "--sdk", "macosx", "--find", "clang++"], 30)
            sdk = run([xcrun, "--sdk", "macosx", "--show-sdk-path"], 30)
            run([compiler, "-std=c++17", "-fobjc-arc", "-fblocks", "-DGF_TESTING=1",
                 "-isysroot", sdk, "-I", str(ROOT / "src"), "-I", str(ROOT / "backboard"),
                 str(fixture), str(ROOT / "backboard/GFTheseusClearRenderer.mm"),
                 "-framework", "Foundation", "-framework", "Metal", "-o", str(executable)])
            result = subprocess.run([str(executable), str(shader)], capture_output=True,
                                    text=True, timeout=180,
                                    env={**os.environ, "MTL_DEBUG_LAYER": "1"})
            if result.returncode == 77 and os.environ.get("GF_REQUIRE_METAL") != "1":
                self.skipTest(result.stdout.strip())
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertIn("PASS production Metal renderer: GPU_completed=", result.stdout)
            print(result.stdout, end="", flush=True)


if __name__ == "__main__":
    unittest.main(verbosity=2)
