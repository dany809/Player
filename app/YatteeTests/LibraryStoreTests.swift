//
//  LibraryStoreTests.swift
//  Player
//
//  The library moves into the app's own folder once, and is never deleted.
//

import Foundation
import SwiftData
import Testing
@testable import Yattee

@Suite("Library store")
@MainActor
struct LibraryStoreTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("library-\(UUID().uuidString)", isDirectory: true)

    private var old: URL { folder.appendingPathComponent("shared/default.store") }
    private var home: URL { folder.appendingPathComponent("own/library.store") }

    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func text(_ url: URL) -> String? { (try? Data(contentsOf: url)).map { String(decoding: $0, as: UTF8.self) } }

    @Test("Comes along from where earlier versions kept it, and stays there too")
    func copies() throws {
        try write("songs", to: old)
        try write("latest", to: URL(fileURLWithPath: old.path + "-wal"))
        #expect(LibraryStore.place(home, before: [folder.appendingPathComponent("nothing.store"), old]) == home)
        #expect(text(home) == "songs")
        #expect(text(URL(fileURLWithPath: home.path + "-wal")) == "latest")
        #expect(text(old) == "songs")
    }

    @Test("Is only brought over once")
    func copiesOnce() throws {
        try write("old", to: old)
        try write("new", to: home)
        #expect(LibraryStore.place(home, before: [old]) == home)
        #expect(text(home) == "new")
    }

    @Test("Starts empty where there was none")
    func startsEmpty() {
        #expect(LibraryStore.place(home, before: [old]) == home)
        #expect(FileManager.default.fileExists(atPath: home.deletingLastPathComponent().path))
        #expect(!FileManager.default.fileExists(atPath: home.path))
    }

    @Test("Is set aside and not deleted")
    func setsAside() throws {
        try write("damaged", to: home)
        try write("latest", to: URL(fileURLWithPath: home.path + "-wal"))
        let place = try LibraryStore.setAside(home, in: folder.appendingPathComponent("aside"))
        #expect(!FileManager.default.fileExists(atPath: home.path))
        #expect(text(place.appendingPathComponent("library.store")) == "damaged")
        #expect(text(place.appendingPathComponent("library.store-wal")) == "latest")
    }

    @Test("Still has its songs after it moved")
    func keepsSongs() throws {
        try FileManager.default.createDirectory(at: old.deletingLastPathComponent(), withIntermediateDirectories: true)
        do {
            let container = try ModelContainer(
                for: DataManager.schema, configurations: [ModelConfiguration(schema: DataManager.schema, url: old, cloudKitDatabase: .none)]
            )
            container.mainContext.insert(SearchHistory(query: "paper moon"))
            try container.mainContext.save()
        }
        let place = LibraryStore.place(home, before: [old])
        let container = try ModelContainer(
            for: DataManager.schema, configurations: [ModelConfiguration(schema: DataManager.schema, url: place, cloudKitDatabase: .none)]
        )
        #expect(try container.mainContext.fetch(FetchDescriptor<SearchHistory>()).map(\.query) == ["paper moon"])
    }

    @Test("A damaged one is told apart from an empty one")
    func damaged() throws {
        try write(String(repeating: "this is not a database ", count: 400), to: home)
        #expect(throws: (any Error).self) {
            try ModelContainer(
                for: DataManager.schema, configurations: [ModelConfiguration(schema: DataManager.schema, url: home, cloudKitDatabase: .none)]
            )
        }
    }

    // MARK: - Sessions

    @Test("A session comes back with its queue")
    func session() throws {
        let video = Video(
            id: .global("aaaaaaaaaaa"), title: "Paper Moon", description: nil, author: Author(id: "a", name: "Nova Lane"),
            duration: 200, publishedAt: nil, publishedText: nil, viewCount: nil, likeCount: nil, thumbnails: [],
            isLive: false, isUpcoming: false, scheduledStartTime: nil
        )
        let next = QueuedVideo(video: video, queueSource: .manual)
        let session = PlayerSession(
            video: video, time: 41, queue: [next], history: [],
            shelf: .init(source: .manual, label: "Late drives", fillers: [next.id], list: [next], isOwnList: true)
        )
        let file = folder.appendingPathComponent("session.json")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(session).write(to: file)
        let kept = PlayerSessionKeeper(file: file).last
        #expect(kept?.video.id == video.id)
        #expect(kept?.time == 41)
        #expect(kept?.queue.map(\.id) == [next.id])
        #expect(kept?.shelf.label == "Late drives")
        #expect(kept?.shelf.fillers == [next.id])
        #expect(kept?.shelf.list?.map(\.id) == [next.id])
    }
}
