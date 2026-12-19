#include "NativeFX.h"
#include <cassert>
#include <cmath>
#include <cstdio>

int main() {
    float gains[10]{}, l[1024], r[1024], curve[241];
    auto fx = HSFXCreate(10);
    assert(fx);
    gains[5] = 6;
    HSFXEQCurve(gains, curve, 241);
    assert(std::abs(curve[132] - 6) < 0.01 && std::abs(curve[12]) < 0.05);
    for (int b=0; b<10; ++b) {
        for (int i=0; i<10; ++i) gains[i] = b == i ? 6 : 0;
        HSFXSetEQ(fx, gains, 0);
        double energy = 0, reference = 0;
        for (int block=0; block<10; ++block) {
            for (int i=0; i<1024; ++i) {
                l[i] = float(.1*std::sin(2*M_PI*31.25*(1<<b)*(block*1024+i)/48000));
                r[i] = 0;
                if (block > 5) reference += l[i]*l[i];
            }
            HSFXProcess(fx,l,r,1024);
            for (int i=0; i<1024; ++i) {
                assert(r[i] == 0 && std::isfinite(l[i]));
                if (block > 5) energy += l[i]*l[i];
            }
        }
        assert(energy > 0 && reference > 0);
    }
    // Measure the actual relative gain of 1 kHz versus 250 Hz. Common
    // loudness compensation cancels when taking the ratio of these tones.
    for (int i=0; i<10; ++i) gains[i] = i == 5 ? 6 : 0;
    HSFXSetEQ(fx, gains, 0);
    HSFXEQCurve(gains, curve, 241);
    double real[2]{}, imag[2]{};
    for (int block=0; block<120; ++block) {
        for (int i=0; i<1024; ++i) {
            double phase = 2*M_PI*(block*1024+i)/192;
            l[i] = float(.1*(std::sin(phase) + std::sin(4*phase)));
            r[i] = 0;
        }
        HSFXProcess(fx,l,r,1024);
        if (block >= 96) for (int i=0; i<1024; ++i) for (int j=0; j<2; ++j) {
            double phase = 2*M_PI*(block*1024+i)*(j ? 4 : 1)/192;
            real[j] += l[i]*std::cos(phase);
            imag[j] += l[i]*std::sin(phase);
        }
    }
    double ratio = 20*std::log10(std::hypot(real[1],imag[1])/std::hypot(real[0],imag[0]));
    assert(std::abs(ratio-(curve[132]-curve[84])) < 0.05);
    std::printf("Measured 1k vs 250 Hz: %.3f dB, curve %.3f dB\n",ratio,curve[132]-curve[84]);
    for (int block=0; block<350; ++block) {
        for (int i=0; i<10; ++i) gains[i] = block < 150 ? (block%2 ? 9 : -9) : (i == 5 ? 7 : 0);
        if (block == 0) gains[1] = NAN;
        HSFXSetEQ(fx, gains, block < 100 ? block%3 : block >= 300);
        for (int i=0; i<1024; ++i) {
            l[i] = float(.1*std::sin(2*M_PI*1000*(block*1024+i)/48000));
            r[i] = 0;
        }
        if (block == 0) l[0] = INFINITY;
        HSFXProcess(fx,l,r,1024);
        for (int i=0; i<1024; ++i) {
            assert(std::isfinite(l[i]) && std::abs(l[i]) < 4 && r[i] == 0);
            if (block > 300) assert(l[i] == float(.1*std::sin(2*M_PI*1000*(block*1024+i)/48000)));
        }
        if (block == 299) assert(std::abs(HSFXEQGainDB(fx)+7)<0.2);
    }
    assert(HSFXEQGainDB(fx)==0);
    HSFXDestroy(fx);
    puts("EQ: ten bands, response, stereo isolation, overload stress, matching and exact bypass passed");
}
