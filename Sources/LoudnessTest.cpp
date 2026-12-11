#include "NativeFX.h"
#include <cassert>
#include <cmath>
#include <cstdio>
int main() {
    for(int mode=0;mode<9;++mode) {
        auto *fx=HSFXCreate(mode);auto *match=HSLevelCreate();auto *verify=HSLevelCreate();
        assert(fx && match && verify);HSFXSetAmount(fx,1);
        float gain=1;
        for(int block=0;block<250;++block) {
            float l[960],r[960],dryL[960],dryR[960];
            for(int i=0;i<960;++i) {
                double t=(block*960+i)/48000.0;
                l[i]=dryL[i]=0.12f*(std::sin(2*M_PI*65*t)+std::sin(2*M_PI*230*t)+std::sin(2*M_PI*1400*t)+std::sin(2*M_PI*4300*t));
                r[i]=dryR[i]=0.12f*(std::sin(2*M_PI*92*t)+std::sin(2*M_PI*440*t)+std::sin(2*M_PI*2800*t)+std::sin(2*M_PI*6500*t));
            }
            HSLevelReference(match,l,r,960);HSFXProcess(fx,l,r,960);HSLevelProcessed(match,l,r,960);
            gain=std::pow(10,HSLevelGainDB(match)/20);
            for(int i=0;i<960;++i){l[i]*=gain;r[i]*=gain;}
            HSLevelReference(verify,dryL,dryR,960);HSLevelProcessed(verify,l,r,960);
            (void)HSLevelGainDB(verify);
        }
        float error=HSLevelGainDB(verify);
        assert(std::fabs(error)<0.35);
        std::printf("Preset %d: weighted mismatch %.3f dB, compensation %.2f dB\n",mode,error,20*std::log10(gain));
        HSFXDestroy(fx);HSLevelDestroy(match);HSLevelDestroy(verify);
    }
    auto *silent=HSLevelCreate();float zeros[2048]={};
    for(int i=0;i<100;++i){HSLevelReference(silent,zeros,zeros,2048);HSLevelProcessed(silent,zeros,zeros,2048);assert(HSLevelGainDB(silent)==0);}
    HSLevelDestroy(silent);
    puts("Weighted matching: all native presets within 0.35 dB on stationary multitone; silence never boosted");
}
