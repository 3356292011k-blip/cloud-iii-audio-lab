#!/bin/zsh
set -eu
cd "${0:A:h}"
python3 Research/build_dts_probe.py --mode stream
python3 Research/build_dts_probe.py --mode stream --spatial off --label stream-natural
build_dir=${CLOUD_III_BUILD_DIR:-NativeBuild}
app_dir="$build_dir/CloudIIIAudioLab.app"
# Swift module caches contain absolute paths and cannot be reused after a move.
cache_key=$(printf '%s' "$PWD" | shasum -a 256)
module_cache="Research/Tools/swift-cache/${cache_key%% *}"
mkdir -p "$app_dir/Contents/MacOS" "$app_dir/Contents/Resources" "$module_cache"
cp Assets/AppIcon-v1.icns "$app_dir/Contents/Resources/AppIcon.icns"
cp Assets/CloudIII-Headphones-v1.png "$app_dir/Contents/Resources/"
clang -O2 -std=c11 -mmacosx-version-min=14.4 -c Sources/AudioQueue.c -o "$build_dir/AudioQueue.o"
clang++ -O2 -std=c++17 -mmacosx-version-min=14.4 -c Sources/NativeFX.cpp -o "$build_dir/NativeFX.o"
swiftc -swift-version 5 -O -target arm64-apple-macos14.4 -module-cache-path "$module_cache" \
  -import-objc-header Sources/AudioQueue.h Sources/PCMFramer.swift Sources/RuntimeSetup.swift Sources/EffectPreset.swift Sources/TuningLibrary.swift Sources/DeviceMemory.swift Sources/EqualizerPanel.swift Sources/Spectrum.swift Sources/QuickControls.swift Sources/OutputProtection.swift Sources/CaptureResampler.swift Sources/AudioPipeline.swift Sources/CloudIIIApp.swift Sources/AudioLabView.swift Sources/HeadphoneModelView.swift \
  "$build_dir/AudioQueue.o" "$build_dir/NativeFX.o" -lc++ -framework SwiftUI -framework AVFoundation -framework CoreAudio -framework AudioToolbox -framework SceneKit \
  -o "$app_dir/Contents/MacOS/CloudIIIAudioLab"
cat > "$app_dir/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>CloudIIIAudioLab</string>
<key>CFBundleIdentifier</key><string>local.cloudiii.audiolab</string>
<key>CFBundleName</key><string>Cloud III Audio Lab</string>
<key>CFBundleDisplayName</key><string>Cloud III Audio Lab</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>LSMinimumSystemVersion</key><string>14.4</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSAudioCaptureUsageDescription</key><string>将正在播放的系统声音经过所选音效处理后送到你的耳机。音频仅在本机处理，不会保存或上传。</string>
</dict></plist>
PLIST
python3 - "$app_dir/Contents/Info.plist" <<'PY'
from pathlib import Path
import plistlib, sys
path = Path(sys.argv[1])
value = plistlib.loads(path.read_bytes())
value['CloudIIIResearchRoot'] = str(Path.cwd() / 'Research')
path.write_bytes(plistlib.dumps(value))
PY
codesign --force --sign - "$app_dir"
printf '%s\n' "Built $app_dir"
