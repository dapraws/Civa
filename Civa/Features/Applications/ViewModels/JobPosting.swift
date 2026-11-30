//
//  JobPosting.swift
//  Civa
//
//  Created by Muhammad Darrel Prawira on 29/11/26.
//

import Foundation

/// What Civa could read from a job posting. Empty text means "not found".
nonisolated struct JobPostingFields: Equatable {
    var position = ""
    var company = ""
    var location = ""
    var description = ""
    /// True when the details came from the page's title because the page has no structured
    /// posting; the description then stays empty and has to be pasted.
    var fromTitleOnly = false
    /// True when Apple Intelligence supplied at least one of the details.
    var readWithModel = false

    var isEmpty: Bool { position.isEmpty && company.isEmpty && location.isEmpty && description.isEmpty }
}

/// Reads a job page's HTML (spec 5.4, link path): the page's JobPosting data first, its title second.
/// Plain string scanning and `JSONSerialization`, no HTML parser.
nonisolated enum JobPostingReader {
    static func fields(fromPage html: String) -> JobPostingFields {
        var fields = postingFields(in: html)
        if !fields.isEmpty, fields.company.isEmpty { fields.company = siteCompany(in: html) }
        return fields
    }

    private static func postingFields(in html: String) -> JobPostingFields {
        for json in ldJSONBlocks(in: html) {
            guard let data = json.data(using: .utf8),
                  let root = try? JSONSerialization.jsonObject(with: data),
                  let posting = jobPosting(in: root) else { continue }
            let fields = JobPostingFields(
                position: clean(name(posting["title"]).decodingHTMLEntities),
                company: clean(name(posting["hiringOrganization"]).decodingHTMLEntities),
                location: clean(location(of: posting)),
                description: (posting["description"] as? String).map { plainText(fromHTML: $0) } ?? ""
            )
            if !fields.isEmpty { return fields }
        }
        return fieldsFromTitle(of: html)
    }

    /// Readable text from HTML: paragraphs become blank-line breaks, list items become "• " lines,
    /// entities are decoded (twice-escaped markup included), scripts and styles are dropped.
    static func plainText(fromHTML html: String) -> String {
        var source = html
        if !source.contains("<") {
            source = source.decodingHTMLEntities
            // Plain text (no markup, even after one decode): keep its own line breaks.
            if !source.contains("<") { return tidy(source) }
        }
        var out = ""
        var index = source.startIndex
        while index < source.endIndex {
            guard source[index] == "<", let tag = tag(in: source, at: index) else {
                let end = source[source.index(after: index)...].firstIndex(of: "<") ?? source.endIndex
                out += collapsingWhitespace(source[index..<end])
                index = end
                continue
            }
            index = tag.end
            switch tag.name {
            case "script", "style":
                if !tag.isClosing, let close = source.range(of: "</\(tag.name)", options: .caseInsensitive, range: index..<source.endIndex) {
                    index = source[close.upperBound...].firstIndex(of: ">").map { source.index(after: $0) } ?? source.endIndex
                }
            case "br", "div", "tr", "section", "article": out += "\n"
            case "p", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote", "table", "ul", "ol":
                out += tag.isClosing || ["p", "h1", "h2", "h3", "h4", "h5", "h6"].contains(tag.name) ? "\n\n" : "\n"
            case "li": if !tag.isClosing { out += "\n• " }
            default: break
            }
        }
        return tidy(out.decodingHTMLEntities)
    }

    // MARK: Pasted posting

    // ponytail: line heuristics tuned to the pastes in CivaTests/Fixtures; add a fixture when a site guesses wrong.
    /// Reads text copied from a job page (spec 5.4, text path). `html` is the clipboard's HTML flavor when it has one.
    static func fields(fromPaste text: String, html: String?) -> JobPostingFields {
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let heading = html.flatMap { $0.firstMatch(of: /(?is)<h1\b[^>]*>(.*?)<\/h1>/) }
            .map { clean(plainText(fromHTML: String($0.1)).replacingOccurrences(of: "\n", with: " ")) } ?? ""
        let titleIndex = heading.isEmpty ? lines.firstIndex(where: isTitleLike) : (lines.firstIndex(of: heading) ?? lines.firstIndex { $0.contains(heading) })
        var found = JobPostingFields(position: heading.isEmpty ? titleIndex.map { clean(lines[$0]) } ?? "" : heading, description: tidyPaste(text))
        guard let titleIndex else { return found }
        // "Company · Location · 2 days ago" in the lines right after the title.
        for line in lines[(titleIndex + 1)...].prefix(5) {
            let parts = line.components(separatedBy: " · ").map(clean)
            guard parts.count >= 2, !parts[0].isEmpty, parts[0].count <= 60 else { continue }
            found.company = parts[0]
            if !parts[1].contains(where: \.isNumber) { found.location = parts[1] }
            return found
        }
        // "Role at Company" on the title line or the three lines before it (breadcrumbs: "Roles at Acme").
        for line in lines[max(0, titleIndex - 3)...titleIndex].reversed() where line.count <= 80 {
            if let range = line.range(of: " at ", options: .backwards) {
                let company = clean(String(line[range.upperBound...]))
                if !company.isEmpty, company.split(separator: " ").count <= 5 { found.company = company; break }
            }
        }
        return found
    }

    static let navPrefixes = ["sign in", "log in", "login", "skip to", "lewati", "we use cookies", "this site uses cookies", "cookie", "accept all", "menu", "home"]

    private static func isTitleLike(_ line: String) -> Bool {
        let lower = line.lowercased()
        guard (3...120).contains(line.count), line.contains(where: \.isLetter),
              line.first.map({ $0.isLetter || $0.isNumber }) ?? false,
              line != line.uppercased(),
              !navPrefixes.contains(where: lower.hasPrefix) else { return false }
        return true
    }

    /// The paste without invisible characters, trailing spaces removed and runs of blank lines collapsed to one.
    private static func tidyPaste(_ text: String) -> String {
        var lines: [String] = []
        for raw in text.withoutInvisibles.components(separatedBy: .newlines) {
            var line = raw
            while let last = line.last, last.isWhitespace { line.removeLast() }
            if line.isEmpty, lines.last?.isEmpty ?? true { continue }
            lines.append(line)
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: JobPosting data

    private static func ldJSONBlocks(in html: String) -> [String] {
        // The "+" may be written as an entity (Grab: "application/ld&#x2B;json").
        let pattern = #"<script\b[^>]*type\s*=\s*["']?application/ld(?:\+|&#x2B;|&#43;|&plus;)json["']?[^>]*>(.*?)</script>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return [] }
        let ns = html as NSString
        return regex.matches(in: html, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range(at: 1)) }
    }

    /// The first JobPosting at the top level, in an array, or inside `@graph`.
    private static func jobPosting(in node: Any) -> [String: Any]? {
        if let array = node as? [Any] { return array.lazy.compactMap(jobPosting(in:)).first }
        guard let object = node as? [String: Any] else { return nil }
        let types = (object["@type"] as? [Any]) ?? [object["@type"] as Any]
        if types.contains(where: { ($0 as? String) == "JobPosting" }) { return object }
        return object["@graph"].flatMap(jobPosting(in:))
    }

    /// A string, or the `name` of an object, or the first of a list of those.
    private static func name(_ value: Any?) -> String {
        switch value {
        case let text as String: return text
        case let object as [String: Any]: return name(object["name"])
        case let list as [Any]: return list.lazy.map(name).first { !$0.isEmpty } ?? ""
        default: return ""
        }
    }

    private static func location(of posting: [String: Any]) -> String {
        let places = (posting["jobLocation"] as? [Any]) ?? [posting["jobLocation"] as Any]
        for place in places {
            guard let address = (place as? [String: Any])?["address"] else { continue }
            let text: String
            if let object = address as? [String: Any] {
                let parts = ["addressLocality", "addressRegion", "addressCountry"].map { name(object[$0]).decodingHTMLEntities }
                text = unique(parts.flatMap { $0.components(separatedBy: ",") })
            } else {
                text = name(address)
            }
            if !clean(text).isEmpty { return text }
        }
        return (posting["jobLocationType"] as? String) == "TELECOMMUTE" ? "Remote" : ""
    }

    private static func unique(_ parts: [String]) -> String {
        var seen = Set<String>()
        return parts.map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
            .joined(separator: ", ")
    }

    // MARK: Title fallback

    private static let siteNames = ["linkedin", "indeed", "glassdoor", "jobstreet", "glints", "kalibrr"]
    // Pages that answer with a wall instead of the posting: nothing to read.
    private static let wallTitles = ["just a moment", "access denied", "attention required", "firewall", "captcha"]

    /// The employer from `og:site_name` when the page names nothing else: "Grab Careers" → "Grab".
    /// A job board's own name is never the employer.
    private static func siteCompany(in html: String) -> String {
        var name = clean(metaContent(of: "og:site_name", in: html).decodingHTMLEntities)
        for suffix in [" careers", " career", " jobs"] where name.lowercased().hasSuffix(suffix) {
            name = clean(String(name.dropLast(suffix.count)))
        }
        return siteNames.contains(where: name.lowercased().contains) ? "" : name
    }

    private static func fieldsFromTitle(of html: String) -> JobPostingFields {
        var title = clean(metaContent(of: "og:title", in: html).decodingHTMLEntities)
        if title.isEmpty { title = clean(titleElement(in: html).decodingHTMLEntities) }
        title = collapsingWhitespace(title[...]).trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty, !wallTitles.contains(where: { title.lowercased().contains($0) }) else { return JobPostingFields() }

        var found = JobPostingFields(fromTitleOnly: true)
        // "Gojek hiring iOS Engineer in Jakarta, Indonesia | LinkedIn"
        if let match = title.firstMatch(of: /^(.+?) hiring (.+) in (.+) \| LinkedIn$/) {
            found.company = clean(String(match.1)); found.position = clean(String(match.2)); found.location = clean(String(match.3))
            return found
        }
        var isLinkedIn = false
        for separator in [" | ", " - ", " – ", " — "] {
            guard let range = title.range(of: separator, options: .backwards),
                  siteNames.contains(where: { title[range.upperBound...].lowercased().contains($0) }) else { continue }
            isLinkedIn = title[range.upperBound...].lowercased().contains("linkedin")
            title = String(title[..<range.lowerBound])
            break
        }
        // LinkedIn: "Role at Company — Location"
        if isLinkedIn, let range = title.range(of: " — ", options: .backwards) {
            found.location = clean(String(title[range.upperBound...]))
            title = String(title[..<range.lowerBound])
        }
        // JobStreet: "Role Job in Location" (the company is not in the title).
        if let match = title.firstMatch(of: /^(.+?) Job in (.+)$/) {
            found.position = clean(String(match.1)); found.location = clean(String(match.2))
            return found
        }
        // ponytail: first separator wins, " at " (last one) before " | " before " - " because LinkedIn
        // titles read "Role - Team at Company"; upgrade to per-site rules if a site needs it.
        for separator in [" at ", " | ", " - "] {
            guard let range = title.range(of: separator, options: separator == " at " ? .backwards : []) else { continue }
            found.position = clean(String(title[..<range.lowerBound]))
            found.company = clean(String(title[range.upperBound...]))
            return found
        }
        found.position = clean(title)
        return found
    }

    private static func titleElement(in html: String) -> String {
        html.firstMatch(of: /(?is)<title[^>]*>(.*?)<\/title>/).map { String($0.1) } ?? ""
    }

    private static func metaContent(of property: String, in html: String) -> String {
        let ns = html as NSString
        guard let tags = try? NSRegularExpression(pattern: "<meta\\b[^>]*>", options: .caseInsensitive) else { return "" }
        for match in tags.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            let tag = ns.substring(with: match.range)
            guard attribute("property", in: tag) == property || attribute("name", in: tag) == property else { continue }
            let content = attribute("content", in: tag) ?? ""
            if !content.isEmpty { return content }
        }
        return ""
    }

    private static func attribute(_ name: String, in tag: String) -> String? {
        let pattern = "\\b\(name)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)')"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: tag, range: NSRange(location: 0, length: (tag as NSString).length)) else { return nil }
        for group in 1...2 where match.range(at: group).location != NSNotFound {
            return (tag as NSString).substring(with: match.range(at: group))
        }
        return nil
    }

    // MARK: Text helpers

    private static func clean(_ text: String) -> String {
        text.withoutInvisibles.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func collapsingWhitespace(_ text: Substring) -> String {
        var result = ""
        var lastWasSpace = false
        for character in text {
            if character.isWhitespace || character == "\u{00A0}" {
                if !lastWasSpace { result.append(" ") }
                lastWasSpace = true
            } else {
                result.append(character)
                lastWasSpace = false
            }
        }
        return result
    }

    /// Trimmed lines, at most one blank line in a row, a bullet joined to its text.
    private static func tidy(_ text: String) -> String {
        var lines: [String] = []
        for raw in text.withoutInvisibles.components(separatedBy: .newlines) {
            let line = collapsingWhitespace(raw[...]).trimmingCharacters(in: .whitespaces)
            if line.isEmpty, lines.last?.isEmpty ?? true { continue }
            if let last = lines.last, last == "•", !line.isEmpty { lines[lines.count - 1] = "• " + line; continue }
            if line.isEmpty, lines.last == "•" { continue }
            lines.append(line)
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private struct Tag { var name: String; var isClosing: Bool; var end: String.Index }

    /// The tag starting at `start` (a "<"), or nil when it is just a less-than sign.
    private static func tag(in text: String, at start: String.Index) -> Tag? {
        let afterBracket = text.index(after: start)
        guard afterBracket < text.endIndex else { return nil }
        let first = text[afterBracket]
        guard first.isLetter || first == "/" || first == "!" else { return nil }
        if text[start...].hasPrefix("<!--") {
            let end = text.range(of: "-->", range: start..<text.endIndex)?.upperBound ?? text.endIndex
            return Tag(name: "!--", isClosing: false, end: end)
        }
        guard let close = text[start...].firstIndex(of: ">") else { return nil }
        let inner = text[afterBracket..<close]
        let isClosing = inner.hasPrefix("/")
        let name = inner.drop { $0 == "/" }.prefix { $0.isLetter || $0.isNumber }.lowercased()
        return Tag(name: name, isClosing: isClosing, end: text.index(after: close))
    }
}

nonisolated private extension String {
    /// Named (common ones) and numeric (`&#38;`, `&#x26;`) HTML entities decoded once.
    var decodingHTMLEntities: String {
        guard contains("&") else { return self }
        let named: [String: String] = [
            "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "ndash": "–", "mdash": "—",
            "hellip": "…", "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”", "bull": "•", "middot": "·",
            "copy": "©", "reg": "®", "trade": "™", "euro": "€",
        ]
        var result = ""
        var index = startIndex
        while index < endIndex {
            if self[index] == "&", let semicolon = self[index...].prefix(12).firstIndex(of: ";") {
                let body = self[self.index(after: index)..<semicolon]
                var decoded: String?
                if body.hasPrefix("#") {
                    let digits = body.dropFirst()
                    let code = digits.first == "x" || digits.first == "X" ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
                    decoded = code.flatMap(Unicode.Scalar.init).map { String(Character($0)) }
                } else {
                    decoded = named[String(body)]
                }
                if let decoded {
                    result += decoded
                    index = self.index(after: semicolon)
                    continue
                }
            }
            result.append(self[index])
            index = self.index(after: index)
        }
        return result
    }
}

// MARK: Link or text, fetch, fill

/// What the user gave the job box: one web link, or a pasted posting.
nonisolated enum JobPostingInput: Equatable {
    case link(URL), text(String)

    static func classify(_ input: String) -> JobPostingInput {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.contains(where: \.isWhitespace),
           let url = URL(string: trimmed),
           ["http", "https"].contains(url.scheme?.lowercased()),
           url.host(percentEncoded: false)?.isEmpty == false {
            return .link(url)
        }
        return .text(trimmed)
    }
}

/// Downloads a job page (spec 5.4, link path).
nonisolated enum JobPostingFetcher {
    enum Failure: Error, Equatable { case status(Int), notAPage, tooLarge }

    static let maxBytes = 5_000_000

    // ponytail: the whole body downloads before the size check; stream with bytes(for:) if huge pages matter.
    static func page(at url: URL, session: URLSession = .shared) async throws -> String {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
        request.setValue("text/html", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw Failure.status(http.statusCode)
        }
        guard ["text/html", "application/xhtml+xml"].contains(response.mimeType?.lowercased() ?? "") else { throw Failure.notAPage }
        guard data.count <= maxBytes else { throw Failure.tooLarge }
        var encoding = String.Encoding.utf8
        if let name = response.textEncodingName {
            let cf = CFStringConvertIANACharSetNameToEncoding(name as CFString)
            if cf != kCFStringEncodingInvalidId { encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf)) }
        }
        return String(data: data, encoding: encoding) ?? String(decoding: data, as: UTF8.self)
    }
}

