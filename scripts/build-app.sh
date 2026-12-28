#!/bin/zsh
# Builds build/Saywright.app and signs it: with the local certificate if there is one, otherwise ad hoc
# (then macOS asks for the permissions again after every build).
set -e
cd "${0:a:h}/.."
identity="Saywright Local Signing"
swift build -c release
app=build/Saywright.app
rm -rf $app
mkdir -p $app/Contents/MacOS $app/Contents/Resources
cp .build/release/Saywright $app/Contents/MacOS/
cp resources/Info.plist $app/Contents/
cp resources/icon/menubar.svg $app/Contents/Resources/
iconset=build/AppIcon.iconset
rm -rf $iconset && mkdir -p $iconset
render() { sips -s format png -z $2 $2 resources/icon/$1.svg --out $iconset/icon_$3.png >/dev/null; }
for size in 16 32 128 256 512; do
  # The small ones have thicker bars.
  render $([[ $size -le 32 ]] && echo icon-small || echo icon) $size ${size}x$size
  render $([[ $size -le 16 ]] && echo icon-small || echo icon) $((size * 2)) ${size}x$size@2x
done
iconutil --convert icns --output $app/Contents/Resources/AppIcon.icns $iconset
if security find-identity -p codesigning | grep -q "\"$identity\""; then
  codesign --force --sign "$identity" --entitlements resources/Saywright.entitlements --options runtime $app
else
  echo "Signing ad hoc: run scripts/make-signing-identity.sh to keep the permissions between builds"
  codesign --force --sign - --entitlements resources/Saywright.entitlements --options runtime $app
fi
echo "Built $app"
