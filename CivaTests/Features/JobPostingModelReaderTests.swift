//
//  JobPostingModelReaderTests.swift
//  CivaTests
//
//  Created by Muhammad Darrel Prawira on 30/11/26.
//

import Foundation
import FoundationModels
import Testing
@testable import Civa

private actor Counter {
    var count = 0
    func bump() { count += 1 }
}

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
        #expect(result.position == "Senior Engineer")
        #expect(result.readWithModel)
    }

    @Test func longFirstLineIsTruncatedNotLost() {
        let result = JobPostingModelReader.paragraphs(from: String(repeating: "word ", count: 5_000))
        #expect(result.count == 1)
        #expect(result[0].count <= JobPostingModelReader.inputBudget)
        #expect(result[0].count > 1_000)
    }

    @Test func titlesStartingWithNavWordsSurvive() {
        let result = JobPostingModelReader.paragraphs(from: "Home Care Nurse\nMenu Engineer\nHome\nMenu: Food\nSign in")
        #expect(result == ["Home Care Nurse", "Menu Engineer"])
    }

    @Test func matchedValueIsTheTextsOwnSlice() {
        let result = JobPostingModelReader.fields(from: answer("senior\nengineer"), paragraphs: ["Senior", "Engineer"])
        #expect(result.position.isEmpty)
        let ok = JobPostingModelReader.fields(from: answer("", "grab holdings"), paragraphs: ["At GRAB   Holdings, we"])
        #expect(ok.company == "GRAB   Holdings")
    }

    @Test func disabledOrUnusableUsesRules() async {
        let rules = JobPostingFields(position: "Rules")
        let calls = Counter()
        let ask: JobPostingAsk = { _ in await calls.bump(); return JobPostingAnswer(position: "X", company: "", location: "", firstParagraph: 0, lastParagraph: 0) }
        let off = await JobPostingModelReader.read(text: "Role", html: nil, rules: rules, enabled: false, usable: true, ask: ask)
        let unusable = await JobPostingModelReader.read(text: "Role", html: nil, rules: rules, enabled: true, usable: false, ask: ask)
        #expect(off == rules)
        #expect(unusable == rules)
        #expect(await calls.count == 0)
    }

    @Test func thrownErrorUsesRules() async {
        struct Boom: Error {}
        let rules = JobPostingFields(position: "Rules")
        let result = await JobPostingModelReader.read(text: "Role", html: nil, rules: rules, enabled: true, usable: true) { _ in throw Boom() }
        #expect(result == rules)
        let cancelled = await JobPostingModelReader.read(text: "Role", html: nil, rules: rules, enabled: true, usable: true) { _ in throw CancellationError() }
        #expect(cancelled.isEmpty)
    }

    @Test func answerIsMergedOverRules() async {
        let rules = JobPostingFields(position: "Rules", company: "Old", location: "Jakarta")
        let result = await JobPostingModelReader.read(text: "Engineer at Grab\nJakarta", html: nil, rules: rules, enabled: true, usable: true) { _ in
            JobPostingAnswer(position: "", company: "Grab", location: "", firstParagraph: 0, lastParagraph: 0)
        }
        #expect(result.company == "Grab")
        #expect(result.location == "Jakarta")
        #expect(result.position == "Rules")
        #expect(result.readWithModel)
    }

    @Test func unsupportedLanguageUsesRules() {
        let english: (Locale.Language) -> Bool = { $0.languageCode?.identifier == "en" }
        #expect(!JobPostingModelReader.isUsable(for: "Kami mencari insinyur perangkat lunak yang berpengalaman untuk bergabung dengan tim kami di Jakarta.", availability: true, supports: english))
        #expect(JobPostingModelReader.isUsable(for: "We are looking for an experienced software engineer to join our team in Jakarta.", availability: true, supports: english))
        #expect(!JobPostingModelReader.isUsable(for: "We are looking for an engineer.", availability: false, supports: english))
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
