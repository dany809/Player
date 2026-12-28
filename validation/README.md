# Player 4.8 validation only

No IPA or GitHub release is created by this branch. Main and 4.7 remain unchanged.

Changes: independent stream availability and expiration, metadata-only preload scheduling, empty-queue skip guard, stale-generation protection, append/insert queue warmup, canonical watch host, first-position-advance timing. The native backend already has reuse logic; do not recreate it to chase speculative gains.

Acceptance: target 99% of at least 100 previously unplayed supported tracks reaching first actual position advance within 3 seconds, with no cache hit or prepared track counted as cold. Test Wi-Fi, cellular, app foreground, lock-screen skip, rapid skips, queue mutations, pause/resume, repeat, audio-only, and explicit quality settings. Track failures separately; timeout is not success. Verify actual audible start independently because position advance is only a proxy. Provider waits, network variability, and unsupported/restricted content are not within Player's control. No universal latency guarantee is possible.
