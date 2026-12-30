//
//  SettingsManager+Hidden.swift
//  Player
//

import Foundation

extension SettingsManager {
    /// Choices whose switches are gone go back to how they come with the app,
    /// or nobody could ever change them again.
    func forgetHiddenChoicesOnce() {
        let done = "player.forgotHiddenChoices"
        guard !localDefaults.bool(forKey: done) else { return }
        localDefaults.set(true, forKey: done)
        let keys: [SettingsKey] = [
            .useSeparateDarkAccentColor, .backgroundPlayback, .preferredAudioLanguage, .preferredSubtitlesLanguage,
            .allowSoftwareDecodedFormats, .returnYouTubeDislikeEnabled, .deArrowEnabled, .deArrowReplaceTitles,
            .deArrowReplaceThumbnails, .deArrowAPIURL, .deArrowThumbnailAPIURL, .listStyle, .showWatchedCheckmark,
            .showAdvancedStreamDetails, .showPlayerAreaDebug, .verboseMPVLogging, .mpvBufferSeconds, .mpvUseEDLStreams,
            .preferPortraitBrowsing, .zoomTransitionsEnabled
        ]
        for key in keys { localDefaults.removeObject(forKey: platformKey(key)) }
        for key in [
            "queueEnabled", "queueAutoPlayNext", "queueAutoPlayCountdown", "customMPVOptions", "customUserAgent",
            "randomizeUserAgentPerRequest", "privacyFrontendSharingEnabled", "saveRecentPlaylists", "searchHistoryLimit",
            "linkActionsRunWithoutConfirmation", "iCloudSyncEnabled"
        ] { localDefaults.removeObject(forKey: key) }
        clearCache()
    }
}
