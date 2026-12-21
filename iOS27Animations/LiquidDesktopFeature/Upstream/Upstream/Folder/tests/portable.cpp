#include "GFFolderIPC.h"
#include "GFFolderSlots.h"
#include <cassert>
#include <cstdio>
#include <limits>
#include <random>
int main() {
    assert(!GFFolderUnpackGeometryState(0).valid);
    assert(!GFFolderPackGeometryState(0,20,3,2,false,false));
    assert(!GFFolderPackGeometryState(NAN,20,3,2,false,false));
    assert(!GFFolderPackGeometryState(20,INFINITY,3,2,false,false));
    auto maximum=GFFolderUnpackGeometryState(GFFolderPackGeometryState(1e8f,1e8f,1e8f,100,true,true));
    assert(maximum.valid && maximum.widthPt==4095 && maximum.screenScale==4 && maximum.cornerRadiusPt<=2047.5f);
    std::mt19937 rng(0xF01DE);
    std::uniform_real_distribution<float> size(1,1000), radius(0,800);
    for(int i=0;i<5000;++i) {
        float w=size(rng),h=size(rng),r=radius(rng),scale=1+(i%13)*.25f;
        bool dark=i&1,cap=i&2;
        auto packed=GFFolderPackGeometryState(w,h,r,scale,dark,cap);
        auto decoded=GFFolderUnpackGeometryState(packed);
        assert(decoded.valid && fabs(decoded.widthPt-w)<=.032f && fabs(decoded.heightPt-h)<=.032f);
        assert(decoded.cornerRadiusPt<=fmin(decoded.widthPt,decoded.heightPt)*.5f);
        assert(decoded.screenScale==scale && decoded.isDark==dark && decoded.continuousCapsule==cap);
        assert(!GFFolderUnpackGeometryState(packed^(1ULL<<63)).valid);
    }
    struct Guarded { bool before=true; bool used[GF_FOLDER_MAX_SLOTS]={}; bool after=true; } pool;
    for(unsigned i=0;i<GF_FOLDER_MAX_SLOTS;++i) assert(GFFolderAcquireSlot(pool.used,GF_FOLDER_MAX_SLOTS)==(int)i);
    assert(GFFolderAcquireSlot(pool.used,GF_FOLDER_MAX_SLOTS)==-1);
    GFFolderReleaseSlot(pool.used,GF_FOLDER_MAX_SLOTS,GF_FOLDER_MAX_SLOTS);
    assert(GFFolderAcquireSlot(pool.used,GF_FOLDER_MAX_SLOTS)==-1 && pool.before && pool.after);
    for(unsigned i=0;i<GF_FOLDER_MAX_SLOTS;++i) GFFolderReleaseSlot(pool.used,GF_FOLDER_MAX_SLOTS,i);
    for(unsigned lifetime=0;lifetime<100000;++lifetime) {
        int slot=GFFolderAcquireSlot(pool.used,GF_FOLDER_MAX_SLOTS); assert(slot==0);
        GFFolderReleaseSlot(pool.used,GF_FOLDER_MAX_SLOTS,slot);
    }
    for(unsigned i=0;i<GF_FOLDER_MAX_SLOTS;++i) assert(!pool.used[i]);
    puts("PASS: 5000 geometry roundtrips; invalid values; 512 simultaneous isolated slots; capacity fail-closed; 100000 reclaimed lifetimes");
}