nonisolated enum JobPostingFill {
    /// The line shown after a read. `hasBox` is false for Fill Empty Fields on a saved
    /// application, where there is no box to paste into.
    static func message(filled: [String], fields: JobPostingFields, hasBox: Bool = true, locale: Locale = .current) -> String {
        guard !filled.isEmpty else {
            // Found something, but every field already had text.
            if !fields.isEmpty { return String(localized: "Nothing to fill: these fields already have text.") }
            return hasBox
                ? String(localized: "Couldn't read this job page. The link is saved; paste the posting here to fill the rest.")
                : String(localized: "Couldn't read this job page.")
        }
        let formatter = ListFormatter()
        formatter.locale = locale
        let list = formatter.string(from: filled) ?? filled.joined(separator: ", ")
        if fields.readWithModel {
            return hasBox
                ? String(localized: "Filled \(list) with Apple Intelligence. Check them before saving.")
                : String(localized: "Filled \(list) with Apple Intelligence.")
        }
        guard fields.fromTitleOnly else { return String(localized: "Filled \(list). Check them before saving.") }
        return hasBox
            ? String(localized: "Filled \(list) from the page title. Paste the posting here to add the description.")
            : String(localized: "Filled \(list) from the page title.")
    }
}

nonisolated extension JobApplication {
    /// Fills only the blank fields, as unsaved edits. Returns the names of what it filled.
    func fillEmptyFields(from fields: JobPostingFields) -> [String] {
        var filled: [String] = []
        func fill(_ keyPath: ReferenceWritableKeyPath<JobApplication, String>, _ value: String, _ name: String) {
            guard self[keyPath: keyPath].isBlank, !value.isBlank else { return }
            self[keyPath: keyPath] = value
            filled.append(name)
        }
        fill(\.position, fields.position, String(localized: "Position"))
        fill(\.company, fields.company, String(localized: "Company"))
        fill(\.location, fields.location, String(localized: "Location"))
        fill(\.jobDescription, fields.description, String(localized: "Description"))
        return filled
    }
}
