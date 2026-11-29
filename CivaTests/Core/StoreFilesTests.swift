//
//  StoreFilesTests.swift
//  CivaTests
//
//  Created by Muhammad Darrel Prawira on 29/11/26.
//

import Foundation
import SQLite3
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

    /// Rows in the application table of one store file read on its own; 0 when the table isn't in the file.
    private func applicationRows(in file: URL) -> Int {
        var db: OpaquePointer?
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement); sqlite3_close(db) }
        guard sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
              sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM ZJOBAPPLICATION", -1, &statement, nil) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_ROW
        else { return 0 }
        return Int(sqlite3_column_int(statement, 0))
    }

    @Test func consistentCopyHoldsSavedRecordsWhileTheStoreIsOpen() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (container, url) = try savedStore()
        let copy = folder.appending(path: "Copy/Civa.store")
        try FileManager.default.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)

        // The record lives only in the -wal: a plain copy of the store file alone would lose it.
        let walSize = try FileManager.default.attributesOfItem(atPath: url.path + "-wal")[.size] as? Int ?? 0
        #expect(walSize > 0)
        let naive = folder.appending(path: "Naive.store")
        try FileManager.default.copyItem(at: url, to: naive)
        #expect(applicationRows(in: naive) == 0)

        try StoreFiles.copyConsistently(from: url, to: copy)

        #expect(!FileManager.default.fileExists(atPath: copy.path + "-wal"))
        #expect(applicationRows(in: copy) == 1)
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
