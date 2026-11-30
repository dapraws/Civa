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

    @Test func descriptionStartsNoHigherThanTheTitle() {
        let paragraphs = ["Join us", "Careers banner", "DevSecOps Engineer", "Own the pipeline.", "Footer"]
        let result = JobPostingModelReader.fields(from: answer("devsecops engineer", "", "", 1, 4), paragraphs: paragraphs)
        #expect(result.description == "DevSecOps Engineer\nOwn the pipeline.")
        // A title only inside a sentence, or below the range, moves nothing.
        let inSentence = JobPostingModelReader.fields(from: answer("Engineer", "", "", 1, 2), paragraphs: ["Intro", "We need an Engineer.", "Engineer"])
        #expect(inSentence.description == "Intro\nWe need an Engineer.")
    }

    @Test func descriptionTakesTheWholeList() {
        let paragraphs = ["Title", "Job scope:", "• Own it.", "Requirements:", "• 6 years.", "• A degree.", "How we hire", "Apply online"]
        let result = JobPostingModelReader.fields(from: answer("", "", "", 1, 3), paragraphs: paragraphs)
        #expect(result.description == "Title\nJob scope:\n• Own it.\nRequirements:\n• 6 years.\n• A degree.")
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

    @Test func navWordBeforeASeparatorIsNavigation() {
        let result = JobPostingModelReader.paragraphs(from: "Home | Jobs\nHome : Careers\nMenu | Search\nHome Care Nurse")
        #expect(result == ["Home Care Nurse"])
    }

    @Test func valuesMatchWholeWordsOnly() {
        #expect(JobPostingModelReader.fields(from: answer("", "Grab"), paragraphs: ["Grabbing the future"]).company.isEmpty)
        #expect(JobPostingModelReader.fields(from: answer("", "Grab"), paragraphs: ["© Grab 2026"]).company == "Grab")
        #expect(JobPostingModelReader.fields(from: answer("Engineer (C++)"), paragraphs: ["Engineer (C++), Jakarta"]).position == "Engineer (C++)")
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
        // Labels and place names don't decide it: the sentences do.
        #expect(JobPostingModelReader.isUsable(for: "Sampoerna\nJakarta, Indonesia\nPenempatan Jakarta Selatan\nKategori Lainnya, Tipe Kontrak\nLowongan Magang\nWe are looking for an experienced software engineer to join our team.", availability: true, supports: english))
        // Only the opening is read: an English posting with a long Indonesian tail is still English.
        let tail = String(repeating: " Kami mencari insinyur perangkat lunak yang berpengalaman.", count: 200)
        #expect(JobPostingModelReader.isUsable(for: String(repeating: "We are looking for an experienced software engineer. ", count: 40) + tail, availability: true, supports: english))
    }

    @Test func onlyASingleHeadingWins() async {
        let rules = JobPostingFields(position: "Join us and grow")
        let ask: JobPostingAsk = { _ in JobPostingAnswer(position: "DevSecOps Engineer", company: "", location: "", firstParagraph: 0, lastParagraph: 0) }
        let text = "Join us and grow\nDevSecOps Engineer"
        let one = await JobPostingModelReader.read(text: text, html: "<h1>Join us and grow</h1>", rules: rules, enabled: true, usable: true, ask: ask)
        let two = await JobPostingModelReader.read(text: text, html: "<h1>Join us and grow</h1><H1 class=\"t\">DevSecOps Engineer</H1>", rules: rules, enabled: true, usable: true, ask: ask)
        #expect(one.position == "Join us and grow")
        #expect(two.position == "DevSecOps Engineer")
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
