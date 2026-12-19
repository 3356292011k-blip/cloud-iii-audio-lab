#pragma once
#include <algorithm>
#include <cstdint>

// One 64-bit snapshot carries all ten signed half-dB values and the A/B switch.
// Only the audio worker owns the filters and the wet loudness meter.
struct GraphicEQ {
    using Filter = signalsmith::filters::BiquadStatic<double>;
    static constexpr uint64_t bypassBit = uint64_t(1) << 60;
    static_assert(std::atomic<uint64_t>::is_always_lock_free);
    std::atomic<uint64_t> request{0};
    std::atomic<float> gainDB{0};
    Filter bands[2][10];
    float current[10]{};
    HSLevel meter;
    float mix = 0, compensation = 1;

    static int steps(float db) {
        return std::isfinite(db) ? int(std::round(std::clamp(db, -9.f, 9.f) * 2)) : 0;
    }
    void update(const float *db, bool bypass) {
        uint64_t state = bypass ? bypassBit : 0;
        for (int i=0; i<10; ++i)
            state |= (uint64_t(steps(db[i])) & 63) << (6*i);
        request.store(state, std::memory_order_relaxed);
    }
    static void configure(Filter &filter, int band, double db) {
        filter.peakDb(31.25 * (1 << band) / 48000., db, 0.85);
    }
    void process(float *left, float *right, size_t count) {
        const auto state = request.load(std::memory_order_relaxed);
        const float targetMix = state && !(state & bypassBit) ? 1 : 0;
        float target[10];
        for (int band=0; band<10; ++band) {
            int value = (state >> (6*band)) & 63;
            target[band] = (value >= 32 ? value - 64 : value) * 0.5f;
        }
        // Keep the wet chain warm even while listening to the original.
        // Compensation is applied to wet samples only, ahead of the crossfade.
        for (size_t start=0; start<count; start+=1024) {
            const size_t frames = std::min<size_t>(1024, count-start);
            float wet[2][1024];
            float *dry[] = {left+start, right+start};
            for (size_t i=0; i<frames; ++i) {
                if ((i % 32) == 0) {
                    for (int b=0; b<10; ++b) {
                        if (current[b] == target[b]) continue;
                        current[b] += std::clamp(target[b] - current[b], -0.25f, 0.25f);
                        configure(bands[0][b], b, current[b]);
                        bands[1][b].copyFrom(bands[0][b]);
                    }
                }
                for (int c=0; c<2; ++c) {
                    if (!std::isfinite(dry[c][i])) dry[c][i] = 0;
                    double v = dry[c][i];
                    for (auto &filter : bands[c]) v = filter(v);
                    wet[c][i] = float(v);
                }
            }
            HSLevelReference(&meter, dry[0], dry[1], frames);
            HSLevelProcessed(&meter, wet[0], wet[1], frames);
            float db = HSLevelGainDB(&meter);
            const float gain = std::pow(10.f, db/20.f);
            for (size_t i=0; i<frames; ++i) {
                compensation += (gain - compensation)*0.002f;
                mix += std::clamp(targetMix-mix, -1.f/960, 1.f/960);
                for (int c=0; c<2; ++c) {
                    if (mix > 0) dry[c][i] += mix*(wet[c][i]*compensation - dry[c][i]);
                }
            }
            gainDB.store(mix == 0 ? 0 : db, std::memory_order_relaxed);
        }
    }
};

// Half an octave of margin on either side aligns each centre with its fader.
extern "C" void HSFXEQCurve(const float *gains, float *out, size_t n) {
    if (!gains || !out || n < 2) return;
    GraphicEQ::Filter filters[10];
    for (int i=0; i<10; ++i)
        GraphicEQ::configure(filters[i], i, 0.5 * GraphicEQ::steps(gains[i]));
    for (size_t i=0; i<n; ++i) {
        double frequency = 31.25 * std::exp2(10.0 * i/(n-1) - 0.5);
        double db = 0;
        for (auto &band : filters) db += band.responseDb(frequency / 48000.);
        out[i] = float(db);
    }
}
