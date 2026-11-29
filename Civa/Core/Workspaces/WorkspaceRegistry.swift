//
//  WorkspaceRegistry.swift
//  Civa
//
//  Created by Muhammad Darrel Prawira on 14/11/26.
//

import Foundation
import Observation

/// One person's Civa: their own career data, plus their own Ovi, welcome, Getting Started and
/// Claude permissions. Appearance, logo lookup and the Claude Desktop connection are shared.
nonisolated struct Workspace: Codable, Identifiable, Hashable {
    let id: UUID
    /// Empty until named; the first workspace takes the profile's full name.
    var name: String
    /// The workspace that existed before workspaces: it keeps Civa's original store in place,
    /// so nothing is moved or copied.
    var isOriginal: Bool

    var displayName: String {
        name.trimmingCharacters(in: .whitespaces).isEmpty ? String(localized: "My Workspace") : name
    }
}

nonisolated enum WorkspaceError: LocalizedError, Equatable {
    case emptyName, duplicateName, isCurrent, missingBackupData

    var errorDescription: String? {
        switch self {
        case .emptyName: String(localized: "Give the workspace a name.")
        case .duplicateName: String(localized: "Another workspace already has that name.")
        case .isCurrent: String(localized: "Switch to another workspace before deleting this one.")
        case .missingBackupData: String(localized: "A workspace in this backup is missing its data.")
        }
    }
}

/// The workspaces on this Mac and which one is open. The list lives in the shared preferences;
/// each new workspace has a folder with its own store and tips. Switching swaps the preferences
/// that belong to a workspace and needs a restart, which opens the other store.
@Observable
final class WorkspaceRegistry {
    static let shared = WorkspaceRegistry()

    /// Preferences that belong to one workspace. Everything else is shared.
    static let workspaceKeys = [
        OviStore.isShownKey, OviStore.tipStateKey,
        Onboarding.welcomeShownKey, Onboarding.checklistHiddenKey,
        "ClaudeReadCategories", "ClaudeSuggestCategories",
    ]
    private static let listKey = "Workspaces"
    private static let currentKey = "CurrentWorkspace"
    private static let pendingKey = "PendingWorkspace"
    /// A list that couldn't be read, kept rather than overwritten.
    private static let unreadableKey = "WorkspacesUnreadable"
    private static let savedPrefix = "WorkspacePreferences."
    /// Each workspace folder describes itself, so a folder put back from the Trash (or a list
    /// that can't be read) brings the workspace back.
    private static let infoFile = "workspace.json"

    /// Where SwiftData keeps `ModelConfiguration("Civa")`: the original workspace's store.
    static let defaultOriginalStoreURL = URL.applicationSupportDirectory.appending(path: "Civa.store")

    private(set) var all: [Workspace]
    private(set) var currentID: UUID

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let root: URL
    @ObservationIgnored private let originalStoreURL: URL
    @ObservationIgnored private let trash: (URL) throws -> Void

    init(
        defaults: UserDefaults = .standard,
        root: URL = .applicationSupportDirectory.appending(path: "Workspaces"),
        originalStoreURL: URL = WorkspaceRegistry.defaultOriginalStoreURL,
        trash: @escaping (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    ) {
        self.defaults = defaults
        self.root = root
        self.originalStoreURL = originalStoreURL
        self.trash = trash
        let stored = defaults.data(forKey: Self.listKey)
        let decoded = stored.flatMap { try? JSONDecoder().decode([Workspace].self, from: $0) }
        if let stored, decoded == nil { defaults.set(stored, forKey: Self.unreadableKey) }
        var list = decoded ?? []
        // Folders the list doesn't know: put back from the Trash, or the list was unreadable.
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        for folder in folders.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            guard let data = try? Data(contentsOf: folder.appending(path: Self.infoFile)),
                  let workspace = try? JSONDecoder().decode(Workspace.self, from: data),
                  !list.contains(where: { $0.id == workspace.id })
            else { continue }
            list.append(workspace)
        }
        // The original store: on first launch, when the list was unreadable, or when its files
        // came back from the Trash.
        if !list.contains(where: \.isOriginal), decoded == nil || FileManager.default.fileExists(atPath: originalStoreURL.path) {
            list.insert(Workspace(id: UUID(), name: "", isOriginal: true), at: 0)
        }
        all = list
        let saved = defaults.string(forKey: Self.currentKey).flatMap(UUID.init(uuidString:))
        currentID = list.contains { $0.id == saved } ? saved! : list[0].id
        persist()
        // A switch asked for before the restart happens here, before anything reads those keys.
        if let pending = defaults.string(forKey: Self.pendingKey).flatMap(UUID.init(uuidString:)) {
            defaults.removeObject(forKey: Self.pendingKey)
            switchTo(pending)
        }
    }

