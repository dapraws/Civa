//
//  ResumeRenderer.swift
//  Civa
//
//  Created by Muhammad Darrel Prawira on 06/11/26.
//

import AppKit

/// Renders a resume to a text-based, single-column PDF (BR-001, FR-050). The editor previews
/// this same PDF, so the preview always matches the export (FR-033).
///
/// Layout is block by block: the header, then one block per entry, with a section heading
/// travelling with its first entry. A block that doesn't fit starts a new page, so an entry
/// is never split across pages. Dividers and the proof check are drawn as shapes, never as
/// text, so applicant tracking systems read only the words.
enum ResumeRenderer {
    /// Red measurements drawn over the preview while spacing or sizes are adjusted. Never exported.
    enum Guide: CaseIterable {
        case margins, sectionSpacing, entrySpacing, lineSpacing
        /// Highlights over the text each size changes.
        case bodySize, nameSize, headingSize

        /// The distance guides the Guides button keeps on; size highlights show only on hover.
        static let distances: Set<Guide> = [.margins, .sectionSpacing, .entrySpacing, .lineSpacing]
    }

    static func pdf(for document: ResumeDocument, guides: Set<Guide> = []) -> Data {
        render(document, guides: guides)
    }

    /// Where a size guide's highlight lands, by page index, in page space from the top-left. For tests.
    static func sizeGuideRects(for document: ResumeDocument, guide: Guide) -> [Int: [CGRect]] {
        var rects: [Int: [CGRect]] = [:]
        _ = render(document, guides: [guide]) { page, highlight in rects[page, default: []] += highlight.rects }
        return rects
    }

    private static func render(
        _ document: ResumeDocument, guides: Set<Guide>, onHighlight: ((Int, Highlight) -> Void)? = nil
    ) -> Data {
        let format = document.format
        let page = format.paper.size
        let margin = format.margins.size
        let side = format.sideMargin.size
        let style = Style(format: format, width: page.width - 2 * side)

        let data = NSMutableData()
        var mediaBox = CGRect(origin: .zero, size: page)
        guard let consumer = CGDataConsumer(data: data),
              let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil)
        else { return Data() }

        let previous = NSGraphicsContext.current
        defer { NSGraphicsContext.current = previous }
        var y = margin
        // The gaps above sections and entries on this page, in page space from the top, for the guides.
        var gaps: [Gap] = []
        var firstLine: CGRect?
        var lineShown = false
        // The text each requested size guide highlights on this page, in page space.
        var highlights: [Highlight] = []
        let sizeGuides = guides.subtracting(Guide.distances)
        var pageIndex = -1

        func beginPage() {
            context.beginPDFPage(nil)
            pageIndex += 1
            context.saveGState()
            context.translateBy(x: 0, y: page.height)
            context.scaleBy(x: 1, y: -1)
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
            y = margin
            gaps = []
            firstLine = nil
            highlights = []
        }

        func endPage() {
            if !guides.isEmpty {
                drawGuides(guides, in: context, style: style, page: page, gaps: gaps, firstLine: firstLine, highlights: highlights)
            }
            context.restoreGState()
            context.endPDFPage()
        }

