//
//  WorkspaceRestoreTests.swift
//  CivaTests
//
//  Created by Muhammad Darrel Prawira on 29/11/26.
//

import Foundation
import SwiftData
import Testing
@testable import Civa

@MainActor
struct WorkspaceRestoreTests {
    private let base = URL.temporaryDirectory.appending(path: "RestoreTests-\(UUID())")
    private let defaults = UserDefaults(suiteName: "WorkspaceRestoreTests-\(UUID())")!
    private let sourceDefaults = UserDefaults(suiteName: "WorkspaceRestoreSource-\(UUID())")!

    private var root: URL { base.appending(path: "target/Workspaces") }

    private func target() -> WorkspaceRegistry {
        WorkspaceRegistry(defaults: defaults, root: root, originalStoreURL: base.appending(path: "target/Original/Civa.store"), trash: { try FileManager.default.removeItem(at: $0) })
    }

    private func fill(_ workspace: Workspace, in registry: WorkspaceRegistry, _ insert: (ModelContext) -> Void) throws {
        let url = registry.resolvedStoreURL(for: workspace)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let container = try ModelContainer.civa(storeURL: url)
        insert(container.mainContext)
        try container.mainContext.save()
    }

    /// A backup of one named workspace holding an application, read back.
    private func backup(named name: String) throws -> CivaBackup.Contents {
        let source = WorkspaceRegistry(defaults: sourceDefaults, root: base.appending(path: "source/Workspaces"), originalStoreURL: base.appending(path: "source/Original/Civa.store"), trash: { try FileManager.default.removeItem(at: $0) })
        let workspace = try source.create(name: name)
        try fill(workspace, in: source) { $0.insert(JobApplication(company: "Beta", position: "Designer")) }
        let file = base.appending(path: "Out/\(UUID()).civabackup")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        source.switchTo(workspace.id)
        sourceDefaults.set(false, forKey: OviStore.isShownKey)
        try CivaBackup.write(registry: source, to: file)
        return try CivaBackup.read(from: file)
    }

    @Test func restoreAddsWorkspacesAndChangesNothingElse() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let workspaces = target()
        try fill(workspaces.current, in: workspaces) { $0.insert(Experience(kind: .professional, organization: "Acme", role: "Intern")) }
        let contents = try backup(named: "Najla")
        defer { contents.discard() }

        let added = try workspaces.restore(contents)

        // The backup holds the source's unnamed original and "Najla".
        #expect(added.count == 2)
        #expect(workspaces.all.count == 3)
        let originalStore = try ModelContainer.civa(storeURL: workspaces.resolvedStoreURL(for: workspaces.all[0]))
        #expect(try originalStore.mainContext.fetch(FetchDescriptor<Experience>()).count == 1)
        let najla = try #require(added.first { $0.name == "Najla" })
        #expect(!najla.isOriginal)
        let store = try ModelContainer.civa(storeURL: workspaces.resolvedStoreURL(for: najla))
        #expect(try store.mainContext.fetch(FetchDescriptor<JobApplication>()).count == 1)
        let saved = defaults.dictionary(forKey: "WorkspacePreferences.\(najla.id.uuidString)")
        #expect(saved?[OviStore.isShownKey] as? Bool == false)
        #expect(!contents.manifest.workspaces.map(\.id).contains(najla.id))
    }

    @Test func takenNamesGetRestored() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let contents = try backup(named: "Najla")
        defer { contents.discard() }
        let workspaces = target()
        let first = try workspaces.restore(contents)
        let second = try workspaces.restore(contents)
        let third = try workspaces.restore(contents)
        #expect(first.map(\.name).contains("Najla"))
        #expect(second.map(\.name).contains("Najla (Restored)"))
        #expect(third.map(\.name).contains("Najla (Restored 2)"))
    }

    @Test func unnamedWorkspaceNextToAnUnnamedStarter() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let contents = try backup(named: "Najla")
        defer { contents.discard() }
        let workspaces = target()
        #expect(workspaces.restoredName("") == "My Workspace (Restored)")
        let added = try workspaces.restore(contents)
        #expect(added.first?.name == "My Workspace (Restored)")
    }

    @Test func failedRestoreLeavesNoTrace() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let contents = try backup(named: "Najla")
        defer { contents.discard() }
        try FileManager.default.removeItem(at: contents.storeURL(for: contents.manifest.workspaces[1]))
        let workspaces = target()
        let before = workspaces.all
        let keys = Set(defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("WorkspacePreferences.") })

        #expect(throws: WorkspaceError.missingBackupData) { try workspaces.restore(contents) }

        #expect(workspaces.all == before)
        let folders = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        #expect(folders.isEmpty)
        let parent = (try? FileManager.default.contentsOfDirectory(atPath: root.deletingLastPathComponent().path)) ?? []
        #expect(!parent.contains { $0.hasPrefix("Restoring-") })
        #expect(Set(defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("WorkspacePreferences.") }) == keys)
    }

    @Test func restoredFolderSurvivesARelaunch() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let contents = try backup(named: "Najla")
        defer { contents.discard() }
        let added = try target().restore(contents)
        let relaunched = target()
        #expect(added.allSatisfy { restored in relaunched.all.contains { $0.id == restored.id } })
    }

    @Test func failedMoveRollsBackWhatWasMoved() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let contents = try backup(named: "Najla")
        defer { contents.discard() }
        let workspaces = target()
        let before = workspaces.all
        let keys = Set(defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("WorkspacePreferences.") })
        let ids = [UUID(), UUID()]
        // Something already sits where the second folder must go, so the first move succeeds and the second fails.
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data().write(to: root.appending(path: ids[1].uuidString))
        var remaining = ids
        #expect(throws: (any Error).self) { try workspaces.restore(contents, makeID: { remaining.removeFirst() }) }

        #expect(workspaces.all == before)
        #expect(!FileManager.default.fileExists(atPath: root.appending(path: ids[0].uuidString).path))
        let parent = (try? FileManager.default.contentsOfDirectory(atPath: root.deletingLastPathComponent().path)) ?? []
        #expect(!parent.contains { $0.hasPrefix("Restoring-") })
        #expect(Set(defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("WorkspacePreferences.") }) == keys)
    }
}
