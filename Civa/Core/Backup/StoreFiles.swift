//
//  StoreFiles.swift
//  Civa
//
//  Created by Muhammad Darrel Prawira on 29/11/26.
//

import Foundation
import SQLite3

/// Copies of a SwiftData store: a consistent one taken while the store is open, and an as-is
/// one of the files exactly as they sit on disk.
nonisolated enum StoreFiles {
    enum Failure: LocalizedError, Equatable {
        case sqlite(code: Int32)

        var errorDescription: String? {
            switch self {
            case .sqlite(let code): String(localized: "Civa couldn't copy your data (database error \(code)).")
            }
        }
    }

    /// SwiftData's folder for large attributes (documents): `Civa.store` -> `.Civa_SUPPORT`.
    static func supportFolder(for store: URL) -> URL {
        store.deletingLastPathComponent().appending(path: ".\(store.deletingPathExtension().lastPathComponent)_SUPPORT")
    }

    static func exists(_ store: URL) -> Bool {
        FileManager.default.fileExists(atPath: store.path)
    }

    /// A single self-contained store file at `destination` (no `-wal`), holding everything saved
    /// so far, plus the support folder beside it. Safe while Civa has the store open.
    static func copyConsistently(from store: URL, to destination: URL) throws {
        try? FileManager.default.removeItem(at: destination)
        var source: OpaquePointer?
        var target: OpaquePointer?
        defer { sqlite3_close(source); sqlite3_close(target) }
        var code = sqlite3_open_v2(store.path, &source, SQLITE_OPEN_READONLY, nil)
        guard code == SQLITE_OK else { throw Failure.sqlite(code: code) }
        code = sqlite3_open_v2(destination.path, &target, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil)
        guard code == SQLITE_OK else { throw Failure.sqlite(code: code) }
        // Civa may be checkpointing the open store at this moment; wait rather than fail with SQLITE_BUSY.
        sqlite3_busy_timeout(source, 5_000)
        sqlite3_busy_timeout(target, 5_000)
        guard let backup = sqlite3_backup_init(target, "main", source, "main") else {
            throw Failure.sqlite(code: sqlite3_errcode(target))
        }
        let step = sqlite3_backup_step(backup, -1)
        code = sqlite3_backup_finish(backup)
        guard step == SQLITE_DONE, code == SQLITE_OK else { throw Failure.sqlite(code: step == SQLITE_DONE ? code : step) }
        // The source is in WAL mode and the copy inherits that; switch it so no -wal is left beside it.
        code = sqlite3_exec(target, "PRAGMA journal_mode=DELETE", nil, nil, nil)
        guard code == SQLITE_OK else { throw Failure.sqlite(code: code) }
        try copyIfPresent(supportFolder(for: store), to: supportFolder(for: destination))
    }

    /// The store, `-wal`, `-shm` and support folder (whichever exist) copied into `folder`, names kept.
    static func copyAsIs(from store: URL, intoFolder folder: URL) throws {
        let base = store.lastPathComponent
        for name in [base, "\(base)-wal", "\(base)-shm"] {
            try copyIfPresent(store.deletingLastPathComponent().appending(path: name), to: folder.appending(path: name))
        }
        let support = supportFolder(for: store)
        try copyIfPresent(support, to: folder.appending(path: support.lastPathComponent))
    }

    private static func copyIfPresent(_ source: URL, to destination: URL) throws {
        let manager = FileManager.default
        guard manager.fileExists(atPath: source.path) else { return }
        try? manager.removeItem(at: destination)
        try manager.copyItem(at: source, to: destination)
    }
}
