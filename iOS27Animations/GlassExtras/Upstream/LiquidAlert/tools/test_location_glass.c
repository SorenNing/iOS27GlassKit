#include "LALocationGlassMath.h"
#include "LAButtonGeometry.h"
#include <assert.h>
#include <stdio.h>

static int near(double a, double b) { return fabs(a-b)<1e-8; }

int main(void) {
    // The iPhone 16,2 capture: 430 pt safe width, 270 pt native card.
    double center=215, width=LALocationGlassWidth(center,270,0,430,1,328);
    assert(near(width,328));
    assert(near((center-135)-(center-width/2),29));
    assert(near((center+width/2)-(center+135),29));
    assert(near(LALocationGlassWidth(160,270,0,320,1,328),288));
    assert(near(LALocationGlassWidth(200,270,0,430,1,328),328));
    assert(near(LALocationGlassWidth(150,270,0,430,1,328),270));
    assert(near(LALocationGlassWidth(215,216,0,430,.8,328),262.4));
    assert(near(LALocationGlassWidth(215,340,0,430,1,328),340));
    assert(near(LALocationGlassWidth(NAN,270,0,430,1,328),270));
    assert(near(LALocationGlassWidth(215,270,0,430,0,328),270));
    LAActionStrip strip;
    // 430pt phone, card 328 x 392, the native map ends at y=260.
    assert(LAResolveActionStrip(width,260,132,3,&strip));
    assert(near(strip.width,300) && near(strip.height,50) && near(strip.pitch,60));
    assert(near((width-strip.width)/2,14) && near(strip.first,270));
    assert(near(strip.bottom,454) && near(LAActionStripHeight(392,strip)-392,62));
    assert(near(LAActionStripHeight(454,strip),454) && near(LAActionStripHeight(480,strip),480));
    assert(near(strip.bottom-LAActionStripY(strip,2)-strip.height,14));
    // Final 328 x 454 card on the 430 x 932 display, not the inset safe-area center.
    double x=LACenteredOrigin(0,430,width), y=LACenteredOrigin(0,932,strip.bottom);
    assert(near(x,51) && near(y,239) && near(y+strip.bottom/2,466));
    assert(near(y+LAActionStripY(strip,2)+25,654));
    assert(near(LACenteredOrigin(-24,844,480),158));
    assert(near(LACenteredOrigin(0,932,480),226));
    assert(LANativeActionSlot(44,132,3)==-1 && LANativeActionSlot(NAN,132,3)==-1);
    assert(LAConfirmedActionSlot(2,3,3)==2 && LAConfirmedActionSlot(-1,3,3)==2);
    assert(LAConfirmedActionSlot(-1,5,3)==1 && LAConfirmedActionSlot(0,6,3)==0);
    assert(LAConfirmedActionSlot(-1,1,3)==-1 && LAConfirmedActionSlot(1,3,3)==-1);
    assert(LAConfirmedActionSlot(3,3,3)==-1 && LAConfirmedActionSlot(-1,7,3)==-1);
    puts("LOCATION_CENTER_OK (215,466), native denial center y=654, ambiguous rows rejected");
    assert(!LAResolveActionStrip(width,NAN,132,3,&strip));
    assert(!LAResolveActionStrip(width,260,0,3,&strip));
    for (unsigned n=2;n<=8;n++) for (unsigned h=36;h<=72;h++) {
        assert(LAResolveActionStrip(288,260,n*h,n,&strip) && near(strip.width,260));
        assert(near(strip.height,50) && near(strip.pitch-strip.height,10));
        double sy=strip.pitch/h;
        for (unsigned i=0;i<n;i++) {
            double centerY=LAActionStripY(strip,i)+25;
            assert(near(centerY,LAActionStripTop(strip)+sy*(i+.5)*h));
            assert(near((centerY-LAActionStripTop(strip))/sy,(i+.5)*h));
            assert(near(17*sy*(1/sy),17));
        }
    }
    puts("LOCATION_GLASS_MATH_OK 392 -> 454 (+62), 300x50, gap 10, bottom 14");
    return 0;
}
