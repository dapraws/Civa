//
//  JobPostingPageTests.swift
//  CivaTests
//
//  Created by Muhammad Darrel Prawira on 29/11/26.
//

import Foundation
import Testing
@testable import Civa

struct JobPostingPageTests {
    @Test func plainTextKeepsParagraphsAndBullets() {
        #expect(JobPostingReader.plainText(fromHTML: "<p>Build &amp; ship</p><ul><li>Swift</li><li>SwiftUI</li></ul>")
                == "Build & ship\n\n• Swift\n• SwiftUI")
        #expect(JobPostingReader.plainText(fromHTML: "&lt;p&gt;Build &amp;amp; ship&lt;/p&gt;") == "Build & ship")
        #expect(JobPostingReader.plainText(fromHTML: "<style>p{}</style>Fish&#38;chips &#x26; <b>more</b><script>x()</script>") == "Fish&chips & more")
    }

    private func ldPage(_ json: String) -> String {
        "<html><head><script type=\"application/ld+json\">\(json)</script></head></html>"
    }

    @Test func readsJSONLDShapes() {
        let posting = """
        {"@type":"JobPosting","title":"iOS Engineer","hiringOrganization":{"@type":"Organization","name":"Acme"},
         "jobLocation":{"address":{"addressLocality":"Jakarta","addressRegion":"DKI Jakarta","addressCountry":{"name":"Indonesia"}}},
         "description":"<p>Build apps</p>"}
        """
        let shapes = [posting, "[{\"@type\":\"WebSite\"},\(posting)]", "{\"@graph\":[{\"@type\":\"Organization\"},\(posting)]}",
                      posting.replacingOccurrences(of: "\"JobPosting\"", with: "[\"Thing\",\"JobPosting\"]")]
        for shape in shapes {
            let fields = JobPostingReader.fields(fromPage: ldPage(shape))
            #expect(fields == JobPostingFields(position: "iOS Engineer", company: "Acme",
                                               location: "Jakarta, DKI Jakarta, Indonesia", description: "Build apps"))
        }
    }

    @Test func jsonLDTextIsEntityDecoded() {
        let fields = JobPostingReader.fields(fromPage: ldPage(#"{"@type":"JobPosting","title":"R&amp;D Engineer","hiringOrganization":"Smith &amp; Co"}"#))
        #expect(fields.position == "R&D Engineer")
        #expect(fields.company == "Smith & Co")
    }

    @Test func encodedScriptTypeIsRead() {
        for type in ["application/ld&#x2B;json", "application/ld&#43;json", "APPLICATION/LD+JSON"] {
            let html = #"<script type="\#(type)">{"@type":"JobPosting","title":"iOS Engineer","hiringOrganization":{"name":"Acme"}}</script>"#
            #expect(JobPostingReader.fields(fromPage: html).company == "Acme", "\(type)")
        }
    }

    @Test func siteNameFillsAMissingCompany() {
        let jsonLD = #"<meta property="og:site_name" content="Acme Careers"><script type="application/ld+json">{"@type":"JobPosting","title":"iOS Engineer","hiringOrganization":{"name":""}}</script>"#
        #expect(JobPostingReader.fields(fromPage: jsonLD).company == "Acme")
        let titleOnly = #"<meta property="og:site_name" content="Acme Jobs"><title>iOS Engineer</title>"#
        let fields = JobPostingReader.fields(fromPage: titleOnly)
        #expect(fields.position == "iOS Engineer")
        #expect(fields.company == "Acme")
        // A job board's own name is never the employer.
        #expect(JobPostingReader.fields(fromPage: #"<meta property="og:site_name" content="LinkedIn"><title>iOS Engineer</title>"#).company == "")
    }

    @Test func remoteWhenNoAddress() {
        let page = ldPage(#"{"@type":"JobPosting","title":"iOS Engineer","hiringOrganization":"Acme","jobLocationType":"TELECOMMUTE"}"#)
        let fields = JobPostingReader.fields(fromPage: page)
        #expect(fields.location == "Remote")
        #expect(fields.company == "Acme")
    }

    @Test func titleFallback() {
        let linkedIn = JobPostingReader.fields(fromPage: "<title>Gojek hiring iOS Engineer in Jakarta, Indonesia | LinkedIn</title>")
        #expect(linkedIn == JobPostingFields(position: "iOS Engineer", company: "Gojek", location: "Jakarta, Indonesia", fromTitleOnly: true))
        let dash = JobPostingReader.fields(fromPage: "<title>iOS Engineer - Acme</title>")
        #expect(dash == JobPostingFields(position: "iOS Engineer", company: "Acme", location: "", fromTitleOnly: true))
        let ogFirst = JobPostingReader.fields(fromPage: #"<title>Careers</title><meta property="og:title" content="iOS Engineer | Acme &amp; Co | Glints">"#)
        #expect(ogFirst.position == "iOS Engineer")
        #expect(ogFirst.company == "Acme & Co")
        #expect(JobPostingReader.fields(fromPage: "<title>Just a moment...</title>").isEmpty)
        #expect(JobPostingReader.fields(fromPage: "<html></html>").isEmpty)
    }

    struct Page: CustomTestStringConvertible, Sendable {
        var name: String
        var position: String
        var company: String
        var location: String
        var hasDescription: Bool
        var fromTitleOnly = false
        var testDescription: String { name }
    }

    static let pages = [
        Page(name: "greenhouse", position: "Abuse Investigator", company: "Stripe", location: "Atlanta, US", hasDescription: true),
        Page(name: "lever", position: "Administrative Business Partner", company: "Palantir Technologies", location: "Singapore", hasDescription: true),
        Page(name: "workday", position: "CAD Engineer", company: "IN01 NVIDIA Graphics Bengaluru", location: "India, Bengaluru", hasDescription: true),
        // Grab writes the script type as "application/ld&#x2B;json".
        Page(name: "grab", position: "Senior TechOps & Release Automation Engineer", company: "Grab", location: "Jakarta, Indonesia", hasDescription: true),
        // PMI's JobPosting leaves the company name empty: the site name fills it.
        Page(name: "pmi", position: "Sampoerna Internship Program - Data, Insights & Analytics Intern", company: "Philip Morris International", location: "Jakarta, Indonesia", hasDescription: true),
        // Traveloka's page has only a <title>.
        Page(name: "traveloka", position: "DevSecOps Engineer", company: "", location: "", hasDescription: false, fromTitleOnly: true),
        // JobStreet and Kalibrr serve the page without JobPosting data: only the title is read.
        Page(name: "jobstreet", position: "CREW OUTLET GEPREKINAJA PINANG TANGERANG", company: "", location: "Tangerang District, Banten", hasDescription: false, fromTitleOnly: true),
        Page(name: "kalibrr", position: "iOS Developer Prodia Digital", company: "PT Prodia Widyahusada Tbk. (Prodia)", location: "", hasDescription: false, fromTitleOnly: true),
        Page(name: "linkedin-guest", position: "Senior Software Engineer, iOS - Consumer Experience", company: "Grab", location: "Jakarta Metropolitan Area", hasDescription: false, fromTitleOnly: true),
        Page(name: "no-jsonld", position: "QA Engineer Webdriver io", company: "Dans Multi Pro", location: "", hasDescription: false, fromTitleOnly: true),
    ]

    private func html(_ name: String) throws -> String {
        let url = try #require(Bundle(for: FixtureToken.self).url(forResource: "job-page-\(name)", withExtension: "html"))
        return try String(contentsOf: url, encoding: .utf8)
    }

    @Test(arguments: pages) func realPages(_ page: Page) throws {
        let fields = JobPostingReader.fields(fromPage: try html(page.name))
        #expect(fields.position == page.position)
        #expect(fields.company == page.company)
        #expect(fields.location == page.location)
        #expect(fields.fromTitleOnly == page.fromTitleOnly)
        if page.hasDescription {
            #expect(fields.description.count > 200)
            #expect(!fields.description.contains("<"))
        } else {
            #expect(fields.description.isEmpty)
        }
    }

    /// Glints answers this client with a "Firewall" wall: nothing to read, so nothing is filled.
    @Test func blockedPageFillsNothing() throws {
        #expect(JobPostingReader.fields(fromPage: try html("glints")).isEmpty)
    }
}
