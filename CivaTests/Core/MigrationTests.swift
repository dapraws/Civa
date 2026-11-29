//
//  MigrationTests.swift
//  CivaTests
//
//  Created by Muhammad Darrel Prawira on 29/11/26.
//

import CoreData
import Foundation
import SwiftData
import Testing
@testable import Civa

/// Release gate: a store written by Civa 1.2.0 (`Fixtures/Store-1.2.0.zip`: the sample profile,
/// plus "Fixture Co" with a 300,000-byte document) opens in this build with nothing lost.
@MainActor
struct MigrationTests {
    private let folder = URL.temporaryDirectory.appending(path: "Migration-\(UUID())")
    private let bytes = Data((0..<300_000).map { UInt8($0 % 251) })

    /// Unzips the fixture and returns its store file.
    private func fixtureStore() throws -> URL {
        let zip = try #require(Bundle(for: FixtureToken.self).url(forResource: "Store-1.2.0", withExtension: "zip"))
        // ditto adds AppleDouble files for extended attributes; they aren't part of the store.
        let files = try ZipReader.files(in: Data(contentsOf: zip)) { path in
            !path.hasPrefix("__MACOSX/") && !path.split(separator: "/").contains { $0.hasPrefix("._") }
        }
        for (path, data) in files {
            let target = folder.appending(path: path)
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: target)
        }
        let store = folder.appending(path: "fixture/Civa.store")
        // Before anything opens it: the fixture must really be a pre-2.0.0 store, or the gate tests no migration.
        let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(type: .sqlite, at: store)
        #expect(metadata["NSStoreModelVersionIdentifiers"] as? [String] == ["1.0.0"])
        return store
    }

    private func count<Model: PersistentModel>(_ type: Model.Type, in context: ModelContext) throws -> Int {
        try context.fetchCount(FetchDescriptor<Model>())
    }

    private func counts(in context: ModelContext) throws -> [String: Int] {
        try Dictionary(uniqueKeysWithValues: CivaSchema.models.map { ("\($0)", try count($0, in: context)) })
    }

    private func skillsByExperience(in context: ModelContext) throws -> [String: [String]] {
        try Dictionary(uniqueKeysWithValues: context.fetch(FetchDescriptor<Experience>()).map {
            ("\($0.organization) / \($0.role)", $0.skills.map(\.name).sorted())
        })
    }

    /// Checks the opened 1.2.0 store against the sample profile built fresh in memory.
    private func expectIntact(_ context: ModelContext) throws {
        let memory = try ModelContainer.civa(inMemory: true)
        let sample = memory.mainContext
        SampleProfile.populate(sample)
        try sample.save()

        var expected = try counts(in: sample)
        expected["JobApplication", default: 0] += 1
        expected["SupportingDocument", default: 0] += 1
        #expect(try counts(in: context) == expected)
        #expect(try skillsByExperience(in: context) == skillsByExperience(in: sample))
        #expect(try skillsByExperience(in: context).values.contains { !$0.isEmpty })

        let fixture = try #require(try context.fetch(FetchDescriptor<JobApplication>(predicate: #Predicate { $0.company == "Fixture Co" })).first)
        #expect(fixture.position == "Fixture Role")
        #expect(fixture.jobDescription == "Kept")
        #expect(fixture.status == .applied)
        #expect(fixture.jobLink == "")
        #expect(fixture.location == "")
        #expect(fixture.documents.map(\.name) == ["Fixture"])
        #expect(fixture.documents.first?.data == bytes)
        #expect(try context.fetch(FetchDescriptor<SupportingDocument>()).allSatisfy { !$0.data.isEmpty })
    }

    @Test func storeFrom120OpensIntact() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try fixtureStore()
        do {
            let container = try ModelContainer.civa(storeURL: store)
            let context = container.mainContext
            try expectIntact(context)
            // The upgraded store really holds the new fields.
            let fixture = try #require(try context.fetch(FetchDescriptor<JobApplication>(predicate: #Predicate { $0.company == "Fixture Co" })).first)
            fixture.jobLink = "https://example.com/jobs/1"
            fixture.location = "Jakarta"
            try context.save()
        }
        let reopened = try ModelContainer.civa(storeURL: store)
        let fixture = try #require(try reopened.mainContext.fetch(FetchDescriptor<JobApplication>(predicate: #Predicate { $0.company == "Fixture Co" })).first)
        #expect(fixture.jobLink == "https://example.com/jobs/1")
        #expect(fixture.location == "Jakarta")
    }

    @Test func backupOfA120StoreRestores() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try fixtureStore()
        let workspaces = WorkspaceRegistry(
            defaults: UserDefaults(suiteName: "MigrationTests-\(UUID())")!,
            root: folder.appending(path: "Workspaces"),
            originalStoreURL: store,
            trash: { try FileManager.default.removeItem(at: $0) }
        )
        let file = folder.appending(path: "Test.civabackup")
        // Backed up while open, as Civa does it.
        try withExtendedLifetime(try ModelContainer.civa(storeURL: store)) {
            try CivaBackup.write(registry: workspaces, to: file)
        }
        let contents = try CivaBackup.read(from: file)
        defer { contents.discard() }

        let restored = try ModelContainer.civa(storeURL: contents.storeURL(for: try #require(contents.manifest.workspaces.first)))
        try expectIntact(restored.mainContext)
    }
}
