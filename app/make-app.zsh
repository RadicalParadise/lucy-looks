#!/bin/zsh -f
# make-app: builds Lucy.app in app/build. Needs only Apple's Command Line Tools, not Xcode.
#   zsh -f app/make-app.zsh              for this Mac
#   zsh -f app/make-app.zsh --release    for Apple and Intel Macs, and a disk image to put on GitHub
#   zsh -f app/make-app.zsh --pictures   also builds LucyShots, which draws the windows
# It's signed without an Apple certificate, so macOS warns people who download it.
emulate -R zsh
setopt err_exit no_unset pipe_fail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
HERE=${${(%):-%x}:A:h}
cd "$HERE"
VERSION=0.3.3 WHAT=${1:-}
[[ $WHAT == (|--release|--pictures) ]] || { print -u2 "make-app: I don't know $WHAT"; exit 64 }
[[ $OSTYPE == darwin* ]] || { print -u2 "make-app: This needs a Mac"; exit 1 }

# Swift 6.3 can't build SwiftUI apps against the macOS 27 files, so use the macOS 26 ones when they're there.
OLDER=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk
[[ -z ${SDKROOT:-} && -d $OLDER && $(/usr/bin/xcode-select -p) == /Library/Developer/CommandLineTools ]] && export SDKROOT=$OLDER

/bin/mkdir -p build
WORK=$(/usr/bin/mktemp -d build/new.XXXXXXXX)

# The compiler by itself, without Swift's package tools: a half-finished update of the Command Line Tools breaks those.
compile() {  # KIND-OF-MAC: arm64 or x86_64
  local bin=$WORK/$1 kind=$1; local -a library=(-parse-as-library -emit-library -static -emit-module)
  /bin/mkdir "$bin"
  part() {  # NAME HOW…: compiles Sources/NAME
    local name=$1; shift
    print "Compiling $name for $kind"
    /usr/bin/xcrun swiftc -O -wmo -target "$kind-apple-macos14.0" -I "$bin" -L "$bin" -module-name $name "$@" Sources/$name/*.swift
  }
  part LucyCore -swift-version 6 $library -emit-module-path "$bin/LucyCore.swiftmodule" -o "$bin/libLucyCore.a"
  part LucyUI -swift-version 5 $library -emit-module-path "$bin/LucyUI.swiftmodule" -o "$bin/libLucyUI.a"
  part Lucy -swift-version 5 -lLucyUI -lLucyCore -o "$bin/Lucy"
  if [[ $WHAT == --pictures ]]; then part LucyShots -swift-version 5 -lLucyUI -lLucyCore -o "$WORK/LucyShots"; /bin/mv -f "$WORK/LucyShots" build/LucyShots; fi
}
kinds=($(/usr/bin/uname -m)); [[ $WHAT == --release ]] && kinds=(arm64 x86_64)
for kind in $kinds; do compile $kind; done
APP=$WORK/Lucy.app
/bin/mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$WORK/Lucy.iconset"
/usr/bin/lipo -create ${^kinds/#/$WORK/}/Lucy -output "$APP/Contents/MacOS/Lucy"
/bin/cp art/figure.png art/wordmark.png art/glasses.png "$APP/Contents/Resources/"
# The credit has to travel with the work it's about, and so does the licence.
/bin/cp ../NOTICE ../LICENSE "$APP/Contents/Resources/"

# Her checks travel inside the app as one archive. Set up compares it with the fingerprint in Info.plist
# before it runs anything. The same checks always give the same fingerprint, whoever builds them and when.
/bin/mkdir "$WORK/engine"
/bin/cp -R ../bin ../lib ../checks "$WORK/engine/"
# Only the default settings. Your own, whatever the file is called, must never end up in a download.
/bin/mkdir "$WORK/engine/settings"
/bin/cp ../settings/default.conf "$WORK/engine/settings/"
/usr/bin/find "$WORK/engine" '(' -name .DS_Store -o -name '*.private.conf' ')' -delete
/bin/chmod -R u=rwX,go=rX "$WORK/engine"
/usr/bin/find "$WORK/engine" -exec /usr/bin/env TZ=UTC /usr/bin/touch -h -t 202601010000 {} +
(cd "$WORK/engine" && /usr/bin/find bin lib checks settings | LC_ALL=C /usr/bin/sort >../engine.list \
  && COPYFILE_DISABLE=1 /usr/bin/tar --format ustar --no-recursion --uid 0 --gid 0 --uname root --gname wheel -cf ../engine.tar -T ../engine.list)
/bin/mv "$WORK/engine.tar" "$APP/Contents/Resources/engine.tar"
ENGINE=$(/usr/bin/shasum -a 256 <"$APP/Contents/Resources/engine.tar"); ENGINE=${ENGINE%% *}

# At the smallest sizes the skyline turns to mush, so those use the glasses alone.
for size in 16 32 128 256 512; do
  for scale in 1 2; do
    pixels=$(( size * scale )) from=art/icon.png name=icon_${size}x${size}
    (( pixels <= 32 )) && from=art/icon-small.png
    (( scale == 2 )) && name+=@2x
    /usr/bin/sips -z $pixels $pixels "$from" --out "$WORK/Lucy.iconset/$name.png" >/dev/null
  done
done
/usr/bin/iconutil -c icns "$WORK/Lucy.iconset" -o "$APP/Contents/Resources/Lucy.icns"

cat >"$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>looks.lucy.app</string>
  <key>CFBundleName</key><string>Lucy</string>
  <key>CFBundleExecutable</key><string>Lucy</string>
  <key>CFBundleIconFile</key><string>Lucy</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>LucyEngine</key><string>$ENGINE</string>
</dict></plist>
PLIST
/usr/bin/plutil -lint -s "$APP/Contents/Info.plist"
# The hardened runtime stops other programs from loading code into her.
/usr/bin/codesign --force --options runtime --sign - "$APP"
/usr/bin/codesign --verify --strict "$APP"

if [[ -e build/Lucy.app ]]; then /bin/mv build/Lucy.app "$WORK/old.app"; fi
/bin/mv "$APP" build/Lucy.app
print "Built $HERE/build/Lucy.app"

if [[ $WHAT == --release ]]; then
  # A disk image with the app beside a link to Applications, so installing is one drag.
  IMAGE=Lucy-Looks-$VERSION.dmg
  /bin/mkdir "$WORK/image"
  /usr/bin/ditto build/Lucy.app "$WORK/image/Lucy.app"
  /bin/ln -s /Applications "$WORK/image/Applications"
  /usr/bin/hdiutil create -quiet -volname "Lucy Looks" -srcfolder "$WORK/image" -fs HFS+ -format UDZO "$WORK/$IMAGE"
  /bin/mv -f "$WORK/$IMAGE" "build/$IMAGE"
  (cd build && /usr/bin/shasum -a 256 "$IMAGE" >"$IMAGE.sha256")
  print "Built $HERE/build/$IMAGE"
fi
/bin/rm -rf -- "$WORK"
