//
//  QueueTests.swift
//  YatteeTests
//
//  What plays after a song: from Favorites, playlists and albums, with Shuffle
//  and without it.
//

import Foundation
import Testing
@testable import Yattee

@MainActor @Suite("Queue", .serialized)
struct QueueTests {
    private let state = PlayerState()
    private let queue = QueueManager(contentService: ContentService(httpClient: HTTPClient()))

    init() {
        queue.setPlayerState(state)
        state.queueMode = .normal
    }

    private func song(_ number: Int, by artist: String? = nil) -> Video {
        Video(
            id: .global("song\(number)"), title: "Song \(number)", description: nil,
            author: Author(id: "artist", name: artist ?? "Artist \(number)"), duration: 200, publishedAt: nil, publishedText: nil, viewCount: nil,
            likeCount: nil, thumbnails: [], isLive: false, isUpcoming: false, scheduledStartTime: nil
        )
    }

    private var waiting: [String] { state.queue.map(\.video.id.videoID) }
    private func ids(_ numbers: some Sequence<Int>) -> [String] { numbers.map { "song\($0)" } }

    /// Starts a list as a tap on a song does.
    private func start(_ songs: [Video], at index: Int, _ source: QueueSource = .library(id: QueueSource.favorites), label: String = "Favorites") {
        queue.playFromList(videos: songs, index: index, queueSource: source, sourceLabel: label)
        state.setCurrentVideo(songs[index], stream: nil)
        state.setPlaybackState(.playing)
        queue.onVideoStarted()
    }

    /// The next song of the queue starts.
    private func next() {
        guard let item = state.advanceQueue() else { return state.setCurrentVideo(nil, stream: nil) }
        if let song = state.currentVideo { state.pushToHistory(QueuedVideo(video: song)) }
        state.setCurrentVideo(item.video, stream: nil)
        queue.onVideoStarted()
    }

    @Test("Without Shuffle a list goes on below the song that was tapped")
    func plain() {
        start((0..<8).map { song($0) }, at: 5)
        #expect(waiting == ids([6, 7]))
        #expect(state.history.map(\.video.id.videoID) == ids(0..<5))
    }

    @Test("Shuffle that is on already plays all of Favorites, also what is above the tapped song")
    func shuffledFromTheStart() {
        state.queueMode = .shuffle
        start((0..<30).map { song($0) }, at: 25)
        #expect(Set(waiting) == Set(ids(0..<30)).subtracting(["song25"]))
        #expect(waiting.count == 29)
        #expect(waiting != ids((26..<30)) + ids(0..<25), "in an order of its own")
    }

    @Test("Shuffle that is turned on later brings in what is above, once each")
    func shuffledLater() {
        start((0..<30).map { song($0) }, at: 20)
        next(); next()
        state.queueMode = .shuffle
        #expect(waiting.count == 29)
        #expect(Set(waiting) == Set(ids(0..<30)).subtracting(["song22"]))
        // Those that were just on come last
        #expect(Set(waiting.suffix(2)) == Set(ids([20, 21])))
        // And nothing waits in the queue and behind it at once
        #expect(Set(state.queue.map(\.id)).isDisjoint(with: state.history.map(\.id)))
        #expect(Set(state.queue.map(\.id)).count == 29)
    }

