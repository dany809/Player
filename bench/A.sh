# What the sound library does with the audio session when it closes its output
cd "$base/plain/app/build/SourcePackages" || say "no packages"
for kind in Libmpv-GPL Libmpv; do
full="$PWD/artifacts/mpvkit/$kind/$kind.xcframework/ios-arm64/Libmpv.framework/Libmpv"; [ -f "$full" ] || full="$PWD/artifacts/mpvkit/$kind/Libmpv.xcframework/ios-arm64/Libmpv.framework/Libmpv"
[ -f "$full" ] || { say "no $kind"; continue; }
say "$full"; file "$full"
rm -rf "$base/objects"; mkdir -p "$base/objects"; ( cd "$base/objects"
ar -t "$full" > members.txt 2>/dev/null; wc -l members.txt; grep -i "avfoundation\|audiounit\|coreaudio" members.txt
for m in $(grep -i "ao_avfoundation\|ao_audiounit" members.txt | sort -u); do ar -x "$full" "$m" 2>/dev/null; otool -tV "$m" > "$out/$kind-$(basename "$m").asm.txt" 2>&1; echo "== $m"; strings -a "$m" | grep -i "setActive\|setCategory\|notif\|session\|flush\|rate\|priorit" | sort -u; done )
break
done
cp "$base/plain/app/build/SourcePackages/workspace-state.json" "$out/packages.txt" 2>/dev/null
