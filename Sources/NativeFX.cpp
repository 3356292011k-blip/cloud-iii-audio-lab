#include "NativeFX.h"
#include "ThirdParty/SignalsmithDSP/filters.h"
#include <atomic>
#include <cmath>
#include <new>
// A light perceptual weighting for level matching, not a certified LUFS meter.
struct HSLevelStream {
    signalsmith::filters::BiquadStatic<float> highpass[2], shelf[2];
    double average=0;
    std::atomic<double> energy{0};
    std::atomic<unsigned long long> frames{0};
    HSLevelStream() {
        for(int c=0;c<2;++c) {highpass[c].highpass(100.0/48000);shelf[c].highShelfDb(1500.0/48000,4);}
    }
    void push(const float *left,const float *right,size_t count) {
        constexpr double decay=0.999940478;
        for(size_t i=0;i<count;++i) {
            float values[2]={left[i],right[i]};double sum=0;
            for(int c=0;c<2;++c) {
                float v=std::isfinite(values[c])?std::fmax(-32,std::fmin(32,values[c])):0;
                v=shelf[c](highpass[c](v));sum+=double(v)*v*0.5;
            }
            average=decay*average+(1-decay)*sum;
        }
        energy.store(average,std::memory_order_relaxed);
        frames.fetch_add(count,std::memory_order_relaxed);
    }
};
struct HSLevel { HSLevelStream reference, processed; float gainDB=0; };

#include "Equalizer.hpp"

struct HSFX {
    GraphicEQ eq;
    signalsmith::filters::BiquadStatic<float> filters[2][3];
    std::atomic<float> amount{0.65f};
    signalsmith::filters::BiquadStatic<float> bassFilters[2][2];
    std::atomic<float> bassEnvelope{0};
    float bassLevel = 0;
    float mix=0.65f, width=1;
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
        if (mode == 3) {
            for (auto &channel : bassFilters) {
                channel[0].highpass(25.0 / 48000);
                channel[1].lowpass(120.0 / 48000);
            }
        }
        (void)boost; // Loudness matching and peak protection live after all effects.
    }
};
extern "C" HSFX *HSFXCreate(int preset) { return new(std::nothrow) HSFX(preset); }
extern "C" void HSFXDestroy(HSFX *fx) { delete fx; }
extern "C" void HSFXSetEQ(HSFX *fx, const float *gains, int bypass) {
    if (fx && fx->preset == 10 && gains) fx->eq.update(gains, bypass != 0);
}
extern "C" float HSFXEQGainDB(HSFX *fx) {
    return fx ? fx->eq.gainDB.load(std::memory_order_relaxed) : 0;
}
extern "C" void HSFXSetAmount(HSFX *fx,float amount) {
    if(fx) fx->amount.store(std::isfinite(amount)?std::fmax(0,std::fmin(1,amount)):0,std::memory_order_relaxed);
}
extern "C" float HSFXBassEnergy(HSFX *fx) {
    return fx ? fx->bassEnvelope.load(std::memory_order_relaxed) : 0;
}
extern "C" void HSFXProcess(HSFX *fx,float *left,float *right,size_t n) {
    if(!fx) return;
    if (fx->preset == 10) { fx->eq.process(left, right, n); return; }
    float target=fx->amount.load(std::memory_order_relaxed);
    for(size_t i=0;i<n;++i) {
        float dry[2]={std::isfinite(left[i])?left[i]:0,std::isfinite(right[i])?right[i]:0},wet[2];
        for(int ch=0;ch<2;++ch) {
            float value=dry[ch];
            for(auto &filter:fx->filters[ch]) value=filter(value);
            wet[ch]=value;
        }
        float mid=(wet[0]+wet[1])*0.5f,side=(wet[0]-wet[1])*0.5f*fx->width;
        wet[0]=mid+side;wet[1]=mid-side;
        fx->mix+=0.001f*(target-fx->mix);
        left[i]=dry[0]+fx->mix*(wet[0]-dry[0]);
        right[i]=dry[1]+fx->mix*(wet[1]-dry[1]);
    }

    // Measure the processed bass without feeding any data back into the audio.
    if (fx->preset == 3 && n > 0) {
        double sum = 0;
        for (size_t i = 0; i < n; ++i) {
            const float lowLeft = fx->bassFilters[0][1](fx->bassFilters[0][0](left[i]));
            const float lowRight = fx->bassFilters[1][1](fx->bassFilters[1][0](right[i]));
            sum += double(lowLeft) * lowLeft + double(lowRight) * lowRight;
        }
        const float rms = std::sqrt(sum / (2 * double(n)));
        const float target = std::isfinite(rms) ? rms : 0;
        const float timeConstant = target > fx->bassLevel ? 0.018f : 0.14f;
        const float response = 1 - std::exp(-float(n) / (48000 * timeConstant));
        fx->bassLevel += response * (target - fx->bassLevel);
        fx->bassEnvelope.store(fx->bassLevel, std::memory_order_relaxed);
    }
}

extern "C" HSLevel *HSLevelCreate() {return new(std::nothrow) HSLevel;}
extern "C" void HSLevelDestroy(HSLevel *level) {delete level;}
extern "C" void HSLevelReference(HSLevel *level,const float *l,const float *r,size_t n) {if(level)level->reference.push(l,r,n);}
extern "C" void HSLevelProcessed(HSLevel *level,const float *l,const float *r,size_t n) {if(level)level->processed.push(l,r,n);}
extern "C" float HSLevelGainDB(HSLevel *level) {
    if(!level)return 0;
    double in=level->reference.energy.load(std::memory_order_relaxed),out=level->processed.energy.load(std::memory_order_relaxed);
    if(level->reference.frames.load()<2048 || level->processed.frames.load()<2048 || in<1e-6 || out<1e-6)return level->gainDB;
    float target=std::fmax(-12,std::fmin(6,10*std::log10(in/out)));
    level->gainDB+=(target<level->gainDB?0.5f:0.12f)*(target-level->gainDB);
    return level->gainDB;
}

extern "C" int HSLevelReady(HSLevel *level) {
    if(!level || level->reference.frames.load()<12000 || level->processed.frames.load()<12000)return 0;
    return level->reference.energy.load()<1e-6 || level->processed.energy.load()>=1e-6;
}
