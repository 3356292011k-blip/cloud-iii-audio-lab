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
