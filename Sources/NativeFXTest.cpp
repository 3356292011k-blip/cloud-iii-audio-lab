#include "NativeFX.h"
#include <cassert>
#include <cmath>
#include <cstdio>
#include <vector>
static double response(int mode,double frequency,bool anti=false) {
    HSFX *fx=HSFXCreate(mode);assert(fx);HSFXSetAmount(fx,1);
    double energy=0;
    for(int block=0;block<60;++block) {
        float left[1024],right[1024];
        for(int i=0;i<1024;++i) {left[i]=0.1f*std::sin(2*M_PI*frequency*(block*1024+i)/48000);right[i]=anti?-left[i]:left[i];}
        HSFXProcess(fx,left,right,1024);
        if(block>=30) for(float v:left) energy+=v*v;
    }
    HSFXDestroy(fx);return std::sqrt(energy/(30*1024));
}
int main() {
    for(int mode=0;mode<=8;++mode) {
        HSFX *fx=HSFXCreate(mode);assert(fx);HSFXSetAmount(fx,1);
        float l[1024],r[1024];unsigned state=12345;
        for(int block=0;block<150;++block) {
            for(int i=0;i<1024;++i) {state=state*1664525+1013904223;l[i]=float(int(state>>8)-8388608)/8388608;r[i]=-l[i];}
            if(block==0) {l[0]=NAN;r[1]=INFINITY;}
            HSFXProcess(fx,l,r,1024);
            for(int i=0;i<1024;++i) assert(std::isfinite(l[i]) && std::isfinite(r[i]) && std::fabs(l[i])<1.5f && std::fabs(r[i])<1.5f);
        }
        HSFXDestroy(fx);
    }
    double bass=response(2,50)/response(2,1000),sub=response(3,50)/response(3,1000);
    double voice=response(4,2800)/response(4,100),wide=response(6,1000,true)/response(6,1000);
    assert(bass>1.5 && sub>bass && voice>2 && wide>1.4);
    assert(std::fabs(response(0,1000)-std::sqrt(0.005))<0.001);
    std::printf("Native effects: 9 presets finite under full-scale noise; bass ratios %.2f / %.2f, voice %.2f, stereo width %.2f; natural unchanged\n",bass,sub,voice,wide);
}
