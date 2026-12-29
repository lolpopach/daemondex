#!/bin/sh
# Build a release archive for Apple silicon and Intel in dist/ and write its checksum into Formula/daemondex.rb.
# Publishes nothing. Afterwards: commit, tag, and attach the archive to a GitHub release by hand.
set -e
cd "$(dirname "$0")/.."
version="$(sed -n 's/^let version = "\(.*\)"$/\1/p' Sources/daemondex/main.swift)"
name="daemondex-$version-macos"
rm -rf "dist/$name"
mkdir -p "dist/$name/bin" "dist/$name/share/daemondex"
for arch in arm64 x86_64; do
  swift build -c release --product daemondex --triple "$arch-apple-macosx13.0" --scratch-path ".build/release-$arch" -Xswiftc -file-prefix-map -Xswiftc "$PWD=."
  cp "$(swift build -c release --triple "$arch-apple-macosx13.0" --scratch-path ".build/release-$arch" --show-bin-path)/daemondex" "dist/$arch"
done
lipo -create dist/arm64 dist/x86_64 -output "dist/$name/bin/daemondex"
rm dist/arm64 dist/x86_64
strip -x "dist/$name/bin/daemondex"
codesign --force --sign - "dist/$name/bin/daemondex"
cp -R notes "dist/$name/share/daemondex/notes"
cp LICENSE README.md "dist/$name/"
# Without the owner options the archive would carry the name of the account that built it.
COPYFILE_DISABLE=1 tar --uid 0 --gid 0 --uname root --gname wheel -C dist -czf "dist/$name.tar.gz" "$name"
sum="$(shasum -a 256 "dist/$name.tar.gz" | cut -d' ' -f1)"
sed -i '' -e "s|^  url .*|  url \"https://github.com/lolpopach/daemondex/releases/download/v$version/$name.tar.gz\"|" -e "s|^  sha256 .*|  sha256 \"$sum\"|" Formula/daemondex.rb
if strings -a "dist/$name/bin/daemondex" | grep -q "^/Users/\|$(id -un)"; then echo "the binary contains a path or name from this Mac" >&2; exit 1; fi
"dist/$name/bin/daemondex" --version
echo "dist/$name.tar.gz  $sum"
