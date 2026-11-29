//
//  StoreFilesTests.swift
//  CivaTests
//
//  Created by Muhammad Darrel Prawira on 29/11/26.
//

import Foundation
import SwiftData
import Testing
@testable import Civa

@MainActor
struct StoreFilesTests {
    private let folder = URL.temporaryDirectory.appending(path: "StoreFiles-\(UUID())")
    private let bytes = Data((0..<300_000).map { UInt8($0 % 251) })

    private func savedStore() throws -> (ModelContainer, URL) {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "Civa.store")
        let container = try ModelContainer.civa(storeURL: url)
        container.mainContext.insert(JobApplication(company: "Acme", position: "iOS Engineer"))
        container.mainContext.insert(SupportingDocument(name: "Big", fileName: "big.bin", data: bytes))
        try container.mainContext.save()
        return (container, url)
    }

    @Test func consistentCopyHoldsSavedRecordsWhileTheStoreIsOpen() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (container, url) = try savedStore()
        let copy = folder.appending(path: "Copy/Civa.store")
        try FileManager.default.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)

        try StoreFiles.copyConsistently(from: url, to: copy)

        #expect(!FileManager.default.fileExists(atPath: copy.path + "-wal"))
        let second = try ModelContainer.civa(storeURL: copy)
        let applications = try second.mainContext.fetch(FetchDescriptor<JobApplication>())
        #expect(applications.map(\.company) == ["Acme"])
        #expect(try second.mainContext.fetch(FetchDescriptor<SupportingDocument>()).first?.data == bytes)
        withExtendedLifetime(container) {}
    }

    @Test func asIsCopyKeepsEveryStoreFile() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (container, url) = try savedStore()
        let target = folder.appending(path: "AsIs")
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)

        try StoreFiles.copyAsIs(from: url, intoFolder: target)

        #expect(StoreFiles.exists(target.appending(path: "Civa.store")))
        for name in ["Civa.store", "Civa.store-wal", "Civa.store-shm"] {
            let source = folder.appending(path: name)
            let copied = target.appending(path: name)
            #expect(FileManager.default.fileExists(atPath: copied.path) == FileManager.default.fileExists(atPath: source.path))
            if FileManager.default.fileExists(atPath: source.path) {
                #expect(try Data(contentsOf: copied) == Data(contentsOf: source))
            }
        }
        let support = StoreFiles.supportFolder(for: url)
        #expect(support.lastPathComponent == ".Civa_SUPPORT")
        #expect(FileManager.default.fileExists(atPath: target.appending(path: ".Civa_SUPPORT").path) == FileManager.default.fileExists(atPath: support.path))
        withExtendedLifetime(container) {}
    }

    @Test func resolvedStoreURLFallsBackToTheOriginal() {
        let defaults = UserDefaults(suiteName: "StoreFilesTests-\(UUID())")!
        let original = URL.temporaryDirectory.appending(path: "Original-\(UUID())/Civa.store")
        let registry = WorkspaceRegistry(defaults: defaults, root: folder, originalStoreURL: original, trash: { _ in })
        #expect(registry.resolvedStoreURL(for: registry.current) == original)
    }
}
