"""Runtime-only reductions applied to the generated integration sources."""
from pathlib import Path


def frontend(folder, dock, edit):
    folder = edit(folder,
        'if (cached && previous && notify_check(token,&changed) == NOTIFY_STATUS_OK && !changed) return previous;',
        'if (cached && notify_check(token,&changed) == NOTIFY_STATUS_OK && !changed) return previous;')
    folder = edit(folder,
        'static BOOL GFEnabled(void);',
        'static BOOL GFEnabled(void);\nstatic void I27LDFolderQueueRefresh(BOOL reload);')
    folder = edit(folder, '''    GFFolderLifecycle *state = GFLifecycle(view);
    if (state.refreshing || state.nativeDepth) return;''', '''    GFFolderLifecycle *state = objc_getAssociatedObject(view,&GFLifecycleKey);
    if (!state && !GFEnabled()) return;
    if (!state) state = GFLifecycle(view);
    if (state.refreshing || state.nativeDepth) return;''')
    # An owned view must still restore when switched off. Unowned views do not
    # allocate a lifecycle just because an Apple callback runs while disabled.
    folder = edit(folder, '    GFFolderLifecycle *state=owner?GFLifecycle(owner):nil;', '''    GFFolderLifecycle *state=owner ? objc_getAssociatedObject(owner,&GFLifecycleKey) : nil;
    if (owner && !state && NSThread.isMainThread && GFEnabled()) state=GFLifecycle(owner);''')
    folder = edit(folder, '    GFFolderLifecycle *state = s ? GFLifecycle(s) : nil;', '''    GFFolderLifecycle *state = s ? objc_getAssociatedObject(s,&GFLifecycleKey) : nil;
    if (s && !state && NSThread.isMainThread && GFEnabled()) state=GFLifecycle(s);''')
    # Observe off->on without requiring another layout for already-visible
    # views. The original 12K-budget startup scan becomes a reusable scan.
    scan_begin = folder.index('            NSUInteger budget=12000;')
    scan_end = folder.index('\n        });', scan_begin)
    scan = folder[scan_begin:scan_end]
    folder = edit(folder, scan, '            if (GFEnabled()) I27LDFolderScanWindows();')
    scan = '\n'.join(line[8:] for line in scan.splitlines())
    folder = edit(folder, 'static void GFChanged(CFNotificationCenterRef c,', '''static void I27LDFolderScanWindows(void) {
''' + scan + '''
}
// Unlock, foreground and preference bursts can target the same views. Keep
// every invalidation, but traverse once per pending main-queue delivery.
static void I27LDFolderQueueRefresh(BOOL reload) {
    static std::atomic<unsigned> requests{0};
    if (requests.fetch_or(reload ? 3u : 1u, std::memory_order_acq_rel)) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        unsigned work=requests.exchange(0, std::memory_order_acq_rel);
        BOOL wasEnabled=GFPreferencesLoaded && GFEnabledCache;
        if (work & 2u) GFPreferencesLoaded=NO;
        GFTickAll();
        if (!wasEnabled && GFEnabled()) I27LDFolderScanWindows();
    });
}
static void GFChanged(CFNotificationCenterRef c,''')
    folder = edit(folder, '#include "GFFolderSlots.h"', '#include "GFFolderSlots.h"\n#include <atomic>')
    folder = edit(folder, '    dispatch_async(dispatch_get_main_queue(),^{ GFPreferencesLoaded = NO; GFTickAll(); });',
                  '    I27LDFolderQueueRefresh(YES);')
    folder = edit(folder, '                dispatch_async(dispatch_get_main_queue(),^{ GFTickAll(); });',
                  '                I27LDFolderQueueRefresh(NO);')
    folder = edit(folder, '''    // Event-driven unlock/foreground repair; no periodic scan and no settings IO.
    dispatch_async(dispatch_get_main_queue(),^{ GFTickAll(); });''', '''    // Event-driven unlock/foreground repair; no polling.
    I27LDFolderQueueRefresh(NO);''')

    dock = edit(dock, 'if (gNGHasCachedReadyState && gNGCachedReadyState != NG_DOCK_READY_OFF) {',
                'if (gNGHasCachedReadyState) {')
    dock = edit(dock, 'static char kNGDockBindingKey;', 'static char kNGDockBindingKey, kI27LDSeenDockKey;')
    dock = edit(dock, '    if (!binding) [NGSeenDocks() addObject:dock];', '''    if (!binding && !objc_getAssociatedObject(dock, &kI27LDSeenDockKey)) {
        [NGSeenDocks() addObject:dock];
        objc_setAssociatedObject(dock, &kI27LDSeenDockKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }''')
    return folder, dock


