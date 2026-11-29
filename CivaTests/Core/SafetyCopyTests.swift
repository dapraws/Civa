//
//  SafetyCopyTests.swift
//  CivaTests
//
//  Created by Muhammad Darrel Prawira on 29/11/26.
//

import CoreData
import Foundation
import SwiftData
import Testing
@testable import Civa

@MainActor
struct SafetyCopyTests {
    private let root = URL.temporaryDirectory.appending(path: "SafetyCopy-\(UUID())")
    private let defaults = UserDefaults(suiteName: "SafetyCopyTests-\(UUID())")!
    private var store: URL { root.appending(path: "Civa.store") }
    private var copies: URL { root.appending(path: "Safety Copies") }

    private func savedStore() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let container = try ModelContainer.civa(storeURL: store)
        container.mainContext.insert(JobApplication(company: "Acme", position: "iOS Engineer"))
        try container.mainContext.save()
    }

    /// A Civa 1.2.0 store, which this build would update.
    private func oldStore() throws -> URL {
        try FixtureStore.extract(into: root)
    }

    private func subfolders() -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: copies, includingPropertiesForKeys: nil)) ?? []
    }

    @Test func copiesOnceBeforeTheFirstOpen() throws {
        let store = try oldStore()
        let workspace = Workspace(id: UUID(), name: "Dara", isOriginal: true)
        let made = try #require(try SafetyCopy.makeIfNeeded(for: workspace, store: store, defaults: defaults, folder: copies))
        #expect(try Data(contentsOf: made.appending(path: "Civa.store")) == Data(contentsOf: store))
        #expect(made.lastPathComponent.hasPrefix("Dara "))
        #expect(SafetyCopy.existingCopy(for: workspace, defaults: defaults) == made)
        #expect(try SafetyCopy.makeIfNeeded(for: workspace, store: store, defaults: defaults, folder: copies) == nil)
        #expect(subfolders().count == 1)
    }

    @Test func noStoreNoCopy() throws {
        let workspace = Workspace(id: UUID(), name: "Dara", isOriginal: true)
        #expect(try SafetyCopy.makeIfNeeded(for: workspace, store: store, defaults: defaults, folder: copies) == nil)
        #expect(subfolders().isEmpty)
        #expect(SafetyCopy.existingCopy(for: workspace, defaults: defaults) == nil)
        // The store appears later (already the new version): still no copy.
        try savedStore()
        #expect(try SafetyCopy.makeIfNeeded(for: workspace, store: store, defaults: defaults, folder: copies) == nil)
        #expect(subfolders().isEmpty)
        #expect(SafetyCopy.existingCopy(for: workspace, defaults: defaults) == nil)
    }

    @Test func failureNamesTheReason() throws {
        let store = try oldStore()
        let blocker = root.appending(path: "blocker")
        try Data().write(to: blocker)
        let workspace = Workspace(id: UUID(), name: "Dara", isOriginal: true)
        #expect(throws: SafetyCopy.Failure.self) {
            try SafetyCopy.makeIfNeeded(for: workspace, store: store, defaults: defaults, folder: blocker)
        }
        #expect(SafetyCopy.existingCopy(for: workspace, defaults: defaults) == nil)
        // The key stayed unset, so the next launch tries again.
        #expect(throws: SafetyCopy.Failure.self) {
            try SafetyCopy.makeIfNeeded(for: workspace, store: store, defaults: defaults, folder: blocker)
        }
    }

    @Test func slashAndColonInANameStayInsideTheFolder() throws {
        let store = try oldStore()
        let workspace = Workspace(id: UUID(), name: "A/B: C", isOriginal: true)
        let made = try #require(try SafetyCopy.makeIfNeeded(for: workspace, store: store, defaults: defaults, folder: copies))
        #expect(made.deletingLastPathComponent().standardizedFileURL == copies.standardizedFileURL)
        #expect(!made.lastPathComponent.contains("/") && !made.lastPathComponent.contains(":"))
        #expect(StoreFiles.exists(made.appending(path: "Civa.store")))
    }

    @Test func aMissingCopyFolderIsNotReported() throws {
        let store = try oldStore()
        let workspace = Workspace(id: UUID(), name: "Dara", isOriginal: true)
        let made = try #require(try SafetyCopy.makeIfNeeded(for: workspace, store: store, defaults: defaults, folder: copies))
        try FileManager.default.removeItem(at: made)
        #expect(SafetyCopy.existingCopy(for: workspace, defaults: defaults) == nil)
    }

    @Test func aStoreAlreadyThisVersionGetsNoCopy() throws {
        try savedStore()
        // SwiftData records the schema version in a new store's metadata, which the skip relies on.
        let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(type: .sqlite, at: store)
        #expect(metadata["NSStoreModelVersionIdentifiers"] as? [String] == ["2.0.0"])
        let workspace = Workspace(id: UUID(), name: "Restored", isOriginal: false)
        #expect(try SafetyCopy.makeIfNeeded(for: workspace, store: store, defaults: defaults, folder: copies) == nil)
        #expect(subfolders().isEmpty)
        #expect(SafetyCopy.existingCopy(for: workspace, defaults: defaults) == nil)
    }

    @Test func copyOfA120StoreStaysUntouchedByTheMigration() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let v1 = try FixtureStore.extract(into: root.appending(path: "fixture-root"))
        let workspace = Workspace(id: UUID(), name: "Dara", isOriginal: true)
        let made = try #require(try SafetyCopy.makeIfNeeded(for: workspace, store: v1, defaults: defaults, folder: copies))

        let originals = try Self.files(under: v1.deletingLastPathComponent())
        let copied = try Self.files(under: made)
        #expect(copied == originals)
        #expect(copied["Civa.store"] != nil)

        do {
            let container = try ModelContainer.civa(storeURL: v1)
            let fixture = try #require(try container.mainContext.fetch(FetchDescriptor<JobApplication>()).first)
            fixture.location = "Jakarta"
            try container.mainContext.save()
        }
        #expect(try Self.files(under: made) == copied)
        #expect(try Data(contentsOf: v1) != copied["Civa.store"])

        #expect(try SafetyCopy.makeIfNeeded(for: workspace, store: v1, defaults: defaults, folder: copies) == nil)
        #expect(subfolders().count == 1)
    }

    /// Bytes of every file under `folder` by relative path.
    private static func files(under folder: URL) throws -> [String: Data] {
        var result: [String: Data] = [:]
        let walker = try #require(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey]))
        for case let url as URL in walker where (try url.resourceValues(forKeys: [.isRegularFileKey])).isRegularFile == true {
            result[String(url.path.dropFirst(folder.path.count + 1))] = try Data(contentsOf: url)
        }
        return result
    }
}