    @Test("Two favorites take turns")
    func two() {
        state.queueMode = .shuffle
        start([song(1, by: "Same"), song(2, by: "Same")], at: 0)
        for turn in 1...8 { next(); #expect(state.currentVideo?.id.videoID == (turn % 2 == 1 ? "song2" : "song1")) }
        state.queueMode = .normal
    }

    @Test("Favorites begin again when all were on, and no other song ever comes")
    func roundAfterRound() {
        let songs = (0..<6).map { song($0) }
        state.queueMode = .shuffle
        start(songs, at: 3)
        var heard = [state.currentVideo!.id.videoID]
        for _ in 0..<29 { next(); heard.append(state.currentVideo?.id.videoID ?? "nothing") }
        #expect(Set(heard) == Set(ids(0..<6)))
        // Each once before any comes again
        #expect(Set(heard.prefix(6)).count == 6)
        for song in ids(0..<6) { #expect(heard.filter { $0 == song }.count >= 4, "\(song) in \(heard)") }
        #expect(zip(heard, heard.dropFirst()).allSatisfy { $0 != $1 }, "none twice in a row: \(heard)")
        #expect(queue.currentQueueSourceLabel == "Favorites")
        #expect(waiting.count >= 1)
        #expect(Set(state.queue.map(\.id)).count == state.queue.count)
    }

    @Test("A favorite that is added meanwhile is one of them, one that is taken away isn't")
    func changedMeanwhile() {
        var library = (0..<5).map { song($0) }
        queue.readLibrary = { $0 == QueueSource.favorites ? library : nil }
        start(library, at: 0)
        library = [song(9)] + library.filter { $0.id.videoID != "song3" }
        state.queueMode = .shuffle
        #expect(Set(waiting) == Set(ids([1, 2, 4, 9])))
    }

    @Test("When Shuffle is turned off, the list goes on after the song that plays")
    func shuffleOff() {
        state.queueMode = .shuffle
        start((0..<10).map { song($0) }, at: 2)
        next(); next()
        let now = Int(state.currentVideo!.id.videoID.dropFirst(4))!
        state.queueMode = .normal
        #expect(waiting == ids((now + 1)..<max(10, now + 1)))
    }

    @Test("Songs that were added by hand stay in front")
    func addedByHand() {
        start((0..<10).map { song($0) }, at: 2)
        queue.playNext(song(77))
        state.queueMode = .shuffle
        #expect(waiting.first == "song77")
        #expect(waiting.count == 10)
        // While it plays, the list still knows where it was
        next()
        #expect(state.currentVideo?.id.videoID == "song77")
        state.queueMode = .normal
        #expect(waiting == ids(3..<10))
    }

    @Test("A song of the list that is put next moves up, stays there with Shuffle, and is on once")
    func movedUp() {
        start((0..<10).map { song($0) }, at: 2)
        queue.playNext(song(7))
        #expect(waiting == ids([7, 3, 4, 5, 6, 8, 9]))
        queue.playNext(song(7))
        #expect(waiting == ids([7, 3, 4, 5, 6, 8, 9]))
        state.queueMode = .shuffle
        #expect(waiting.first == "song7")
        #expect(waiting.count == 9 && Set(waiting).count == 9)
        state.queueMode = .normal
        #expect(waiting == ids([7, 3, 4, 5, 6, 8, 9]))
        next()
        #expect(state.currentVideo?.id.videoID == "song7")
        #expect(waiting == ids([3, 4, 5, 6, 8, 9]))
    }

    @Test("A list that repeats comes back to what was above the tapped song")
    func repeats() {
        state.queueMode = .repeatAll
        start((0..<5).map { song($0) }, at: 3)
        #expect(waiting == ids([4]))
        next()
        #expect(waiting == ids(0..<4))
        for _ in 0..<4 { next() }
        #expect(state.currentVideo?.id.videoID == "song3")
        #expect(waiting == ids([4, 0, 1, 2]))
        state.queueMode = .normal
    }

    @Test("More favorites than the history holds all repeat")
    func repeatsManyMore() {
        state.queueMode = .repeatAll
        start((0..<60).map { song($0) }, at: 59)
        #expect(waiting == ids(0..<59))
        state.queueMode = .normal
    }

    @Test("From Shuffle to Repeat, the whole list repeats")
    func shuffleToRepeat() {
        state.queueMode = .shuffle
        start((0..<6).map { song($0) }, at: 4)
        state.queueMode = .repeatAll
        #expect(waiting == ids([5, 0, 1, 2, 3]))
        state.queueMode = .normal
    }

    @Test("An album is shuffled as a whole too")
    func album() {
        start((0..<12).map { song($0, by: "One Band") }, at: 6, .playlist(playlistID: "MPREb1", continuation: nil), label: "An Album")
        state.queueMode = .shuffle
        #expect(Set(waiting) == Set(ids(0..<12)).subtracting(["song6"]))
        #expect(queue.isPlayingAlbum)
    }

    @Test("A part of Favorites, such as what a search found, stays among itself")
    func partOfFavorites() {
        queue.readLibrary = { $0 == QueueSource.favorites ? (0..<20).map { song($0) } : nil }
        state.queueMode = .shuffle
        start([song(3), song(8), song(12)], at: 0, .library(id: ""))
        for _ in 0..<9 { next(); #expect(["song3", "song8", "song12"].contains(state.currentVideo?.id.videoID)) }
    }

    @Test("A kept session still knows that it was Favorites")
    func session() throws {
        let songs = (0..<9).map { song($0) }
        queue.readLibrary = { $0 == QueueSource.favorites ? songs : nil }
        start(songs, at: 7)
        let kept = PlayerSession(video: songs[7], time: 10, queue: state.queue, history: state.history, shelf: queue.shelf)
        let read = try JSONDecoder().decode(PlayerSession.self, from: JSONEncoder().encode(kept))
        #expect(read.shelf.list == nil && read.shelf.library == QueueSource.favorites)
        queue.clearQueue()
        queue.bringBack(read)
        state.setCurrentVideo(songs[7], stream: nil)
        #expect(waiting == ids([8]))
        state.queueMode = .shuffle
        #expect(Set(waiting) == Set(ids(0..<9)).subtracting(["song7"]))
    }

    @Test("A session of the version before keeps its songs, and Favorites are recognized")
    func oldSession() throws {
        let songs = (0..<9).map { song($0) }
        queue.readLibrary = { $0 == QueueSource.favorites ? songs : nil }
        start(songs, at: 7)
        let kept = PlayerSession(video: songs[7], time: 10, queue: state.queue, history: state.history, shelf: queue.shelf)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(kept)) as? [String: Any])
        var shelf = try #require(json["shelf"] as? [String: Any])
        shelf["library"] = nil
        shelf["source"] = ["manual": [String: String]()]
        shelf["order"] = state.queue.map(\.id)
        json["shelf"] = shelf
        let read = try JSONDecoder().decode(PlayerSession.self, from: JSONSerialization.data(withJSONObject: json))
        queue.bringBack(read)
        state.setCurrentVideo(songs[7], stream: nil)
        state.queueMode = .shuffle
        #expect(Set(waiting) == Set(ids(0..<9)).subtracting(["song7"]))

        // Another list of that version has only what was still in its queue, and loses none of it
        shelf["label"] = "An Album"
        json["shelf"] = shelf
        state.queueMode = .normal
        queue.bringBack(try JSONDecoder().decode(PlayerSession.self, from: JSONSerialization.data(withJSONObject: json)))
        state.setCurrentVideo(songs[7], stream: nil)
        // Nothing plays, so that Shuffle doesn't ask for songs that go with it
        state.setPlaybackState(.idle)
        state.queueMode = .shuffle
        #expect(waiting == ids([8]))
        state.queueMode = .normal
        #expect(waiting == ids([8]))
    }

    @Test("Clearing the queue can be undone, list and all")
    func undo() {
        start((0..<10).map { song($0) }, at: 4)
        let songs = state.queue, shelf = queue.shelf
        queue.clearQueue()
        #expect(waiting.isEmpty)
        queue.readLibrary = { $0 == QueueSource.favorites ? (0..<10).map { song($0) } : nil }
        queue.putBack(songs, shelf)
        #expect(waiting == ids(5..<10))
        state.queueMode = .shuffle
        #expect(waiting.count == 9)
        state.queueMode = .normal
    }

    @Test("A long list is shuffled in no time")
    func manySongs() {
        state.queueMode = .shuffle
        let songs = (0..<4000).map { song($0, by: "Artist \($0 % 300)") }
        let began = Date()
        start(songs, at: 2000)
        #expect(waiting.count == 3999)
        #expect(Date().timeIntervalSince(began) < 2)
        state.queueMode = .normal
    }
}
