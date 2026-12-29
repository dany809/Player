#!/usr/bin/env python3
"""Install the iOS skin and lyrics after the Player 5.0 patches.

Keep all service objects, queue sources, menu actions, account settings, and
row gesture handlers in the original files. Fail on upstream source drift.
"""
from pathlib import Path
import shutil

root = Path("Player-Yattee/Yattee")
source = Path(__file__).resolve().parents[1] / "afterglow"
for name in ("Afterglow", "LyricsCore", "SongWords"):
    shutil.copyfile(source / f"{name}.swift", root / "Views/Player" / f"{name}.swift")


def edit(file, old, new, count=1):
    path = root / file
    text = path.read_text()
    if text.count(old) != count:
        raise ValueError(f"{file}: expected {count}, got {text.count(old)} for {old[:70]!r}")
    path.write_text(text.replace(old, new))


def between(file, begin, end, body):
    text = (root / file).read_text()
    start = text.index(begin)
    stop = text.index(end, start + len(begin))
    edit(file, text[start:stop], body)


# Home. Keep the user's chosen grid/list layout and every tap/long press.
edit("YatteeApp.swift", "            ContentView()\n                .appEnvironment(appEnvironment)",
     """            ContentView()
                #if os(iOS)
                .modifier(AfterglowTheme(player: appEnvironment.playerService))
                #endif
                .appEnvironment(appEnvironment)""")
home = "Views/Home/HomeView.swift"
edit(home, """        backgroundStyle.color
            .ignoresSafeArea()
            .overlay(
                ScrollView {
                    LazyVStack(spacing: 0) {
                        Spacer().frame(height: 12)""", """        Group {
            #if os(iOS)
            AfterglowPaper()
            #else
            backgroundStyle.color.ignoresSafeArea()
            #endif
        }
            .allowsHitTesting(true)
            .overlay(
                ScrollView {
                    LazyVStack(spacing: 0) {
                        Spacer().frame(height: 4)""")
# Avoid changing the underlying data-loading or recommendation task.
between(home, "    private func homeMessage(", "    private func isMusicCandidate", '''    private func homeMessage(_ message: String) -> some View {
        AfterglowHint(message: message, symbol: message.hasPrefix("Heart") ? "heart" :
                        message.hasPrefix("Your") ? "clock.arrow.circlepath" : "waveform")
    }

''')
edit(home, """                            loadMoreVideos: loadMoreRecentBookmarksCallback
                        )
                    }""", r"""                            loadMoreVideos: loadMoreRecentBookmarksCallback
                        )
                        #if os(iOS)
                        .environment(\.afterglowFeature, index == 0)
                        #endif
                    }""")
edit(home, '''                    Text(title)
                        .font(.system(.title3, design: .rounded, weight: .heavy))
                    Image(systemName: "chevron.right")
                        .font(.caption)
                }
                .foregroundStyle(accentColor)''', '''                    Text(title)
                        .font(.title2.weight(.bold)).tracking(-0.55)
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.bold()).foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())''')
edit(home, '''            Text("You May Like")
                .font(.system(.title3, design: .rounded, weight: .heavy))''', '''            Text("You May Like")
                .font(.title2.weight(.bold)).tracking(-0.55)''')
edit(home, '.padding(.horizontal, listStyle == .inset ? 32 : 16)\n        .padding(.top, 16)',
     '.padding(.horizontal, 20)\n        .padding(.top, 18)')
edit(home, 'ProgressView().frame(maxWidth: .infinity).padding(20)',
     'LoadingView(message: "Finding songs").frame(maxWidth: .infinity).padding(20)')

# Shared list, grid and state surfaces used by Home, Search, History, library
# detail screens, channels, playlists, downloads and the related queue.
row = "Views/Components/VideoRowView.swift"
edit(row, "    var body: some View {\n        HStack(alignment: .center, spacing: 12) {", r"""    #if os(iOS)
    @Environment(\.afterglowFeature) private var featured
    #else
    private var featured: Bool { false }
    #endif

    var body: some View {
        Group {
            if featured {
                VStack(alignment: .leading, spacing: 12) {
                    thumbnailView
                        .zoomTransitionSource(id: video.id)
                    infoView
                }
                .padding(.vertical, 6)
            } else {
                regularRow
            }
        }
        .contentShape(Rectangle())
        .accessibilityIdentifier("video.row.\(video.id.videoID)")
        .accessibilityLabel(accessibilityLabelText)
    }

    private var regularRow: some View {
        HStack(alignment: .center, spacing: 13) {""")
