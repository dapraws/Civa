//
//  SizeGuideTests.swift
//  CivaTests
//
//  Created by Muhammad Darrel Prawira on 02/12/26.
//

import Foundation
import PDFKit
import Testing
@testable import Civa

/// Hovering Body, Name or Headings highlights what that size changes, only in the preview.
@MainActor
struct SizeGuideTests {
    private func document(_ change: (inout ResumeDocument) -> Void = { _ in }) -> ResumeDocument {
        var document = ResumeDocument(header: ResumeHeader(fullName: "Raka Pratama", email: "raka@example.com"))
        var experience = ResumeSection(kind: .experience)
        experience.entries = [ResumeEntry(title: "iOS Engineer", subtitle: "Gojek", dates: "2024", bullets: ["Rebuilt checkout"])]
        document.sections = [experience]
        document.format.fontSize = 10.5
        document.format.nameSize = 23
        document.format.headingSize = 13.5
        change(&document)
        return document
    }

    private func text(_ data: Data) throws -> String {
        try #require(PDFDocument(data: data)?.string)
    }

    @Test func sizeGuidesDrawOnlyInPreview() throws {
        let document = document()
        let exported = ResumeRenderer.pdf(for: document)
        // PDF bytes carry a creation date, so compare what's on the page.
        let plain = try text(exported)
        #expect(try text(ResumeRenderer.pdf(for: document, guides: [])) == plain)
        #expect(!plain.contains(" pt"), "\(plain)")
        for (guide, pill) in [(ResumeRenderer.Guide.bodySize, "10.5 pt"), (.nameSize, "23 pt"), (.headingSize, "13.5 pt")] {
            let preview = ResumeRenderer.pdf(for: document, guides: [guide])
            let shown = try text(preview)
            #expect(shown.contains(pill), "\(guide): \(shown)")
            // The resume's own words are all still there, only the pill is added.
            for word in ["Raka Pratama", "Experience", "iOS Engineer", "Rebuilt checkout"] {
                #expect(shown.contains(word), "\(guide): \(word)")
            }
        }
    }

    @Test func nameGuideCoversTheNameLine() throws {
        let pdf = try #require(PDFDocument(data: ResumeRenderer.pdf(for: document(), guides: [.nameSize])))
        let page = try #require(pdf.page(at: 0))
        let name = try #require(pdf.findString("Raka Pratama", withOptions: []).first).bounds(for: page)
        let pill = try #require(pdf.findString("23 pt", withOptions: []).first).bounds(for: page)
        // The pill sits on the name's line.
        #expect(pill.midY > name.minY && pill.midY < name.maxY, "\(name) \(pill)")
    }

    @Test func sizeGuidesWithMissingParts() throws {
        let empty = document { $0.header = ResumeHeader(); $0.sections = [] }
        let noHeadings = document { $0.sections = [] }
        let all: Set<ResumeRenderer.Guide> = [.bodySize, .nameSize, .headingSize]
        #expect(PDFDocument(data: ResumeRenderer.pdf(for: empty, guides: all)) != nil)
        let shown = try text(ResumeRenderer.pdf(for: noHeadings, guides: all))
        #expect(!shown.contains("13.5 pt"), "\(shown)")
        #expect(shown.contains("23 pt"))
    }
}
