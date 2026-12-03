//
//  Organization.swift
//  Civa
//
//  Created by Muhammad Darrel Prawira on 06/11/26.
//

import Foundation
import SwiftData

/// The website picked for a company or school name, used to show its logo. Matched by name,
/// so one pick shows the logo in Experience, Education, and Applications alike.
@Model
nonisolated final class Organization {
    #Unique<Organization>([\.key])

    /// The name, trimmed and lowercased.
    var key: String
    var name: String
    var domain: String

    init(name: String, domain: String) {
        self.key = Organization.key(for: name)
        self.name = name
        self.domain = domain
    }

    static func key(for name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

extension Organization {
    /// Points `name` at `domain`, replacing an earlier pick for the same name.
    @MainActor static func link(_ name: String, to domain: String, in context: ModelContext) {
        let key = key(for: name)
        if let existing = try? context.fetch(FetchDescriptor<Organization>(predicate: #Predicate { $0.key == key })).first {
            existing.domain = domain
        } else {
            context.insert(Organization(name: name.trimmingCharacters(in: .whitespacesAndNewlines), domain: domain))
        }
    }

    /// The bare host of a typed website ("https://www.Gojek.com/id" → "gojek.com"), or nil when it isn't one.
    static func domain(fromWebsite text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains(" "),
              let host = URL(string: trimmed.contains("://") ? trimmed : "https://\(trimmed)")?.host()?.lowercased(),
              host.contains("."), !host.hasPrefix("."), !host.hasSuffix(".")
        else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}