edit(row, r'''            infoView
        }
        .contentShape(Rectangle())
        .accessibilityIdentifier("video.row.\(video.id.videoID)")
        .accessibilityLabel(accessibilityLabelText)''', '''            infoView
        }''')
edit(row, '        1\n        #else\n        16.0 / 9.0', '        featured ? 1.58 : 1\n        #else\n        16.0 / 9.0')
edit(row, '.frame(width: style.thumbnailHeight, height: style.thumbnailHeight)',
     '.frame(width: featured ? nil : style.thumbnailHeight, height: featured ? nil : style.thumbnailHeight)')
edit(row, 'cornerRadius: style == .compact ? 9 : style == .regular ? 12 : 16,',
     'cornerRadius: featured ? 18 : style == .compact ? 8 : style == .regular ? 12 : 16,')
edit(row, '.font(titleFont.weight(.semibold))', '.font(featured ? .title2.bold() : titleFont.weight(.semibold))\n                .tracking(featured ? -0.55 : -0.15)')
edit(row, '        .subheadline\n    }\n    private var authorFont', '        style == .compact ? .subheadline : .body\n    }\n    private var authorFont')
edit(row, 'style == .compact ? .caption2 : .caption\n    }\n    private var metadataFont',
     'style == .compact ? .caption : .subheadline\n    }\n    private var metadataFont')
edit("Views/Components/VideoListRow.swift", "private let verticalPadding: CGFloat = 12", "private let verticalPadding: CGFloat = 9")
edit("Views/Components/VideoListRow.swift", "let width = contentWidth ?? rowStyle.thumbnailWidth", """#if os(iOS)
        let width = contentWidth ?? rowStyle.thumbnailHeight
        #else
        let width = contentWidth ?? rowStyle.thumbnailWidth
        #endif""")
edit("Views/Components/VideoListRow.swift", ".fill(Color(uiColor: .separator))", ".fill(Color.primary.opacity(0.09))")
edit("Views/Components/VideoListContent.swift", "private let cardCornerRadius: CGFloat = 16", "private let cardCornerRadius: CGFloat = 23")
edit("Views/Components/VideoListContent.swift", ".background(ListBackgroundStyle.card.color)", """.background(ListBackgroundStyle.card.color.opacity(0.78))
                .overlay { RoundedRectangle(cornerRadius: cardCornerRadius).strokeBorder(.primary.opacity(0.055)).allowsHitTesting(false) }""")
edit("Views/Components/VideoCardView.swift", '''        .padding(8)
        .background(Color.playerCard.opacity(0.55), in: RoundedRectangle(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Color.primary.opacity(0.05), lineWidth: 1).allowsHitTesting(false) }''',
     '''        .padding(.bottom, 5)
        .padding(.horizontal, 3)''')
edit("Views/Home/HomeHorizontalCards.swift", "private let spacing: CGFloat = 28", "private let spacing: CGFloat = 12")
edit("Views/Home/HomeHorizontalCards.swift", "private let cardHeight: CGFloat = 210", "private let cardHeight: CGFloat = 218")
edit("Views/Components/VideoThumbnailView.swift", "                    .fill(.quaternary)\n                    .overlay {", """                    .fill(.primary.opacity(0.07))
                    .overlay {""")
states = "Views/Components/LoadStateView.swift"
edit(states, "            ProgressView()\n                .scaleEffect(1.5)", '''            #if os(iOS)
            ProgressView()
                .tint(.playerReadableAccent)
                .controlSize(.regular)
                .frame(width: 54, height: 54)
                .background(Color.playerReadableAccent.opacity(0.09), in: Circle())
            #else
            ProgressView().scaleEffect(1.5)
            #endif'''.replace('.tint(.playerReadableAccent)', '.tint(Color.playerReadableAccent)'))
