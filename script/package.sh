#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
./script/swiftpm test -c release
./script/build_and_run.sh --build

app="dist/TabDeck.app"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")"
arch="$(xcrun lipo -archs "$app/Contents/MacOS/TabDeck" | tr ' ' '-')"
prefix="TabDeck-v$version"
tmp="$(mktemp -d "$PWD/.build/package.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
stage="$tmp/installer/TabDeck"
src="$tmp/source/TabDeck"
mkdir -p "$stage" "$src"
export COPYFILE_DISABLE=1
dmg="$prefix-$arch.dmg"
zipsrc="$prefix-source.zip"

# Assemble the read-only drag-to-install volume without mounting a disk.
ditto --noextattr --norsrc "$app" "$stage/TabDeck.app"
ln -s /Applications "$stage/Applications"
cmp LICENSE "$stage/TabDeck.app/Contents/Resources/LICENSE"
codesign --verify --strict --verbose=2 "$stage/TabDeck.app"
CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache" xcrun swift script/Installer.swift "$tmp"
tiffutil -cathidpicheck "$tmp/installer-1.tiff" "$tmp/installer-2.tiff" -out "$stage/.background.tiff"
dd if=/dev/zero of="$stage/.DS_Store" bs=8196 count=1 2>/dev/null
hdiutil makehybrid -hfs -hfs-volume-name TabDeck -hfs-openfolder "$stage" -o "$tmp/plain.dmg" "$stage"
python3 script/finder.py style "$tmp/plain.dmg" "$stage"
hdiutil convert "$tmp/plain.dmg" -format UDZO -o "$tmp/$dmg"
hdiutil verify "$tmp/$dmg"
hdiutil convert "$tmp/$dmg" -format UDTO -o "$tmp/readback.cdr"
python3 script/finder.py verify "$tmp/readback.cdr" "$stage"

# Include hidden repository configuration, but never the developer's working directory.
for item in Package.swift Sources Tests Resources Artwork script docs .github .gitattributes .gitignore README.md README.en.md LICENSE; do
    ditto --noextattr --norsrc "$item" "$src/$item"
done
find "$src" -type f \( -name '.DS_Store' -o -name '._*' -o -name '*.pyc' \) -delete
ditto -c -k --norsrc --noextattr --keepParent "$src" "$tmp/$zipsrc"
unzip -tq "$tmp/$zipsrc"
ditto -x -k "$tmp/$zipsrc" "$tmp/unpacked"
for file in .gitattributes .gitignore .github/workflows/build.yml LICENSE README.md; do
    cmp "$file" "$tmp/unpacked/TabDeck/$file"
done
for file in package.sh build_and_run.sh swiftpm; do
    test -x "$tmp/unpacked/TabDeck/script/$file"
done
mv "$tmp/$dmg" "$tmp/$zipsrc" dist/
(cd dist && shasum -a 256 "$dmg" > "$dmg.sha256" && shasum -a 256 -c "$dmg.sha256")
