#!/bin/zsh
# Builds build/Saywright.app and signs it: with the local certificate if there is one, otherwise ad hoc
# (then macOS asks for the permissions again after every build).
set -e
cd "${0:a:h}/.."
identity="Saywright Local Signing"
swift build -c release
app=build/Saywright.app
rm -rf $app
mkdir -p $app/Contents/MacOS
cp .build/release/Saywright $app/Contents/MacOS/
cp resources/Info.plist $app/Contents/
if security find-identity -p codesigning | grep -q "\"$identity\""; then
  codesign --force --sign "$identity" --entitlements resources/Saywright.entitlements --options runtime $app
else
  echo "Signing ad hoc: run scripts/make-signing-identity.sh to keep the permissions between builds"
  codesign --force --sign - --entitlements resources/Saywright.entitlements --options runtime $app
fi
echo "Built $app"
