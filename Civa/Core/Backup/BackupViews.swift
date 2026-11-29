//
//  BackupViews.swift
//  Civa
//
//  Created by Muhammad Darrel Prawira on 29/11/26.
//

import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// A Back Up or Restore asked for from a menu, Settings, or Finder; the main window carries it out.
@Observable
final class BackupCenter {
    static let shared = BackupCenter()

    enum Request: Equatable {
        case backUp
        /// A file chosen in Finder, or nil to ask with an open panel.
        case restore(URL?)
    }

    var request: Request?

    static let helpWhenUnavailable = String(localized: "Available with My Real Data")

    static var type: UTType {
        UTType(exportedAs: "com.dapraws.civa.backup", conformingTo: .zip)
    }
}

/// File ▸ Back Up Civa… and Restore from Backup…
struct BackupCommands: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Divider()
        Button("Back Up Civa…") { ask(.backUp) }
            .disabled(!WorkspaceSwitcher.isAvailable)
            .help(WorkspaceSwitcher.isAvailable ? "" : BackupCenter.helpWhenUnavailable)
        Button("Restore from Backup…") { ask(.restore(nil)) }
            .disabled(!WorkspaceSwitcher.isAvailable)
            .help(WorkspaceSwitcher.isAvailable ? "" : BackupCenter.helpWhenUnavailable)
    }

    private func ask(_ request: BackupCenter.Request) {
        BackupCenter.shared.request = request
        openWindow(id: "main")
    }
}

extension View {
    /// Back Up and Restore: unsaved edits are resolved first, then the panels, progress, and alerts.
    func backupFlow(_ changes: UnsavedChangesGuard) -> some View {
        modifier(BackupFlow(changes: changes))
    }
}

private struct BackupFlow: ViewModifier {
    let changes: UnsavedChangesGuard
    @Environment(\.modelContext) private var context
    @State private var center = BackupCenter.shared
    @State private var isWriting = false
    @State private var backedUp: URL?
    @State private var backUpError: String?
    @State private var restoreError: String?
    /// A backup read and waiting for the user's yes. Always discarded when it goes.
    @State private var confirming: CivaBackup.Contents?

    func body(content: Content) -> some View {
        content
            .onChange(of: center.request, initial: true) { _, request in
                guard let request else { return }
                center.request = nil
                guard WorkspaceSwitcher.isAvailable else { return }
                switch request {
                case .backUp: backUp()
                case .restore(let url): restore(from: url)
                }
            }
            .sheet(isPresented: $isWriting) { BackupProgressSheet() }
            .alert(
                "Backed Up Civa",
                isPresented: Binding(get: { backedUp != nil }, set: { if !$0 { backedUp = nil } })
            ) {
                Button("Show in Finder") {
                    if let url = backedUp { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    backedUp = nil
                }
                Button("OK") { backedUp = nil }
            } message: {
                Text("Saved “\(backedUp?.lastPathComponent ?? "")”.")
            }
            .alert(
                "Couldn't Back Up Civa",
                isPresented: Binding(get: { backUpError != nil }, set: { if !$0 { backUpError = nil } })
            ) {
                Button("OK") { backUpError = nil }
            } message: {
                Text(backUpError ?? "")
            }
            .alert(
                "Couldn't Restore",
                isPresented: Binding(get: { restoreError != nil }, set: { if !$0 { restoreError = nil } })
            ) {
                Button("OK") { restoreError = nil }
            } message: {
                Text(restoreError ?? "")
            }
            .alert(
                confirmTitle,
                isPresented: Binding(get: { confirming != nil }, set: { if !$0 { dropConfirming() } })
            ) {
                Button("Restore") {
                    guard let contents = confirming else { return }
                    confirming = nil
                    changes.perform(onCancel: { contents.discard() }) { restoreAndRestart(contents) }
                }
                Button("Cancel", role: .cancel) { dropConfirming() }
            } message: {
                Text(confirmMessage)
            }
    }

    // MARK: Back up

    private func backUp() {
        changes.perform {
            // A failed save would leave edits out of the backup, so stop and say why.
            do { try context.save() } catch {
                backUpError = error.localizedDescription
                return
            }
            let panel = NSSavePanel()
            panel.allowedContentTypes = [BackupCenter.type]
            panel.nameFieldStringValue = CivaBackup.defaultFileName(on: .now)
            panel.canCreateDirectories = true
            guard panel.runModal() == .OK, let url = panel.url else { return }
            isWriting = true
            Task {
                // Let the progress sheet draw before the copy holds the main actor.
                // ponytail: the copy runs on the main actor, so the spinner may stall; split write into a snapshot plus off-main zip if backups get large.
                try? await Task.sleep(for: .milliseconds(250))
                var failure: String?
                do { try CivaBackup.write(registry: .shared, to: url) } catch { failure = error.localizedDescription }
                isWriting = false
                // One presentation at a time: wait for the sheet to leave before the alert.
                try? await Task.sleep(for: .milliseconds(400))
                if let failure { backUpError = failure } else { backedUp = url }
            }
        }
    }

    // MARK: Restore

    private func restore(from file: URL?) {
        var url = file
        if url == nil {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [BackupCenter.type]
            panel.allowsMultipleSelection = false
            panel.canChooseDirectories = false
            guard panel.runModal() == .OK else { return }
            url = panel.url
        }
        guard let url else { return }
        do {
            confirming = try CivaBackup.read(from: url)
        } catch {
            restoreError = error.localizedDescription
        }
    }

    private func dropConfirming() {
        confirming?.discard()
        confirming = nil
    }

    private func restoreAndRestart(_ contents: CivaBackup.Contents) {
        let registry = WorkspaceRegistry.shared
        defer { contents.discard() }
        do {
            guard let first = try registry.restore(contents).first else { return }
            registry.scheduleSwitch(to: first.id)
            AppRelauncher.relaunch { error in
                registry.cancelScheduledSwitch()
                WorkspaceSwitcher.shared.error = error.localizedDescription
            }
        } catch {
            restoreError = error.localizedDescription
        }
    }

    private var restoredNames: [String] {
        let registry = WorkspaceRegistry.shared
        return confirming?.manifest.workspaces.map { registry.restoredName($0.name) } ?? []
    }

    private var confirmTitle: Text {
        let count = confirming?.manifest.workspaces.count ?? 0
        return count == 1 ? Text("Restore 1 Workspace?") : Text("Restore \(count) Workspaces?")
    }

    private var confirmMessage: String {
        let names = ListFormatter.localizedString(byJoining: restoredNames)
        let first = restoredNames.first ?? ""
        return String(localized: "\(names). They're added next to your workspaces; nothing is replaced. Civa restarts to open “\(first)”.")
    }
}

/// Shown while a backup is written.
struct BackupProgressSheet: View {
    var body: some View {
        VStack(spacing: Space.m) {
            ProgressView()
            Text("Backing Up Civa…")
        }
        .padding(Space.xl)
        .frame(minWidth: 260)
        .interactiveDismissDisabled()
    }
}

#Preview("Progress") {
    BackupProgressSheet()
}

#Preview("Progress, dark") {
    BackupProgressSheet().preferredColorScheme(.dark)
}
