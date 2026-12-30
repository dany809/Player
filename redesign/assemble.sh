#!/bin/bash
# Applies every 5.0 patch, then the redesign, to the extracted source.
# Run from the repository root after unzipping the source.
set -euo pipefail
for patch in music-player home-and-reliability multi-source youtubekit-test local-discovery \
  local-speed-audit foreground-and-recovery prepared-playback; do
  python3 "patches/$patch.py"
done
rm -rf Player-Yattee/Vendor && mkdir -p Player-Yattee/Vendor
git clone --quiet https://github.com/alexeichhorn/YouTubeKit.git Player-Yattee/Vendor/YouTubeKit
git -C Player-Yattee/Vendor/YouTubeKit checkout --quiet 90a6270e62b6db94340e7bd4b09d1280e6ea8073
for patch in kit-performance kit-runtime-cache remote-track-transition kit-startup-cache; do
  python3 "patches/$patch.py"
done
python3 redesign/kit-session.py
cp validation/PlayerReadiness.swift Player-Yattee/Yattee/Services/Player/PlayerReadiness.swift
for patch in readiness-validation media-activation redesign; do
  python3 "patches/$patch.py"
done
