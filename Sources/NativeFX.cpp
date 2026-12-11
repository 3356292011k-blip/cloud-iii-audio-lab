#include "NativeFX.h"
#include "ThirdParty/SignalsmithDSP/filters.h"
#include <atomic>
#include <cmath>
#include <new>
struct HSFX {
    signalsmith::filters::BiquadStatic<float> filters[2][3];
    std::atomic<float> amount{0.65f};
    float mix=0.65f, headroom=1, width=1;
    int preset;
    HSFX(int mode):preset(mode) {
        float boost=0;
        for (int ch=0;ch<2;++ch) {
            auto &f=filters[ch];
            switch(mode) {
                case 1: f[0].lowShelfDb(140.0/48000,3); f[1].highShelfDb(6000.0/48000,-1); boost=3; break;
                case 2: f[0].lowShelfDb(110.0/48000,6); boost=6; break;
                case 3: f[0].lowShelfDb(85.0/48000,10); f[1].highpass(25.0/48000); boost=10; break;
                case 4: f[0].highpass(85.0/48000); f[1].peakDb(2800.0/48000,3); f[2].lowShelfDb(250.0/48000,-2); boost=3; break;
                case 5: f[0].lowShelfDb(110.0/48000,4); f[1].highShelfDb(4500.0/48000,2); boost=6; width=1.2f; break;
                case 6: width=1.5f; break;
            }
        }
        if (boost>0) headroom=std::pow(10.0f,-boost/20)*0.95f;
        if (width>1) headroom/=width;
    }
};
extern "C" HSFX *HSFXCreate(int preset) { return new(std::nothrow) HSFX(preset); }
extern "C" void HSFXDestroy(HSFX *fx) { delete fx; }
extern "C" void HSFXSetAmount(HSFX *fx,float amount) {
    if(fx) fx->amount.store(std::isfinite(amount)?std::fmax(0,std::fmin(1,amount)):0,std::memory_order_relaxed);
}
extern "C" void HSFXProcess(HSFX *fx,float *left,float *right,size_t n) {
    if(!fx) return;
    float target=fx->amount.load(std::memory_order_relaxed);
    for(size_t i=0;i<n;++i) {
        float dry[2]={std::isfinite(left[i])?left[i]:0,std::isfinite(right[i])?right[i]:0},wet[2];
        for(int ch=0;ch<2;++ch) {
            float value=dry[ch];
            for(auto &filter:fx->filters[ch]) value=filter(value);
            wet[ch]=value;
        }
        float mid=(wet[0]+wet[1])*0.5f,side=(wet[0]-wet[1])*0.5f*fx->width;
        wet[0]=(mid+side)*fx->headroom;wet[1]=(mid-side)*fx->headroom;
        fx->mix+=0.001f*(target-fx->mix);
        left[i]=dry[0]+fx->mix*(wet[0]-dry[0]);
        right[i]=dry[1]+fx->mix*(wet[1]-dry[1]);
    }
}