def backboard(upstream: Path, text, prefix, diagnostic, edit):
    module = 'Folder' if prefix == 'GF' else 'Dock'
    h = (upstream / f'Upstream/{module}/backboard/{prefix}BackboardRender.h').read_text()
    # The combined dispatcher has already proved ownership and decoded the
    # route; pass that exact value instead of rereading the filter or table.
    tail13 = 'uintptr_t opaque6, uintptr_t opaque7, uintptr_t opaque8)'
    tail14 = 'uintptr_t opaque5, uintptr_t opaque6, uintptr_t opaque7)'
    for sig in (tail13, tail14):
        pos = h.index(f'void {prefix}BackboardRender13(')
        h = h[:pos] + edit(h[pos:], sig + ';', sig[:-1] + f', {prefix}BackboardRoute route);')
        text = edit(text, sig + ' {', sig[:-1] + f', {prefix}BackboardRoute route) {{')
    text = edit(text, 'static void ExecuteRender(const RenderCall &a) {',
                f'static void ExecuteRender(const RenderCall &a, {prefix}BackboardRoute route) {{')
    start = text.index('    uint32_t atom = a.filter ?')
    end = text.index('\n    }', start) + len('\n    }\n')
    assert 'gBindings.lookupRoute(atom, &route)' in text[start:end]
    text = text[:start] + text[end:]
    for tail in ('flags, opaque6, opaque7, opaque8, false, 0.0});', '0, opaque5, opaque6, opaque7, true, opaqueD2});'):
        text = edit(text, tail, tail[:-2] + ', route);')
    if prefix == 'GF' and not diagnostic:
        # Release builds must not accumulate JSON reports and completion blocks
        # on QuartzCore command buffers during scrolling. Keep diagnostics in
        # the opt-in build; the actual early return behavior stays identical.
        start = text.index('enum GFRenderFailure : unsigned {')
        end = text.index('static void ExecuteRender', start)
        text = text[:start] + text[end:]
        text = edit(text, '    id<MTLCommandBuffer> initialCommand = ReadObjCField(a.context, layout.commandBufferOffset);\n', '')
        text = edit(text, '    id<MTLTexture> initialSource = ReadObjCField(a.surface, layout.sourceTextureOffset);\n', '')
        for line in ('    const bool sourceChangedByStock = (source != initialSource);\n',
                     '    const bool commandChangedByStock = (command != initialCommand);\n',
                     '    bool commandChangedByStop = false;\n',
                     '    id<MTLCommandBuffer> beforeStop = command;\n',
                     '    commandChangedByStop = (command != beforeStop);\n'):
            text = edit(text, line, '')
        start = text.index('    auto buildSnapshot =')
        end = text.index('    if ((uintptr_t)destSurface', start)
        text = text[:start] + text[end:]
        import re
        text, changed = re.subn(r'fail\((?:[^;\n]|\n[ ]+)*?\); return;', 'return;', text)
        assert changed == 15, changed
        text = edit(text, '''        fail(surfaceStatus == GFTheseusSurfaceInvalid ? GFDimensionMismatch : GFRegionUnavailable);
        return;''', '        return;')
        start = text.index('    // This buffer belongs to QuartzCore')
        end = text.index('\n}\n', start)
        text = text[:start] + text[end:]
    return h, text


def strip_frontend_diagnostics(folder, edit):
    folder = edit(folder, "@property(nonatomic) uint32_t diagnosticReasons;\n", "")
    start = folder.index('static void GFFrontendDiagnostic(')
    end = folder.index('static void GFRestore(', start)
    folder = folder[:start] + folder[end:]
    import re
    folder, changed = re.subn(r'^\s*GFFrontendDiagnostic\([^\n]+\);\n', '\n', folder, flags=re.M)
    assert changed == 4, changed
    return folder


def dispatcher(upstream: Path):
    original = (upstream / "Integration/Backboard.mm").read_text()
    start = original.index("enum class Owner")
    end = original.index("\nstatic void *attach", start)
    return original[:start] + '''enum class Owner { Stock, Dock, Folder };
static Owner owner(void *filter, NGBackboardRoute *dock = nullptr, GFBackboardRoute *folder = nullptr) {
    if (!filter) return Owner::Stock;
    uint32_t atom;
    memcpy(&atom, static_cast<const char *>(filter) + (osMajor < 15 ? 0x14 : 0x18), sizeof(atom));
    if (dockActive.load(std::memory_order_acquire) &&
        dockRoutes.lookup(atom, dock ? &dock->isFloating : nullptr, dock ? &dock->isDark : nullptr)) return Owner::Dock;
    if (folderActive.load(std::memory_order_acquire) &&
        folderRoutes.lookup(atom, folder ? &folder->slot : nullptr, folder ? &folder->isDark : nullptr)) return Owner::Folder;
    return Owner::Stock;
}
static uintptr_t identity(void *self, void *filter) {
    if (owner(filter) != Owner::Stock) return 0;
    auto next = originalIdentity.load(std::memory_order_acquire);
    return next ? next(self, filter) : 0;
}
static void render13(void *s, void *f, uintptr_t o, void *c, float a, void *surf,
                     float scale, uintptr_t flags, uintptr_t x, uintptr_t y, uintptr_t z) {
    NGBackboardRoute dock{};
    GFBackboardRoute folder{};
    switch (owner(f, &dock, &folder)) {
        case Owner::Dock: NGBackboardRender13(s, f, o, c, a, surf, scale, flags, x, y, z, dock); break;
        case Owner::Folder: GFBackboardRender13(s, f, o, c, a, surf, scale, flags, x, y, z, folder); break;
        case Owner::Stock:
            if (auto next = original13.load(std::memory_order_acquire)) next(s, f, o, c, a, surf, scale, flags, x, y, z);
            break;
    }
}
static void render14(void *s, void *f, uintptr_t o, void *c, float a, void *surf,
                     float scale, double d, uintptr_t x, uintptr_t y, uintptr_t z) {
    NGBackboardRoute dock{};
    GFBackboardRoute folder{};
    switch (owner(f, &dock, &folder)) {
        case Owner::Dock: NGBackboardRender14(s, f, o, c, a, surf, scale, d, x, y, z, dock); break;
        case Owner::Folder: GFBackboardRender14(s, f, o, c, a, surf, scale, d, x, y, z, folder); break;
        case Owner::Stock:
            if (auto next = original14.load(std::memory_order_acquire)) next(s, f, o, c, a, surf, scale, d, x, y, z);
            break;
    }
}
''' + original[end:]