        beginPage()
        for block in blocks(for: document, style: style) {
            // Without the final line break: text layout turns it into an empty extra line,
            // which added about a line of hidden space under every block.
            let text = block.text.droppingFinalLineBreak
            let height = style.height(of: text)
            // The space above is added here, not as paragraph spacing: text drawing ignores
            // spacing before the first line it draws. None at the top of a page.
            var gap = y > margin ? block.spacingBefore : 0
            // ponytail: an entry taller than a whole page overflows; split it by line if that ever happens.
            if y + gap + height > page.height - margin, y > margin {
                endPage()
                beginPage()
                gap = 0
            }
            if gap > 0 {
                gaps.append(Gap(guide: block.startsWithHeading ? .sectionSpacing : .entrySpacing, top: y, bottom: y + gap))
            }
            y += gap
            if let line = block.firstLine, !lineShown {
                firstLine = line.offsetBy(dx: side, dy: y)
                lineShown = true
            }
            if !sizeGuides.isEmpty {
                for (guide, range) in block.sizeRanges(length: text.length) where sizeGuides.contains(guide) {
                    let rects = style.rects(of: range, in: text).map { $0.offsetBy(dx: side, dy: y) }
                    guard !rects.isEmpty else { continue }
                    highlights.append(Highlight(guide: guide, rects: rects))
                    onHighlight?(pageIndex, highlights[highlights.count - 1])
                }
            }
            text.draw(
                with: CGRect(x: side, y: y, width: style.width, height: height),
                options: [.usesLineFragmentOrigin, .usesFontLeading]
            )
            for rule in block.rules {
                context.setStrokeColor(style.accent.cgColor)
                context.setLineWidth(format.dividerWidth)
                context.move(to: CGPoint(x: side, y: y + rule))
                context.addLine(to: CGPoint(x: side + style.width, y: y + rule))
                context.strokePath()
            }
            if let mark = block.mark {
                drawCheck(in: context, at: CGPoint(x: side + mark.x, y: y + mark.y), size: style.format.fontSize * 0.7)
            }
            for link in block.links {
                // The context is flipped, and link rects are in page space, so flip the rect back.
                let rect = CGRect(x: side + link.rect.minX, y: page.height - y - link.rect.maxY, width: link.rect.width, height: link.rect.height)
                context.setURL(link.url as CFURL, for: rect)
            }
            y += height
        }
        endPage()
        context.closePDF()
        return data as Data
    }

    /// A small gray check, the proof mark: a shape, so text extraction never sees it.
    private static func drawCheck(in context: CGContext, at center: CGPoint, size: CGFloat) {
        let half = size / 2
        context.saveGState()
        context.setStrokeColor(NSColor(white: 0.45, alpha: 1).cgColor)
        context.setLineWidth(max(0.8, size * 0.12))
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.addEllipse(in: CGRect(x: center.x - half, y: center.y - half, width: size, height: size))
        context.strokePath()
        context.move(to: CGPoint(x: center.x - half * 0.45, y: center.y + half * 0.02))
        context.addLine(to: CGPoint(x: center.x - half * 0.1, y: center.y + half * 0.38))
        context.addLine(to: CGPoint(x: center.x + half * 0.5, y: center.y - half * 0.35))
        context.strokePath()
        context.restoreGState()
    }

    /// Text that moves to a new page as a whole, with what's drawn over it. Offsets are from
    /// the block's top-left.
    private struct Block {
        let text: NSAttributedString
        /// Clickable areas: one per line a link covers, so a wrapped URL opens in full.
        var links: [(url: URL, rect: CGRect)] = []
        /// Rules under headings, by their distance from the block's top.
        var rules: [CGFloat] = []
        /// The center of the proof check.
        var mark: CGPoint?
        /// Whether a section heading opens the block, with the section spacing above it.
        var startsWithHeading = false
        /// Space above the block, unless it starts a page.
        var spacingBefore: CGFloat = 0
        /// The entry's first line, for the line spacing guide.
        var firstLine: CGRect?
        /// The name and the section heading, for the size guides. The rest is body text.
        var nameRange: NSRange?
        var headingRange: NSRange?

        /// What each size guide highlights in this block, within `length` characters.
        func sizeRanges(length: Int) -> [(Guide, NSRange)] {
            let whole = NSRange(location: 0, length: length)
            // A heading ends in its line break; without it the tint stops at the last letter.
            let heading = headingRange.map { NSRange(location: $0.location, length: max(0, $0.length - 1)) }
            let special = [(Guide.nameSize, nameRange), (.headingSize, heading)].compactMap { guide, range in
                range.map { (guide, NSIntersectionRange($0, whole)) }
            }.filter { $0.1.length > 0 }
            // Body is what's left. The name and the heading always open their block; the name's
            // range stops before its line break.
            let bodyStart = min(length, max(headingRange.map(NSMaxRange) ?? 0, nameRange.map { NSMaxRange($0) + 1 } ?? 0))
            let body = NSRange(location: bodyStart, length: length - bodyStart)
            return special + (body.length > 0 ? [(.bodySize, body)] : [])
        }
    }

    private struct Highlight {
        let guide: Guide
        let rects: [CGRect]
    }

    private struct Gap {
        let guide: Guide
        let top: CGFloat
        let bottom: CGFloat
    }

    // MARK: - Guides

    private static let guideColor = NSColor(srgbRed: 0.93, green: 0.22, blue: 0.27, alpha: 1)

    private static func drawGuides(
        _ guides: Set<Guide>, in context: CGContext, style: Style, page: CGSize, gaps: [Gap], firstLine: CGRect?,
        highlights: [Highlight]
    ) {
        let format = style.format
        let margin = format.margins.size
        let side = format.sideMargin.size
        context.saveGState()
        context.setStrokeColor(guideColor.cgColor)
        if guides.contains(.margins) {
            let content = CGRect(x: side, y: margin, width: page.width - 2 * side, height: page.height - 2 * margin)
            context.setLineWidth(0.6)
            context.setLineDash(phase: 0, lengths: [3, 2])
            context.stroke(content)
            context.setLineDash(phase: 0, lengths: [])
            verticalBeam(in: context, x: page.width / 2, from: 0, to: margin)
            pill(String(localized: "Top \(format.margins.inches)"), leading: CGPoint(x: page.width / 2 + 6, y: margin / 2))
            // In the bottom margin, where it can't cover text or the section guides.
            let y = page.height - margin / 2
            horizontalBeam(in: context, y: y, from: 0, to: side)
            pill(String(localized: "Side \(format.sideMargin.inches)"), leading: CGPoint(x: side + 4, y: y))
        }
        for gap in gaps where guides.contains(gap.guide) {
            // Sections on the left, entries on the right, so both can show at once.
            let isSection = gap.guide == .sectionSpacing
            context.setStrokeColor(guideColor.withAlphaComponent(0.35).cgColor)
            context.setLineWidth(0.5)
            for line in [gap.top, gap.bottom] {
                context.move(to: CGPoint(x: side, y: line))
                context.addLine(to: CGPoint(x: page.width - side, y: line))
            }
            context.strokePath()
            context.setStrokeColor(guideColor.cgColor)
            let x = isSection ? side - 5 : page.width - side + 5
            verticalBeam(in: context, x: x, from: gap.top, to: gap.bottom)
            let label = "\(points(gap.bottom - gap.top)) pt"
            if isSection {
                pill(label, trailing: CGPoint(x: x - 4, y: (gap.top + gap.bottom) / 2))
            } else {
                pill(label, leading: CGPoint(x: x + 4, y: (gap.top + gap.bottom) / 2))
            }
        }
        if guides.contains(.lineSpacing), let line = firstLine {
            // Left margin, two short lines, so it fits even narrow margins.
            context.setStrokeColor(guideColor.cgColor)
            let x = side - 5
            verticalBeam(in: context, x: x, from: line.minY, to: line.maxY)
            pill("\(format.lineSpacingTitle)×\n\(points(line.height)) pt", trailing: CGPoint(x: x - 4, y: line.midY))
        }
        // A tint over the text a size changes, and its size once per page, after the first run.
        context.setFillColor(guideColor.withAlphaComponent(0.15).cgColor)
        context.fill(highlights.flatMap(\.rects))
        var labelled: Set<Guide> = []
        for highlight in highlights where labelled.insert(highlight.guide).inserted {
            guard let first = highlight.rects.first else { continue }
            let size = switch highlight.guide {
            case .nameSize: format.resolvedNameSize
            case .headingSize: format.resolvedHeadingSize
            default: format.fontSize
            }
            // Kept on the page when the run reaches the right margin.
            pill("\(points(CGFloat(size))) pt", leading: CGPoint(x: min(first.maxX + 4, page.width - 28), y: first.midY))
        }
        context.restoreGState()
    }

    /// "10" or "13.8".
    private static func points(_ value: CGFloat) -> String {
        let rounded = (value * 10).rounded() / 10
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", rounded)
    }

    /// A red I-beam: a line with a tick at each end.
    private static func verticalBeam(in context: CGContext, x: CGFloat, from top: CGFloat, to bottom: CGFloat) {
        context.setLineWidth(0.8)
        context.move(to: CGPoint(x: x, y: top))
        context.addLine(to: CGPoint(x: x, y: bottom))
        for end in [top, bottom] {
            context.move(to: CGPoint(x: x - 2.5, y: end))
            context.addLine(to: CGPoint(x: x + 2.5, y: end))
        }
        context.strokePath()
    }

    private static func horizontalBeam(in context: CGContext, y: CGFloat, from left: CGFloat, to right: CGFloat) {
        context.setLineWidth(0.8)
        context.move(to: CGPoint(x: left, y: y))
        context.addLine(to: CGPoint(x: right, y: y))
        for end in [left, right] {
            context.move(to: CGPoint(x: end, y: y - 2.5))
            context.addLine(to: CGPoint(x: end, y: y + 2.5))
        }
        context.strokePath()
    }

    /// A red label like "10 pt", placed by its center, its trailing edge, or its leading edge.
    private static func pill(_ text: String, center: CGPoint? = nil, trailing: CGPoint? = nil, leading: CGPoint? = nil) {
        let label = NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: 6.5, weight: .bold), .foregroundColor: NSColor.white,
        ])
        let size = label.size()
        let box = CGSize(width: size.width + 6, height: size.height + 2)
        let origin: CGPoint = if let center {
            CGPoint(x: center.x - box.width / 2, y: center.y - box.height / 2)
        } else if let trailing {
            CGPoint(x: trailing.x - box.width, y: trailing.y - box.height / 2)
        } else {
            CGPoint(x: leading?.x ?? 0, y: (leading?.y ?? 0) - box.height / 2)
        }
        let rect = CGRect(origin: origin, size: box)
        guideColor.setFill()
        let radius = min(box.height, 9) / 2
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
        label.draw(at: CGPoint(x: rect.minX + 3, y: rect.minY + 1))
    }

    private static func blocks(for document: ResumeDocument, style: Style) -> [Block] {
        let template = style.format.layout
        let header = NSMutableAttributedString()
        let person = document.header.printed
        let alignment: NSTextAlignment = template == .classic ? .left : .center
        var nameRange: NSRange?
        let nameScale = style.format.nameSize.map { CGFloat($0 / style.format.fontSize) } ?? template.nameScale
        if !person.fullName.isBlank {
            let start = header.length
            let scale = nameScale
            let name = template == .tech
                ? style.smallCaps(person.fullName, scale: scale, bold: true, color: style.accent, alignment: alignment, after: 2)
                : style.text(
                    person.fullName, scale: scale, bold: true, color: style.accent,
                    after: template == .harvard ? 6 + style.format.dividerWidth : 2, alignment: alignment
                )
            header.append(name)
            nameRange = NSRange(location: start, length: (person.fullName as NSString).length)
        }
        if !person.headline.isBlank {
            // Never larger than the name: Harvard sets the name at body size, and a chosen name size can be small.
            header.append(style.text(person.headline, scale: min(1.1, nameScale), after: 2, alignment: alignment))
        }
        // Links get real link areas: left to the viewer, a URL that wraps opens only its first line.
        let contactParts: [(text: String, url: URL?)] = [
            (person.location, nil),
            (person.email, URL.mailLink(person.email)),
            (person.phone, nil),
        ] + person.links.map { (URL.shortLinkText($0.url), URL.webLink($0.url)) }
        let shownParts = contactParts.filter { !$0.text.isBlank }
        var contactLinks: [(url: URL, range: NSRange)] = []
        if !shownParts.isEmpty {
            let separator = template == .tech ? " | " : template == .harvard ? " • " : " · "
            var contact = ""
            for (index, part) in shownParts.enumerated() {
                if index > 0 { contact += separator }
                let start = header.length + (contact as NSString).length
                contact += part.text
                if let url = part.url { contactLinks.append((url, NSRange(location: start, length: (part.text as NSString).length))) }
            }
            header.append(style.text(contact, scale: 0.95, color: template == .harvard ? .black : .darkGray, after: 2, alignment: alignment))
        }
        let summaryHasHeading = style.format.showsSummaryHeading == true
        let summary = document.printedSummary
        if !summary.isBlank, !summaryHasHeading {
            // Part of the header block, right under the contact line. MIT, Harvard and Tech center
            // the header, so the summary there stays centered even when justified; only Classic's justifies.
            header.append(style.text(summary, before: 2, after: 2, alignment: alignment == .left ? style.bodyAlignment : alignment))
        }

        var blocks: [Block] = []
        if header.length > 0 {
            // No rule under the header: the first heading's rule follows right after, as in the
            // MIT and Jake's samples. Harvard's template rules off the name instead.
            var block = Block(text: header)
            block.links = contactLinks.flatMap { link in style.rects(of: link.range, in: header).map { (link.url, $0) } }
            block.nameRange = nameRange
            if template == .harvard, let nameRange {
                block.rules = [style.lineRect(of: nameRange, in: header).maxY + 2 + style.format.dividerWidth / 2]
            }
            blocks.append(block)
        }
        if !summary.isBlank, summaryHasHeading {
            let text = NSMutableAttributedString()
            let headingRange = style.appendHeading(String(localized: "Summary"), to: text)
            text.append(style.text(summary, after: 2, alignment: style.bodyAlignment))
            var block = Block(
                text: text, rules: style.dividerOffsets(headingRange, in: text), startsWithHeading: true,
                spacingBefore: style.format.sectionSpacing
            )
            block.headingRange = headingRange
            blocks.append(block)
        }

        for section in document.sections where !section.entries.isEmpty {
            for (index, entry) in section.entries.enumerated() {
                let text = NSMutableAttributedString()
                var rules: [CGFloat] = []
                var headingRange: NSRange?
                if index == 0 {
                    let range = style.appendHeading(section.title, to: text)
                    rules = style.dividerOffsets(range, in: text)
                    headingRange = range
                }
                // Skill lines and one-line achievements and certifications sit tight; entries take the entry spacing.
                let spacing = index == 0 ? style.format.sectionSpacing : sitsTight(section, index, style.format) ? 0 : style.format.entryGap
                if section.kind == .skills {
                    text.append(skillLine(entry, style: style))
                    var block = Block(text: text, rules: rules, startsWithHeading: index == 0, spacingBefore: spacing)
                    block.headingRange = headingRange
                    blocks.append(block)
                    continue
                }
                let entryStart = text.length
                let (titleRange, markIndex) = appendEntry(entry, in: section, to: text, style: style)
                var block = Block(text: text, rules: rules, startsWithHeading: index == 0, spacingBefore: spacing)
                block.headingRange = headingRange
                block.firstLine = style.lineRect(of: NSRange(location: entryStart, length: 1), in: text)
                // Link Proof shows the check and makes the title open the proof.
                if let url = entry.proofLink(style.format) {
                    let line = style.lineRect(of: titleRange, in: text)
                    block.links = [(url, CGRect(x: 0, y: line.minY, width: style.width, height: line.height))]
                    let end = style.glyphRect(of: NSRange(location: markIndex, length: 1), in: text)
                    block.mark = CGPoint(x: end.maxX + style.format.fontSize * 0.65, y: end.midY)
                }
                blocks.append(block)
            }
        }
        return blocks
    }

    private static func sitsTight(_ section: ResumeSection, _ index: Int, _ format: ResumeFormat) -> Bool {
        switch section.kind {
        case .skills: true
        case .achievements, .certifications:
            // Bullets on the entry above take the normal gap, so the next title isn't pinned under one.
            !section.entries[index - 1].bullets.contains { !$0.isBlank } && SectionStyleResolver.resolve(kind: section.kind, template: format.layout, hasOrganization: true, style: section.style)
                .layout == .oneLine
        default: false
        }
    }

    /// The entry's lines, in its section's resolved style. Returns the range of the title text,
    /// which the proof link covers, and the character the proof check follows.
    private static func appendEntry(
        _ entry: ResumeEntry, in section: ResumeSection, to text: NSMutableAttributedString, style: Style
    ) -> (title: NSRange, mark: Int) {
        let format = style.format
        let kind = section.kind
        var title = entry.title
        if kind == .education, entry.shows(.grade, in: format), let grade = entry.grade, !grade.isBlank {
            title = [title, grade].filter { !$0.isBlank }.joined(separator: ", ")
        }
        let dates = entry.shows(.dates, in: format) ? entry.datesText(format.dateStyle ?? .short) : ""
        let details = [
            entry.shows(.employmentType, in: format) ? entry.employmentType ?? "" : "",
            entry.shows(.workArrangement, in: format) ? entry.workArrangement ?? "" : "",
        ].filter { !$0.isBlank }
        let organization = entry.organization
        // With no organization, the order has nothing to change.
        var sectionStyle = section.style
        if organization.isBlank { sectionStyle?.order = nil }
        let look = SectionStyleResolver.resolve(
            kind: kind, template: format.layout, hasOrganization: !organization.isBlank, style: sectionStyle
        )
        let organizationFirst = look.order == .organizationFirst
        // Employment type and work arrangement ride with the title where the template prints them
        // there (organization first), and stay with it when the order flips.
        let detailsWithTitle = organizationFirst || SectionStyleResolver.resolve(
            kind: kind, template: format.layout, hasOrganization: !organization.isBlank, style: nil
        ).order == .organizationFirst
        let location = entry.shows(.location, in: format) ? entry.location ?? "" : ""
        let rightLocation = look.locationPlacement == .right ? location : ""
        let run = style.run
        // The title with the details that ride with it ("iOS Engineer · Internship"), marked so
        // the proof check can find it wherever it lands.
        func titleRun(withDetails: Bool) -> NSAttributedString {
            let parts = ([title] + (withDetails ? details : [])).map { run($0, look.title) }
            let marked = NSMutableAttributedString(attributedString: style.joined(parts, " · ", look.title))
            marked.addAttribute(.entryTitle, value: true, range: NSRange(location: 0, length: marked.length))
            return marked
        }
        // Right-column items, location first: "Jakarta, Indonesia · Mar 2024 – Present".
        func right(dates showsDates: Bool, location showsLocation: Bool) -> NSAttributedString {
            style.joined([
                run(showsLocation ? rightLocation : "", look.location), run(showsDates ? dates : "", look.dates),
            ], look.rightSeparator, look.dates)
        }

        var lines: [(left: NSAttributedString, right: NSAttributedString, base: ResolvedLook, holdsTitle: Bool)] = []
        if look.layout == .oneLine {
            // "iOS Engineer · Internship, Gojek, Jakarta" with the dates on the right.
            let inline = look.locationPlacement == .withOrganization ? location : ""
            let organizationParts = [run(organization, look.organization), run(inline, look.location)]
            let parts = organizationFirst ? organizationParts + [titleRun(withDetails: true)] : [titleRun(withDetails: true)] + organizationParts
            let left = style.joined(parts, look.joinSeparator, organizationFirst ? look.organization : look.title)
            lines = [(left, right(dates: true, location: true), organizationFirst ? look.organization : look.title, true)]
        } else {
            let titleLine = (
                left: titleRun(withDetails: detailsWithTitle),
                right: right(dates: look.datesBelongToTitle, location: look.locationBelongsToTitle),
                base: look.title, holdsTitle: true
            )
            // Location next to the organization takes what the subtitle carries after it
            // ("Gojek · Jakarta"), as the title-first templates always printed it.
            let organizationText = NSMutableAttributedString(attributedString: run(organization, look.organization))
            if look.locationPlacement == .withOrganization, !location.isBlank {
                if entry.subtitle != organization {
                    let separator = section.style?.separator == nil
                        ? String(entry.subtitle.dropFirst(organization.count).dropLast(location.count))
                        : look.locationSeparator
                    organizationText.append(run(separator, look.organization))
                    organizationText.append(run(location, look.location))
                } else if section.style?.locationPlacement == .withOrganization {
                    // A subtitle without the location: chosen explicitly, so it still shows.
                    if !organization.isBlank { organizationText.append(run(look.locationSeparator, look.organization)) }
                    organizationText.append(run(location, look.location))
                }
            }
            let organizationLine = (
                left: style.joined(
                    [organizationText] + (detailsWithTitle ? [] : details.map { run($0, look.organization) }),
                    " · ", look.organization
                ),
                right: right(dates: !look.datesBelongToTitle, location: !look.locationBelongsToTitle),
                base: look.organization, holdsTitle: false
            )
            if organizationFirst {
                lines = [organizationLine, titleLine]
            } else {
                lines = [titleLine]
                if !organizationLine.left.string.isBlank || !organizationLine.right.string.isBlank {
                    lines.append(organizationLine)
                }
            }
        }

        // A blank title keeps the check on its line's first character, as before styles.
        var titleRange = NSRange(location: text.length, length: 1)
        for (index, line) in lines.enumerated() {
            // The entry's last heading line takes 1 pt below; the first of two takes none.
            let after: CGFloat = index > 0 || look.layout == .oneLine ? 1 : 0
            let paired = NSMutableAttributedString(attributedString: style.pair(line.left, line.right, base: line.base, after: after))
            if line.holdsTitle {
                titleRange.location = text.length
                titleRange = paired.range(of: .entryTitle, offsetBy: text.length) ?? titleRange
            }
            paired.removeAttribute(.entryTitle, range: NSRange(location: 0, length: paired.length))
            text.append(paired)
        }
        if kind == .education {
            if entry.shows(.thesis, in: format), let thesis = entry.thesis, !thesis.isBlank {
                text.append(labeled(String(localized: "Thesis"), thesis, style: style))
            }
            let coursework = entry.shows(.coursework, in: format) ? (entry.coursework ?? []).filter { !$0.isBlank } : []
            if !coursework.isEmpty {
                text.append(labeled(String(localized: "Relevant Coursework"), coursework.joined(separator: ", "), style: style))
            }
        }
        for bullet in entry.bullets where !bullet.isBlank {
            text.append(style.text("•\t\(bullet)", after: 1, indent: 12, alignment: style.bodyAlignment))
        }
        // Room for the proof check without adding a character: after the title, or after what
        // follows it on the same line (", Microsoft"), so text extraction reads no stray space.
        var mark = NSMaxRange(titleRange) - 1
        let breaks = CharacterSet(charactersIn: "\t\n\u{2028}")
        let string = text.string as NSString
        while mark + 1 < string.length,
              let next = Unicode.Scalar(string.character(at: mark + 1)), !breaks.contains(next) {
            mark += 1
        }
        if entry.proofLink(format) != nil, titleRange.length > 0 {
            text.addAttribute(.kern, value: format.fontSize * 1.1, range: NSRange(location: mark, length: 1))
        }
        return (titleRange, mark)
    }

    /// "Thesis: On-device speech recognition", with the label in bold.
    private static func labeled(_ label: String, _ value: String, style: Style) -> NSAttributedString {
        let line = NSMutableAttributedString(string: "\(label): ", attributes: style.attributes(bold: true, after: 1))
        line.append(style.text(value, after: 1))
        return line
    }

    /// "Languages: Swift, Kotlin", or just the skills when there's no category.
    private static func skillLine(_ entry: ResumeEntry, style: Style) -> NSAttributedString {
        let line = NSMutableAttributedString()
        if !entry.title.isBlank {
            line.append(NSAttributedString(string: "\(entry.title): ", attributes: style.attributes(bold: true)))
        }
        line.append(style.text(entry.subtitle, after: 1))
        return line
    }
}

