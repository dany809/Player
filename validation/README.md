# Player 5.0 validation and acceptance

The separate validation branch passed compilation and eight readiness tests. The main workflow now packages an unsigned IPA only after the same checks and the IPA audit. The previous 4.7 release is retained. Physical-device latency is not certified.

Changes: independent stream availability and expiration, metadata-only preload scheduling, empty-queue skip guard, stale-generation protection, append/insert queue warmup, canonical watch host, first-position-advance timing. The native backend already has reuse logic; do not recreate it to chase speculative gains.

Acceptance: target 99% of at least 100 previously unplayed supported tracks reaching first actual position advance within 3 seconds, with no cache hit or prepared track counted as cold. Test Wi-Fi, cellular, app foreground, lock-screen skip, rapid skips, queue mutations, pause/resume, repeat, audio-only, and explicit quality settings. Track failures separately; timeout is not success. Verify actual audible start independently because position advance is only a proxy. Provider waits, network variability, and unsupported/restricted content are not within Player's control. No universal latency guarantee is possible.