    var current: Workspace {
        all.first { $0.id == currentID } ?? all[0]
    }

    /// nil: the original store, where SwiftData puts it by default.
    func storeURL(for workspace: Workspace) -> URL? {
        workspace.isOriginal ? nil : folder(workspace.id).appending(path: "Civa.store")
    }

    /// The store file this workspace opens, original or not.
    func resolvedStoreURL(for workspace: Workspace) -> URL {
        storeURL(for: workspace) ?? originalStoreURL
    }

    /// nil: TipKit's default place, which the original workspace already uses.
    func tipsURL(for workspace: Workspace) -> URL? {
        workspace.isOriginal ? nil : folder(workspace.id).appending(path: "Tips")
    }

    @discardableResult
    func create(name: String) throws -> Workspace {
        let name = try validated(name, excluding: nil)
        let workspace = Workspace(id: UUID(), name: name, isOriginal: false)
        try FileManager.default.createDirectory(at: folder(workspace.id), withIntermediateDirectories: true)
        try writeInfo(workspace)
        all.append(workspace)
        persist()
        return workspace
    }

    func rename(_ id: UUID, to name: String) throws {
        let name = try validated(name, excluding: id)
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        all[index].name = name
        try? writeInfo(all[index])
        persist()
    }

    /// Moves the workspace's data to the Trash (recoverable) and forgets it.
    func delete(_ id: UUID) throws {
        guard id != currentID else { throw WorkspaceError.isCurrent }
        guard let workspace = all.first(where: { $0.id == id }) else { return }
        if workspace.isOriginal {
            let folder = originalStoreURL.deletingLastPathComponent()
            let base = originalStoreURL.lastPathComponent
            let stem = originalStoreURL.deletingPathExtension().lastPathComponent
            // The store, its journal files, and SwiftData's folder for large attributes (documents).
            for name in [base, "\(base)-shm", "\(base)-wal", ".\(stem)_SUPPORT"] {
                let url = folder.appending(path: name)
                if FileManager.default.fileExists(atPath: url.path) { try trash(url) }
            }
        } else if FileManager.default.fileExists(atPath: folder(id).path) {
            try trash(folder(id))
        }
        // Its saved preferences stay, for when it's put back from the Trash.
        all.removeAll { $0.id == id }
        persist()
    }

    /// Opens `id` at the next launch; the caller restarts Civa. The preferences swap then, in the
    /// new copy, so whatever the closing copy still writes stays in this workspace.
    func scheduleSwitch(to id: UUID) {
        guard id != currentID, all.contains(where: { $0.id == id }) else { return }
        defaults.set(id.uuidString, forKey: Self.pendingKey)
    }

    /// The restart failed: stay here.
    func cancelScheduledSwitch() {
        defaults.removeObject(forKey: Self.pendingKey)
    }

    /// Saves this workspace's own preferences, loads the other's, and makes it current. Runs at
    /// launch for a scheduled switch.
    func switchTo(_ id: UUID) {
        guard id != currentID, all.contains(where: { $0.id == id }) else { return }
        var saved: [String: Any] = [:]
        for key in Self.workspaceKeys {
            if let value = defaults.object(forKey: key) { saved[key] = value }
        }
        defaults.set(saved, forKey: Self.savedPrefix + currentID.uuidString)
        let target = defaults.dictionary(forKey: Self.savedPrefix + id.uuidString) ?? [:]
        for key in Self.workspaceKeys {
            defaults.set(target[key], forKey: key)
        }
        currentID = id
        persist()
    }

    /// This workspace's own preferences: live values for the open one, the saved copy for the rest.
    func preferences(for id: UUID) -> [String: Any] {
        guard id == currentID else { return defaults.dictionary(forKey: Self.savedPrefix + id.uuidString) ?? [:] }
        var live: [String: Any] = [:]
        for key in Self.workspaceKeys {
            if let value = defaults.object(forKey: key) { live[key] = value }
        }
        return live
    }