private extension NSAttributedString {
    var droppingFinalLineBreak: NSAttributedString {
        guard string.hasSuffix("\n") else { return self }
        return attributedSubstring(from: NSRange(location: 0, length: length - 1))
    }

    /// Without spaces and tabs at either end, as `String.trimmingCharacters(in: .whitespaces)`.
    var trimmingWhitespace: NSAttributedString {
        let string = string as NSString
        let first = string.rangeOfCharacter(from: CharacterSet.whitespaces.inverted)
        guard first.location != NSNotFound else { return NSAttributedString() }
        let last = string.rangeOfCharacter(from: CharacterSet.whitespaces.inverted, options: .backwards)
        return attributedSubstring(from: NSRange(location: first.location, length: NSMaxRange(last) - first.location))
    }

    /// From the first to the last character carrying `key`, moved by `offset`; nil when none do.
    func range(of key: NSAttributedString.Key, offsetBy offset: Int) -> NSRange? {
        var span: NSRange?
        enumerateAttribute(key, in: NSRange(location: 0, length: length)) { value, range, _ in
            guard value != nil else { return }
            span = span.map { NSUnionRange($0, range) } ?? range
        }
        return span.map { NSRange(location: $0.location + offset, length: $0.length) }
    }
}

private extension NSAttributedString.Key {
    /// Marks an entry's title while its line is built; removed before drawing.
    static let entryTitle = Self("CivaEntryTitle")
}

