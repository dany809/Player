#!/bin/bash
# Builds every commit of this branch on its own, and marks each one on GitHub.
# Several Macs share the work: a Mac takes the next commit that nobody has.
# Usage: every-commit.sh FROM PLACE   (PLACE spreads the Macs over the list)
set -uo pipefail
from="$1"; place="${2:-0}"
root="$PWD"; work="${RUNNER_TEMP:-/tmp}/commits"; mkdir -p "$work/app"

mark() { # sha, state, words
  gh api -X POST "repos/$GITHUB_REPOSITORY/statuses/$1" -f state="$2" -f context="Builds" -f description="$3" \
    -f target_url="https://github.com/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID" >/dev/null || echo "could not mark $1"
}
taken() { # whether a commit is known to build, or a Mac of this run has it
  gh api "repos/$GITHUB_REPOSITORY/commits/$1/statuses" \
    --jq '[.[]|select(.context=="Builds")][0]|select(.state=="success" or (.target_url|endswith(env.GITHUB_RUN_ID)))|.state' 2>/dev/null | grep -q .
}
attempt() { # sha
  local tree="$work/tree"; rm -rf "$tree"; mkdir -p "$tree"
  git archive "$1" | tar x -C "$tree" && cd "$tree" || return 1
  local source=app fit=ipa/xcode26.py
  if [ ! -f "$fit" ]; then
    # Older commits hold a zip and patches instead of the source.
    source=Player-Yattee; fit=redesign/xcode26.py
    unzip -q -o Player-Ultimate-Undefeated-2-source.zip && bash redesign/assemble.sh >/dev/null || { echo "The patches don't apply."; cd "$root"; return 1; }
  fi
  [ "${XCODE:-}" = 27 ] || python3 "$fit" >/dev/null || { cd "$root"; return 1; }
  # Only what changed is copied, so only that is compiled again.
  python3 "$root/checks/sync.py" "$source" "$work/app"
  cd "$work/app" || return 1
  if [ ! -d build ]; then
    for try in 1 2 3 4; do
      xcodebuild -resolvePackageDependencies -project Yattee.xcodeproj -scheme Yattee -derivedDataPath build > "$work/packages.log" 2>&1 && break
      tail -3 "$work/packages.log"; sleep $((try * 15))
    done
  fi
  xcodebuild -project Yattee.xcodeproj -scheme Yattee -configuration Debug -destination 'generic/platform=iOS Simulator' \
    -derivedDataPath build ARCHS="$(uname -m)" ONLY_ACTIVE_ARCH=YES COMPILER_INDEX_STORE_ENABLE=NO DEBUG_INFORMATION_FORMAT=dwarf \
    CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO build > "$work/build.log" 2>&1
  local result=$?
  [ $result = 0 ] || { grep -E 'error:|fatal' "$work/build.log" | sed "s#$work/app/##" | sort -u | head -40; tail -3 "$work/build.log"; }
  cd "$root"; return $result
}

# The older commits need YouTubeKit. It is fetched once, so that a lost connection
# doesn't count against a commit.
kit=https://github.com/alexeichhorn/YouTubeKit.git
for try in 1 2 3 4; do
  rm -rf "$work/kit.git"
  git clone -q --mirror "$kit" "$work/kit.git" && git config --global url."$work/kit.git".insteadOf "$kit" && break
  sleep $((try * 15))
done

# A run that is stopped says nothing about the commit it was at.
stopped=""; trap 'stopped=yes' INT TERM

commits=(); while read -r sha; do commits+=("$sha"); done < <(git rev-list --reverse "$from..HEAD")
count=${#commits[@]}; bad=0
echo "$count commits"
for ((n = 0; n < count; n++)); do
  sha="${commits[$(((n + place * count / 4) % count))]}"
  taken "$sha" && continue
  mark "$sha" pending "Building in run $GITHUB_RUN_ID"
  title=$(git log -1 --format=%s "$sha"); start=$(date +%s)
  if attempt "$sha"; then
    mark "$sha" success "Compiles for iPhone"; echo "OK   ${sha::7} $title ($(($(date +%s) - start)) s)"
  elif [ -n "$stopped" ]; then
    mark "$sha" pending "Waiting for a Mac"; exit 1
  else
    mark "$sha" failure "Does not compile"; echo "FAIL ${sha::7} $title ($(($(date +%s) - start)) s)"; bad=1
  fi
done
exit $bad
