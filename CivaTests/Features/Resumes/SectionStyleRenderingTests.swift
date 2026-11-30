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
    /// this fails, today's output is written next to the test run for a diff.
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
}