nonisolated extension ResumeEntry {
    /// The proof to link and mark, when the resume links proof.
    func proofLink(_ format: ResumeFormat) -> URL? {
        format.linksProof == false || !shows(.proof, in: format) ? nil : proofURL.flatMap(URL.webLink)
    }

    /// The subtitle without the location at its end: "Gojek" from "Gojek · Jakarta, Indonesia".
    var organization: String {
        guard let location, !location.isBlank else { return subtitle }
        for separator in [" · ", ", "] where subtitle.hasSuffix(separator + location) {
            return String(subtitle.dropLast((separator + location).count))
        }
        return subtitle == location ? "" : subtitle
    }
}

extension ResumeFormat {
    /// "Single" for 1.0, else "1.15".
    var lineSpacingName: String {
        lineSpacing == 1 ? String(localized: "Single") : lineSpacingTitle
    }

    /// "1.15", whatever the Mac's language.
    var lineSpacingTitle: String {
        String(format: "%.2f", lineSpacing).replacingOccurrences(of: "(\\.\\d)0$", with: "$1", options: .regularExpression)
    }
}

extension ResumeFormat.Margins {
    /// "0.75 in".
    var inches: String {
        switch self {
        case .narrow: "0.5 in"
        case .normal: "0.75 in"
        case .wide: "1 in"
        }
    }
}

