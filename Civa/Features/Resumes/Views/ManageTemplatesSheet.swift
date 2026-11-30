//
//  ManageTemplatesSheet.swift
//  Civa
//
//  Created by Muhammad Darrel Prawira on 30/11/26.
//

import SwiftData
import SwiftUI

/// Custom templates: rename, delete, and the one used for new resumes (spec §5.7). Every change
/// saves at once through its own context, so the open resume's unsaved edits stay unsaved.
struct ManageTemplatesSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \ResumeTemplate.name) private var templates: [ResumeTemplate]
    @State private var renaming: ResumeTemplate?
    @State private var deleting: ResumeTemplate?
    @State private var storeError: String?

    var body: some View {
        VStack(spacing: 0) {
            if templates.isEmpty {
                ContentUnavailableView(
                    "No Templates Yet",
                    systemImage: "square.on.square",
                    description: Text("Choose Save as Template in the Template menu to keep a resume's look for later.")
                )
            } else {
                List(templates) { template in
                    row(template)
                }
            }
            Divider()
            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction).civaButton(.primary)
            }
            .padding()
        }
        .frame(width: 520, height: 360)
        .sheet(item: $renaming) { template in
            TemplateNameSheet(title: "Rename Template", action: "Rename", name: template.name) { name in
                let id = template.id
                try ResumeTemplates.write(in: context.container) { side in
                    let name = try ResumeTemplates.validatedName(name, excluding: id, in: side)
                    ResumeTemplates.template(id: id, in: side)?.name = name
                }
            }
        }
        .confirmationDialog(
            "Delete “\(deleting?.name ?? "")”?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
        ) {
            Button("Delete", role: .destructive) {
                if let id = deleting?.id {
                    write { side in
                        if let template = ResumeTemplates.template(id: id, in: side) { side.delete(template) }
                    }
                }
            }
        } message: {
            Text("Resumes that use it keep their look.")
        }
        .alert(
            "Civa Couldn't Save Your Changes",
            isPresented: Binding(get: { storeError != nil }, set: { if !$0 { storeError = nil } })
        ) {
            Button("OK") {}
        } message: {
            Text(storeError ?? "")
        }
    }

    private func row(_ template: ResumeTemplate) -> some View {
        HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text(template.name)
                Text(template.format.layout.title)
                    .font(.caption)
                    .foregroundStyle(Color.textSecondary)
            }
            Spacer()
            Toggle("Default for New Resumes", isOn: Binding(
                get: { template.isDefault },
                set: { isOn in
                    let id = template.id
                    write { side in ResumeTemplates.setDefault(isOn ? ResumeTemplates.template(id: id, in: side) : nil, in: side) }
                }
            ))
            .toggleStyle(.checkbox)
            Button("Rename…") { renaming = template }
                .civaButton(.secondary, size: .small)
            Button("Delete…", role: .destructive) { deleting = template }
                .civaButton(.secondary, size: .small)
        }
        .padding(.vertical, 2)
    }

    private func write(_ change: (ModelContext) throws -> Void) {
        do {
            try ResumeTemplates.write(in: context.container, change)
        } catch {
            storeError = error.localizedDescription
        }
    }
}

/// Asks for a template's name. `onSave` validates and saves; what it throws shows under the field.
struct TemplateNameSheet: View {
    let title: LocalizedStringKey
    let action: LocalizedStringKey
    let onSave: (String) throws -> Void
    @State private var name: String
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    init(title: LocalizedStringKey, action: LocalizedStringKey, name: String = "", onSave: @escaping (String) throws -> Void) {
        self.title = title
        self.action = action
        self.onSave = onSave
        _name = State(initialValue: name)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text(title)
                .font(.bodyEmphasis)
                .accessibilityAddTraits(.isHeader)
            TextField("Template Name", text: $name, prompt: Text("Compact MIT"))
                .onChange(of: name) { error = nil }
            if let error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(Color.danger)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction).civaButton(.secondary)
                Button(action, action: save)
                    .keyboardShortcut(.defaultAction).civaButton(.primary)
                    .disabled(name.isBlank)
            }
        }
        .padding(Space.l)
        .frame(width: 360)
    }

    private func save() {
        do {
            try onSave(name)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

#Preview("Manage Templates") {
    let container = try! ModelContainer.civa(inMemory: true)
    let compact = ResumeTemplate(name: "Compact MIT", format: { var format = ResumeFormat(); format.apply(.mit); return format }())
    compact.isDefault = true
    container.mainContext.insert(compact)
    container.mainContext.insert(ResumeTemplate(name: "Harvard Wide"))
    return ManageTemplatesSheet()
        .modelContainer(container)
}

#Preview("Name") {
    TemplateNameSheet(title: "Save as Template", action: "Save") { _ in throw ResumeTemplates.NameError.taken }
}
