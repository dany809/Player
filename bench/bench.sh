#!/bin/bash
# One Mac that stays on while the app is being worked on. It fetches its orders from the
# branch "probe" and brings the results to the folder bench of the branch "previews".
set -u
export top="$GITHUB_WORKSPACE" base="$RUNNER_TEMP/bench"; mkdir -p "$base"
git config --global user.name "github-actions[bot]"
git config --global user.email "41898282+github-actions[bot]@users.noreply.github.com"
url="https://x-access-token:$GH_TOKEN@github.com/$GITHUB_REPOSITORY.git"
git clone -q --depth 1 --branch previews "$url" "$base/results"

# The first Mac is A, the second B. A place is taken by pushing a file, which only one can do first.
role=""
for try in 1 2 3 4 5 6 7 8; do
  cd "$base/results"; git fetch -q --depth 1 origin previews; git reset -q --hard FETCH_HEAD
  role=""; for name in A B; do [ -e "bench/taken/$GITHUB_RUN_ID-$name" ] || { role=$name; break; }; done
  [ -n "$role" ] || break
  mkdir -p bench/taken; echo "$1" > "bench/taken/$GITHUB_RUN_ID-$role"
  git add -A; git commit -qm "Mac $role is on"
  git push -q origin HEAD:previews && break
  role=""; sleep $try
done
[ -n "$role" ] || { echo "Two Macs are at it."; exit 0; }
export role; echo "This is Mac $role."

last=none; quiet=$(date +%s); born=$quiet
cd "$top"
while :; do
  now=$(date +%s)
  [ $((now - quiet)) -lt 4200 ] && [ $((now - born)) -lt 19500 ] || { echo "No more orders."; break; }
  git fetch -q --depth 1 origin probe 2>/dev/null || { sleep 4; continue; }
  id=$(git show "FETCH_HEAD:bench/$role.id" 2>/dev/null || echo none)
  if [ "$id" = none ] || [ "$id" = "$last" ]; then sleep 4; continue; fi
  [ "$id" = stop ] && { echo "Told to stop."; break; }
  last="$id"; sha=$(git rev-parse FETCH_HEAD)
  rm -rf "$base/fresh" "$base/out"; mkdir -p "$base/fresh" "$base/out"
  git archive "$sha" | tar x -C "$base/fresh"
  echo "$(date -u +%H:%M:%S) order $id of $sha"
  ( export id sha; cd "$base"; . "$base/fresh/bench/tools.sh"; . "$base/fresh/bench/$role.sh" ) > "$base/out/log.txt" 2>&1
  ( export id sha; cd "$base"; . "$base/fresh/bench/tools.sh"; echo "$id" > "$base/out/done.txt"; bring )
  quiet=$(date +%s); cd "$top"
done
