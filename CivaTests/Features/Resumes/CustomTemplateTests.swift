//
//  CustomTemplateTests.swift
//  CivaTests
//
//  Created by Muhammad Darrel Prawira on 30/11/26.
//

import Foundation
import SwiftData
import Testing
@testable import Civa

/// Custom templates hold a resume's look only, never its content (spec §5.7).
@MainActor
struct CustomTemplateTests {
    private let compact = SectionStyle(order: .titleFirst, title: .init(weight: .bold, italic: false), layout: .oneLine)
    private let italicSchool = SectionStyle(organization: .init(weight: .regular, italic: true), locationPlacement: .withOrganization)

    /// A styled look: MIT with set sizes, justified, navy, Experience and Education styled.
    private func styledDocument() -> ResumeDocument {
        var document = ResumeDocument(header: ResumeHeader(fullName: "Raka Pratama"))
        document.summary = "iOS engineer."
        document.format.apply(.mit)
        document.format.fontSize = 11
        document.format.nameSize = 20
        document.format.headingSize = 12
        document.format.alignment = .justified
        document.format.accent = .navy
        document.sections = [
            ResumeSection(kind: .experience, entries: [ResumeEntry(title: "iOS Engineer", subtitle: "Grab")], style: compact),
            ResumeSection(kind: .education, entries: [ResumeEntry(title: "B.Sc.", subtitle: "UI")], style: italicSchool),
            ResumeSection(kind: .skills, entries: [ResumeEntry(title: "Languages", subtitle: "Swift")]),
        ]
        return document
    }

    @Test func saveThenApplyReproducesTheLook() throws {
        let container = try ModelContainer.civa(inMemory: true)  // keep alive: the context doesn't retain it
        let context = container.mainContext
        let source = styledDocument()
        let template = try ResumeTemplates.save(source, named: "Compact", in: context)

        var other = ResumeDocument(header: ResumeHeader(fullName: "Dina Sari"))
        other.summary = "Designer."
        other.sections = [
            ResumeSection(kind: .education, entries: [ResumeEntry(title: "B.Des.", subtitle: "ITB")], heading: "Education and Training"),
            ResumeSection(kind: .projects, entries: [ResumeEntry(title: "Kirana")], style: SectionStyle(title: .init(weight: .regular, italic: true))),
            ResumeSection(kind: .experience, entries: [ResumeEntry(title: "Designer", subtitle: "Gojek")]),
        ]
        let before = other
        ResumeTemplates.apply(template, to: &other)

        var expected = source.format
        expected.customTemplateID = template.id
        #expect(other.format == expected)
        #expect(other.format.resolvedNameSize == 20)
        #expect(other.format.resolvedHeadingSize == 12)
        #expect(other.format.alignment == .justified)
        // Each section takes the template's style for its kind; kinds it has none for go back to the base.
        #expect(other.sections.map(\.style) == [italicSchool, nil, compact])
        // Content, order and headings never change.
        #expect(other.header == before.header)
        #expect(other.summary == before.summary)
        #expect(other.sections.map(\.id) == before.sections.map(\.id))
        #expect(other.sections.map(\.kind) == [.education, .projects, .experience])
        #expect(other.sections.map(\.heading) == before.sections.map(\.heading))
        #expect(other.sections.map(\.entries) == before.sections.map(\.entries))
    }

    @Test func firstSectionOfEachKindIsSaved() throws {
        let container = try ModelContainer.civa(inMemory: true)
        let context = container.mainContext
        var document = ResumeDocument()
        document.sections = [
            ResumeSection(kind: .organizational, heading: "Leadership Experience", style: compact),
            ResumeSection(kind: .organizational, style: italicSchool),
            // The first Experience section is unstyled, so Experience stores nothing.
            ResumeSection(kind: .experience),
            ResumeSection(kind: .experience, style: compact),
        ]
        let template = try ResumeTemplates.save(document, named: "Leader", in: context)
        #expect(template.sectionStyles == [.organizational: compact])
        #expect(template.format.customTemplateID == nil)
    }

