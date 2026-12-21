#include "../LF27Math.hpp"
#include <cassert>
#include <iostream>
using namespace LF27;
static bool near(double a,double b,double eps=1e-9){return std::abs(a-b)<eps;}
int main(){
 Settings s;
 assert(near(s.gestureXScaling,200)&&near(s.gestureYScaling,400));
 assert(near(s.response,.643)&&near(s.trackingResponse,.377));
 assert(near(rubber(-100,.05),-.05)&&near(rubber(100,.05),1.05));
 assert(near(rubber(-.05,.05),-.05*std::tanh(.55)));
 for(int j=0;j<=100;++j){double x=j/100.;assert(near(rubber(x,.05),x));assert(near(hardwareIntensity(x,s),x>=.02?x:0));}
 Point left=drag({.5,.5},-20,-40,-1,s),right=drag({.5,.5},20,-40,1,s);
 assert(near(left.width,.8)&&near(left.intensity,.8));assert(near(right.width,.8));
 auto r=released({.5,.5},preferredWidth,preferredHeight,1,s);
 assert(near(r.width,.62)&&near(r.intensity,.38));
 assert(released({0,.01},0,0,1,s).intensity==0);
 assert(state({.119,1},true,s)==RootState::Narrow);
 assert(state({.12,.02},true,s)==RootState::On);
 assert(state({1,.0199},true,s)==RootState::Off);
 assert(state({1,1},false,s)==RootState::Collapsed);
 Beam a=beam({0,0}),b=beam({1,1});
 assert(near(a.rainbowX,.3)&&near(a.rainbowY,.5));
 assert(near(b.rainbowX,1)&&near(b.rainbowY,1));
 assert(near(a.straightOpacity,.525)&&near(b.straightOpacity,0));
 assert(near(a.spreadX,1.969)&&near(b.spreadX,3.749));
 assert(near(a.spreadY,1.37)&&near(a.spreadZ,1.81));
 assert(near(a.rainLeftDegrees,-50.9)&&near(a.rainRightDegrees,54.1));
 assert(near(a.flashlightOpacity,.25)&&near(b.flashlightOpacity,.419));
 assert(near(a.beamDimmer,.7)&&near(b.beamDimmer,0));
 auto d=indicator({1,1});
 assert(near(d.leftDegrees,42)&&near(d.rightDegrees,-35));
 assert(near(d.holderDegrees,-38)&&near(d.circleSize,1000));
 assert(near(d.tickY,822.1)&&near(d.instanceDegrees,3.8));
 assert(near(d.glyphX,276.1637)&&near(d.glyphY,320.5));assert(!d.showingMax);
 assert(indicator({0,.899}).showingMax&&!indicator({0,.9}).showingMax);
 auto size=stretched({.5,.5},s);assert(near(size.width,716./3)&&near(size.height,1018./3));
 auto above=stretched({2,2},s);assert(above.width>preferredWidth&&above.height<preferredHeight);
 auto below=stretched({-2,-2},s);assert(below.height>preferredHeight);
 auto widthAX=adjustedForAccessibility({.95,.4},true,true);
 assert(near(widthAX.width,1)&&near(widthAX.intensity,.4));
 auto intensityAX=adjustedForAccessibility({.6,.05},false,false);
 assert(near(intensityAX.width,.6)&&near(intensityAX.intensity,0));
 assert(near(adjustedForAccessibility({0,0},false,true).intensity,accessibilityStep));
 assert(adjustedForAccessibility({0,1},true,false).width==0);
 assert(adjustedForAccessibility({1,1},false,true).intensity==1);
 assert(hardwareIntensity(intensityAX.intensity,s)==0);
 std::cout<<"PASS: math settings, rubber, mirrored 2D pan, projection, beam/indicator endpoints, state boundaries, stretch, adjustable axes/clamps\n";
}
