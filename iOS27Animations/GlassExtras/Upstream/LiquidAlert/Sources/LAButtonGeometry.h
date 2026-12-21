#ifndef LA_BUTTON_GEOMETRY_H
#define LA_BUTTON_GEOMETRY_H
#include <math.h>

// In points, in the card's coordinate space, independent of title/stock row width.
static const double LAButtonHeight = 50.0;
static const double LAButtonSpacing = 10.0;
static const double LAButtonSideInset = 14.0;

static inline double LAButtonStackWidth(double cardWidth) {
    return cardWidth-2*LAButtonSideInset;
}
// Size in card space first, then center in the actual display coordinate space.
static inline double LACenteredOrigin(double origin, double extent, double card) {
    return origin+(extent-card)/2;
}
static inline int LANativeActionSlot(double center, double extent, unsigned count) {
    if (!isfinite(center) || !isfinite(extent) || count<2 || count>8 ||
        center<0 || extent<=0 || center>=extent) return -1;
    double y=(center/extent)*count;
    int slot=(int)y;
    return fabs(y-slot-.5)<.3 ? slot : -1;
}
// If the native label is missing, only a single unoccupied slot is conclusive.
static inline int LAConfirmedActionSlot(int observed, unsigned occupied, unsigned count) {
    if (count<2 || count>8 || observed< -1 || observed>=(int)count || (occupied>>count)) return -1;
    if (observed>=0) return (occupied & (1u<<observed)) ? -1 : observed;
    for (unsigned i=0;i<count;i++) {
        if (occupied & (1u<<i)) continue;
        if (observed>=0) return -1;
        observed=(int)i;
    }
    return observed;
}
typedef struct { double width, height, pitch, first, bottom; } LAActionStrip;
static inline int LAResolveActionStrip(double cardWidth, double top, double extent,
                                        unsigned count, LAActionStrip *out) {
    if (!out || count<2 || count>8 || !isfinite(cardWidth) || !isfinite(top) ||
        !isfinite(extent) || cardWidth<=2*LAButtonSideInset || extent<=0) return 0;
    const double pitch=LAButtonHeight+LAButtonSpacing;
    const double first=top+LAButtonSpacing;
    *out=(LAActionStrip){LAButtonStackWidth(cardWidth),LAButtonHeight,pitch,first,
                         first+(count-1)*pitch+LAButtonHeight+LAButtonSideInset};
    return isfinite(out->bottom);
}
// The native action strip retains its ordering and callbacks. Its hit slots
// cover each pill up to the midpoint of the gap between successive actions.
static inline double LAActionStripTop(LAActionStrip strip) {
    return strip.first-(strip.pitch-strip.height)/2;
}
static inline double LAActionStripHeight(double original, LAActionStrip strip) {
    return fmax(original,strip.bottom);
}
static inline double LAActionStripY(LAActionStrip strip, unsigned index) {
    return strip.first+index*strip.pitch;
}
#endif
