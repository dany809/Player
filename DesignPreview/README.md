# Player design preview

A standalone SwiftUI comparison of Home and Now Playing. The default compact tab order, Home sections and controls follow Player. Nothing in this folder is referenced by the app archive, patches or build workflows.

- **Afterglow** uses the cover palette and a panoramic favorite. Now Playing expands the illustration to the edges.
- **Folio** pairs square sleeves with a typeset track list on warm paper. Now Playing slides the record partly out of its jacket.
- **Signal** uses a tight cover grid, a circular progress dial and a high-contrast waveform.

## Trying the designs

Select A, B or C at the top, then tap a cover or the title in the mini player. The same comparison strip stays available in Now Playing. Tap the down arrow to return. Compare another track with next and previous, drag the position or volume, or toggle play and favorite. Reload to restore the initial sample state.

The six tracks and their vector covers are original fixtures. Interaction is silent. Time and the waveform are illustrative. The other tabs, auxiliary icons and settings show placement only. This preview has no lyrics service, network access, persistence or connection to the app's playback state.

## Running the Swift sources

Use the SwiftUI Cloud preview runner on this directory, or add the Swift files to a separate iOS 18+ SwiftUI app target in Xcode. Use `PlayerStudies` as the only app entry point. Keep it out of the shipping Yattee target.
