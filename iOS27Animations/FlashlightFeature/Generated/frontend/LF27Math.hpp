// Static reconstruction of Apple 27.3 behavior, not Apple source.
// Upstream reference credit: Author Ning. See NOTES.md.
#pragma once
#include <cmath>
#include <algorithm>
namespace LF27 {
struct Point { double width, intensity; };
struct Size { double width, height; };
struct Settings {
    double minimumIntensity=.02, minimumHWIntensity=.02;
    double gestureXScaling=200, gestureYScaling=400, gestureClampFactor=.05;
    double tapMoveThreshold=10, tapTimeThreshold=.1;
    double dampingRatio=.983, response=.643, retargetImpulse=.029;
    double trackingDampingRatio=.739, trackingResponse=.377, trackingRetargetImpulse=.029;
    double inertialProjectionDeceleration=.998, inertiaFactor=.12;
    double overshootClampFactor=.035, heightStretchFactor=.6, widthStretchFactor=.5;
    double persistenceDelay=.75, autoDismissalDelay=2;
    float minimumFrameRate=80, maximumFrameRate=120, preferredFrameRate=120;
    unsigned highFrameRateReason=0x110026;
};
constexpr double packageScale=3, preferredWidth=716.0/3, preferredHeight=1018.0/3;
inline double clamp(double x,double lo=0,double hi=1) { return std::max(lo,std::min(x,hi)); }
inline double mix(double t,double a,double b) { return (1-t)*a+t*b; }
inline double rubber(double x,double c) {
    if(x<0) return -c*std::tanh(-.55*x/c);
    if(x>1) return 1+c*std::tanh(.55*(x-1)/c);
    return x;
}
inline Point rubber(Point p,double c) { return {rubber(p.width,c),rubber(p.intensity,c)}; }
inline Point unit(Point p) { return {clamp(p.width),clamp(p.intensity)}; }
// VoiceOver adaptation only: the recovered 27.3 setter clamps both axes, but
// its AX bundle's step size was not recovered. Do not label 10% a native default.
constexpr double accessibilityStep=.1;
inline Point adjustedForAccessibility(Point p,bool widthAxis,bool increment) {
    p=unit(p);double &axis=widthAxis?p.width:p.intensity;
    axis=clamp(axis+(increment?accessibilityStep:-accessibilityStep));return p;
}
inline double overshoot(double x) { return x<0?x:(x>1?x-1:0); }
inline Point drag(Point p,double dx,double dy,double direction,const Settings&s) {
    return {p.width+direction*dx/(s.gestureXScaling/packageScale),
            p.intensity-dy/(s.gestureYScaling/packageScale)};
}
inline Point released(Point p,double vx,double vy,double direction,const Settings&s) {
    p.width+=vx/preferredWidth*direction*s.inertiaFactor;
    p.intensity-=vy/preferredHeight*s.inertiaFactor;
    p=unit(p); if(p.intensity<s.minimumIntensity)p.intensity=0; return p;
}
inline Size stretched(Point raw,const Settings&s) {
    Point p=rubber(raw,s.overshootClampFactor);
    double sy=1-overshoot(p.intensity)*(1-s.heightStretchFactor);
    return {preferredWidth/sy+preferredWidth*overshoot(p.width)*s.widthStretchFactor,
            preferredHeight*sy};
}
inline double hardwareIntensity(double i,const Settings&s) {
    if(i<s.minimumIntensity)return 0;
    return clamp(s.minimumHWIntensity+(i-s.minimumIntensity)*(1-s.minimumHWIntensity)/(1-s.minimumIntensity),s.minimumHWIntensity,1);
}
enum class RootState { Collapsed, Off, Narrow, On };
inline RootState state(Point p,bool expanded,const Settings&s) {
    return !expanded?RootState::Collapsed:p.intensity<s.minimumIntensity?RootState::Off:
           p.width<.12?RootState::Narrow:RootState::On;
}
struct Beam {
    double rainbowX,rainbowY,rainbowOpacity;
    double spreadX,spreadY,spreadZ;
    double straightX,straightY,straightOpacity;
    double rainOpacity,rainLeftDegrees,rainRightDegrees;
    double beamDimmer,rainDimmer,flashlightOpacity,rainbowDimmer,middleDimmer;
};
inline Beam beam(Point p) {
    const double w=p.width,i=p.intensity;
    // Earlier .79->.57 / .79->1.11 rainbow transforms are overwritten by these
    // final values in native updateBeamLayers... (0x22a4e03d4).
    return {mix(w,.3,1),mix(w,.5,1),mix(w,.25,.53),
            mix(w,1.969,3.749),1.37,1.81,
            mix(w,.63,3.33),mix(w,2.96,1),.525*std::pow(1-w,3),
            mix(w,.03,.28),mix(w,-50.9,0),mix(w,54.1,0),
            mix(i,.7,0),mix(i,.95,0),mix(i,.25,.419),mix(i,.7,0),mix(i,1,0)};
}
struct Indicator {
    double leftDegrees,rightDegrees,holderDegrees,circleSize,tickY;
    double instanceDegrees,ringDegrees,glyphX,glyphY;
    bool showingMax;
};
inline Indicator indicator(Point p) {
    double w=p.width,i=p.intensity,k=mix(w,1.35,1),dy=(k*641-641)*.5;
    double gy=mix(i,-220,dy)+12*std::pow(1-w,3)*std::pow(w,3)+(1-i)*mix(w,0,-50);
    return {mix(w,5,42),mix(w,-5,-35),mix(w,-6.4,-38)+mix(i,-10,0),
            mix(i,180,1000)*k,822.1+dy,mix(w,2.5,3.8),mix(w,10.5,0),
            276.1637+mix(i,20,(1-w)*10),320.5+gy,i<.9};
}
}
