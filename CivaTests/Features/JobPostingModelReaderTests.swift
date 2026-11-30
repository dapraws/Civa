//
//  JobPostingModelReaderTests.swift
//  CivaTests
//
//  Created by Muhammad Darrel Prawira on 30/11/26.
//

import Testing
@testable import Civa

struct JobPostingModelReaderTests {
    private func answer(_ position: String = "", _ company: String = "", _ location: String = "", _ first: Int = 0, _ last: Int = 0) -> JobPostingAnswer {
        JobPostingAnswer(position: position, company: company, location: location, firstParagraph: first, lastParagraph: last)
    }

    @Test func navigationLinesAreDropped() {
        let text = "Skip to main content\n* \nLife at Grab\nSenior Engineer\nLocation Jakarta, Indonesia\nWe build things."
        let result = JobPostingModelReader.paragraphs(from: text)
        #expect(!result.contains("Skip to main content"))
        #expect(!result.contains { $0.hasPrefix("*") })
        #expect(result.contains("Location Jakarta, Indonesia"))
        #expect(result.contains("We build things."))
    }

    @Test func longPasteStaysInBudget() {
        let text = (["Role title"] + Array(repeating: "Similar job title here", count: 2_000)).joined(separator: "\n")
        let result = JobPostingModelReader.paragraphs(from: text)
        #expect(result.first == "Role title")
        #expect(result.reduce(0) { $0 + $1.count } <= JobPostingModelReader.inputBudget)
        #expect(result.count < 2_000)
    }

    @Test func promptNumbersFromOne() {
        #expect(JobPostingModelReader.prompt(for: ["a", "b"]) == "[1] a\n[2] b")
    }

    @Test func rangeBecomesOriginalParagraphs() {
        let result = JobPostingModelReader.fields(from: answer("", "", "", 2, 3), paragraphs: ["Nav", "Role text.", "Tasks text.", "Footer"])
        #expect(result.description == "Role text.\nTasks text.")
    }

    @Test func invalidRangesGiveNoDescription() {
        let paragraphs = ["a", "b", "c"]
        for (first, last) in [(0, 1), (3, 2), (2, 99)] {
            #expect(JobPostingModelReader.fields(from: answer("", "", "", first, last), paragraphs: paragraphs).description.isEmpty)
        }
        let many = (1...8).map { "line \($0)" }
        #expect(JobPostingModelReader.fields(from: answer("", "", "", 4, 4), paragraphs: many).description.isEmpty)
    }

    @Test func valuesNotInTheTextAreDropped() {
        let result = JobPostingModelReader.fields(from: answer(" senior  engineer ", "Gojek"), paragraphs: ["Grab", "Senior Engineer"])
        #expect(result.company.isEmpty)
        #expect(result.position == "senior  engineer")
        #expect(result.readWithModel)
    }

    @Test func mergeFillsGapsAndHeadingWins() {
        let model = JobPostingFields(position: "A", company: "", readWithModel: true)
        let rules = JobPostingFields(position: "B", company: "Grab")
        let result = JobPostingModelReader.merged(model, over: rules, headingPosition: "C")
        #expect(result.position == "C")
        #expect(result.company == "Grab")
        #expect(result.readWithModel)
    }
}
