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

    // MARK: - Weight, color, separators, spacing

    /// The width "iOS Engineer" takes with the title in `weight`, in `font`.
    private func titleWidth(_ weight: SectionStyle.Weight, font: ResumeFormat.Font) throws -> CGFloat {
        var document = document(.classic, experience: SectionStyle(title: .init(weight: weight)))
        document.format.font = font
        return try box("iOS Engineer", in: pdf(document)).width
    }

    @Test func semiboldIsBetweenRegularAndBold() throws {
        let regular = try titleWidth(.regular, font: .helveticaNeue)
        let semibold = try titleWidth(.semibold, font: .helveticaNeue)
        let bold = try titleWidth(.bold, font: .helveticaNeue)
        #expect(regular < semibold && semibold < bold, "\(regular) \(semibold) \(bold)")
    }

    /// Fonts without a semibold face print Semibold as Bold.
    @Test(arguments: [ResumeFormat.Font.georgia, .timesNewRoman, .arial])
    func semiboldFallsBackToBold(_ font: ResumeFormat.Font) throws {
        #expect(try titleWidth(.semibold, font: font) == titleWidth(.bold, font: font))
    }

    @Test func grayTextStaysText() throws {
        let gray = SectionStyle(dates: .init(color: .gray))
        let pdf = try pdf(document(.classic, experience: gray))
        let plain = try self.pdf(document(.classic))
        #expect(flat(pdf) == flat(plain))
        let selection = try #require(pdf.findString("2024", withOptions: []).first)
        let color = try #require(selection.attributedString?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor)
        let white = try #require(color.usingColorSpace(.genericGamma22Gray)).whiteComponent
        #expect(abs(white - 0.38) < 0.02, "\(color)")
    }

    @Test func separatorsAppearInText() throws {
        let oneLine = try pdf(document(.classic, certifications: SectionStyle(layout: .oneLine, separator: .pipe)))
        #expect(flat(oneLine).contains("Azure AI Fundamentals | Microsoft"), "\(flat(oneLine))")
        let nextTo = SectionStyle(locationPlacement: .withOrganization, separator: .comma)
        let comma = try pdf(document(.mit, experience: nextTo))
        #expect(flat(comma).contains("Gojek, Jakarta, Indonesia"), "\(flat(comma))")
        #expect(!flat(comma).contains("Gojek ·"), "\(flat(comma))")
    }

    /// One-line Achievements and Certifications sit tight like skills; two-line entries keep the
    /// entry spacing.
    @Test func tightOnlyForOneLineAchievementsAndCertifications() throws {
        func tops(_ layout: SectionStyle.Layout, gap: Double) throws -> [CGFloat] {
            var document = document(.classic, certifications: SectionStyle(layout: layout))
            document.sections[1].entries = (1...3).map {
                ResumeEntry(title: "Certificate \($0)", subtitle: "Issuer", dates: "2025")
            }
            var second = document.sections[0].entries[0]
            second.title = "Android Engineer"
            document.sections[0].entries.append(second)
            document.sections.reverse()
            document.format.entrySpacing = gap
            let pdf = try pdf(document)
            return try ["Certificate 1", "Certificate 2", "Certificate 3", "iOS Engineer", "Android Engineer"]
                .map { try box($0, in: pdf).maxY }
        }
        func distances(_ tops: [CGFloat]) -> [CGFloat] { [tops[0] - tops[1], tops[1] - tops[2], tops[3] - tops[4]] }
        let tight = try distances(tops(.oneLine, gap: 0))
        let spaced = try distances(tops(.oneLine, gap: 10))
        #expect(abs(tight[0] - spaced[0]) < 0.5 && abs(tight[1] - spaced[1]) < 0.5, "\(tight) \(spaced)")
        #expect(abs(spaced[2] - tight[2] - 10) < 0.5, "\(tight) \(spaced)")
        // Two lines: certifications keep the entry spacing.
        let twoLines = try distances(tops(.twoLines, gap: 10))
        let twoLinesTight = try distances(tops(.twoLines, gap: 0))
        #expect(abs(twoLines[0] - twoLinesTight[0] - 10) < 0.5, "\(twoLines) \(twoLinesTight)")
    }

    /// Tight only when the entry above has no bullets.
    @Test func bulletsKeepTheGapAboveTheNextOneLineEntry() throws {
        func gap(bullet: String?, spacing: Double) throws -> CGFloat {
            var document = document(.classic, certifications: SectionStyle(layout: .oneLine))
            document.sections[1].entries = (1...2).map {
                ResumeEntry(title: "Certificate \($0)", subtitle: "Issuer", dates: "2025")
            }
            if let bullet { document.sections[1].entries[0].bullets = [bullet] }
            document.format.entrySpacing = spacing
            let pdf = try pdf(document)
            return try box("Certificate 1", in: pdf).maxY - box("Certificate 2", in: pdf).maxY
        }
        // With a bullet above, the entry spacing applies; without one it stays tight.
        let bulleted = try gap(bullet: "Passed with distinction", spacing: 10) - gap(bullet: "Passed with distinction", spacing: 0)
        let plain = try gap(bullet: nil, spacing: 10) - gap(bullet: nil, spacing: 0)
        #expect(abs(bulleted - 10) < 0.5 && abs(plain) < 0.5, "\(bulleted) \(plain)")
    }

    /// The right column joins location and dates with the chosen separator.
    @Test(arguments: [(SectionStyle.Separator.pipe, "|"), (.comma, ","), (.dash, "·")])
    func rightColumnUsesTheSeparator(_ separator: SectionStyle.Separator, _ mark: String) throws {
        let style = SectionStyle(order: .titleFirst, locationPlacement: .right, layout: .oneLine, separator: separator)
        let pdf = try pdf(document(.classic, experience: style))
        let text = flat(pdf)
        // A dash keeps the middot in the right column: date ranges already use one.
        let right = separator == .dash ? " · " : separator.text
        #expect(text.contains("Jakarta, Indonesia\(right)2024 – Present") || text.contains("\(mark) 2024 – Present"), "\(text)")
        if separator != .middot { #expect(separator == .dash || !text.contains("· 2024"), "\(text)") }
        if separator == .dash { #expect(!text.contains("Indonesia – 2024"), "\(text)") }
        // By position too: PDFKit may pull right-column runs out of their line.
        let page = try #require(pdf.page(at: 0))
        let marks = pdf.findString(mark, withOptions: []).map { $0.bounds(for: page) }
        let indonesia = try box("Indonesia", in: pdf)
        let year = try box("2024", in: pdf)
        #expect(marks.contains { abs($0.midY - year.midY) < 2 && $0.minX >= indonesia.maxX - 0.5 && $0.maxX <= year.minX + 0.5 }, "\(marks) \(indonesia) \(year)")
    }
}
