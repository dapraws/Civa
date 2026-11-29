//
//  SafetyCopy.swift
//  Civa
//
//  Created by Muhammad Darrel Prawira on 29/11/26.
//

import CoreData
import Foundation

/// A copy of a workspace's store files, untouched, made just before Civa opens them with a new
/// schema for the first time. Never deleted by Civa.
nonisolated enum SafetyCopy {
    struct Failure: LocalizedError {
        let reason: String
        var errorDescription: String? {
            String(localized: "Civa couldn't make a safety copy of your data before updating it, so it left your data as it was. \(reason)")
        }
    }

    static let defaultFolder = URL.applicationSupportDirectory.appending(path: "Safety Copies")

    /// Shared (not per-workspace) preferences, so this key is deliberately not in `WorkspaceRegistry.workspaceKeys`.
    private static func key(for workspace: Workspace) -> String {
        "SafetyCopy.\(workspace.id.uuidString).\(CivaSchema.versionIdentifier)"
    }

    /// nil: already copied for this schema version, or there was no store yet, or it is already this version
    /// (recorded, so a later launch never copies).
    /// Call before anything opens the store, so a plain file copy is consistent.
    @discardableResult
    static func makeIfNeeded(for workspace: Workspace, store: URL, defaults: UserDefaults = .standard,
                             folder: URL = defaultFolder, now: Date = .now) throws -> URL? {
        let key = key(for: workspace)
        guard defaults.string(forKey: key) == nil else { return nil }
        // A new user: nothing to protect, and a store made later is already this version.
        guard StoreFiles.exists(store) else { defaults.set("", forKey: key); return nil }
        // Already this version (a restored workspace, say): no update to protect it from.
        // Metadata that can't be read falls through to a copy.
        guard !isCurrentVersion(store) else { defaults.set("", forKey: key); return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm"
        let name = workspace.displayName.replacing(/[\/:]/, with: "-")
        let copy = folder.appending(path: "\(name) \(formatter.string(from: now))")
        do {
            try FileManager.default.createDirectory(at: copy, withIntermediateDirectories: true)
            try StoreFiles.copyAsIs(from: store, intoFolder: copy)
        } catch {
            throw Failure(reason: error.localizedDescription)
        }
        defaults.set(copy.path, forKey: key)
        return copy
    }

    private static func isCurrentVersion(_ store: URL) -> Bool {
        let metadata = try? NSPersistentStoreCoordinator.metadataForPersistentStore(type: .sqlite, at: store)
        let versions = metadata?["NSStoreModelVersionIdentifiers"] as? [String] ?? []
        return versions.contains("\(CivaSchema.versionIdentifier)")
    }

    /// The saved copy, if its folder is still there.
    static func existingCopy(for workspace: Workspace, defaults: UserDefaults = .standard) -> URL? {
        guard let path = defaults.string(forKey: key(for: workspace)), !path.isEmpty,
              FileManager.default.fileExists(atPath: path) else { return nil }
        return URL(filePath: path)
    }
}
