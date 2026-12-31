compile demo
f="$(app_of demo)/Yattee"; ls -la "$(app_of demo)" | head -40
for b in "$f" "$(app_of demo)/Yattee.debug.dylib"; do [ -f "$b" ] && { echo "== $b"; otool -X -s __TEXT __entitlements "$b" | head -3; segedit "$b" -extract __TEXT __entitlements /dev/stdout 2>/dev/null | head -40; }; done
codesign -d --entitlements - "$(app_of demo)" 2>&1 | head -30