    @Test func updateLeavesOtherResumesAlone() throws {
        let container = try ModelContainer.civa(inMemory: true)
        let context = container.mainContext
        var source = styledDocument()
        let template = try ResumeTemplates.save(source, named: "Compact", in: context)
        var applied = ResumeDocument.blank
        ResumeTemplates.apply(template, to: &applied)
        let other = Resume(title: "Grab", document: applied)
        context.insert(other)
        try context.save()
        let savedAt = template.updatedAt

        source.format.fontSize = 9
        source.sections[0].style = nil
        ResumeTemplates.update(template, from: source)
        try context.save()

        #expect(template.format.fontSize == 9)
        #expect(template.sectionStyles[.experience] == nil)
        #expect(template.updatedAt >= savedAt)
        #expect(other.document == applied)
    }

    /// Review Focus 5.
    @Test func deletedTemplateLeavesResumesAlone() throws {
        let container = try ModelContainer.civa(inMemory: true)
        let context = container.mainContext
        let template = try ResumeTemplates.save(styledDocument(), named: "Compact", in: context)
        var applied = ResumeDocument.blank
        ResumeTemplates.apply(template, to: &applied)
        let resume = Resume(title: "Grab", document: applied)
        context.insert(resume)
        try context.save()

        // While the template exists, Reset returns to its saved values.
        var templates = try context.fetch(FetchDescriptor<ResumeTemplate>())
        var linked = ResumeTemplates.linked(applied.format, among: templates)
        #expect(linked?.id == template.id)
        #expect(ResumeTemplates.resetStyle(for: .experience, linkedTo: linked) == compact)
        var sized = applied.format
        sized.nameSize = 26
        sized.headingSize = nil
        ResumeTemplates.resetSizes(&sized, linkedTo: linked)
        #expect(sized.nameSize == 20)
        #expect(sized.headingSize == 12)

        context.delete(template)
        try context.save()

        #expect(resume.document == applied)
        #expect(resume.document.format.customTemplateID != nil)
        templates = try context.fetch(FetchDescriptor<ResumeTemplate>())
        linked = ResumeTemplates.linked(resume.document.format, among: templates)
        #expect(linked == nil)
        // Reset falls back to the built-in base.
        #expect(ResumeTemplates.resetStyle(for: .experience, linkedTo: linked) == nil)
        sized.nameSize = 26
        ResumeTemplates.resetSizes(&sized, linkedTo: linked)
        #expect(sized.nameSize == nil)
        #expect(sized.headingSize == nil)
    }

    @Test func defaultAppliesToBuilderNotTailor() throws {
        let container = try ModelContainer.civa(inMemory: true)
        let context = container.mainContext
        let template = try ResumeTemplates.save(styledDocument(), named: "Compact", in: context)
        ResumeTemplates.setDefault(template, in: context)
        let standard = try #require(ResumeTemplates.defaultTemplate(in: context))
        #expect(standard.id == template.id)

        var expected = template.format
        expected.customTemplateID = template.id
        let job = Experience(kind: .professional, organization: "Grab", role: "iOS Engineer")
        let built = ResumeBuilder.document(from: .init(experiences: [job]), template: standard)
        #expect(built.format == expected)
        #expect(built.sections.map(\.style) == [compact])
        #expect(built.sections[0].entries.map(\.title) == ["iOS Engineer"])

        let blank = ResumeBuilder.blank(template: standard)
        #expect(blank.format == expected)
        #expect(blank.sections.map(\.kind) == ResumeDocument.blank.sections.map(\.kind))
        #expect(blank.sections.map(\.style) == [compact, italicSchool, nil, nil])

        // Without a default, both start as today.
        #expect(ResumeBuilder.document(from: .init(experiences: [job])).format == ResumeFormat())
        #expect(ResumeBuilder.blank(template: nil).format == ResumeFormat())

        // Tailor from Master keeps the Master's look.
        var masterDocument = ResumeDocument.blank
        masterDocument.format.apply(.harvard)
        let master = Resume(title: "Master", document: masterDocument)
        let tailored = master.tailoredCopy(title: "Grab", targetPosition: "iOS Engineer", jobDescription: "")
        #expect(tailored.document.format == masterDocument.format)
    }