edit(states, '''            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 50))
                .foregroundStyle(.yellow)''', '''            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 32, weight: .medium))
                .foregroundStyle(.tint)
                .frame(width: 72, height: 72)
                .background(.primary.opacity(0.06), in: Circle())''')
edit(states, "            Text(title)\n                .font(.headline)", "            Text(title)\n                .font(.title2.bold()).multilineTextAlignment(.center)")

# Now Playing. Keep the real media surfaces, seek binding, volume view,
# on-tap handlers, and the configurable mini-player layout.
style = "Views/Components/PlayerVisualStyle.swift"
between(style, "extension Color {", "// Undefeated", """extension Color {
    static let playerCobalt = Color(red: 0.78, green: 0.29, blue: 0.18)
    static let playerAmber = Color(red: 1, green: 0.68, blue: 0.48)
    static let playerInk = Color(red: 0.094, green: 0.063, blue: 0.09)
    static let playerPage = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.074, green: 0.065, blue: 0.08, alpha: 1)
            : UIColor(red: 0.988, green: 0.976, blue: 0.96, alpha: 1)
    })
    static let playerCard = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.146, green: 0.127, blue: 0.15, alpha: 1)
            : UIColor(red: 1, green: 0.997, blue: 0.99, alpha: 1)
    })
    static let playerReadableAccent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 1, green: 0.65, blue: 0.46, alpha: 1)
            : UIColor(red: 0.66, green: 0.21, blue: 0.11, alpha: 1)
    })
}

""")
edit(style, 'struct PlayerMusicDeck: View {', r'''struct PlayerMusicDeck: View {
    @Environment(\.afterglow) private var palette
    @Environment(\.colorScheme) private var scheme
    private var trackTint: Color { scheme == .dark ? palette.highlight : palette.daylight }''')
s = (root / style).read_text()
a = s.index('            VStack(spacing: 2) {\n                let duration')
b = s.index('            HStack(spacing: 12) {', a)
c = s.index('            HStack(spacing: 0) {', b)
meta = s[b:c].replace('.font(.title3.weight(.bold))', '.font(.title.weight(.bold)).tracking(-0.7)').replace('.font(.subheadline)', '.font(.body.weight(.medium))')
seek = s[a:b].replace('Color.playerReadableAccent', 'trackTint')
edit(style, s[a:c], meta + """            .contentShape(Rectangle())
            .modifier(SongWordsSwipe())
""" + seek)
edit(style, '.frame(width: 68, height: 68)\n                    .foregroundStyle(.white)\n                    .background(Color.playerCobalt, in: Circle())',
     '''.frame(width: 70, height: 70)
                    .foregroundStyle(scheme == .dark ? Color.playerInk : Color.white)
                    .background(trackTint, in: Circle())
                    .shadow(color: trackTint.opacity(0.16), radius: 14, y: 5)''')
edit(style, 'if isBusy { ProgressView().tint(.white) }', 'if isBusy { ProgressView().tint(scheme == .dark ? Color.playerInk : Color.white) }')
edit(style, '            .padding(.vertical, 12)\n            HStack(spacing: 8)', '            .padding(.vertical, 3)\n            HStack(spacing: 8)')
edit(style, '            .buttonStyle(.plain)\n        }\n        .padding(.horizontal, 20)',
     '''            .buttonStyle(.plain)
            SongWordsButton()
        }
        .padding(.horizontal, 22)''')
edit(style, 'saved ? Color.pink : Color.secondary', 'saved ? Color.playerReadableAccent : Color.secondary')
edit("Views/Player/ExpandedPlayerSheet.swift", "        playerContentWithOverlays\n            .applyPlayerSheets(",
     """        playerContentWithOverlays
            #if os(iOS)
            .modifier(AfterglowPlayerShell(player: playerService))
            .modifier(AfterglowTheme(player: playerService))
            #endif
            .applyPlayerSheets(""")
edit("Views/Player/PortraitDetailsPanel.swift", "            .background(Color.playerPage)\n            .onAppear { onMusicDeckVisibilityChanged?(true) }",
     """            .background { AfterglowPaper() }
            .onAppear { onMusicDeckVisibilityChanged?(true) }""")
