#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode="${1:-run}"
# Keep the installed app's privacy records and preferences separate from
# locally launched builds. Only package.sh / --build use the release identity.
app="$PWD/dist/TabDeck Dev.app"
if [[ "$mode" == --build ]]; then app="$PWD/dist/TabDeck.app"; fi
bin="$app/Contents/MacOS/TabDeck"
case "$mode" in
  run|--check-ui|--verify|--build|--build-dev|--debug|--logs|--telemetry) ;;
  *) echo "usage: $0 [run|--build|--verify|--check-ui|--debug|--logs|--telemetry]" >&2; exit 2 ;;
esac
# Only stop the process launched from this checkout.
if [[ "$mode" != --build && "$mode" != --build-dev ]]; then
  while read -r pid; do
    if [[ "$(ps -p "$pid" -o comm=)" == "$bin" ]]; then kill "$pid" || true; fi
  done < <(pgrep -x TabDeck 2>/dev/null || true)
fi
./script/swiftpm build -c release
build="$(./script/swiftpm build -c release --show-bin-path)"
mkdir -p .build/TabDeck.iconset dist
if [[ ! -f .build/TabDeck.icns || script/Icon.swift -nt .build/TabDeck.icns || Artwork/TabDeck-master.png -nt .build/TabDeck.icns ]]; then
  CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache" xcrun swift script/Icon.swift "$PWD/.build/TabDeck.iconset"
fi
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/Info.plist "$app/Contents/Info.plist"
if [[ "$mode" != --build ]]; then
  /usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier org.tabdeck.TabDeck.dev' \
    -c 'Set :CFBundleName TabDeck Dev' -c 'Set :CFBundleDisplayName TabDeck Dev' "$app/Contents/Info.plist"
fi
cp .build/TabDeck.icns Resources/Lake.jpg LICENSE "$app/Contents/Resources/"
for lang in en zh-Hans; do
  mkdir -p "$app/Contents/Resources/$lang.lproj"
  cp "Resources/$lang.lproj/InfoPlist.strings" "$app/Contents/Resources/$lang.lproj/"
done
cp "$build/TabDeck" "$bin.new"
xcrun strip -S -x "$bin.new"
mv "$bin.new" "$bin"
chmod +x "$bin"
/usr/bin/codesign --force --sign - --timestamp=none "$app"
/usr/bin/codesign --verify --strict "$app"
case "$mode" in
  --build|--build-dev) echo "$app" ;;
  --debug) lldb -- "$bin" ;;
  --check-ui)
    work="$PWD/.build/check"
    mkdir -p "$work"
    rm -f "$work/result.txt"
    /usr/bin/open -n "$app" --args --check-ui "$work"
    for i in {1..60}; do [[ -f "$work/result.txt" ]] && break; sleep 0.25; done
    cat "$work/result.txt"
    grep -q "key=true settled=true selected=2 closed=true" "$work/result.txt" ;;
  --verify)
    /usr/bin/open -n "$app"
    sleep 1.4
    ps -ax -o comm= | grep -Fx "$bin" ;;
  --logs|--telemetry)
    /usr/bin/open -n "$app"
    /usr/bin/log stream --info --style compact --predicate 'process == "TabDeck"' ;;
  run) /usr/bin/open -n "$app" ;;
esac
