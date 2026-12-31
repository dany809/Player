# How iOS decides which app the song on the lock screen belongs to
root=$(xcrun simctl list runtimes -j | python3 -c "import json,sys; r=[x for x in json.load(sys.stdin)['runtimes'] if x['platform']=='iOS']; print(r[-1]['runtimeRoot'])"); say "$root"
sup="$root/System/Library/PrivateFrameworks/MediaRemote.framework"; ls "$sup" "$sup/Support" 2>/dev/null
d=$(find "$root" -name mediaremoted -type f 2>/dev/null | head -1); say "daemon $d"
strings -a "$d" | grep -iE "application-identifier|signing|bundleIdentifier|parentApp|com\.apple\.mediaremote\.|entitle" | sort -u | head -150 > "$out/daemon-strings.txt"
f="$sup/MediaRemote"; ls -la "$f"; strings -a "$f" 2>/dev/null | grep -iE "application-identifier|SigningIdentifier|parentApp|BundleIDForAudit|entitle" | sort -u | head -100 > "$out/framework-strings.txt"
nm -gU "$f" 2>/dev/null | grep -iE "Parent|LocalOrigin|CanBeNowPlaying|NowPlayingClient|SigningId|BundleId" | head -80 > "$out/framework-symbols.txt"
m=$(find "$root/System/Library" -name MediaServices -type f | head -1); say "$m"; strings -a "$m" | grep -iE "application-identifier|Signing|AuditToken|BundleID" | sort -u | head -60 > "$out/services-strings.txt"
nm -u "$d" | grep -iE "SecTask|MSV.*Bundle|AuditToken|csops|CPCopy|LSBundle|LaunchServices" | head -40 > "$out/daemon-imports.txt"
nm -u "$m" | grep -iE "SecTask|csops|CPCopy|LS" | head -40 > "$out/services-imports.txt"
wc -l "$out"/*.txt
