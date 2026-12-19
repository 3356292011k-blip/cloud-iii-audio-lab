#!/bin/zsh
set -eu
cd "${0:A:h}"
zsh build.sh
release=NativeBuild/Release
app="$release/CloudIIIAudioLab.app"
mkdir -p "$release"
python3 - "$app" <<'PY'
import shutil,sys
from pathlib import Path
p=Path(sys.argv[1])
if p.exists(): shutil.rmtree(p)
PY
ditto NativeBuild/CloudIIIAudioLab.app "$app"
mkdir -p "$app/Contents/Resources"
cp Research/runtime_manifest.json Research/Tools/dts-stream.exe Research/Tools/dts-stream-natural.exe "$app/Contents/Resources/"
cp THIRD_PARTY_NOTICES.md "$app/Contents/Resources/"
cp Sources/ThirdParty/SignalsmithDSP/LICENSE.txt "$app/Contents/Resources/SignalsmithDSP-LICENSE.txt"
python3 - "$app/Contents/Info.plist" <<'PY'
import plistlib,sys
from pathlib import Path
p=Path(sys.argv[1]); value=plistlib.loads(p.read_bytes())
value.pop('CloudIIIResearchRoot',None)
value['CloudIIIStandalone']=True
value['CFBundleVersion']='12'
value['CFBundleShortVersionString']='0.2.0'
p.write_bytes(plistlib.dumps(value))
PY
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
ditto -c -k --keepParent "$app" "$release/CloudIIIAudioLab-0.2.0-beta.11-arm64.zip"
zip -q "$release/CloudIIIAudioLab-0.2.0-beta.11-arm64.zip" LICENSE
(cd "$release" && shasum -a 256 CloudIIIAudioLab-0.2.0-beta.11-arm64.zip > SHA256SUMS.txt)
printf '%s\n' "Packaged $release/CloudIIIAudioLab-0.2.0-beta.11-arm64.zip"
