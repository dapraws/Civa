//
//  JobPostingModelReader.swift
//  Civa
//
//  Created by Muhammad Darrel Prawira on 30/11/26.
//

import Foundation
import FoundationModels
import NaturalLanguage

/// What the on-device model returns for a pasted job posting (spec 5.3).
@Generable
nonisolated struct JobPostingAnswer: Equatable {
    @Guide(description: "The full job title exactly as written in the text, not shortened, or an empty string if it is not there.")
    var position: String
    @Guide(description: "The hiring company's full name as written in the text rather than an abbreviation, or an empty string if it is not there.")
    var company: String
    @Guide(description: "The job location exactly as written in the text, or an empty string if it is not there.")
    var location: String
    @Guide(description: "The number of the first paragraph of the posting itself (the role, not site navigation).")
    var firstParagraph: Int
    @Guide(description: "The number of the last paragraph of the posting itself: the end of its last section of responsibilities, requirements, skills or benefits, not footers, job alerts, similar jobs or hiring steps.")
    var lastParagraph: Int
}

typealias JobPostingAsk = @Sendable ([String]) async throws -> JobPostingAnswer

/// The pure layer around the model (spec 5.2 and 5.4): numbered paragraphs in, fields out.
nonisolated enum JobPostingModelReader {
    static let settingKey = "ReadJobPostingsWithAppleIntelligence"
    /// Off: the model missed the 3-of-3 check in JobPostingModelQualityTests (spec 5.9, 2026-11-30).
    static let enabledByDefault = false
    // ponytail: character estimate (about 2,400 tokens); measure with tokenCount on 26.4+ if answers get cut.
    static let inputBudget = 9_000

    /// Non-empty lines without invisibles or navigation, from the start until the budget is reached.
    static func paragraphs(from text: String, budget: Int = inputBudget) -> [String] {
        var kept: [String] = []
        var total = 0
        for raw in text.withoutInvisibles.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !isNavigation(line) else { continue }
            // ponytail: a line over the budget is cut to fit and ends the list; split by sentence if answers need the tail.
            let room = budget - total
            guard room > 0 else { break }
            kept.append(String(line.prefix(room)))
            total += min(line.count, room)
            if line.count >= room { break }
        }
        return kept
    }

    private static func isNavigation(_ line: String) -> Bool {
        if line.allSatisfy({ "*•·-–—|>".contains($0) || $0.isWhitespace }) { return true }
        let lower = line.lowercased()
        guard line.count <= 40 else { return false }
        return JobPostingReader.navPrefixes.contains { prefix in
            guard lower.hasPrefix(prefix) else { return false }
            let rest = lower.dropFirst(prefix.count)
            guard let next = rest.first else { return true }
            // "Home Care Nurse" and "Menu Engineer" are titles; "Home | Jobs" and "Sign in to apply" are navigation.
            if prefix.contains(" ") { return !next.isLetter }
            let after = rest.drop(while: \.isWhitespace).first
            return !next.isLetter && (!next.isWhitespace || after == "|" || after == ":")
        }
    }

    static func prompt(for paragraphs: [String]) -> String {
        paragraphs.enumerated().map { "[\($0.offset + 1)] \($0.element)" }.joined(separator: "\n")
    }

    static func fields(from answer: JobPostingAnswer, paragraphs: [String]) -> JobPostingFields {
        /// The text's own slice for the value (its casing and spacing), within one paragraph.
        func kept(_ value: String) -> String {
            let words = value.withoutInvisibles.split(whereSeparator: \.isWhitespace).map { NSRegularExpression.escapedPattern(for: String($0)) }
            // Whole words only: "Grab" is not in "Grabbing".
            let whole = "(?<![\\p{L}\\p{N}])" + words.joined(separator: "\\s+") + "(?![\\p{L}\\p{N}])"
            guard !words.isEmpty, let pattern = try? NSRegularExpression(pattern: whole, options: .caseInsensitive) else { return "" }
            for paragraph in paragraphs {
                if let match = pattern.firstMatch(in: paragraph, range: NSRange(paragraph.startIndex..., in: paragraph)),
                   let range = Range(match.range, in: paragraph) {
                    return String(paragraph[range])
                }
            }
            return ""
        }
        var found = JobPostingFields(position: kept(answer.position), company: kept(answer.company), location: kept(answer.location))
        var (first, last) = (answer.firstParagraph, answer.lastParagraph)
        // The posting doesn't start above its own title line: what's above it is the site's menus and banners.
        if !found.position.isEmpty, let title = paragraphs.firstIndex(where: { $0.caseInsensitiveCompare(found.position) == .orderedSame }),
           title + 1 > first, title + 1 <= last {
            first = title + 1
        }
        if first >= 1, first <= last, last <= paragraphs.count, !(paragraphs.count >= 6 && last - first < 1) {
            // A posting doesn't end partway through a list: take the rest of it, and a heading's list right after it.
            // ponytail: a "Similar jobs" heading with a bulleted list right after the range would be taken too.
            func isItem(_ index: Int) -> Bool { index < paragraphs.count && paragraphs[index].first.map { "•◦*-–·".contains($0) } == true }
            while last < paragraphs.count {
                if isItem(last) { last += 1 } else if paragraphs[last].count <= 60, isItem(last + 1) { last += 2 } else { break }
            }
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

    // MARK: - The model

    private static let instructions = """
        The text is copied from a job page, in numbered paragraphs like "[3] text". Return the full job \
        title, the hiring company and the job location, copied exactly as written. For the company, use \
        the most complete name the text gives, such as a name rather than its initials. Return an empty \
        string for any of them that is not in the text. Also return the numbers of the first and the last \
        paragraph of the posting itself. The posting runs from its title through every section about the \
        role, such as the summary, responsibilities, requirements or qualifications, skills and benefits. \
        These sections often have their own headings and long lists, and all of them belong to the \
        posting, including every item of the requirements and benefits lists. Its last paragraph is the \
        last item of the last such section. After it, many pages have parts that are not the posting: \
        hiring-process steps, a "what it's like to work here" or video section, apply, save and share \
        buttons, an introduction to the team, employee quotes, job alerts, similar jobs and the footer. \
        Stop before any of these. Leave out site navigation.
        """

    /// The real on-device call: one session per Fill, nothing leaves the Mac.
    static let modelAsk: JobPostingAsk = { paragraphs in
        let session = LanguageModelSession(model: .default, instructions: instructions)
        let response = try await session.respond(to: prompt(for: paragraphs), generating: JobPostingAnswer.self, options: GenerationOptions(samplingMode: .greedy))
        return response.content
    }

    /// The model is there, ready, and speaks the text's language (undetermined counts as supported).
    static func isUsable(
        for text: String,
        availability: Bool = SystemLanguageModel.default.isAvailable,
        supports: (Locale.Language) -> Bool = { language in
            SystemLanguageModel.default.supportedLanguages.contains { $0.languageCode == language.languageCode }
        }
    ) -> Bool {
        guard availability else { return false }
        // Sentences tell the language; labels and place names ("Jakarta, Indonesia") can sway it alone.
        // The opening is enough, and long pastes stay quick.
        let prose = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.count >= 40 }.joined(separator: "\n")
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String((prose.isEmpty ? text : prose).prefix(2_000)))
        guard let dominant = recognizer.dominantLanguage, dominant != .undetermined else { return true }
        return supports(Locale.Language(identifier: dominant.rawValue))
    }

    /// The model's read merged over the rules; the rules alone when it is off, unusable, fails or finds nothing.
    static func read(text: String, html: String?, rules: JobPostingFields, enabled: Bool, usable: Bool, ask: JobPostingAsk = modelAsk) async -> JobPostingFields {
        let paragraphs = paragraphs(from: text)
        guard enabled, usable, !paragraphs.isEmpty else { return rules }
        do {
            let found = fields(from: try await ask(paragraphs), paragraphs: paragraphs)
            guard found.readWithModel else { return rules }
            // One <h1> is the job title; several mean the page also uses them for banners and sections.
            // ponytail: counts "<h1" anywhere, including comments and scripts; strip those first if a page trips it.
            let hasHeading = html?.matches(of: /(?i)<h1\b/).count == 1
            return merged(found, over: rules, headingPosition: hasHeading ? rules.position : nil)
        } catch is CancellationError {
            return JobPostingFields()
        } catch {
            return rules
        }
    }
}
