//
//  SafetyCopyTests.swift
//  CivaTests
//
//  Created by Muhammad Darrel Prawira on 29/11/26.
//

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

    private func subfolders() -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: copies, includingPropertiesForKeys: nil)) ?? []
    }

    @Test func copiesOnceBeforeTheFirstOpen() throws {
        try savedStore()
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
    }

    @Test func failureNamesTheReason() throws {
        try savedStore()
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
        try savedStore()
        let workspace = Workspace(id: UUID(), name: "A/B: C", isOriginal: true)
        let made = try #require(try SafetyCopy.makeIfNeeded(for: workspace, store: store, defaults: defaults, folder: copies))
        #expect(made.deletingLastPathComponent().standardizedFileURL == copies.standardizedFileURL)
        #expect(!made.lastPathComponent.contains("/") && !made.lastPathComponent.contains(":"))
        #expect(StoreFiles.exists(made.appending(path: "Civa.store")))
    }

    @Test func aMissingCopyFolderIsNotReported() throws {
        try savedStore()
        let workspace = Workspace(id: UUID(), name: "Dara", isOriginal: true)
        let made = try #require(try SafetyCopy.makeIfNeeded(for: workspace, store: store, defaults: defaults, folder: copies))
        try FileManager.default.removeItem(at: made)
        #expect(SafetyCopy.existingCopy(for: workspace, defaults: defaults) == nil)
    }
}
