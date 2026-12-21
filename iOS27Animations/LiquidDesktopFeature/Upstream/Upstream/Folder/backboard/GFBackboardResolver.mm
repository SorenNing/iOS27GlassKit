#include "GFBackboardResolver.h"
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <mach/vm_prot.h>
#include <dlfcn.h>
#include <string.h>
#if __has_include(<ptrauth.h>)
#include <ptrauth.h>
#endif

namespace {

struct SegmentRange {
    uintptr_t begin;
    uintptr_t end;
    vm_prot_t protection;
};

static SegmentRange gRanges[32] = {};
static size_t gRangeCount = 0;
static uintptr_t gText = 0;
static uintptr_t gTextEnd = 0;
static bool gInitialized = false;
static bool gScannedCluster = false;
static uintptr_t gAddFilter = 0;
static uintptr_t gGaussianDesc = 0;
static uintptr_t gFilterTableSlot = 0;
static const char *gLastError = "not initialized";

static bool Fail(const char *error) {
    gLastError = error;
    return false;
}

static bool InRange(uintptr_t addr, size_t len, const SegmentRange &r) {
    return addr >= r.begin && addr < r.end && len <= (r.end - addr);
}

static bool Readable(uintptr_t addr, size_t len) {
    for (size_t i = 0; i < gRangeCount; ++i) {
        if ((gRanges[i].protection & VM_PROT_READ) && InRange(addr, len, gRanges[i])) return true;
    }
    return false;
}

static bool Executable(uintptr_t addr, size_t len = 4) {
    for (size_t i = 0; i < gRangeCount; ++i) {
        if ((gRanges[i].protection & VM_PROT_EXECUTE) && InRange(addr, len, gRanges[i])) return true;
    }
    return false;
}

static uint32_t ReadWord(uintptr_t addr) {
    uint32_t w = 0;
    memcpy(&w, (const void *)addr, 4);
    return w;
}

static uintptr_t ReadPtr(uintptr_t addr) {
    uintptr_t p = 0;
    memcpy(&p, (const void *)addr, sizeof(p));
    return p;
}

static int64_t SignExtend(uint64_t value, unsigned bits) {
    return (int64_t)(value << (64 - bits)) >> (64 - bits);
}

static uintptr_t AdrpPage(uintptr_t pc, uint32_t insn) {
    uint64_t imm = ((insn >> 5) & 0x7ffffu) * 4u + ((insn >> 29) & 3u);
    return (pc & ~(uintptr_t)0xfff) + (uintptr_t)(SignExtend(imm, 21) * 4096);
}

static uintptr_t DecodeAdrpAdd(uintptr_t pc) {
    if (!Readable(pc, 8)) return 0;
    uint32_t a = ReadWord(pc), b = ReadWord(pc + 4);
    if ((a & 0x9f000000u) != 0x90000000u || (b & 0x7f800000u) != 0x11000000u) return 0;
    uintptr_t imm = (b >> 10) & 0xfffu;
    if (b & 0x400000u) imm <<= 12;
    return AdrpPage(pc, a) + imm;
}

static uintptr_t DecodeAdrpLdr(uintptr_t pc) {
    if (!Readable(pc, 8)) return 0;
    uint32_t a = ReadWord(pc), b = ReadWord(pc + 4);
    if ((a & 0x9f000000u) != 0x90000000u || (b >> 22) != 0x3e5u) return 0;
    return AdrpPage(pc, a) + ((b >> 7) & 0x7ff8u);
}

static uintptr_t FindCString(const char *needle) {
    size_t n = strlen(needle) + 1;
    if (!gInitialized || n > gTextEnd - gText) return 0;
    const char *p = (const char *)gText;
    const char *end = (const char *)(gTextEnd - n);
    while (p <= end) {
        p = (const char *)memchr(p, *needle, (size_t)(end - p) + 1);
        if (!p) break;
        if (memcmp(p, needle, n) == 0) return (uintptr_t)p;
        ++p;
    }
    return 0;
}

static uintptr_t FindXref(uintptr_t target) {
    if (!target) return 0;
    for (uintptr_t p = gText; p + 8 <= gTextEnd; p += 4) {
        if (DecodeAdrpAdd(p) == target) return p;
    }
    return 0;
}

static uintptr_t FindPrologue(uintptr_t site, unsigned maxWords) {
    uintptr_t start = (site - gText > maxWords * 4u) ? (site - maxWords * 4u) : gText;
    for (uintptr_t p = site; ; p -= 4) {
        uint32_t w = ReadWord(p);
        if (w == 0xd503237fu) return p;
        if ((w & 0xffe003e0u) == 0xa9a003e0u || (w & 0xff8003ffu) == 0xd10003ffu) {
            return (p > gText && ReadWord(p - 4) == 0xd503237fu) ? (p - 4) : p;
        }
        if (p <= start) break;
    }
    return 0;
}

static uintptr_t MatchRegistrationCall(uintptr_t pc, uintptr_t end, uintptr_t *outDesc) {
    if ((ReadWord(pc) & 0xff80001fu) != 0x52800000u) return 0;
    uintptr_t desc = DecodeAdrpAdd(pc - 8);
    if (!desc || (desc & 7u)) return 0;
    for (unsigned i = 1; i <= 4 && pc + i * 4 < end; ++i) {
        uint32_t w = ReadWord(pc + i * 4);
        if ((w >> 26) == 0x25u) {
            *outDesc = desc;
            return pc + i * 4 + (uintptr_t)(SignExtend(w & 0x3ffffffu, 26) * 4);
        }
    }
    return 0;
}

static void ScanGaussianCluster(void) {
    if (gScannedCluster || !gInitialized) return;
    gScannedCluster = true;
    if (gTextEnd - gText < 40) return;
    uintptr_t end = gTextEnd - 32;
    for (uintptr_t p = gText + 8; p < end; p += 4) {
        uintptr_t descs[8] = {};
        uintptr_t target = MatchRegistrationCall(p, end, &descs[0]);
        if (!target) continue;
        unsigned count = 1;
        uintptr_t cursor = p;
        while (count < 8) {
            uintptr_t limit = (cursor + 64 < end) ? (cursor + 64) : end;
            uintptr_t desc = 0;
            bool found = false;
            while ((cursor += 4) < limit) {
                if (MatchRegistrationCall(cursor, end, &desc) == target) {
                    descs[count++] = desc;
                    found = true;
                    break;
                }
            }
            if (!found) break;
        }
        if (count < 4) continue;

        uintptr_t table = 0;
        for (unsigned back = 2; back <= 25 && p >= gText + back * 4; ++back) {
            uintptr_t cand = p - back * 4;
            if (cand <= gText) break;
            table = DecodeAdrpLdr(cand);
            if (table) break;
        }
        if (!Executable(target) || !Readable(descs[1], 8) || !Readable(table, 8)) {
            Fail("Gaussian cluster has out-of-image target or slot");
            return;
        }
        gAddFilter = target;
        gGaussianDesc = descs[1];
        gFilterTableSlot = table;
        return;
    }
    Fail("Gaussian filter registration cluster not found");
}

static bool InitQuartzCoreImage(void) {
    if (gInitialized) return true;
    for (uint32_t i = 0; i < _dyld_image_count(); ++i) {
        const char *name = _dyld_get_image_name(i);
        if (!name || !strstr(name, "QuartzCore")) continue;
        const auto *hdr = (const mach_header_64 *)_dyld_get_image_header(i);
        if (!hdr || hdr->magic != MH_MAGIC_64) continue;
        intptr_t slide = _dyld_get_image_vmaddr_slide(i);
        uintptr_t cursor = (uintptr_t)(hdr + 1);
        uintptr_t end = cursor + hdr->sizeofcmds;
        gRangeCount = 0;
        gText = 0;
        gTextEnd = 0;
        for (uint32_t c = 0; c < hdr->ncmds && cursor + sizeof(load_command) <= end; ++c) {
            const auto *lc = (const load_command *)cursor;
            if (lc->cmdsize < sizeof(load_command) || lc->cmdsize > end - cursor) {
                return Fail("invalid QuartzCore load command");
            }
            if (lc->cmd == LC_SEGMENT_64 && lc->cmdsize >= sizeof(segment_command_64)) {
                const auto *seg = (const segment_command_64 *)cursor;
                if (seg->vmsize && seg->initprot) {
                    if (gRangeCount >= 32) return Fail("too many QuartzCore segments");
                    uintptr_t base = (uintptr_t)seg->vmaddr + (uintptr_t)slide;
                    if (seg->vmsize > UINTPTR_MAX - base) return Fail("QuartzCore segment overflow");
                    gRanges[gRangeCount++] = {base, base + (uintptr_t)seg->vmsize, seg->initprot};
                    if (strncmp(seg->segname, "__TEXT", 16) == 0) {
                        gText = base;
                        gTextEnd = base + (uintptr_t)seg->vmsize;
                    }
                }
            }
            cursor += lc->cmdsize;
        }
        if (!gText || gTextEnd <= gText || !Readable(gText, gTextEnd - gText)) {
            return Fail("QuartzCore __TEXT unavailable");
        }
        gInitialized = true;
        gLastError = "none";
        return true;
    }
    return Fail("QuartzCore image not loaded");
}

static uintptr_t ResolveInternAtom(void) {
    uintptr_t exported = GFBackboardStripCode((uintptr_t)dlsym(RTLD_DEFAULT, "CAInternAtomWithCString"));
    if (exported && Executable(exported)) return exported;
    if (!gInitialized) return 0;
    for (uintptr_t p = gText; p + 28 <= gTextEnd; p += 4) {
        if (ReadWord(p) == 0xa9be4ff4u && ReadWord(p + 4) == 0xa9017bfdu &&
            ReadWord(p + 8) == 0x910043fdu && ReadWord(p + 12) == 0xaa0003f3u &&
            (ReadWord(p + 16) >> 26) == 0x25u && ReadWord(p + 20) == 0xaa0003f4u &&
            (ReadWord(p + 24) & 0x7f00001fu) == 0x35000000u) {
            return (p > gText && ReadWord(p - 4) == 0xd503237fu) ? (p - 4) : p;
        }
    }
    Fail("CAInternAtomWithCString not found");
    return 0;
}

static uintptr_t ResolveStopEncoders(void) {
    uintptr_t site = FindXref(FindCString("!memoryless_in_use ()"));
    uintptr_t entry = site ? FindPrologue(site, 0x200) : 0;
    if (!entry) Fail("stop_encoders not found");
    return entry;
}

static ptrdiff_t ResolveMetalCmdBufOffset(void) {
    uintptr_t site = FindXref(FindCString("Command buffer allocation failed!\n"));
    uintptr_t entry = site ? FindPrologue(site, 0x400) : 0;
    if (!entry) {
        Fail("start_command_buffer anchor not found");
        return -1;
    }
    uint32_t aliases = 1u;
    for (unsigned i = 0; i < 48 && entry + i * 4 + 4 <= gTextEnd; ++i) {
        uint32_t w = ReadWord(entry + i * 4);
        if ((w & 0xffe0ffe0u) == 0xaa0003e0u) {
            uint32_t bit = 1u << (w & 31u);
            aliases = (aliases & (1u << ((w >> 16) & 31u))) ? (aliases | bit) : (aliases & ~bit);
        } else if ((w >> 23) == 0x1f2u) {
            uint32_t offset = (w >> 7) & 0x7ff8u;
            if (offset >= 0x400u && (aliases & (1u << ((w >> 5) & 31u)))) return (ptrdiff_t)offset;
            if (w & 0x400000u) aliases &= ~(1u << (w & 31u));
        }
    }
    Fail("Metal commandBuffer offset not found");
    return -1;
}

static int ResolveRenderVtableSlot(const uintptr_t *vtable, unsigned count) {
    if (!vtable || count < 2 || !Readable((uintptr_t)vtable, count * 8)) return -1;
    for (unsigned slot = 0; slot + 1 < count; ++slot) {
        uintptr_t fn = GFBackboardStripCode(vtable[slot]);
        if (!Executable(fn)) continue;
        for (unsigned i = 0; i < 23 && Executable(fn + i * 4); ++i) {
            uint32_t w = ReadWord(fn + i * 4);
            if (w == 0xd65f03c0u) break;
            if (w == 0xf9400008u && Executable(fn + (i + 1) * 4)) {
                uint32_t load = ReadWord(fn + (i + 1) * 4);
                uint32_t target = (load >> 10) & 0xfffu;
                if ((load & 0xffc003ffu) == 0xf9400108u && target == slot + 1) {
                    for (unsigned k = i + 2; k < i + 16 && Executable(fn + k * 4); ++k) {
                        uint32_t b = ReadWord(fn + k * 4);
                        if ((b & 0xffdfffffu) == 0xd61f0100u) return (int)target;
                        if (b == 0xd65f03c0u) break;
                    }
                }
            } else if (w == 0xf9400010u) {
                for (unsigned j = i + 1; j < 23 && j < i + 10 && Executable(fn + j * 4); ++j) {
                    uint32_t load = ReadWord(fn + j * 4);
                    if ((load & 0xffe00fffu) != 0xf8400e08u) continue;
                    uint32_t target = (load >> 15) & 0x3fu;
                    if (target != slot + 1) break;
                    for (unsigned k = j + 1; k <= 23 && k < j + 10 && Executable(fn + k * 4); ++k) {
                        uint32_t b = ReadWord(fn + k * 4);
                        if (((b | 0x200000u) >> 11) == 0x1ae7e1u) return (int)target;
                        if (b == 0xd65f03c0u) break;
                    }
                    break;
                }
            }
        }
    }
    Fail("Gaussian render slot not found");
    return -1;
}

static int ResolveEdgeInfoVtableSlot(const uintptr_t *vtable, unsigned count) {
    if (!vtable || !Readable((uintptr_t)vtable, count * 8)) return -1;
    for (unsigned slot = 0; slot < count; ++slot) {
        uintptr_t fn = GFBackboardStripCode(vtable[slot]);
        if (!Executable(fn)) continue;
        unsigned flags = 0;
        for (unsigned i = 0; i < 80 && Executable(fn + i * 4); ++i) {
            uint32_t w = ReadWord(fn + i * 4);
            if (w == 0xaa0503f7u) flags |= 1u;
            if (w == 0xaa0603f4u) flags |= 2u;
            if (w == 0x2d0002e1u) flags |= 4u;
            if (w == 0x39000288u) flags |= 8u;
            if (w == 0xd65f0fffu || w == 0xd65f03c0u) break;
        }
        if (flags == 15u) return (int)slot;
    }
    Fail("Gaussian edge_info slot not found");
    return -1;
}

} // namespace