layout = "Views/Player/ExpandedPlayerSheet+Layouts.swift"
edit(layout, '''                                ZStack {
                                    Color.playerInk
                                    thumbnailImage.resizable().aspectRatio(contentMode: .fill)
                                        .blur(radius: 24)
                                        .opacity(0.38)
                                        .clipped()
                                    thumbnailImage.resizable().aspectRatio(contentMode: .fit)
                                        .padding(18)
                                        .clipShape(RoundedRectangle(cornerRadius: 20))
                                        .shadow(color: .black.opacity(0.35), radius: 12, y: 6)
                                }
                                .clipped()''', '''                                AfterglowCover(artwork: thumbnailImage)''', 2)

mini = "Views/Player/MiniPlayerView.swift"
edit(mini, "    private var currentVideo: Video? { playerState?.currentVideo }", r"""    #if os(iOS)
    @Environment(\.afterglow) private var palette
    @Environment(\.colorScheme) private var glowScheme
    private var miniTint: Color { glowScheme == .dark ? palette.highlight : palette.daylight }
    #else
    private var miniTint: Color { .pink }
    #endif
    private var currentVideo: Video? { playerState?.currentVideo }""")
edit(mini, ".frame(width: 64, height: 36)", ".frame(width: playerState?.currentStream?.isAudioOnly == true ? 40 : 64, height: 40)")
edit(mini, 'CGSize(width: 56, height: 32)', 'CGSize(width: playerState?.currentStream?.isAudioOnly == true ? 40 : 56, height: 40)')
edit(mini, '''        .glassBackground(.regular, in: .rect(cornerRadius: 18), fallback: .regularMaterial)
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Color.playerReadableAccent.opacity(0.14), lineWidth: 1).allowsHitTesting(false) }''',
     '''        .background { AfterglowMiniMaterial() }
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(miniTint.opacity(0.22), lineWidth: 0.8).allowsHitTesting(false) }''')
edit(mini, '''        .glassBackground(.regular, in: .capsule, fallback: .regularMaterial)
        .overlay { Capsule().strokeBorder(Color.playerReadableAccent.opacity(0.22), lineWidth: 1).allowsHitTesting(false) }''',
     '''        .background { AfterglowMiniMaterial() }
        .overlay { Capsule().strokeBorder(miniTint.opacity(0.22), lineWidth: 1).allowsHitTesting(false) }''')
edit(mini, '.fill(Color.playerAmber)', '.fill(miniTint)')
edit(mini, 'isCurrentVideoFavorite ? Color.pink : Color.primary', 'isCurrentVideoFavorite ? miniTint : Color.primary')
edit(mini, '''            Image(systemName: playPauseIcon)
                .font(isTabAccessory ? .title3 : .title2)''', '''            Image(systemName: playPauseIcon)
                .font(.system(size: 20, weight: .semibold))''')

# Library pages and secondary surfaces
favorites = "Views/Home/BookmarksListView.swift"
between(favorites, '                Image(systemName: "heart.fill").font(.system(size: 28', '                VStack(alignment: .leading, spacing: 3)', '''                ZStack(alignment: .bottomTrailing) {
                    if let first = filteredBookmarks.first {
                        FallbackLazyImage(urls: first.toVideo().thumbnailURLsByQuality) { state in
                            if let cover = state.image {
                                cover.resizable().scaledToFill()
                            } else { Color.playerCard }
                        }
                        .frame(width: 76, height: 76)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .shadow(color: .black.opacity(0.16), radius: 6, y: 3)
                    }
                    Image(systemName: "heart.fill").font(.subheadline.bold())
                        .foregroundStyle(Color.playerAmber).frame(width: 32, height: 32)
                        .background(Color.playerInk, in: Circle())
                }
''')
edit(favorites, '.background(Color.playerCard.opacity(0.65), in: RoundedRectangle(cornerRadius: 22))',
     '.background(Color.playerCard, in: RoundedRectangle(cornerRadius: 24))\n        .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(.primary.opacity(0.05)).allowsHitTesting(false) }')
