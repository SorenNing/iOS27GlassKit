#include "LAGlassPlatterMath.h"
#include <assert.h>
#include <stdio.h>

static int near(double a,double b) { return fabs(a-b)<1e-8; }

int main(void) {
    assert(near(LAGPRadius(328,145,34),34));
    assert(near(LAGPRadius(328,40,34),20));
    LAGPRimPoint top=LAGPRim(0,-72.5,164,72.5,34);
    LAGPRimPoint side=LAGPRim(164,0,164,72.5,34);
    LAGPRimPoint corner=LAGPRim(130+34/sqrt(2),38.5+34/sqrt(2),164,72.5,34);
    assert(near(top.distance,0) && near(top.nx,0) && near(top.ny,-1));
    assert(near(side.distance,0) && near(side.nx,1) && near(side.ny,0));
    assert(near(corner.distance,0) && near(corner.nx,corner.ny));
    assert(LAGPSampleRim(top,1).glow>LAGPSampleRim(top,0).glow);
    assert(LAGPSampleRim(side,1).shade>LAGPSampleRim(side,0).shade);
    assert(LAGPSampleRim(side,1).glow==0);
    for (unsigned byte=0;byte<256;byte++) {
        const uint8_t base=(uint8_t)byte;
        assert(LAGPBoostByte(base,0)==0);
        assert(LAGPBoostByte(base,1)==base);
        assert(LAGPBoostByte(base,3)==(byte>85 ? 255 : 3*byte));
        assert(LAGPBoostByte(base,0.5)==(byte+1)/2);
    }
    size_t cases=0;
    for (int y=-95;y<=95;y++) for (int x=-185;x<=185;x++) {
        LAGPRimPoint p=LAGPRim(x+0.125,y+0.125,164,72.5,34);
        LAGPRimPoint mirror=LAGPRim(-x-0.125,y+0.125,164,72.5,34);
        assert(near(p.distance,mirror.distance));
        assert(near(p.nx*p.nx+p.ny*p.ny,1));
        assert(near(LAGPRimCoverage(p.distance,p.nx,p.ny)+LAGPRimCoverage(-p.distance,p.nx,p.ny),1));
        for (int dark=0;dark<=1;dark++) {
            LAGPRimBytes a=LAGPSampleRim(p,dark), b=LAGPSampleRim(mirror,dark);
            assert(a.shade==b.shade && a.glow==b.glow);
            if (p.distance>3 || p.distance< -128) assert(!a.shade && !a.glow);
            cases++;
        }
    }
    printf("GLASS_PLATTER_MATH_OK %zu samples\n",cases);
    return 0;
}
