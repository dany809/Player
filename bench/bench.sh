#!/bin/bash
# One Mac that stays on while the app is being worked on. It fetches its orders from the
# branch "probe" and brings the results to the folder bench of the branch "previews".
set -u
export top="$GITHUB_WORKSPACE" base="$RUNNER_TEMP/bench"; mkdir -p "$base"
git config --global user.name "github-actions[bot]"
git config --global user.email "41898282+github-actions[bot]@users.noreply.github.com"
# git would put the token into the keychain, and then xcodebuild waits for somebody to allow it to look there
git config --global credential.helper ""
url="https://x-access-token:$GH_TOKEN@github.com/$GITHUB_REPOSITORY.git"
git clone -q --depth 1 --branch previews "$url" "$base/results"

# The first Mac is A, the second B. A place is taken by pushing a file, which only one can do first.
role=""
for try in 1 2 3 4 5 6 7 8; do
  cd "$base/results"; git fetch -q --depth 1 origin previews; git reset -q --hard FETCH_HEAD
  role=""; for name in $(cat "$top/bench/ROLES" 2>/dev/null || echo A B); do [ -e "bench/taken/$GITHUB_RUN_ID-$name" ] || { role=$name; break; }; done
  [ -n "$role" ] || break
  mkdir -p bench/taken; echo "$1" > "bench/taken/$GITHUB_RUN_ID-$role"
  git add -A; git commit -qm "Mac $role is on"
  git push -q origin HEAD:previews && break
  role=""; sleep $try
done
[ -n "$role" ] || { echo "Two Macs are at it."; exit 0; }
export role; echo "This is Mac $role."

# Brings what there is so far.
bring() {
  for try in 1 2 3 4 5 6; do
    ( cd "$base/results" && git fetch -q --depth 1 origin previews && git reset -q --hard FETCH_HEAD \
      && rm -rf "bench/$role" && mkdir -p "bench/$role" && cp -R "$base/out/." "bench/$role/" && git add -A \
      && git commit -qm "Mac $role, order $id" --allow-empty && git push -q origin HEAD:previews ) && return 0
    sleep $try
  done
}

last=none; quiet=$(date +%s); born=$quiet; worker=""; brought=0; seen=""
while :; do
  now=$(date +%s)
  [ $((now - quiet)) -lt 4200 ] && [ $((now - born)) -lt 19500 ] || { echo "No more orders."; break; }
  # How far it is
  if [ -n "$worker" ]; then
    if kill -0 "$worker" 2>/dev/null; then
      size=$(wc -c < "$base/out/log.txt" 2>/dev/null); quiet=$now
      if [ $((now - brought)) -ge 20 ] && { [ "$size" != "$seen" ] || [ -e "$base/bring" ]; }; then rm -f "$base/bring"; bring; brought=$(date +%s); seen=$size; fi
    else
      wait "$worker"; echo "$(date -u +%H:%M:%S) over: $?"; worker=""; echo "$id" > "$base/out/done.txt"; bring; quiet=$(date +%s)
    fi
  fi
  cd "$top"
  git fetch -q --depth 1 origin probe || { sleep 4; continue; }
  new=$(git show "FETCH_HEAD:bench/$role.id" 2>/dev/null || echo none)
  if [ "$new" = none ] || [ "$new" = "$last" ]; then sleep 4; continue; fi
  if [ "$new" = stop ]; then echo "Told to stop."; [ -z "$worker" ] || kill -TERM -- "-$worker"; break; fi
  # A new order waits for the last one, unless it says that it doesn't
  if [ -n "$worker" ]; then
    case "$new" in *now) echo "The last order is given up."; kill -TERM -- "-$worker"; sleep 2; kill -KILL -- "-$worker" 2>/dev/null; wait "$worker" 2>/dev/null; worker="";; *) sleep 4; continue;; esac
  fi
  last="$new"; id="$new"; sha=$(git rev-parse FETCH_HEAD); export id sha
  rm -rf "$base/fresh" "$base/out"; mkdir -p "$base/fresh" "$base/out"
  git archive "$sha" | tar x -C "$base/fresh"
  echo "$(date -u +%H:%M:%S) order $id of $sha"
  perl -e 'setpgrp(0, 0); exec @ARGV' bash -c 'cd "$base"; . "$base/fresh/bench/tools.sh"; . "$base/fresh/bench/$role.sh"' > "$base/out/log.txt" 2>&1 &
  worker=$!; brought=$now; seen=""
done
