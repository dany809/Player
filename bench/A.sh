# What the sound library does with the audio session when it closes its output
source_of plain && packages plain
cd "$base/plain/app/build/SourcePackages" || say "no packages"
find . -maxdepth 7 -iname "*libmpv*" | head -20
lib=$(find . -path "*ios-arm64*" -not -path "*simulator*" -type f -name "Libmpv" | head -1); say "library: $lib"; file "$lib"
rm -rf "$base/objects"; mkdir -p "$base/objects"; full="$PWD/$lib"; cd "$base/objects"
ar -t "$full" > members.txt 2>/dev/null; wc -l members.txt; grep -i "avfoundation\|audiounit\|coreaudio" members.txt
for m in $(grep -i "ao_avfoundation\|ao_audiounit\|avfoundation" members.txt | sort -u); do ar -x "$full" "$m" 2>/dev/null; otool -tV "$m" > "$out/$(basename "$m").asm.txt" 2>&1; echo "== $m"; strings -a "$m" | grep -i "setActive\|setCategory\|notif\|session\|flush\|rate" | sort -u; done
strings -a "$full" | grep -E "^mpv v?[0-9]|v0\.[0-9]+\.[0-9]+" | sort -u | head
xcrun simctl list runtimes; xcodebuild -version
