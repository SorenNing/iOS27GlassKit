#!/usr/bin/env python3
"""Portable contracts for backboardd Theseus Clear renderer, crash guard, and IPC."""
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


class BackboardContracts(unittest.TestCase):
    def test_backboard_renderer_embeds_compiled_theseus_metallib(self):
        src = (ROOT / 'backboard/NGTheseusClearRenderer.mm').read_text()
        hdr = (ROOT / 'backboard/NGTheseusClearRenderer.h').read_text()
        self.assertIn('NGTheseusMetallib.inc', src)
        self.assertIn('glassRenderFragment', src)
        self.assertNotIn('newFunctionWithName:@"gaussianBlurHorizontal"', src)
        self.assertNotIn('newFunctionWithName:@"gaussianBlurVertical"', src)
        self.assertIn('static_assert(sizeof(NGTheseusGlassParams) == 1152', hdr)
        self.assertIn('static_assert(offsetof(NGTheseusGlassParams, tint) == 96', hdr)

    def test_backboard_register_has_crash_guard_and_unique_atoms(self):
        reg = (ROOT / 'backboard/NGBackboardRegister.mm').read_text()
        ipc = (ROOT / 'src/NGDockIPC.h').read_text()
        self.assertIn('CheckCrashLoopGuard', reg)
        self.assertIn('gsd-backboardd-guard.bin', ipc)
        self.assertIn('gsd-gaussian-identity-state.bin', ipc)
        self.assertIn('com.ning.glassswitchdock.theseus.dock.light', ipc)
        self.assertIn('com.ning.glassswitchdock.theseus.floating.dark', ipc)
        self.assertIn('dlsym', reg)
        self.assertIn('MSHookFunction', reg)
        self.assertIn('gPreviousRender13', reg)

    def test_backboard_render_validates_surfaces_and_stops_encoders(self):
        rnd = (ROOT / 'backboard/NGBackboardRender.mm').read_text()
        self.assertIn('DimensionMatches', rnd)
        self.assertIn('notify_register_dispatch', rnd)
        self.assertNotIn('notify_check(', rnd)
        self.assertIn('stopEncoders', rnd)
        self.assertIn('NGTheseusRenderToDestination', rnd)
        self.assertIn('MTLTextureUsageRenderTarget', rnd)

    def test_029_backboard_renderer_has_one_full_res_pass_no_scratch(self):
        src = (ROOT / 'backboard/NGTheseusClearRenderer.mm').read_text()
        rnd = (ROOT / 'backboard/NGBackboardRender.mm').read_text()
        for obsolete in ('blurW', 'blurH', 'blurPixelsPerPoint', 'lastUsedFrame',
                         'CheckinScratchTriple', 'CheckoutScratchLocked', 'EncodeBlurPass'):
            self.assertNotIn(obsolete, src)
        self.assertEqual(src.count('renderCommandEncoderWithDescriptor:'), 1)
        self.assertEqual(src.count('drawPrimitives:'), 1)
        self.assertIn('id<MTLTexture> textures[5] = { sourceTexture, sourceTexture, clearTex, sourceTexture, clearTex };', src)
        self.assertIn('setFragmentTextures:textures withRange:NSMakeRange(0, 5)', src)
        self.assertNotIn('gReusablePassDesc', src)
        self.assertIn('MTLFunctionConstantValues', src)
        self.assertIn('gUniformBuffers', src)
        self.assertIn('setFragmentBuffer:uniformBuffer offset:0 atIndex:0', src)
        self.assertIn('gZeroMergeBuffer', src)
        self.assertIn('setFragmentBuffer:zeroMergeBuffer offset:0 atIndex:1', src)
        self.assertIn('dstW = destinationTexture.width', src)
        self.assertIn('std::atomic', rnd)

    def test_dock_pass_is_thread_local_and_drops_destination(self):
        src = (ROOT / 'backboard/NGTheseusClearRenderer.mm').read_text()
        for expected in ('pthread_key_create(&gDockThreadKey, ReleaseDockThreadState) == 0',
                         'pthread_getspecific(gDockThreadKey)',
                         'pthread_setspecific(gDockThreadKey, state) != 0',
                         'texture ? CreateDockPassDesc() : state->pass',
                         'loadAction = MTLLoadActionClear;',
                         'clearColor = MTLClearColorMake(0.0, 0.0, 0.0, 0.0);',
                         'storeAction = MTLStoreActionStore;'):
            self.assertIn(expected, src)
        render = src[src.index('BOOL NGTheseusRenderToDestination('):
                     src.index('void NGTheseusRendererShutdown(')]
        self.assertEqual(render.count('ScopedUnfairLock guard(&gRenderLock)'), 1)
        self.assertIn('\n    }\n\n    MTLRenderPassDescriptor *finalPass = ThreadLocalDockPassDesc(thread);', render)
        self.assertRegex(render, r'(?s)@try \{.*?texture = destinationTexture;.*?'
                                 r'renderCommandEncoderWithDescriptor:finalPass.*?'
                                 r'@finally \{.*?texture = nil;\n    \}\n    if \(!enc\) return NO;')

    def test_thread_resources_are_exact_and_epoch_scoped(self):
        src = (ROOT / 'backboard/NGTheseusClearRenderer.mm').read_text()
        render = src[src.index('BOOL NGTheseusRenderToDestination('):src.index('void NGTheseusRendererShutdown(')]
        lookup, slow = render.split('ScopedUnfairLock guard(&gRenderLock);', 1)
        for fragment in ('thread && commandBuffer.retainedReferences',
                         'gRenderResourceEpoch.load(std::memory_order_acquire)',
                         'thread->epoch == epoch && thread->device == device',
                         'thread->explicitLibrary == explicitLibrary && thread->format == destFormat',
                         'thread->key == uniformKey'):
            self.assertIn(fragment, lookup)
        self.assertNotIn('thread->epoch = gRenderResourceEpoch.load', lookup)
        self.assertIn('if (canReuseResources && uniformBuffer)', slow)
        self.assertIn('setFragmentBytes:&fallbackParams length:sizeof(fallbackParams)', slow)
        self.assertEqual(src.count('gRenderResourceEpoch.fetch_add(1, std::memory_order_acq_rel)'), 3)
        state = src[src.index('struct DockThreadState {'):src.index('static pthread_key_t gDockThreadKey;')]
        for forbidden in ('MTLCommandBuffer', 'sourceTexture', 'destinationTexture'):
            self.assertNotIn(forbidden, state)

    def test_resolver_tolerates_hooked_edge_info_for_coexistence(self):
        res = (ROOT / 'backboard/NGBackboardResolver.mm').read_text()
        self.assertNotIn('out->edgeInfoSlot < 0 || out->renderSlot < 0', res)
        self.assertIn('out->edgeInfoSlot >= 0 && out->renderSlot == out->edgeInfoSlot', res)


if __name__ == '__main__':
    unittest.main()
