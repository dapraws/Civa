//
//  SectionStyleLabelsTests.swift
//  CivaTests
//
//  Created by Muhammad Darrel Prawira on 30/11/26.
//

import Testing
@testable import Civa

struct SectionStyleLabelsTests {
    @Test func popoverLabelsFollowTheKind() {
        let expected: [ResumeSection.Kind: (String, String)] = [
            .experience: ("Role", "Company"), .organizational: ("Role", "Company"),
            .education: ("Degree", "School"), .certifications: ("Name", "Issuer"),
            .achievements: ("Title", "Issuer"), .projects: ("Name", "Role"),
        ]
        for (kind, words) in expected {
            let labels = SectionStyleLabels.labels(for: kind)
            #expect(labels.title == words.0 && labels.organization == words.1)
        }
    }
}
