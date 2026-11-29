//
//  CivaBackupTests.swift
//  CivaTests
//
//  Created by Muhammad Darrel Prawira on 29/11/26.
//

import Foundation
import SwiftData
import Testing
@testable import Civa

@MainActor
struct CivaBackupTests {
    private let defaults = UserDefaults(suiteName: "CivaBackupTests-\(UUID())")!
    private let root = URL.temporaryDirectory.appending(path: "BackupWorkspaces-\(UUID())")
    private let original = URL.temporaryDirectory.appending(path: "BackupOriginal-\(UUID())/Civa.store")
    private let out = URL.temporaryDirectory.appending(path: "BackupOut-\(UUID())")

    private func registry() -> WorkspaceRegistry {
        WorkspaceRegistry(defaults: defaults, root: root, originalStoreURL: original, trash: { try FileManager.default.removeItem(at: $0) })
    }

    private func destination() throws -> URL {
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        return out.appending(path: "Test.civabackup")
    }

    private func store(for workspace: Workspace, in registry: WorkspaceRegistry, fill: (ModelContext) -> Void) throws {
        let url = registry.resolvedStoreURL(for: workspace)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let container = try ModelContainer.civa(storeURL: url)
        fill(container.mainContext)
        try container.mainContext.save()
    }

    @Test func roundTripKeepsEveryWorkspace() throws {
        defer { try? FileManager.default.removeItem(at: out) }
        let workspaces = registry()
        let najla = try workspaces.create(name: "Najla")
        _ = try workspaces.create(name: "Rina")
        try store(for: workspaces.current, in: workspaces) { $0.insert(Experience(kind: .professional, organization: "Acme", role: "Intern")) }
        try store(for: najla, in: workspaces) { $0.insert(JobApplication(company: "Beta", position: "Designer")) }
        defaults.set(false, forKey: OviStore.isShownKey)

        let file = try destination()
        try CivaBackup.write(registry: workspaces, to: file)
        let contents = try CivaBackup.read(from: file)
        defer { try? FileManager.default.removeItem(at: contents.folder) }

        #expect(contents.manifest.workspaces.map(\.name) == ["", "Najla", "Rina"])
        #expect(contents.manifest.schemaVersion == "2.0.0")
        let entries = contents.manifest.workspaces
        let container0 = try ModelContainer.civa(storeURL: contents.storeURL(for: entries[0]))
        #expect(try container0.mainContext.fetch(FetchDescriptor<Experience>()).count == 1)
        let container1 = try ModelContainer.civa(storeURL: contents.storeURL(for: entries[1]))
        #expect(try container1.mainContext.fetch(FetchDescriptor<JobApplication>()).count == 1)
        let prefs = try PropertyListSerialization.propertyList(from: entries[0].preferences, format: nil) as? [String: Any]
        #expect(prefs?[OviStore.isShownKey] as? Bool == false)
        // A workspace that never saved anything keeps its entry, with no store.
        #expect(entries[2].hasStore == false)
        #expect(entries[0].hasStore && entries[1].hasStore)
        #expect(!FileManager.default.fileExists(atPath: contents.storeURL(for: entries[2]).path))
    }

    @Test func largeDocumentSurvivesWithItsSupportFolder() throws {
        defer { try? FileManager.default.removeItem(at: out) }
        let bytes = Data((0..<300_000).map { UInt8($0 % 251) })
        let workspaces = registry()
        try store(for: workspaces.current, in: workspaces) { $0.insert(SupportingDocument(name: "Big", fileName: "big.bin", data: bytes)) }
        let file = try destination()
        try CivaBackup.write(registry: workspaces, to: file)
        let contents = try CivaBackup.read(from: file)
        let restored = contents.storeURL(for: contents.manifest.workspaces[0])
        #expect(FileManager.default.fileExists(atPath: StoreFiles.supportFolder(for: restored).path))
        let container = try ModelContainer.civa(storeURL: restored)
        let documents = try container.mainContext.fetch(FetchDescriptor<SupportingDocument>())
        #expect(documents.first?.data == bytes)
        contents.discard()
        #expect(!FileManager.default.fileExists(atPath: contents.folder.path))
    }

    @Test func newerSchemaIsRefused() throws {
        defer { try? FileManager.default.removeItem(at: out) }
        let workspaces = registry()
        let file = try destination()
        try CivaBackup.write(registry: workspaces, to: file)
        let contents = try CivaBackup.read(from: file)
        defer { try? FileManager.default.removeItem(at: contents.folder) }
        var manifest = contents.manifest
        manifest.schemaVersion = "99.0.0"
        try CivaBackup.encoder.encode(manifest).write(to: contents.folder.appending(path: "manifest.json"))
        let newer = out.appending(path: "Newer.civabackup")
        try CivaBackup.zip(contents.folder, to: newer)
        #expect(throws: CivaBackup.Failure.newerVersion) { try CivaBackup.read(from: newer) }
    }

    @Test func newerFormatWithChangedFieldsIsRefusedAsNewer() throws {
        defer { try? FileManager.default.removeItem(at: out) }
        let file = try destination()
        try CivaBackup.write(registry: registry(), to: file)
        let contents = try CivaBackup.read(from: file)
        defer { try? FileManager.default.removeItem(at: contents.folder) }
        let url = contents.folder.appending(path: "manifest.json")
        var json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        json["formatVersion"] = 2
        json["spaces"] = json.removeValue(forKey: "workspaces")
        json["extra"] = "unknown"
        try JSONSerialization.data(withJSONObject: json).write(to: url)
        let newer = out.appending(path: "Newer.civabackup")
        try CivaBackup.zip(contents.folder, to: newer)
        #expect(throws: CivaBackup.Failure.newerVersion) { try CivaBackup.read(from: newer) }
    }

    @Test func notABackupIsUnreadable() throws {
        defer { try? FileManager.default.removeItem(at: out) }
        let file = try destination()
        try Data("hello".utf8).write(to: file)
        #expect(throws: CivaBackup.Failure.unreadable) { try CivaBackup.read(from: file) }

        // A real zip whose end-of-directory record claims ZIP64.
        let good = out.appending(path: "Good.civabackup")
        try CivaBackup.write(registry: registry(), to: good)
        var bytes = [UInt8](try Data(contentsOf: good))
        let end = try #require((0...(bytes.count - 22)).reversed().first { bytes[$0] == 0x50 && bytes[$0 + 1] == 0x4B && bytes[$0 + 2] == 5 && bytes[$0 + 3] == 6 })
        bytes[end + 10] = 0xFF
        bytes[end + 11] = 0xFF
        let zip64 = out.appending(path: "Zip64.civabackup")
        try Data(bytes).write(to: zip64)
        #expect(throws: CivaBackup.Failure.unreadable) { try CivaBackup.read(from: zip64) }
    }

    @Test func failedWriteLeavesNoFile() {
        let destination = out.appending(path: "Missing/Test.civabackup")
        #expect(throws: (any Error).self) { try CivaBackup.write(registry: registry(), to: destination) }
        #expect(!FileManager.default.fileExists(atPath: destination.path))
    }

    @Test func defaultFileNameUsesTheDate() {
        let date = DateComponents(calendar: .init(identifier: .gregorian), year: 2026, month: 11, day: 29, hour: 12).date!
        #expect(CivaBackup.defaultFileName(on: date) == "Civa Backup 2026-11-29.civabackup")
    }
}
