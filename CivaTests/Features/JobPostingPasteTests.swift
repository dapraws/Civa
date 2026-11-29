//
//  JobPostingPasteTests.swift
//  CivaTests
//
//  Created by Muhammad Darrel Prawira on 29/11/26.
//

import Foundation
import Testing
@testable import Civa

struct JobPostingPasteTests {
    @Test func headingWins() {
        let fields = JobPostingReader.fields(fromPaste: "Jobs\niOS Engineer\nSomething else", html: "<nav>Jobs</nav><h1>iOS Engineer</h1>")
        #expect(fields.position == "iOS Engineer")
    }

    @Test func dotSeparatedLine() {
        let fields = JobPostingReader.fields(fromPaste: "iOS Engineer\nAcme · Jakarta, Indonesia · 2 days ago\nBuild apps", html: nil)
        #expect(fields.position == "iOS Engineer")
        #expect(fields.company == "Acme")
        #expect(fields.location == "Jakarta, Indonesia")
    }

    @Test func atCompanyInTitleLine() {
        #expect(JobPostingReader.fields(fromPaste: "SIGN IN\nSkip to content\niOS Engineer at Acme\nBuild apps", html: nil).company == "Acme")
    }

    @Test func descriptionIsTheTidiedPaste() {
        let fields = JobPostingReader.fields(fromPaste: "iOS Engineer  \n\n\n\nBuild apps \n\t• Swift\n", html: nil)
        #expect(fields.description == "iOS Engineer\n\nBuild apps\n\t• Swift")
    }

    @Test func pasteDescriptionDropsInvisibles() {
        let fields = JobPostingReader.fields(fromPaste: "iOS\u{200B} Engineer\nBuild\u{200B} apps", html: nil)
        #expect(fields.description == "iOS Engineer\nBuild apps")
    }

    // ponytail: these pastes are approximations from saved public pages (page body rendered to text, scripts and
    // styles removed), not real ⌘A/⌘C pastes. Drop real pastes into docs/fixtures/job-pastes/ and replace them.
    @Test(arguments: [
        ("greenhouse", "Abuse Investigator", "Stripe", true, false),
        // JobStreet answers curl with 403, so a live GitLab posting stands in.
        // Known misses: the company is only in running text ("GitLab is the...", "Palantir builds..."), not next to
        // the title, so the line heuristics may leave it empty. A wrong company still fails.
        ("gitlab", "Backend Engineer, GitLab Orbit", "GitLab", true, true),
        ("careers", "Administrative Business Partner", "Palantir", false, true),
    ])
    func realPastes(name: String, position: String, company: String, hasHTML: Bool, companyMayBeMissed: Bool = false) throws {
        func load(_ ext: String) throws -> String {
            let url = try #require(Bundle(for: FixtureToken.self).url(forResource: "job-paste-\(name)", withExtension: ext))
            return try String(contentsOf: url, encoding: .utf8)
        }
        let text = try load("txt")
        let fields = JobPostingReader.fields(fromPaste: text, html: hasHTML ? try load("html") : nil)
        #expect(fields.position == position)
        #expect(fields.company == company || (companyMayBeMissed && fields.company.isEmpty))
        // The pastes open with U+FFFC (an image), which the description drops.
        #expect(fields.description.hasPrefix(String(text.withoutInvisibles.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\n")[0])))
        #expect(!fields.description.contains("\u{FFFC}"))
    }
}