uintptr_t GFBackboardStripCode(uintptr_t p) {
#if __has_feature(ptrauth_calls)
    return p ? (uintptr_t)ptrauth_strip((void *)p, ptrauth_key_asia) : 0;
#else
    return p;
#endif
}

uintptr_t GFBackboardStripData(uintptr_t p) {
#if __has_feature(ptrauth_calls)
    return p ? (uintptr_t)ptrauth_strip((void *)p, ptrauth_key_asda) : 0;
#else
    return p;
#endif
}

void *GFBackboardMakeCallable(uintptr_t p) {
    p = GFBackboardStripCode(p);
#if __has_feature(ptrauth_calls)
    return p ? ptrauth_sign_unauthenticated((void *)p, ptrauth_key_asia, 0) : nullptr;
#else
    return (void *)p;
#endif
}

const char *GFBackboardResolverLastError(void) {
    return gLastError;
}

bool GFBackboardResolveSymbols(GFBackboardResolvedSymbols *out, unsigned osMajor) {
    if (!out) return Fail("null resolution output");
    memset(out, 0, sizeof(*out));
    out->renderSlot = -1;
    out->edgeInfoSlot = -1;
    out->commandBufferOffset = -1;
    if (!InitQuartzCoreImage()) return false;

    uintptr_t atom = ResolveInternAtom();
    ScanGaussianCluster();
    uintptr_t stop = ResolveStopEncoders();
    if (!atom || !gAddFilter || !stop || !gGaussianDesc || !gFilterTableSlot) return false;

    uintptr_t vtableAddr = GFBackboardStripData(ReadPtr(gGaussianDesc));
    if (!vtableAddr || !Readable(vtableAddr, 22 * 8)) return Fail("Gaussian vtable unreadable");
    out->gaussianVtable = (const uintptr_t *)vtableAddr;
    out->edgeInfoSlot = ResolveEdgeInfoVtableSlot(out->gaussianVtable, 22);
    out->renderSlot = ResolveRenderVtableSlot(out->gaussianVtable, 22);
    if (out->renderSlot < 0 && osMajor < 15 && out->edgeInfoSlot > 2 &&
        Executable(GFBackboardStripCode(out->gaussianVtable[out->edgeInfoSlot - 3]))) {
        out->renderSlot = out->edgeInfoSlot - 3;
    }
    if (out->renderSlot < 0 || out->renderSlot >= 22 ||
        (out->edgeInfoSlot >= 0 && out->renderSlot == out->edgeInfoSlot)) {
        return Fail("invalid Gaussian render vtable slot");
    }

    out->internAtom = (GFInternAtomFn)GFBackboardMakeCallable(atom);
    out->addFilter = (GFAddFilterFn)GFBackboardMakeCallable(gAddFilter);
    out->stopEncoders = (GFStopEncodersFn)GFBackboardMakeCallable(stop);
    out->gaussianDescriptor = (const void *)gGaussianDesc;
    out->filterTableSlot = (const uintptr_t *)gFilterTableSlot;
    out->commandBufferOffset = ResolveMetalCmdBufOffset();
    if (out->commandBufferOffset < 0) return false;

    gLastError = "none";
    return true;
}
