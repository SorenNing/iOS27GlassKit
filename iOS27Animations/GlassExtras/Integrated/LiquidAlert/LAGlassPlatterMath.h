/* Rounded-rectangle adaptation of GlassPlatter / Theseus rim math.
 * Upstream Theseus: Copyright 2025 Vadim Drobinin. Apache-2.0; see NOTICE-GlassPlatter.
 */
#ifndef LA_GLASS_PLATTER_MATH_H
#define LA_GLASS_PLATTER_MATH_H
#include <math.h>
#include <stddef.h>
#include <stdint.h>

#define LA_GP_BODY_INSET (2.0 / 3.0)
#define LA_GP_SIDE_INSET (1.0 / 3.0)
#define LA_GP_OUTSET (1.0 / 6.0)
#define LA_GP_SHADOW_SIGMA 2.8
#define LA_GP_SHADOW_OFFSET 8.03
#define LA_GP_SHADOW_OPACITY 0.012

typedef struct { double distance, nx, ny; } LAGPRimPoint;
typedef struct { uint8_t shade, glow; } LAGPRimBytes;

static inline uint8_t LAGPBoostByte(uint8_t base, double gain) {
    return (uint8_t)fmin(255, fmax(0, (double)base*gain)+0.5);
}

static inline double LAGPRadius(double w, double h, double r) {
    return fmax(0.0, fmin(r, fmin(w,h)*0.5));
}

static inline LAGPRimPoint LAGPRim(double dx, double dy, double hw, double hh, double r) {
    const double qx=fabs(dx)-(hw-r), qy=fabs(dy)-(hh-r);
    const double ax=fmax(0,qx), ay=fmax(0,qy);
    const double sx=dx<0?-1:1, sy=dy<0?-1:1;
    if (ax>0 && ay>0) {
        const double n=sqrt(ax*ax+ay*ay);
        return (LAGPRimPoint){n-r,sx*ax/n,sy*ay/n};
    }
    return qx>qy ? (LAGPRimPoint){qx-r,sx,0} : (LAGPRimPoint){qy-r,0,sy};
}

static inline double LAGPRimCoverage(double d, double nx, double ny) {
    const double major=fmax(fabs(nx),fabs(ny)), minor=fmin(fabs(nx),fabs(ny));
    const double outer=(major+minor)*0.5, offset=fabs(d);
    if (offset>=outer) return d<0 ? 1 : 0;
    if (offset<=(major-minor)*0.5 || minor<0.0001) return fmin(1,fmax(0,0.5-d/major));
    const double tail=outer-offset, area=tail*tail/(2*major*minor);
    return d<0 ? 1-area : area;
}

static inline double LAGPProfile(int dark, double depth) {
    static const uint8_t darkGlow[]={53,38,25,10,8,7,6,5,4,4,3,3,2,2,2,1,1};
    static const uint8_t lightGlow[]={43,30,17,6,4,3,2,2,1,1};
    const uint8_t *p=dark?darkGlow:lightGlow;
    const size_t count=dark?sizeof(darkGlow):sizeof(lightGlow);
    const double pos=depth-0.5;
    if (pos>=(double)(count-1)) return 0;
    if (pos<=0) return p[0];
    const size_t i=(size_t)pos;
    return p[i]+(p[i+1]-p[i])*(pos-(double)i);
}

static inline LAGPRimBytes LAGPSampleRim(LAGPRimPoint p, int dark) {
    const double d=p.distance;
    if (d>3 || d< -128) return (LAGPRimBytes){0,0}; // Farther Gaussian tails truncate to zero in RGBA8.
    const double x2=p.nx*p.nx, y2=p.ny*p.ny, side=x2*x2*x2;
    const double inside=LAGPRimCoverage(d,p.nx,p.ny);
    const double near=LAGPRimCoverage(d-1,p.nx,p.ny);
    const double far=LAGPRimCoverage(d-2,p.nx,p.ny);
    double shade=(near-inside)*(dark?0.70*side:0.12+0.23*side)+(far-near)*(dark?0.34*side:0.06+0.11*side);
    double glow=0;
    if (inside>0) {
        const double depth=fmax(-d,0), t=(depth-33)/18, u=depth/35;
        if (d> -18 && y2>0) glow=LAGPProfile(dark,depth)*(y2==1?1:pow(y2,0.8))*inside;
        if (p.ny<0) shade+=0.016*exp(-t*t)*y2*inside;
        if (x2>0) shade+=0.021*exp(-u*u)*x2*inside;
    }
    return (LAGPRimBytes){(uint8_t)(255*fmin(1,fmax(0,shade))),(uint8_t)fmin(255,fmax(0,glow))};
}
#endif
