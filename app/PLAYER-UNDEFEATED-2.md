# Player Ultimate Undefeated 2

## Single player interface
- The portrait Info page uses the glass music deck as its only play/pause, skip and progress UI.
- Tap the video/artwork to reveal video-specific controls: fullscreen, PiP, quality/tracks, close. These hide automatically, including when paused.
- Fullscreen, landscape and other detail pages retain original controls, so playback remains accessible when the deck is absent.
- Custom video gestures remain available in full video mode; portrait music mode uses a single tap for its utility overlay instead.

## Faster startup
- New iOS default playback buffer: one second rather than three. Existing explicit preferences are honored. Settings > Advanced > MPV Player > Playback buffer can be changed to 1 second or increased for unstable networks.
- One-second setting caps the extra MPV startup buffer wait at two seconds; regular streaming cache remains enabled.
- iOS playback no longer waits for the sheet transition, optional SponsorBlock response or fixed 250 ms thumbnail animation delay. SponsorBlock segments are still loaded and chapters refreshed; initial segments may arrive after playback starts.
- Optional dislike metadata no longer delays queue continuation/preload; stale metadata updates are guarded.
- Added startup duration and stream-lookup duration logs. These can identify app startup vs remote server latency.
- Server, credentials, playback engine, bundle identity, existing data and downloads configuration were not changed.

## Validation and limitations
- iOS Swift frontend syntax parse and ZIP integrity verified. No Xcode or iPhone runtime testing available here.
- Playback still depends on server response, source resolution, and network speed. A shorter initial buffer can increase early stutter on slow networks; raise it to two or three seconds if needed.
