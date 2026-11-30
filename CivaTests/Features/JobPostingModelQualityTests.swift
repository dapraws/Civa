//
//  JobPostingModelQualityTests.swift
//  CivaTests
//
//  Created by Muhammad Darrel Prawira on 30/11/26.
//

import Foundation
import FoundationModels
import Testing
@testable import Civa

/// One real posting and what a person reads on it (spec 5.9).
struct RealPosting: Sendable, CustomTestStringConvertible {
    let name: String
    let hasHTML: Bool
    let position: String
    /// A whole-match pattern: PMI's company may be written as Sampoerna or Philip Morris.
    let company: String
    let location: String
    /// Sentences of the posting itself (role, tasks, requirements), which the description must keep.
    let postingSentences: [String]
    /// Lines from the page around the posting (menus, videos, team, steps, footer), which it must leave out.
    let pageLines: [String]

    var testDescription: String { name }
}

/// What the model answered, or the error it threw, for the failure messages.
private actor AnswerBox {
    var said = "no call"
    func keep(_ said: String) { self.said = said }
}

/// The real on-device model on three full job pages, through Fill's own path. Runs only where the model is
/// available; its result decides `JobPostingModelReader.enabledByDefault` (the 3-of-3 bar in spec 5.9).
/// Last result (2026-11-30): Grab keeps its video and team sections, PMI's company comes back as "PMI".
/// Remove `.disabled` to measure again after tuning.
@Suite(.serialized)
struct JobPostingModelQualityTests {
    // The pmi paste is the user's real copy (links reduced to their text): the saved page builds the
    // posting in the browser, so its body has no posting to derive from, and there is no HTML flavor.
    static let postings = [
        RealPosting(name: "grab", hasHTML: true, position: "Senior TechOps & Release Automation Engineer", company: "Grab",
                    location: "Jakarta, Indonesia", postingSentences: ["Manage end-to-end DevHome operations"],
                    pageLines: ["Grab does not accept unsolicited resumes", "Play video", "Meet the Engineering team"]),
        RealPosting(name: "pmi", hasHTML: false, position: "Sampoerna Internship Program - Data, Insights & Analytics Intern",
                    company: ".*(Sampoerna|Philip Morris).*", location: "Jakarta, Indonesia",
                    postingSentences: ["Support the collection, organization, and analysis of data"],
                    pageLines: ["Sign up to receive job alerts", "Digital Interview"]),
        RealPosting(name: "traveloka", hasHTML: true, position: "DevSecOps Engineer", company: "Traveloka",
                    location: "BSD City, Indonesia", postingSentences: ["Own and drive the most complex, highest-impact SDLC security programs",
                                       "You have at least 6 years of relevant experience in DevSecOps"],
                    pageLines: ["Be advised that Traveloka maintains a structured recruitment process",
                                "Join Traveloka and channel your passion into a rewarding career"]),
    ]

    @Test(.enabled(if: SystemLanguageModel.default.isAvailable), .disabled("below the 3-of-3 bar; see TECHNICAL.md"), arguments: postings)
    func modelReadsRealPosting(_ posting: RealPosting) async throws {
        func load(_ ext: String) throws -> String {
            let url = try #require(Bundle(for: FixtureToken.self).url(forResource: "job-paste-\(posting.name)-full", withExtension: ext))
            return try String(contentsOf: url, encoding: .utf8)
        }
        let text = try load("txt")
        let html = posting.hasHTML ? try load("html") : nil
        let box = AnswerBox()
        let fields = await JobPostingModelReader.read(
            text: text, html: html, rules: JobPostingReader.fields(fromPaste: text, html: html),
            enabled: true, usable: JobPostingModelReader.isUsable(for: text)
        ) { paragraphs in
            do {
                let answer = try await JobPostingModelReader.modelAsk(paragraphs)
                await box.keep(String(describing: answer))
                return answer
            } catch {
                await box.keep(String(describing: error))
                throw error
            }
        }
        let answer = await box.said
        #expect(fields.readWithModel, "\(answer)")
        #expect(fields.position == posting.position, "\(answer)")
        #expect(fields.company.wholeMatch(of: try Regex(posting.company)) != nil, "\(fields.company) — \(answer)")
        #expect(fields.location == posting.location, "\(answer)")
        for sentence in posting.postingSentences {
            #expect(fields.description.contains(sentence), "\(answer)")
        }
        for line in posting.pageLines {
            #expect(!fields.description.contains(line), "\(answer)")
        }
    }
}