private struct Style {
    let format: ResumeFormat
    let width: CGFloat

    var accent: NSColor {
        switch format.accent {
        case .black: .black
        case .navy: NSColor(srgbRed: 0.11, green: 0.20, blue: 0.40, alpha: 1)
        case .teal: NSColor(srgbRed: 0.04, green: 0.38, blue: 0.40, alpha: 1)
        case .burgundy: NSColor(srgbRed: 0.45, green: 0.10, blue: 0.18, alpha: 1)
        }
    }

    func height(of text: NSAttributedString) -> CGFloat {
        ceil(text.boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        ).height)
    }

    /// Lays the text out the way `draw(with:options:)` does, for measuring parts of it. The
    /// storage is returned too: a layout manager doesn't keep its text alive.
    private func layout(_ text: NSAttributedString) -> (NSTextStorage, NSLayoutManager, NSTextContainer) {
        let storage = NSTextStorage(attributedString: text)
        let manager = NSLayoutManager()
        manager.usesFontLeading = true
        let container = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        manager.ensureLayout(for: container)
        return (storage, manager, container)
    }

    /// The lines holding `range`, without paragraph spacing.
    func lineRect(of range: NSRange, in text: NSAttributedString) -> CGRect {
        let (storage, manager, _) = layout(text)
        defer { withExtendedLifetime(storage) {} }
        let glyphs = manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        var rect = CGRect.null
        manager.enumerateLineFragments(forGlyphRange: glyphs) { _, used, _, _, _ in rect = rect.union(used) }
        return rect.isNull ? .zero : rect
    }

    /// Where the glyphs of `range` sit.
    func glyphRect(of range: NSRange, in text: NSAttributedString) -> CGRect {
        let (storage, manager, container) = layout(text)
        defer { withExtendedLifetime(storage) {} }
        let glyphs = manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        var rect = manager.boundingRect(forGlyphRange: glyphs, in: container)
        // The kern after the last glyph widens its rect; measure the glyph alone.
        if let kern = text.attribute(.kern, at: range.location, effectiveRange: nil) as? CGFloat { rect.size.width -= kern }
        return rect
    }

    /// One line with a left and a right part, like a title and its dates. The right part stays
    /// on the first line at the right edge and the left part wraps before it, so a long title
    /// never pushes the dates down. Both parts are runs from `run(_:_:)`, each in its own
    /// emphasis; the tab and line breaks take `base`.
    ///
    /// It stays one paragraph in reading order (left, right, rest of left), so text extraction
    /// and ATS parsers read it as before: the part of the left that fits beside the right part,
    /// a right tab, the right part, then a line break and the rest of the left.
    func pair(
        _ left: NSAttributedString, _ right: NSAttributedString, base: ResolvedLook, after: CGFloat = 0
    ) -> NSAttributedString {
        let line = NSMutableAttributedString()
        if right.string.isBlank {
            line.append(left)
        } else {
            let room = ceil(right.size().width) + format.fontSize
            let measured = NSMutableAttributedString(attributedString: left)
            measured.append(run("\n", base))
            measured.addAttribute(.paragraphStyle, value: paragraph(tail: room), range: NSRange(location: 0, length: measured.length))
            let fits = min(firstLineLength(of: measured), left.length)
            line.append(left.attributedSubstring(from: NSRange(location: 0, length: fits)).trimmingWhitespace)
            line.append(run("\t", base))
            line.append(right)
            let rest = left.attributedSubstring(from: NSRange(location: fits, length: left.length - fits)).trimmingWhitespace
            if rest.length > 0 {
                // U+2028 breaks the line without starting a new paragraph, so the spacing stays as one line.
                line.append(run("\u{2028}", base))
                line.append(rest)
            }
        }
        line.append(run("\n", base))
        let lineStyle = paragraph(after: after, rightTab: right.string.isBlank ? nil : width)
        line.addAttribute(.paragraphStyle, value: lineStyle, range: NSRange(location: 0, length: line.length))
        return line
    }

    /// Gray text: dark enough to print.
    static let gray = NSColor(white: 0.38, alpha: 1)

    /// `string` in `look`, a piece of a `pair` line.
    func run(_ string: String, _ look: ResolvedLook) -> NSAttributedString {
        var attributes = attributes(italic: look.italic, color: look.color == .gray ? Self.gray : .black)
        attributes[.font] = font(scale: 1, weight: look.weight, italic: look.italic)
        return NSAttributedString(string: string, attributes: attributes)
    }

    /// The parts that aren't blank, with `separator` in `emphasis` between them.
    func joined(_ parts: [NSAttributedString], _ separator: String, _ emphasis: ResolvedLook) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for part in parts where !part.string.isBlank {
            if result.length > 0 { result.append(run(separator, emphasis)) }
            result.append(part)
        }
        return result
    }

    /// How many characters of `text` its first line holds.
    private func firstLineLength(of text: NSAttributedString) -> Int {
        let (storage, manager, _) = layout(text)
        defer { withExtendedLifetime(storage) {} }
        guard manager.numberOfGlyphs > 0 else { return 0 }
        var glyphs = NSRange()
        manager.lineFragmentRect(forGlyphAt: 0, effectiveRange: &glyphs)
        return manager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil).length
    }

    /// One rect per line the text in `range` takes.
    func rects(of range: NSRange, in text: NSAttributedString) -> [CGRect] {
        let (storage, manager, container) = layout(text)
        defer { withExtendedLifetime(storage) {} }
        let glyphs = manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        var rects: [CGRect] = []
        manager.enumerateEnclosingRects(
            forGlyphRange: glyphs, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: container
        ) { rect, _ in rects.append(rect) }
        return rects
    }

    /// A section heading in the template's style. Returns its range.
    func appendHeading(_ title: String, to text: NSMutableAttributedString) -> NSRange {
        let start = text.length
        // The section spacing above is added by the layout; this is the room below, before the first entry.
        let before: CGFloat = 0
        let after: CGFloat = format.dividers ? 6 + format.dividerWidth : 5
        let scale = format.headingSize.map { CGFloat($0 / format.fontSize) } ?? format.layout.headingScale
        switch format.layout {
        case .classic:
            text.append(self.text(title, scale: scale, bold: true, color: accent, before: before, after: after))
        case .mit:
            text.append(self.text(title.uppercased(), scale: scale, bold: true, color: accent, before: before, after: after))
        case .harvard:
            text.append(self.text(title, scale: scale, bold: true, color: accent, before: before, after: after, alignment: .center))
        case .tech:
            text.append(smallCaps(title, scale: scale, bold: false, color: accent, alignment: .left, before: before, after: after))
        }
        return NSRange(location: start, length: text.length - start)
    }

    /// A rule under the heading at `range`, when the resume shows dividers.
    func dividerOffsets(_ range: NSRange, in text: NSAttributedString) -> [CGFloat] {
        format.dividers ? [lineRect(of: range, in: text).maxY + 2 + format.dividerWidth / 2] : []
    }

    func font(scale: CGFloat, bold: Bool, italic: Bool) -> NSFont {
        font(scale: scale, weight: bold ? .bold : .regular, italic: italic)
    }

    /// Semibold is the family's next face above regular (Helvetica Neue Medium); families
    /// without one print it bold.
    func font(scale: CGFloat, weight: SectionStyle.Weight, italic: Bool) -> NSFont {
        let manager = NSFontManager.shared
        let size = format.fontSize * scale
        let family = format.font.rawValue
        let slant: NSFontTraitMask = italic ? .italicFontMask : []
        if weight == .semibold, let face = manager.font(withFamily: family, traits: slant, weight: 6, size: size),
           manager.weight(of: face) > 5 {
            return face
        }
        let bold = weight != .regular
        return manager.font(withFamily: family, traits: bold ? slant.union(.boldFontMask) : slant, weight: 5, size: size)
            ?? .systemFont(ofSize: size, weight: bold ? .bold : .regular)
    }

    /// The summary's and bullets' alignment; lines with a right column, headings and the header
    /// never justify.
    var bodyAlignment: NSTextAlignment { format.alignment == .justified ? .justified : .left }

    func attributes(
        scale: CGFloat = 1, bold: Bool = false, italic: Bool = false, color: NSColor = .black,
        before: CGFloat = 0, after: CGFloat = 0, indent: CGFloat = 0, rightTab: CGFloat? = nil,
        alignment: NSTextAlignment = .left, tail: CGFloat = 0
    ) -> [NSAttributedString.Key: Any] {
        let paragraph = paragraph(before: before, after: after, indent: indent, rightTab: rightTab, alignment: alignment, tail: tail)
        return [.font: font(scale: scale, bold: bold, italic: italic), .foregroundColor: color, .paragraphStyle: paragraph]
    }

    func paragraph(
        before: CGFloat = 0, after: CGFloat = 0, indent: CGFloat = 0, rightTab: CGFloat? = nil,
        alignment: NSTextAlignment = .left, tail: CGFloat = 0
    ) -> NSParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = format.lineSpacing
        paragraph.paragraphSpacingBefore = before
        paragraph.paragraphSpacing = after
        paragraph.headIndent = indent
        paragraph.tailIndent = -tail
        paragraph.alignment = alignment
        paragraph.tabStops = [
            indent > 0 ? NSTextTab(textAlignment: .left, location: indent) : nil,
            rightTab.map { NSTextTab(textAlignment: .right, location: $0) },
        ].compactMap(\.self)
        return paragraph
    }

    /// One paragraph, ending in a newline.
    func text(
        _ string: String, scale: CGFloat = 1, bold: Bool = false, italic: Bool = false, color: NSColor = .black,
        before: CGFloat = 0, after: CGFloat = 0, indent: CGFloat = 0, rightTab: CGFloat? = nil,
        alignment: NSTextAlignment = .left, tail: CGFloat = 0
    ) -> NSAttributedString {
        NSAttributedString(string: string + "\n", attributes: attributes(
            scale: scale, bold: bold, italic: italic, color: color,
            before: before, after: after, indent: indent, rightTab: rightTab, alignment: alignment, tail: tail
        ))
    }

    /// Small capitals, as LaTeX sets them: real capitals, with the lowercase letters as smaller
    /// capitals. Extracted text reads as plain capitals.
    func smallCaps(
        _ string: String, scale: CGFloat, bold: Bool, color: NSColor, alignment: NSTextAlignment,
        before: CGFloat = 0, after: CGFloat = 0
    ) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for character in string {
            let isLower = character.isLowercase
            result.append(NSAttributedString(
                string: String(character).uppercased(),
                attributes: attributes(
                    scale: isLower ? scale * 0.8 : scale, bold: bold, color: color,
                    before: before, after: after, alignment: alignment
                )
            ))
        }
        result.append(NSAttributedString(string: "\n", attributes: attributes(scale: scale, bold: bold, color: color, before: before, after: after, alignment: alignment)))
        return result
    }
}
