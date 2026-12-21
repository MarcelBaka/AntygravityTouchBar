#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

MIN_MACOS="10.15"
OUT="build/obj"
APP_NAME="Antygravity touch bar app"
APP="build/$APP_NAME.app"
ASSET_PREFIX="Antygravity-Touch-Bar"

if [ "${UNIVERSAL:-0}" = "1" ]; then ARCHS="arm64 x86_64"; else ARCHS="${ARCHS:-$(uname -m)}"; fi

build_with_swiftpm() {
  local arch_flags=()
  if [ "$ARCHS" != "$(uname -m)" ]; then
    for a in $ARCHS; do arch_flags+=(--arch "$a"); done
  fi
  swift build -c release --product AntygravityTouchBar "${arch_flags[@]+"${arch_flags[@]}"}" &&
  swift build -c release --product agytb "${arch_flags[@]+"${arch_flags[@]}"}" &&
  BIN=$(swift build -c release --show-bin-path "${arch_flags[@]+"${arch_flags[@]}"}") &&
  cp "$BIN/AntygravityTouchBar" "$OUT/AntygravityTouchBar" &&
  cp "$BIN/agytb" "$OUT/agytb"
}

build_with_swiftc() {
  local sdk; sdk=$(xcrun --sdk macosx --show-sdk-path)
  local slices_app=() slices_cli=()
  for a in $ARCHS; do
    local d="$OUT/$a"; mkdir -p "$d"
    local tgt="$a-apple-macos$MIN_MACOS"
    echo "swiftc: $tgt"
    swiftc -O -sdk "$sdk" -target "$tgt" -parse-as-library -whole-module-optimization \
      -module-name AgyBarCore -emit-module -emit-module-path "$d/AgyBarCore.swiftmodule" \
      -emit-library -static -o "$d/libAgyBarCore.a" Sources/AgyBarCore/*.swift
    swiftc -O -sdk "$sdk" -target "$tgt" -I "$d" -L "$d" -lAgyBarCore \
      -module-name AntygravityTouchBar -o "$d/AntygravityTouchBar" Sources/AntygravityTouchBar/*.swift
    swiftc -O -sdk "$sdk" -target "$tgt" -I "$d" -L "$d" -lAgyBarCore \
      -module-name agytb -o "$d/agytb" Sources/agytb/*.swift
    slices_app+=("$d/AntygravityTouchBar"); slices_cli+=("$d/agytb")
  done
  lipo -create "${slices_app[@]}" -output "$OUT/AntygravityTouchBar"
  lipo -create "${slices_cli[@]}" -output "$OUT/agytb"
}

version_number() { echo "$1" | awk -F. '{ print $1 * 10000 + $2 * 100 + $3 }'; }
expected_minos() { if [ "$1" = "arm64" ]; then echo "11.0"; else echo "$MIN_MACOS"; fi; }

check_minos() {
  local ok=0 bin a want got
  for bin in "$OUT/AntygravityTouchBar" "$OUT/agytb"; do
    for a in $(lipo -archs "$bin"); do
      want=$(expected_minos "$a")
      got=$(vtool -arch "$a" -show-build "$bin" 2>/dev/null | awk '/minos/ { print $2; exit }')
      [ -n "$got" ] || continue
      if [ "$(version_number "$got")" -gt "$(version_number "$want")" ]; then
        echo "$(basename "$bin") ($a) requires macOS $got, expected $want"
        ok=1
      fi
    done
  done
  return $ok
}

rm -rf "$OUT"; mkdir -p "$OUT"
if [ "${USE_SWIFTC:-0}" != "1" ] && build_with_swiftpm && check_minos; then
  echo "Built with SwiftPM"
else
  echo "Building with swiftc"
  rm -rf "$OUT"; mkdir -p "$OUT"
  build_with_swiftc
  check_minos || { echo "error: the build does not run on macOS $MIN_MACOS" >&2; exit 1; }
fi

# Generate AppIcon.icns if missing (iconutil first, pure-Python PNG ICNS fallback for restricted sandboxes)
if [ ! -f Resources/AppIcon.icns ] && [ -f Resources/BrandLogo.png ]; then
  ICONSET="build/AppIcon.iconset"
  rm -rf "$ICONSET"
  if "$OUT/AntygravityTouchBar" --iconset "$ICONSET" Resources/BrandLogo.png; then
    if command -v iconutil >/dev/null 2>&1; then
      iconutil -c icns "$ICONSET" -o Resources/AppIcon.icns 2>/dev/null || true
    fi
    if [ ! -f Resources/AppIcon.icns ] && command -v python3 >/dev/null 2>&1; then
      python3 - "$ICONSET" Resources/AppIcon.icns <<'PY'
import pathlib, struct, sys
iconset, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
# Standard macOS PNG-backed ICNS OSType chunks (supported since macOS 10.7)
entries = [
    ("icp4", "icon_16x16.png"),
    ("icp5", "icon_32x32.png"),
    ("ic11", "icon_16x16@2x.png"),
    ("ic12", "icon_32x32@2x.png"),
    ("ic07", "icon_128x128.png"),
    ("ic13", "icon_128x128@2x.png"),
    ("ic08", "icon_256x256.png"),
    ("ic14", "icon_256x256@2x.png"),
    ("ic09", "icon_512x512.png"),
    ("ic10", "icon_512x512@2x.png"),
]
chunks = []
for ostype, name in entries:
    p = iconset / name
    if p.exists():
        data = p.read_bytes()
        chunks.append(ostype.encode("ascii") + struct.pack(">I", len(data) + 8) + data)
body = b"".join(chunks)
out.write_bytes(b"icns" + struct.pack(">I", len(body) + 8) + body)
PY
    fi
  fi
  rm -rf "$ICONSET"
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Helpers" "$APP/Contents/Resources"
cp "$OUT/AntygravityTouchBar" "$APP/Contents/MacOS/AntygravityTouchBar"
cp "$OUT/agytb" "$APP/Contents/Helpers/agytb"
cp Resources/Info.plist "$APP/Contents/Info.plist"
[ -f Resources/BrandLogo.png ] && cp Resources/BrandLogo.png "$APP/Contents/Resources/"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$APP/Contents/Resources/"
codesign --force --sign - "$APP/Contents/Helpers/agytb"
codesign --force --sign - "$APP"
ARCHS_BUILT=$(lipo -archs "$APP/Contents/MacOS/AntygravityTouchBar")
echo "Built $APP ($ARCHS_BUILT, macOS $MIN_MACOS+)"

case "$ARCHS_BUILT" in
  arm64) FLAVOR="AppleSilicon" ;;
  x86_64) FLAVOR="Intel" ;;
  *) FLAVOR="Universal" ;;
esac

for arg in "$@"; do
  case "$arg" in
    --install)
      pkill -x AntygravityTouchBar || true
      rm -rf "/Applications/$APP_NAME.app"
      cp -R "$APP" /Applications/
      open "/Applications/$APP_NAME.app"
      echo "Installed to /Applications/$APP_NAME.app"
      ;;
    --zip)
      ZIP="build/$ASSET_PREFIX-$FLAVOR.zip"
      rm -f "$ZIP"
      ditto -c -k --keepParent "$APP" "$ZIP"
      echo "Zipped $ZIP"
      ;;
    --dmg)
      DMG="build/$ASSET_PREFIX-$FLAVOR.dmg"
      STAGE="build/dmg"
      rm -rf "$STAGE" "$DMG"
      mkdir -p "$STAGE"
      cp -R "$APP" "$STAGE/"
      ln -s /Applications "$STAGE/Applications"
      hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
      rm -rf "$STAGE"
      echo "Created $DMG"
      ;;
  esac
done
