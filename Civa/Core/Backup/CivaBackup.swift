//
//  CivaBackup.swift
//  Civa
//
//  Created by Muhammad Darrel Prawira on 29/11/26.
//

import Foundation
import SwiftData

/// A `.civabackup` file: a zip holding a manifest and, per workspace, its store, support folder
/// and preferences. Written from a consistent copy, so it is safe while Civa is open.
// ponytail: ZipReader reads the whole backup into memory and has no ZIP64, so `write` refuses a backup of 4 GB or more;
// a streaming ZIP64 reader lifts that.
nonisolated enum CivaBackup {
    static let formatVersion = 1
    static let fileExtension = "civabackup"
    static var schemaVersion: Schema.Version { CivaSchema.versionIdentifier }

    struct Manifest: Codable {
        var formatVersion: Int
        var appVersion: String
        var build: String
        var schemaVersion: String
        var created: Date
        var workspaces: [Entry]
    }

    /// The part of a manifest every format version keeps.
    private struct Versions: Decodable {
        var formatVersion: Int
        var schemaVersion: String
    }

    struct Entry: Codable {
        /// The id inside the backup.
        var id: UUID
        var name: String
        /// Binary plist of the workspace's own preferences.
        var preferences: Data
        /// False when the workspace had never saved anything, so there is no store to restore.
        var hasStore: Bool
    }

    struct Contents {
        let manifest: Manifest
        let folder: URL

        func storeURL(for entry: Entry) -> URL {
            folder.appending(path: "workspaces/\(entry.id.uuidString)/Civa.store")
        }

        /// Removes the extracted temp folder.
        func discard() {
            try? FileManager.default.removeItem(at: folder)
        }
    }

    enum Failure: LocalizedError, Equatable {
        case newerVersion, unreadable, tooLarge

        var errorDescription: String? {
            switch self {
            case .newerVersion: String(localized: "This backup is from a newer Civa. Update Civa, then restore again.")
            case .unreadable: String(localized: "This file isn't a Civa backup, or it's damaged.")
            case .tooLarge: String(localized: "This backup is too large to save as one file.")
            }
        }
    }

    /// Inside the archive the support folder is plain `support`, so hidden-file handling can't drop documents.
    private static let archivedSupport = "support"
    private static let manifestName = "manifest.json"

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()

    static func defaultFileName(on date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return "Civa Backup \(formatter.string(from: date)).\(fileExtension)"
    }

    @MainActor
    static func write(registry: WorkspaceRegistry, to destination: URL) throws {
        let manager = FileManager.default
        let stage = manager.temporaryDirectory.appending(path: "CivaBackup-\(UUID().uuidString)")
        // The sandbox grants only the file picked in the save panel, not its folder, so the zip is
        // built in a replacement folder on the same volume and then swapped in.
        let replacement = try manager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: destination, create: true)
        let temp = replacement.appending(path: destination.lastPathComponent)
        defer { try? manager.removeItem(at: stage); try? manager.removeItem(at: replacement) }

        var entries: [Entry] = []
        for workspace in registry.all {
            let folder = stage.appending(path: "workspaces/\(workspace.id.uuidString)")
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            let source = registry.resolvedStoreURL(for: workspace)
            let hasStore = StoreFiles.exists(source)
            if hasStore {
                let copy = folder.appending(path: "Civa.store")
                try StoreFiles.copyConsistently(from: source, to: copy)
                let support = StoreFiles.supportFolder(for: copy)
                if manager.fileExists(atPath: support.path) {
                    try manager.moveItem(at: support, to: folder.appending(path: archivedSupport))
                }
            }
            let preferences = try PropertyListSerialization.data(fromPropertyList: registry.preferences(for: workspace.id), format: .binary, options: 0)
            entries.append(Entry(id: workspace.id, name: workspace.name, preferences: preferences, hasStore: hasStore))
        }
        let info = Bundle.main.infoDictionary
        let manifest = Manifest(
            formatVersion: formatVersion,
            appVersion: info?["CFBundleShortVersionString"] as? String ?? "",
            build: info?["CFBundleVersion"] as? String ?? "",
            schemaVersion: string(schemaVersion),
            created: Date(),
            workspaces: entries
        )
        try encoder.encode(manifest).write(to: stage.appending(path: manifestName))

        try zip(stage, to: temp)
        let size = try temp.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size < Int(UInt32.max) else { throw Failure.tooLarge }
        if manager.fileExists(atPath: destination.path) {
            _ = try manager.replaceItemAt(destination, withItemAt: temp)
        } else {
            try manager.moveItem(at: temp, to: destination)
        }
    }

    /// Zips `folder` (its contents sit under the folder's own name inside the archive) into `destination`.
    static func zip(_ folder: URL, to destination: URL) throws {
        var failure: Error?
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: folder, options: .forUploading, error: &coordinationError) { zipped in
            // The zip is only valid inside this block.
            do { try FileManager.default.copyItem(at: zipped, to: destination) } catch { failure = error }
        }
        if let error = coordinationError ?? failure { throw error }
    }

    static func read(from url: URL) throws -> Contents {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appending(path: "CivaRestore-\(UUID().uuidString)")
        do {
            let contents = try extract(url, into: folder)
            return contents
        } catch {
            try? manager.removeItem(at: folder)
            throw error
        }
    }

    private static func extract(_ url: URL, into folder: URL) throws -> Contents {
        let manager = FileManager.default
        let files: [String: Data]
        do {
            files = try ZipReader.files(in: Data(contentsOf: url), where: { _ in true })
        } catch {
            throw Failure.unreadable
        }
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        for (path, data) in files {
            // The archive nests everything under one top folder; drop it.
            var parts = path.split(separator: "/").map(String.init)
            guard parts.count > 1 else { continue }
            parts.removeFirst()
            guard !parts.contains("..") else { throw Failure.unreadable }
            if parts.count >= 3, parts[0] == "workspaces", let index = parts.firstIndex(of: archivedSupport), index == 2 {
                parts[2] = ".Civa_SUPPORT"
            }
            let target = parts.reduce(folder) { $0.appending(path: $1) }
            try manager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: target)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        // The versions first: a newer Civa may have changed the rest of the manifest.
        guard let data = try? Data(contentsOf: folder.appending(path: manifestName)),
              let versions = try? decoder.decode(Versions.self, from: data),
              let schema = version(versions.schemaVersion)
        else { throw Failure.unreadable }
        guard versions.formatVersion <= formatVersion, schema <= schemaVersion else { throw Failure.newerVersion }
        guard let manifest = try? decoder.decode(Manifest.self, from: data) else { throw Failure.unreadable }
        return Contents(manifest: manifest, folder: folder)
    }

    private static func string(_ version: Schema.Version) -> String {
        "\(version.major).\(version.minor).\(version.patch)"
    }

    private static func version(_ string: String) -> Schema.Version? {
        let parts = string.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Schema.Version(parts[0], parts[1], parts[2])
    }
}
