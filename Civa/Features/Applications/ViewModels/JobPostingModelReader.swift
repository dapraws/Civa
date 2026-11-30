//
//  JobPostingModelReader.swift
//  Civa
//
//  Created by Muhammad Darrel Prawira on 30/11/26.
//

import Foundation
import FoundationModels

/// What the on-device model returns for a pasted job posting (spec 5.3).
@Generable
nonisolated struct JobPostingAnswer: Equatable {
    @Guide(description: "The job title exactly as written in the text, or an empty string if it is not there.")
    var position: String
    @Guide(description: "The hiring company exactly as written in the text, or an empty string if it is not there.")
    var company: String
    @Guide(description: "The job location exactly as written in the text, or an empty string if it is not there.")
    var location: String
    @Guide(description: "The number of the first paragraph of the posting itself (the role, not site navigation).")
    var firstParagraph: Int
    @Guide(description: "The number of the last paragraph of the posting itself (requirements or benefits, not footers, similar jobs or hiring steps).")
    var lastParagraph: Int
}

/// The pure layer around the model (spec 5.2 and 5.4): numbered paragraphs in, fields out.
nonisolated enum JobPostingModelReader {
    // ponytail: character estimate (about 2,400 tokens); measure with tokenCount on 26.4+ if answers get cut.
    static let inputBudget = 9_000

    /// Non-empty lines without invisibles or navigation, from the start until the budget is reached.
    static func paragraphs(from text: String, budget: Int = inputBudget) -> [String] {
        var kept: [String] = []
        var total = 0
        for raw in text.withoutInvisibles.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !isNavigation(line) else { continue }
            guard total + line.count <= budget else { break }
            kept.append(line)
            total += line.count
        }
        return kept
    }

    private static func isNavigation(_ line: String) -> Bool {
        if line.allSatisfy({ "*•·-–—|>".contains($0) || $0.isWhitespace }) { return true }
        let lower = line.lowercased()
        return line.count <= 40 && JobPostingReader.navPrefixes.contains(where: lower.hasPrefix)
    }

    static func prompt(for paragraphs: [String]) -> String {
        paragraphs.enumerated().map { "[\($0.offset + 1)] \($0.element)" }.joined(separator: "\n")
    }

    static func fields(from answer: JobPostingAnswer, paragraphs: [String]) -> JobPostingFields {
        let haystack = normalized(paragraphs.joined(separator: "\n"))
        func kept(_ value: String) -> String {
            let text = value.withoutInvisibles.trimmingCharacters(in: .whitespacesAndNewlines)
            return !text.isEmpty && haystack.contains(normalized(text)) ? text : ""
        }
        var found = JobPostingFields(position: kept(answer.position), company: kept(answer.company), location: kept(answer.location))
        let (first, last) = (answer.firstParagraph, answer.lastParagraph)
        if first >= 1, first <= last, last <= paragraphs.count, !(paragraphs.count >= 6 && last - first < 1) {
            found.description = paragraphs[(first - 1)..<last].joined(separator: "\n")
        }
        found.readWithModel = !found.isEmpty
        return found
    }

    /// The model's fields, gaps filled from the rules; the paste's own heading wins for the position.
    static func merged(_ model: JobPostingFields, over rules: JobPostingFields, headingPosition: String?) -> JobPostingFields {
        var result = model
        if result.position.isEmpty { result.position = rules.position }
        if result.company.isEmpty { result.company = rules.company }
        if result.location.isEmpty { result.location = rules.location }
        if result.description.isEmpty { result.description = rules.description }
        if let heading = headingPosition, !heading.isEmpty { result.position = heading }
        return result
    }

    private static func normalized(_ text: String) -> String {
        text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
