//
//  OrganizationLinkTests.swift
//  CivaTests
//
//  Created by Muhammad Darrel Prawira on 03/12/26.
//

import SwiftData
import Testing
@testable import Civa

@MainActor
struct OrganizationLinkTests {
    @Test func websiteNormalizes() {
        #expect(Organization.domain(fromWebsite: "https://www.Gojek.com/id") == "gojek.com")
        #expect(Organization.domain(fromWebsite: " gojek.com ") == "gojek.com")
        #expect(Organization.domain(fromWebsite: "careers.grab.com") == "careers.grab.com")
        #expect(Organization.domain(fromWebsite: "hello") == nil)
        #expect(Organization.domain(fromWebsite: "") == nil)
        #expect(Organization.domain(fromWebsite: "not a site.com") == nil)
    }

    @Test func linkReplacesExistingDomain() throws {
        let container = try ModelContainer.civa(inMemory: true)
        let context = container.mainContext
        context.insert(Organization(name: "PT Gojek Indonesia", domain: "a.com"))
        try context.save()

        Organization.link("  pt gojek indonesia ", to: "gojek.com", in: context)
        let all = try context.fetch(FetchDescriptor<Organization>())
        #expect(all.count == 1)
        #expect(all.first?.domain == "gojek.com")

        Organization.link("Grab Indonesia", to: "grab.com", in: context)
        let grab = try context.fetch(FetchDescriptor<Organization>()).first { $0.key == "grab indonesia" }
        #expect(grab?.domain == "grab.com")
    }
}