    /// Adds every workspace in `contents` as a new one (new ids), never replacing any. Each is built
    /// beside `root` and moved in only when all are complete, so a failure leaves nothing behind.
    @discardableResult
    func restore(_ contents: CivaBackup.Contents, makeID: () -> UUID = UUID.init) throws -> [Workspace] {
        let manager = FileManager.default
        let staging = root.deletingLastPathComponent().appending(path: "Restoring-\(UUID().uuidString)")
        var moved: [URL] = []
        var savedKeys: [String] = []
        do {
            try manager.createDirectory(at: staging, withIntermediateDirectories: true)
            var added: [Workspace] = []
            var preferences: [(UUID, [String: Any])] = []
            for entry in contents.manifest.workspaces {
                let workspace = Workspace(id: makeID(), name: Self.uniqueName(entry.name, among: all + added), isOriginal: false)
                let built = staging.appending(path: workspace.id.uuidString)
                try manager.createDirectory(at: built, withIntermediateDirectories: true)
                if entry.hasStore {
                    let store = contents.storeURL(for: entry)
                    guard StoreFiles.exists(store) else { throw WorkspaceError.missingBackupData }
                    try StoreFiles.copyAsIs(from: store, intoFolder: built)
                }
                try JSONEncoder().encode(workspace).write(to: built.appending(path: Self.infoFile))
                let plist = try PropertyListSerialization.propertyList(from: entry.preferences, format: nil)
                preferences.append((workspace.id, plist as? [String: Any] ?? [:]))
                added.append(workspace)
            }
            try manager.createDirectory(at: root, withIntermediateDirectories: true)
            // Before the moves, so a crash can only leave harmless orphan keys, never a workspace without its settings.
            for (id, saved) in preferences {
                let key = Self.savedPrefix + id.uuidString
                defaults.set(saved, forKey: key)
                savedKeys.append(key)
            }
            for workspace in added {
                let target = folder(workspace.id)
                try manager.moveItem(at: staging.appending(path: workspace.id.uuidString), to: target)
                moved.append(target)
            }
            try? manager.removeItem(at: staging)
            all.append(contentsOf: added)
            persist()
            return added
        } catch {
            try? manager.removeItem(at: staging)
            for url in moved { try? manager.removeItem(at: url) }
            for key in savedKeys { defaults.removeObject(forKey: key) }
            throw error
        }
    }

    /// `name` for a restored workspace, with "(Restored)" added when another workspace already has it.
    func restoredName(_ name: String) -> String {
        Self.uniqueName(name, among: all)
    }

    private static func uniqueName(_ name: String, among workspaces: [Workspace]) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = trimmed.isEmpty ? String(localized: "My Workspace") : trimmed
        func taken(_ candidate: String) -> Bool {
            workspaces.contains { $0.displayName.caseInsensitiveCompare(candidate) == .orderedSame }
        }
        if !taken(base) { return base }
        var candidate = "\(base) (Restored)"
        var number = 2
        while taken(candidate) {
            candidate = "\(base) (Restored \(number))"
            number += 1
        }
        return candidate
    }

    /// The first workspace takes the profile's full name, once.
    func nameOriginalIfNeeded(_ fullName: String) {
        let fullName = fullName.trimmingCharacters(in: .whitespacesAndNewlines)
        // Only from the original's own profile, never another workspace's.
        guard current.isOriginal, !fullName.isEmpty, let index = all.firstIndex(where: { $0.isOriginal && $0.name.isEmpty }),
              !all.contains(where: { $0.name.caseInsensitiveCompare(fullName) == .orderedSame })
        else { return }
        all[index].name = fullName
        persist()
    }

    private func writeInfo(_ workspace: Workspace) throws {
        try JSONEncoder().encode(workspace).write(to: folder(workspace.id).appending(path: Self.infoFile))
    }

    private func folder(_ id: UUID) -> URL {
        root.appending(path: id.uuidString)
    }

    private func validated(_ name: String, excluding id: UUID?) throws -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw WorkspaceError.emptyName }
        let taken = all.contains { $0.id != id && $0.displayName.caseInsensitiveCompare(name) == .orderedSame }
        guard !taken else { throw WorkspaceError.duplicateName }
        return name
    }

    private func persist() {
        defaults.set(try? JSONEncoder().encode(all), forKey: Self.listKey)
        defaults.set(currentID.uuidString, forKey: Self.currentKey)
    }
}
