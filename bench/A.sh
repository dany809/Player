# What the sound library does with the audio session when it closes its output
cd "$base/plain/app/build/SourcePackages"
full="$PWD/artifacts/mpvkit/Libmpv-GPL/Libmpv.xcframework/ios-arm64/Libmpv.framework/Libmpv"
rm -rf "$base/objects"; mkdir -p "$base/objects"; cd "$base/objects"
lipo "$full" -thin arm64 -output thin.a 2>/dev/null || cp "$full" thin.a; file thin.a
ar -t thin.a > members.txt; wc -l members.txt; grep -i "avfoundation\|audiounit\|coreaudio" members.txt
for m in $(grep -i "ao_avfoundation\|ao_audiounit" members.txt | sort -u); do ar -x thin.a "$m"; otool -tV "$m" > "$out/$(basename "$m").asm.txt" 2>&1; echo "== $m"; strings -a "$m" | grep -v "^[^A-Za-z]" | sort -u | head -80; done
