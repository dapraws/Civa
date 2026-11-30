//
//  SectionStyleRenderingTests.swift
//  CivaTests
//
//  Created by Muhammad Darrel Prawira on 30/11/26.
//

import Foundation
import PDFKit
import SwiftData
import Testing
@testable import Civa

/// Each page's text and line boxes, rounded to 0.5 pt so PDFKit's selection noise doesn't count.
private struct RenderSnapshot: Codable, Equatable {
    struct Page: Codable, Equatable {
        var text: String
        var lines: [[Double]]
    }

    var pages: [Page]

    init(_ pdf: PDFDocument) {
        func half(_ value: CGFloat) -> Double { (Double(value) * 2).rounded() / 2 }
        pages = (0..<pdf.pageCount).compactMap(pdf.page(at:)).map { page in
            let lines = page.selection(for: page.bounds(for: .mediaBox))?.selectionsByLine() ?? []
            return Page(text: page.string ?? "", lines: lines.map { line in
                let box = line.bounds(for: page)
                return [half(box.minX), half(box.minY), half(box.width), half(box.height)]
            })
        }
    }
}

@MainActor
struct SectionStyleRenderingTests {
    /// The debug sample's Master resume, built from the Career Profile as the app builds it.
    private func master() throws -> ResumeDocument {
        let container = try ModelContainer.civa(inMemory: true)
        SampleProfile.populate(container.mainContext)
        let resumes = try container.mainContext.fetch(FetchDescriptor<Resume>(predicate: #Predicate { $0.isMaster }))
        return try #require(resumes.first).document
    }

    /// The Master on every template, with and without a summary heading.
    private func unstyledRenders() throws -> [String: RenderSnapshot] {
        let master = try master()
        var renders: [String: RenderSnapshot] = [:]
        for template in ResumeFormat.Template.allCases {
            var document = master
            document.format.apply(template)
            renders["\(template)"] = RenderSnapshot(try #require(PDFDocument(data: ResumeRenderer.pdf(for: document))))
            document.format.showsSummaryHeading = true
            renders["\(template)-summary-heading"] = RenderSnapshot(try #require(PDFDocument(data: ResumeRenderer.pdf(for: document))))
        }
        return renders
    }

    /// Resumes without section styles or the new format options print exactly as before them.
    /// `Fixtures/render-baseline.json` was rendered by the renderer before section styles. When
    /// this fails, today's output goes to the app container's tmp folder and, base64 between
    /// RENDER-BASELINE markers, to the test log (the container isn't readable from outside).
    @Test func unstyledOutputIsUnchanged() throws {
        let renders = try unstyledRenders()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let actual = URL.temporaryDirectory.appending(path: "render-baseline.json")
        let url = Bundle(for: FixtureToken.self).url(forResource: "render-baseline", withExtension: "json")
        let baseline = try url.map { try JSONDecoder().decode([String: RenderSnapshot].self, from: Data(contentsOf: $0)) }
        if baseline != renders {
            let json = try encoder.encode(renders)
            try json.write(to: actual)
            print("RENDER-BASELINE-BEGIN \(json.base64EncodedString()) RENDER-BASELINE-END")
        }
        let expected = try #require(baseline, "No baseline; today's output is at \(actual.path)")
        #expect(expected.keys.sorted() == renders.keys.sorted())
        for (name, render) in renders.sorted(by: { $0.key < $1.key }) {
            let old = try #require(expected[name])
            #expect(old.pages.count == render.pages.count, "\(name): page count")
            for (index, (before, after)) in zip(old.pages, render.pages).enumerated() {
                #expect(before.text == after.text, "\(name) page \(index + 1): text; see \(actual.path)")
                #expect(before.lines == after.lines, "\(name) page \(index + 1): line boxes; see \(actual.path)")
            }
        }
    }

    // MARK: - Styles

    private func document(
        _ template: ResumeFormat.Template, experience: SectionStyle? = nil, certifications: SectionStyle? = nil
    ) -> ResumeDocument {
        var document = ResumeDocument(header: ResumeHeader(fullName: "Raka Pratama", email: "raka@example.com"))
        document.summary = "iOS engineer."
        var work = ResumeSection(kind: .experience, style: experience)
        work.entries = [ResumeEntry(
            title: "iOS Engineer", subtitle: "Gojek · Jakarta, Indonesia", dates: "2024 – Present",
            bullets: ["Rebuilt checkout"], location: "Jakarta, Indonesia"
        )]
        var certs = ResumeSection(kind: .certifications, style: certifications)
        certs.entries = [ResumeEntry(title: "Azure AI Fundamentals", subtitle: "Microsoft", dates: "2025")]
        document.sections = [work, certs]
        document.format.apply(template)
        return document
    }

    private func pdf(_ document: ResumeDocument) throws -> PDFDocument {
        try #require(PDFDocument(data: ResumeRenderer.pdf(for: document)))
    }

    /// The text with every run of whitespace as one space: PDFKit breaks right-column text oddly.
    private func flat(_ pdf: PDFDocument) -> String {
        (pdf.string ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private func box(_ string: String, in pdf: PDFDocument) throws -> CGRect {
        let page = try #require(pdf.page(at: 0))
        return try #require(pdf.findString(string, withOptions: []).first, "\(string)").bounds(for: page)
    }

    private func sameLine(_ a: String, _ b: String, in pdf: PDFDocument) throws -> Bool {
        try abs(box(a, in: pdf).midY - box(b, in: pdf).midY) < 2
    }

    @Test func titleFirstReadsTitleThenOrganization() throws {
        let mit = try pdf(document(.mit, experience: SectionStyle(order: .titleFirst)))
        let text = flat(mit)
        let role = try #require(text.range(of: "iOS Engineer")?.lowerBound)
        let company = try #require(text.range(of: "Gojek")?.lowerBound)
        #expect(role < company, "\(text)")
        // MIT: dates stay with the title, location with the organization.
        #expect(try sameLine("iOS Engineer", "2024", in: mit))
        #expect(try sameLine("Gojek", "Jakarta", in: mit))
        // Tech: dates belong to the organization and location to the title, and they move with them.
        let tech = try pdf(document(.tech, experience: SectionStyle(order: .titleFirst)))
        #expect(try sameLine("iOS Engineer", "Jakarta", in: tech))
        #expect(try sameLine("Gojek", "2024", in: tech))
        #expect(try box("iOS Engineer", in: tech).midY > box("Gojek", in: tech).midY)
    }

    @Test(arguments: ResumeFormat.Template.allCases)
    func oneLineEntryIsOneLine(_ template: ResumeFormat.Template) throws {
        let pdf = try pdf(document(template, certifications: SectionStyle(layout: .oneLine)))
        #expect(try sameLine("Azure AI Fundamentals", "Microsoft", in: pdf))
        #expect(try sameLine("Azure AI Fundamentals", "2025", in: pdf))
        #expect(flat(pdf).contains("Azure AI Fundamentals, Microsoft"), "\(flat(pdf))")
        let page = try #require(pdf.page(at: 0))
        let lines = (page.selection(for: page.bounds(for: .mediaBox))?.selectionsByLine() ?? []).filter {
            ($0.string ?? "").contains("Azure")
        }
        #expect(lines.count == 1)
        #expect(lines.first?.string?.contains("Microsoft") == true)
    }

    @Test func locationNextToOrganization() throws {
        let pdf = try pdf(document(.mit, experience: SectionStyle(locationPlacement: .withOrganization)))
        #expect(flat(pdf).contains("Gojek · Jakarta, Indonesia"), "\(flat(pdf))")
        let page = try #require(pdf.page(at: 0))
        let rightEdge = page.bounds(for: .mediaBox).width - ResumeFormat.Margins.normal.size
        #expect(try box("Jakarta", in: pdf).maxX < rightEdge - 50)
        #expect(try sameLine("Gojek", "Jakarta", in: pdf))
    }

    /// PDFKit's text pulls bold right-column runs out of their line (today's dates too), so the
    /// order on the line is checked by position as well as by text.
    @Test func rightColumnReadsLocationThenDates() throws {
        let style = SectionStyle(order: .titleFirst, locationPlacement: .right, layout: .oneLine)
        let pdf = try pdf(document(.classic, experience: style))
        let text = flat(pdf)
        #expect(text.contains("iOS Engineer, Gojek Jakarta, Indonesia"), "\(text)")
        #expect(text.contains("· 2024 – Present"), "\(text)")
        let line = try ["iOS Engineer", "Gojek", "Jakarta", "·", "2024", "Present"].map { try box($0, in: pdf) }
        #expect(Set(line.map { Int($0.midY) }).count == 1, "\(line)")
        #expect(zip(line, line.dropFirst()).allSatisfy { $0.maxX < $1.minX }, "\(line)")
        let rightEdge = try #require(pdf.page(at: 0)).bounds(for: .mediaBox).width - ResumeFormat.Margins.normal.size
        #expect(abs(line[5].maxX - rightEdge) < 1.5)
    }

    @Test func justifiedBulletsKeepWords() throws {
        var document = document(.classic)
        let bullet = "Rebuilt the GoPay payment confirmation flow in SwiftUI, cutting checkout drop-off by 14% across every market and every device"
        document.sections[0].entries[0].bullets = [bullet, bullet]
        document.summary = String(repeating: "Ships SwiftUI features used by millions and cares about performance. ", count: 3)
        let left = try pdf(document)
        document.format.alignment = .justified
        let justified = try pdf(document)
        #expect(flat(left) == flat(justified))
        // The first line of a wrapped bullet now reaches the right margin.
        func firstLineEnd(_ pdf: PDFDocument) throws -> CGFloat {
            let page = try #require(pdf.page(at: 0))
            let lines = page.selection(for: page.bounds(for: .mediaBox))?.selectionsByLine() ?? []
            return try #require(lines.first { ($0.string ?? "").contains("Rebuilt the GoPay") }).bounds(for: page).maxX
        }
        let rightEdge = try #require(left.page(at: 0)).bounds(for: .mediaBox).width - ResumeFormat.Margins.normal.size
        #expect(try abs(firstLineEnd(justified) - rightEdge) < 1.5)
        #expect(try firstLineEnd(left) < rightEdge - 3)
    }

    @Test func sizesChangeGlyphHeights() throws {
        var document = document(.classic)
        document.format.nameSize = 14
        document.format.headingSize = 10
        let small = try pdf(document)
        document.format.nameSize = 24
        document.format.headingSize = 16
        let large = try pdf(document)
        #expect(try box("Raka Pratama", in: large).height > box("Raka Pratama", in: small).height + 4)
        #expect(try box("Experience", in: large).height > box("Experience", in: small).height + 2)
    }

    @Test func noEntrySplitsAcrossPages() throws {
        var document = document(.mit, experience: SectionStyle(layout: .oneLine))
        document.format.alignment = .justified
        document.sections[0].entries = (1...8).map { index in
            ResumeEntry(
                title: "Engineer \(index)", subtitle: "Company \(index)", dates: "2024 – Present",
                bullets: (1...5).map { "Result \(index).\($0): shipped the feature to every user on time, across every platform we support." }
            )
        }
        let pdf = try pdf(document)
        #expect(pdf.pageCount > 1)
        for index in 1...8 {
            let pages = (0..<pdf.pageCount).filter { (pdf.page(at: $0)?.string ?? "").contains("Result \(index).") }
            let titlePages = (0..<pdf.pageCount).filter { (pdf.page(at: $0)?.string ?? "").contains("Engineer \(index)") }
            #expect(pages.count == 1, "Engineer \(index) spans pages \(pages)")
            #expect(titlePages == pages, "Engineer \(index): title on \(titlePages), bullets on \(pages)")
        }
    }

    /// The proof link still covers the title's line when the title sits mid-line.
    @Test func proofLinkCoversTheOneLineTitle() throws {
        var document = document(.mit, certifications: SectionStyle(order: .organizationFirst, layout: .oneLine))
        document.sections[1].entries[0].proofURL = "https://learn.microsoft.com/cert"
        let pdf = try pdf(document)
        #expect(flat(pdf).contains("Microsoft, Azure AI Fundamentals"), "\(flat(pdf))")
        let page = try #require(pdf.page(at: 0))
        let title = try box("Fundamentals", in: pdf)
        #expect(page.annotations.contains { $0.url != nil && $0.bounds.contains(CGPoint(x: title.midX, y: title.midY)) })
        // Title first: the check's room opens right after the title, before ", Microsoft".
        var titleFirst = self.document(.mit, certifications: SectionStyle(layout: .oneLine))
        let plain = try box("Microsoft", in: self.pdf(titleFirst))
        titleFirst.sections[1].entries[0].proofURL = "https://learn.microsoft.com/cert"
        let marked = try self.pdf(titleFirst)
        // PDFKit reads the check's room as a space: "Azure AI Fundamentals , Microsoft".
        #expect(flat(marked).contains("Azure AI Fundamentals , Microsoft"), "\(flat(marked))")
        #expect(try box("Microsoft", in: marked).minX - plain.minX > titleFirst.format.fontSize * 0.9)
    }

    /// Employment type and work arrangement stay with the title when the order flips.
    @Test func detailsStayWithTheTitle() throws {
        var document = document(.mit, experience: SectionStyle(order: .titleFirst))
        document.format.showsEmploymentType = true
        document.sections[0].entries[0].employmentType = "Internship"
        let pdf = try pdf(document)
        #expect(flat(pdf).contains("iOS Engineer · Internship"), "\(flat(pdf))")
        #expect(try sameLine("iOS Engineer", "Internship", in: pdf))
        #expect(try !sameLine("Gojek", "Internship", in: pdf))
    }
}
