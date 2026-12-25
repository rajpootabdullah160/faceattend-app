#!/bin/sh
# Gets the face engine (ONNX Runtime 1.32.0, as on Android) from Microsoft's NuGet package.
set -e
cd "$(dirname "$0")"
[ -d Frameworks/onnxruntime.xcframework ] && exit 0
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
curl -fsSL --retry 3 -o "$work/engine.zip" \
  https://api.nuget.org/v3-flatcontainer/microsoft.ml.onnxruntime/1.32.0/microsoft.ml.onnxruntime.1.32.0.nupkg
echo "a9150bc2992cbbb6722070da9910e1ffa989a8bfc67bdd5bb8e745ca755641db  $work/engine.zip" | shasum -a 256 -c -
unzip -q "$work/engine.zip" runtimes/ios/native/onnxruntime.xcframework.zip -d "$work"
mkdir -p Frameworks
unzip -q "$work/runtimes/ios/native/onnxruntime.xcframework.zip" -d Frameworks
