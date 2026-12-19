#!/bin/zsh
set -eu
cd "${0:A:h}"
build_dir=${CLOUD_III_TEST_DIR:-NativeBuild/Tests}
cache_key=$(printf '%s' "$PWD" | shasum -a 256)
module_cache="$build_dir/swift-cache/${cache_key%% *}"
mkdir -p "$module_cache"
clang -O2 -std=c11 Sources/AudioQueue.c Sources/AudioQueueTest.c -o "$build_dir/audio-queue-test"
"$build_dir/audio-queue-test"
swiftc -O -module-cache-path "$module_cache" Sources/PCMFramer.swift Sources/PCMFramerTest.swift -o "$build_dir/pcm-framer-test"
"$build_dir/pcm-framer-test"

clang++ -O2 -std=c++17 Sources/NativeFX.cpp Sources/NativeFXTest.cpp -o "$build_dir/native-fx-test"
"$build_dir/native-fx-test"
clang++ -O2 -std=c++17 Sources/NativeFX.cpp Sources/LoudnessTest.cpp -o "$build_dir/loudness-test"
"$build_dir/loudness-test"
clang -O2 -std=c11 -c Sources/AudioQueue.c -o "$build_dir/AudioQueue.o"
clang++ -O2 -std=c++17 -c Sources/NativeFX.cpp -o "$build_dir/NativeFX.o"
swiftc -swift-version 5 -O -module-cache-path "$module_cache" -import-objc-header Sources/AudioQueue.h Sources/Spectrum.swift Sources/OutputProtection.swift Sources/OutputProtectionTest.swift "$build_dir/AudioQueue.o" "$build_dir/NativeFX.o" -lc++ -framework AVFoundation -framework AudioToolbox -o "$build_dir/output-protection-test"
"$build_dir/output-protection-test"

clang++ -O2 -std=c++17 Sources/EqualizerTest.cpp "$build_dir/NativeFX.o" -o "$build_dir/equalizer-test"
"$build_dir/equalizer-test"
swiftc -O -module-cache-path "$module_cache" Sources/TuningLibrary.swift Sources/TuningTest.swift -o "$build_dir/tuning-test"
"$build_dir/tuning-test"
swiftc -O -module-cache-path "$module_cache" -import-objc-header Sources/AudioQueue.h Sources/Spectrum.swift Sources/SpectrumTest.swift "$build_dir/AudioQueue.o" -framework Accelerate -o "$build_dir/spectrum-test"
"$build_dir/spectrum-test"

swiftc -swift-version 5 -D UI_PREVIEW -module-cache-path "$module_cache" -import-objc-header Sources/AudioQueue.h \
  Sources/PCMFramer.swift Sources/RuntimeSetup.swift Sources/EffectPreset.swift Sources/TuningLibrary.swift \
  Sources/DeviceMemory.swift Sources/Spectrum.swift Sources/OutputProtection.swift Sources/CaptureResampler.swift \
  Sources/AudioPipeline.swift Sources/CloudIIIApp.swift Sources/DeviceMemoryTest.swift \
  "$build_dir/AudioQueue.o" "$build_dir/NativeFX.o" -lc++ -framework SwiftUI -framework AVFoundation \
  -framework CoreAudio -framework AudioToolbox -o "$build_dir/device-memory-test"
CLOUD_III_RESEARCH_ROOT="${build_dir:A}/fixtures" "$build_dir/device-memory-test"
