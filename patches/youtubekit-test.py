#!/usr/bin/env python3
"""Experimental on-device playback adapter, separate from the stable workflow."""
from pathlib import Path
root = Path("Player-Yattee")
project = root / "Yattee.xcodeproj/project.pbxproj"
s = project.read_text()
def once(old,new):
    global s
    assert s.count(old)==1, old
    s=s.replace(old,new,1)
once("/* Begin PBXBuildFile section */", """/* Begin PBXBuildFile section */
		A01F00000000000000000003 /* YouTubeKit in Frameworks */ = {isa = PBXBuildFile; productRef = A01F00000000000000000002 /* YouTubeKit */; };""")
once("				37767AB52F05766100D248FC /* NukeUI in Frameworks */,","				37767AB52F05766100D248FC /* NukeUI in Frameworks */,\n				A01F00000000000000000003 /* YouTubeKit in Frameworks */,")
once("				370E71972F9A1A41000E04B2 /* Sparkle */,","				370E71972F9A1A41000E04B2 /* Sparkle */,\n				A01F00000000000000000002 /* YouTubeKit */,")
once('				370E71962F9A1A41000E04B2 /* XCRemoteSwiftPackageReference "Sparkle" */,','				370E71962F9A1A41000E04B2 /* XCRemoteSwiftPackageReference "Sparkle" */,\n				A01F00000000000000000001 /* XCRemoteSwiftPackageReference "YouTubeKit" */,')
once("/* Begin XCRemoteSwiftPackageReference section */", """/* Begin XCRemoteSwiftPackageReference section */
		A01F00000000000000000001 /* XCRemoteSwiftPackageReference "YouTubeKit" */ = {
			isa = XCRemoteSwiftPackageReference;
			repositoryURL = "https://github.com/alexeichhorn/YouTubeKit.git";
			requirement = {
				kind = revision;
				revision = 90a6270e62b6db94340e7bd4b09d1280e6ea8073;
			};
		};""")
once("/* Begin XCSwiftPackageProductDependency section */", """/* Begin XCSwiftPackageProductDependency section */
		A01F00000000000000000002 /* YouTubeKit */ = {
			isa = XCSwiftPackageProductDependency;
			package = A01F00000000000000000001 /* XCRemoteSwiftPackageReference "YouTubeKit" */;
			productName = YouTubeKit;
		};""")
project.write_text(s)

p=root/"Yattee/Services/Player/LocalYouTubeKit.swift"
p.write_text(r'''#if os(iOS)
import Foundation
@preconcurrency import YouTubeKit

// Experimental local-only provider. No remote relay or account credentials.
enum LocalYouTubeKit {
    static func resolve(videoID: String) async throws -> [Stream] {
        let source = YouTube(videoID: videoID, methods: [.local])
        let results = try await source.streams
        try Task.checkCancellation()
        let supported = results.filter {
            ($0.includesAudioTrack || $0.includesVideoTrack) &&
            ["mp4", "m4a", "webm"].contains($0.fileExtension.rawValue)
        }
        guard !supported.isEmpty else { throw APIError.noStreams }
        // Honor the library's declared availability, including preroll waiting.
        if let latest = supported.max(by: { $0.availableAt < $1.availableAt }) {
            try await latest.waitUntilAvailable()
        }
        try Task.checkCancellation()
        return supported.map { item in
            let resolution = item.videoResolution.map {
                StreamResolution(width: $0 * 16 / 9, height: $0)
            }
            return Stream(
                url: item.url,
                resolution: resolution,
                format: item.fileExtension.rawValue,
                videoCodec: videoCodecName(item.videoCodec),
                audioCodec: audioCodecName(item.audioCodec),
                bitrate: item.bitrate ?? item.averageBitrate,
                isAudioOnly: item.includesAudioTrack && !item.includesVideoTrack
            )
        }
    }

    private static func videoCodecName(_ codec: YouTubeKit.VideoCodec?) -> String? {
        guard let codec else { return nil }
        switch codec {
        case .mp4v: return "mp4v"
        case .av1: return "av01"
        case .avc1: return "avc1"
        case .vp9: return "vp9"
        case .unknown(let name): return name
        }
    }

    private static func audioCodecName(_ codec: YouTubeKit.AudioCodec?) -> String? {
        guard let codec else { return nil }
        switch codec {
        case .mp4a: return "mp4a"
        case .opus: return "opus"
        case .ec3: return "ec-3"
        case .ac3: return "ac-3"
        case .unknown(let name): return name
        }
    }

    static func isAccessDenied(_ error: Error) -> Bool {
        if let e = error as? YouTubeKitError {
            switch e {
            case .videoUnavailable, .videoAgeRestricted, .videoPrivate, .membersOnly, .videoRegionBlocked, .recordingUnavailable:
                return true
            default:
                return false
            }
        }
        return false
    }
}
#endif
''')
p=root/"Yattee/Services/Player/PlayerService.swift"
s=p.read_text()
anchor="""        guard let instance = try await findInstance(for: video) else {
            throw APIError.noInstance
        }

        // For extracted videos, use the extract endpoint with the original URL"""
assert s.count(anchor)==1
s=s.replace(anchor,r'''        #if os(iOS)
        // Local extraction only for regular YouTube videos. Existing servers remain
        // available for search, recommendations, other sources and technical fallback.
        if case .global(let provider) = video.id.source,
           provider == ContentSource.youtubeProvider,
           !video.isLive, !video.isUpcoming {
            let generation = playbackGeneration
            let started = Date()
            do {
                let streams = try await LocalYouTubeKit.resolve(videoID: video.id.videoID)
                try Task.checkCancellation()
                guard generation == playbackGeneration else { throw CancellationError() }
                guard selectStreamAndBackend(from: streams).stream != nil else {
                    throw APIError.noStreams
                }
                // Local URLs must not be rewritten by server proxy settings.
                originalStreams = []
                playbackDetailsSource = nil
                LoggingService.shared.logPlayer("YouTubeKit local lookup took \(String(format: "%.2f", Date().timeIntervalSince(started)))s")
                return (video, streams, [], [])
            } catch {
                try Task.checkCancellation()
                guard generation == playbackGeneration else { throw CancellationError() }
                if LocalYouTubeKit.isAccessDenied(error) { throw error }
                LoggingService.shared.logPlayerError("YouTubeKit local lookup failed; trying existing source", error: error)
            }
        }
        #endif

''' + anchor,1)
p.write_text(s)
print("YouTubeKit experimental adapter and Xcode package reference installed.")
