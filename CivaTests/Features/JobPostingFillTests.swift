//
//  JobPostingFillTests.swift
//  CivaTests
//
//  Created by Muhammad Darrel Prawira on 29/11/26.
//

import Foundation
import Testing
@testable import Civa

/// Answers every request by its path, so tests running side by side don't share state.
final class FetchStub: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var responses: [String: (status: Int, mime: String, body: Data)] = [:]

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let stub = Self.responses[request.url?.path ?? ""] ?? (404, "text/html", Data())
        let response = HTTPURLResponse(url: request.url!, statusCode: stub.status, httpVersion: nil,
                                       headerFields: ["Content-Type": stub.mime])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: stub.body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

struct JobPostingFillTests {
    @Test func onlyOneWebLinkIsALink() {
        #expect(JobPostingInput.classify("  https://jobs.example.com/123?ref=x  ")
                == .link(URL(string: "https://jobs.example.com/123?ref=x")!))
        for text in ["file:///etc/hosts", "javascript:alert(1)", "mailto:a@b.c", "https://a.com https://b.com",
                     "Apply at https://a.com/job", "https://"] {
            #expect(JobPostingInput.classify(text) == .text(text.trimmingCharacters(in: .whitespacesAndNewlines)), "\(text)")
        }
    }

    @Test func typedFieldsStay() {
        let application = JobApplication(company: "", position: "Mine")
        let filled = application.fillEmptyFields(from: JobPostingFields(position: "Theirs", company: "Acme"))
        #expect(application.position == "Mine")
        #expect(application.company == "Acme")
        #expect(filled == ["Company"])
    }

    @Test func messagesMatchTheCase() {
        let all = JobPostingFields(position: "P", company: "C", location: "L", description: "D")
        #expect(JobPostingFill.message(filled: ["Position", "Company", "Location", "Description"], fields: all, locale: Locale(identifier: "en_GB"))
                == "Filled Position, Company, Location and Description. Check them before saving.")
        #expect(JobPostingFill.message(filled: ["Position"], fields: all) == "Filled Position. Check them before saving.")
        let title = JobPostingFields(position: "P", company: "C", fromTitleOnly: true)
        #expect(JobPostingFill.message(filled: ["Position", "Company"], fields: title, locale: Locale(identifier: "en_GB"))
                == "Filled Position and Company from the page title. Paste the posting here to add the description.")
        #expect(JobPostingFill.message(filled: [], fields: JobPostingFields())
                == "Couldn't read this job page. The link is saved; paste the posting here to fill the rest.")
        #expect(JobPostingFill.message(filled: [], fields: JobPostingFields(position: "P"))
                == "Nothing to fill: these fields already have text.")
        // Fill Empty Fields on a saved application has no box to paste into.
        #expect(JobPostingFill.message(filled: ["Position", "Company"], fields: title, hasBox: false, locale: Locale(identifier: "en_GB"))
                == "Filled Position and Company from the page title.")
        #expect(JobPostingFill.message(filled: [], fields: JobPostingFields(), hasBox: false) == "Couldn't read this job page.")
        #expect(JobPostingFill.message(filled: ["Position"], fields: all, hasBox: false) == "Filled Position. Check them before saving.")
    }

    @Test func messageNamesAppleIntelligence() {
        let model = JobPostingFields(position: "P", company: "C", readWithModel: true)
        let gb = Locale(identifier: "en_GB")
        #expect(JobPostingFill.message(filled: ["Position", "Company"], fields: model, locale: gb)
                == "Filled Position and Company with Apple Intelligence. Check them before saving.")
        #expect(JobPostingFill.message(filled: ["Position", "Company"], fields: model, hasBox: false, locale: gb)
                == "Filled Position and Company with Apple Intelligence.")
    }

    @Test func fetcherRefusesNonPages() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FetchStub.self]
        let session = URLSession(configuration: configuration)
        FetchStub.responses["/pdf"] = (200, "application/pdf", Data("x".utf8))
        FetchStub.responses["/gone"] = (404, "text/html", Data())
        FetchStub.responses["/ok"] = (200, "text/html; charset=utf-8", Data("<title>x</title>".utf8))
        FetchStub.responses["/big"] = (200, "text/html", Data(count: 5_000_001))

        await #expect(throws: JobPostingFetcher.Failure.notAPage) {
            try await JobPostingFetcher.page(at: URL(string: "https://e.com/pdf")!, session: session)
        }
        await #expect(throws: JobPostingFetcher.Failure.status(404)) {
            try await JobPostingFetcher.page(at: URL(string: "https://e.com/gone")!, session: session)
        }
        await #expect(throws: JobPostingFetcher.Failure.tooLarge) {
            try await JobPostingFetcher.page(at: URL(string: "https://e.com/big")!, session: session)
        }
        let html = try await JobPostingFetcher.page(at: URL(string: "https://e.com/ok")!, session: session)
        #expect(html == "<title>x</title>")
    }
}
