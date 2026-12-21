#ifndef LA_LOCATION_GLASS_MATH_H
#define LA_LOCATION_GLASS_MATH_H
#include <math.h>

// All edges and the returned width are in the same projected coordinates.
// Never shift the platform's center or shrink below its stock width.
static inline double LALocationGlassWidth(double center, double nativeWidth,
                                          double safeMin, double safeMax,
                                          double scale, double preferredWidth) {
    if (!isfinite(center) || !isfinite(nativeWidth) || !isfinite(safeMin) || !isfinite(safeMax) ||
        !isfinite(scale) || !isfinite(preferredWidth) || nativeWidth<=0 || scale<=0 || preferredWidth<=0)
        return nativeWidth;
    double halfRoom=fmin(center-safeMin,safeMax-center)-16*scale;
    return fmax(nativeWidth,fmin(preferredWidth*scale,2*halfRoom));
}
#endif
