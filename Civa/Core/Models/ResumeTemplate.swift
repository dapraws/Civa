//
//  ResumeTemplate.swift
//  Civa
//
//  Created by Muhammad Darrel Prawira on 30/11/26.
//

import Foundation
import SwiftData

/// A resume's look saved under a name: its whole `ResumeFormat` and a section style per section
/// kind. Never content, section order or headings (spec §5.7). Stored as JSON like
/// `Resume.document`, so later optional `ResumeFormat` fields need no migration.
@Model
nonisolated final class ResumeTemplate {
    var id = UUID()
    var name: String
    var formatData: Data
    var sectionStylesData: Data
    /// Used for new resumes from the Career Profile, Blank, and Claude's drafts. At most one; see
    /// `ResumeTemplates.setDefault`.
    var isDefault = false
    var createdAt = Date.now
    var updatedAt = Date.now

    var format: ResumeFormat {
        get { (try? JSONDecoder().decode(ResumeFormat.self, from: formatData)) ?? ResumeFormat() }
        set { formatData = (try? JSONEncoder().encode(newValue)) ?? formatData }
    }

    /// Keyed by `Kind.rawValue` in JSON: an enum-keyed dictionary would encode as a flat array.
    var sectionStyles: [ResumeSection.Kind: SectionStyle] {
        get {
            let stored = (try? JSONDecoder().decode([String: SectionStyle].self, from: sectionStylesData)) ?? [:]
            return Dictionary(uniqueKeysWithValues: stored.compactMap { key, style in
                ResumeSection.Kind(rawValue: key).map { ($0, style) }
            })
        }
        set {
            let stored = Dictionary(uniqueKeysWithValues: newValue.map { ($0.key.rawValue, $0.value) })
            sectionStylesData = (try? JSONEncoder().encode(stored)) ?? sectionStylesData
        }
    }

    init(name: String, format: ResumeFormat = ResumeFormat(), sectionStyles: [ResumeSection.Kind: SectionStyle] = [:]) {
        self.name = name
        self.formatData = Data()
        self.sectionStylesData = Data()
        self.format = format
        self.sectionStyles = sectionStyles
    }
}

/// Saving, applying, and managing custom templates. Callers save the context; the views write
/// through a side context (`write`) so an open editor's unsaved edits stay unsaved.
nonisolated enum ResumeTemplates {
    enum NameError: LocalizedError, Equatable {
        case blank, taken

        var errorDescription: String? {
            switch self {
            case .blank: String(localized: "Give the template a name.")
            case .taken: String(localized: "Another template already has that name.")
            }
        }
    }

    /// A new template with the document's look. The caller links the resume to it.
    static func save(_ document: ResumeDocument, named name: String, in context: ModelContext) throws -> ResumeTemplate {
        let template = ResumeTemplate(name: try validatedName(name, excluding: nil, in: context))
        update(template, from: document)
        context.insert(template)
        return template
    }

    /// Takes the document's format, and each kind's style from its first section of that kind.
    /// Resumes already using the template don't change.
    static func update(_ template: ResumeTemplate, from document: ResumeDocument) {
        var format = document.format
        format.customTemplateID = nil
        template.format = format
        template.sectionStyles = sectionStyles(of: document)
        template.updatedAt = .now
    }

    /// Each kind's style, from the document's first section of that kind.
    static func sectionStyles(of document: ResumeDocument) -> [ResumeSection.Kind: SectionStyle] {
        var styles: [ResumeSection.Kind: SectionStyle] = [:]
        for kind in ResumeSection.Kind.allCases {
            if let style = document.sections.first(where: { $0.kind == kind })?.style { styles[kind] = style }
        }
        return styles
    }

    /// Gives each section the style for its kind; kinds without one get the built-in base.
    static func setSectionStyles(_ styles: [ResumeSection.Kind: SectionStyle], on document: inout ResumeDocument) {
        for index in document.sections.indices {
            document.sections[index].style = styles[document.sections[index].kind]
        }
    }

    /// The template's format (linked to it) and each section's style for its kind; content,
    /// order and headings stay.
    static func apply(_ template: ResumeTemplate, to document: inout ResumeDocument) {
        var format = template.format
        format.customTemplateID = template.id
        document.format = format
        setSectionStyles(template.sectionStyles, on: &document)
    }

    static func defaultTemplate(in context: ModelContext) -> ResumeTemplate? {
        try? context.fetch(FetchDescriptor<ResumeTemplate>(predicate: #Predicate { $0.isDefault })).first
    }

    /// Makes `template` the only default, or clears the default when nil.
    static func setDefault(_ template: ResumeTemplate?, in context: ModelContext) {
        let templates = (try? context.fetch(FetchDescriptor<ResumeTemplate>())) ?? []
        for each in templates { each.isDefault = each.id == template?.id }
    }

    /// The trimmed name, unless it's blank or another template has it in any case.
    static func validatedName(_ name: String, excluding id: UUID?, in context: ModelContext) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw NameError.blank }
        let others = ((try? context.fetch(FetchDescriptor<ResumeTemplate>())) ?? []).filter { $0.id != id }
        guard !others.contains(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) else { throw NameError.taken }
        return trimmed
    }

    static func template(id: UUID?, in context: ModelContext) -> ResumeTemplate? {
        guard let id else { return nil }
        return try? context.fetch(FetchDescriptor<ResumeTemplate>(predicate: #Predicate { $0.id == id })).first
    }

    /// The custom template a resume started from, if it still exists.
    static func linked(_ format: ResumeFormat, among templates: [ResumeTemplate]) -> ResumeTemplate? {
        guard let id = format.customTemplateID else { return nil }
        return templates.first { $0.id == id }
    }

    /// Reset to Template for one section: the linked template's style for its kind, or the
    /// built-in base (nil) when unlinked or the template was deleted.
    static func resetStyle(for kind: ResumeSection.Kind, linkedTo template: ResumeTemplate?) -> SectionStyle? {
        template?.sectionStyles[kind]
    }

    /// Reset Sizes: the linked template's name and heading sizes, else the built-in base's.
    static func resetSizes(_ format: inout ResumeFormat, linkedTo template: ResumeTemplate?) {
        let saved = template?.format
        format.nameSize = saved?.nameSize
        format.headingSize = saved?.headingSize
    }

    /// Runs `change` in its own context and saves it, so `context`'s unsaved edits (an open
    /// editor's) stay unsaved. Then fetches templates on `context`, which refreshes the instances
    /// it and its `@Query`s hold.
    static func write(refreshing context: ModelContext, _ change: (ModelContext) throws -> Void) throws {
        let side = ModelContext(context.container)
        side.autosaveEnabled = false
        try change(side)
        try side.save()
        _ = try? context.fetch(FetchDescriptor<ResumeTemplate>())
    }
}