edit("Views/Components/PlaylistCardView.swift", "RoundedRectangle(cornerRadius: isCompact ? 6 : 8)", "RoundedRectangle(cornerRadius: isCompact ? 12 : 18)", 2)
edit("Views/Components/PlaylistCardView.swift", 'Image(systemName: "play.square.stack")', 'Image(systemName: "music.note.list")', 2)
edit("Views/Components/PlaylistCardView.swift", '.font(titleFont)\n                    .fontWeight(.medium)', '.font(titleFont)\n                    .fontWeight(.bold).tracking(-0.25)')
edit("Views/Home/PlaylistsListView.swift", 'Label(String(localized: "home.playlists.title"), systemImage: "list.bullet.rectangle")', 'Label(String(localized: "home.playlists.title"), systemImage: "music.note.list").foregroundStyle(.tint)')
edit("Views/Player/QueueItemRow.swift", '''                    cornerRadius: 6,
                    duration: queuedVideo.video.formattedDuration''', '''                    cornerRadius: 11,
                    duration: queuedVideo.video.formattedDuration,
                    artworkAspectRatio: 1''')
edit("Views/Player/QueueItemRow.swift", '.frame(width: 80, height: 45)', '.frame(width: 56, height: 56)')
edit("Views/Player/QueueItemRow.swift", '.fontWeight(.medium)\n                        .lineLimit(2)', '.fontWeight(.semibold)\n                        .lineLimit(2)')
edit("Views/Player/QueueManagementSheet.swift", '''            Image(systemName: "list.bullet")
                .font(.system(size: 48))
                .foregroundStyle(.tertiary)''', '''            Image(systemName: "music.note.list")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(.tint)
                .frame(width: 76, height: 76)
                .background(.primary.opacity(0.06), in: Circle())''')
edit("Views/Downloads/DownloadsView.swift", '.glassBackground(.regular, in: .rect(cornerRadius: 22), fallback: .thinMaterial)',
     '.background(Color.playerCard, in: RoundedRectangle(cornerRadius: 22))')
edit("Views/Downloads/DownloadsView.swift", '.tint(Color.playerCobalt)', '.tint(Color.playerReadableAccent)')
edit("Views/Search/SearchView.swift", '.background(Color.playerPage.ignoresSafeArea())', '.background { AfterglowPaper() }')
edit(style, 'Text("Explore your sound").font(.title2.weight(.bold)).tracking(-0.6)', 'Text("Browse music").font(.title.weight(.bold)).tracking(-0.8)')
edit(style, 'Text("Search anything or choose a mood.")', 'Text("Search for a song or choose a mood.")')
edit(style, 'Image(systemName: "sparkles").font(.title2.weight(.semibold))', 'Image(systemName: "waveform").font(.title2.weight(.semibold))')
edit(style, '.background(Color.playerCard.opacity(0.65), in: RoundedRectangle(cornerRadius: 22))', '.background(Color.playerCard, in: RoundedRectangle(cornerRadius: 22))')
edit(style, '.background(genre.3.opacity(0.16), in: RoundedRectangle(cornerRadius: 16))', '.background(genre.3.opacity(0.09), in: RoundedRectangle(cornerRadius: 16))')
edit(style, 'Image(systemName: genre.1).font(.system(size: 17, weight: .semibold))',
     'Image(systemName: genre.1).font(.system(size: 17, weight: .semibold)).foregroundStyle(genre.3)')
settings = "Views/Settings/SettingsView.swift"
edit(settings, '''                                Text("Player").font(.title2.bold())
                                Text("Ultimate Undefeated").font(.caption.weight(.semibold)).foregroundStyle(Color.playerReadableAccent)
                                Text("Make it yours.").font(.caption).foregroundStyle(.secondary)''',
     '''                                Text("Player").font(.title.bold()).tracking(-0.8)
                                Text("Afterglow").font(.subheadline.weight(.semibold)).foregroundStyle(Color.playerReadableAccent)''')
edit(settings, '''            .navigationTitle(String(localized: "settings.title"))
            .navigationBarTitleDisplayMode(.inline)''', '''            .scrollContentBackground(.hidden)
            .background { AfterglowPaper() }
            .listSectionSpacing(20)
            .navigationTitle(String(localized: "settings.title"))
            .navigationBarTitleDisplayMode(.inline)''')

print("Applied Afterglow and on-demand song lyrics to Player.")