    @Test func atMostOneDefault() throws {
        let container = try ModelContainer.civa(inMemory: true)
        let context = container.mainContext
        let first = try ResumeTemplates.save(.blank, named: "First", in: context)
        let second = try ResumeTemplates.save(.blank, named: "Second", in: context)
        _ = try ResumeTemplates.save(.blank, named: "Third", in: context)

        ResumeTemplates.setDefault(first, in: context)
        ResumeTemplates.setDefault(second, in: context)
        let defaults = try context.fetch(FetchDescriptor<ResumeTemplate>()).filter(\.isDefault)
        #expect(defaults.map(\.id) == [second.id])
        #expect(ResumeTemplates.defaultTemplate(in: context)?.id == second.id)

        ResumeTemplates.setDefault(nil, in: context)
        #expect(try context.fetch(FetchDescriptor<ResumeTemplate>()).allSatisfy { !$0.isDefault })
        #expect(ResumeTemplates.defaultTemplate(in: context) == nil)
    }

    @Test func namesAreUniqueAndTrimmed() throws {
        let container = try ModelContainer.civa(inMemory: true)
        let context = container.mainContext
        let template = try ResumeTemplates.save(.blank, named: "  Compact \n", in: context)
        #expect(template.name == "Compact")

        #expect(throws: ResumeTemplates.NameError.taken) {
            try ResumeTemplates.validatedName(" compact", excluding: nil, in: context)
        }
        #expect(throws: ResumeTemplates.NameError.taken) {
            try ResumeTemplates.save(.blank, named: "COMPACT", in: context)
        }
        #expect(throws: ResumeTemplates.NameError.blank) {
            try ResumeTemplates.validatedName("   ", excluding: nil, in: context)
        }
        // Renaming a template to its own name in another case is fine.
        #expect(try ResumeTemplates.validatedName("compact ", excluding: template.id, in: context) == "compact")
        #expect(ResumeTemplates.NameError.blank.localizedDescription == "Give the template a name.")
        #expect(ResumeTemplates.NameError.taken.localizedDescription == "Another template already has that name.")
    }

    /// A side-context write saves at once, refreshes what the main context holds, and leaves the
    /// main context's unsaved edits unsaved.
    @Test func writeRefreshesHeldTemplatesAndKeepsEditsUnsaved() throws {
        let container = try ModelContainer.civa(inMemory: true)
        let context = container.mainContext
        let held = try ResumeTemplates.save(.blank, named: "Compact", in: context)
        try context.save()
        let resume = Resume(title: "Unsaved", document: .blank)
        context.insert(resume)

        let id = held.id
        try ResumeTemplates.write(refreshing: context) { side in
            ResumeTemplates.template(id: id, in: side)?.name = "Roomy"
            ResumeTemplates.setDefault(ResumeTemplates.template(id: id, in: side), in: side)
        }
        #expect(held.name == "Roomy")
        #expect(held.isDefault)
        #expect(context.hasChanges)
        #expect(try ModelContext(container).fetch(FetchDescriptor<Resume>()).isEmpty)
    }

    @Test func pickingABuiltInClearsTheLink() {
        var format = ResumeFormat()
        format.customTemplateID = UUID()
        format.nameSize = 20
        format.apply(.mit)
        #expect(format.customTemplateID == nil)
        #expect(format.layout == .mit)
        // Set sizes stay, as for any template switch.
        #expect(format.nameSize == 20)
    }
}
