//
//  SectionStyleTests.swift
//  CivaTests
//
//  Created by Muhammad Darrel Prawira on 30/11/26.
//

import Foundation
import Testing
@testable import Civa

struct SectionStyleTests {
    private typealias Resolved = ResolvedSectionStyle

    @Test func oldDocumentsDecodeUnchanged() throws {
        let json = """
        {"header":{"fullName":"A","headline":"","email":"","phone":"","location":"","links":[]},
         "summary":"","sections":[{"id":"00000000-0000-0000-0000-000000000001","kind":"experience","entries":[]}],
         "format":{"font":"Arial","fontSize":11,"margins":"normal","lineSpacing":1.15,"sectionSpacing":10,"accent":"black","paper":"a4","template":"harvard"}}
        """
        let document = try JSONDecoder().decode(ResumeDocument.self, from: Data(json.utf8))
        #expect(document.sections[0].style == nil)
        #expect(document.format.alignment == nil)
        let output = String(decoding: try JSONEncoder().encode(document), as: UTF8.self)
        for key in ["style", "alignment", "nameSize", "headingSize", "customTemplateID"] {
            #expect(!output.contains("\"\(key)\""))
        }
    }

    @Test func defaultsMatchToday() {
        func r(_ kind: ResumeSection.Kind, _ template: ResumeFormat.Template, org: Bool = true) -> Resolved {
            SectionStyleResolver.resolve(kind: kind, template: template, hasOrganization: org, style: nil)
        }
        // Classic: title first, everything on today's titleFirst look.
        for kind in [ResumeSection.Kind.experience, .education, .projects, .certifications] {
            let c = r(kind, .classic)
            #expect(c.order == .titleFirst && c.title == .bold && c.organization == .italic && c.dates == .bold)
            #expect(c.location == .italic && c.locationPlacement == .withOrganization && c.layout == .twoLines)
            #expect(c.datesBelongToTitle)
        }
        // Projects and certifications stay title first on every template.
        for template in ResumeFormat.Template.allCases {
            #expect(r(.projects, template).order == .titleFirst)
            #expect(r(.certifications, template).title == .bold)
        }
        // Organization first only when there is an organization.
        #expect(r(.experience, .mit, org: false).order == .titleFirst)
        let mit = r(.experience, .mit)
        #expect(mit == Resolved(
            order: .organizationFirst, title: .italic, organization: .bold, dates: .italic, location: .bold,
            locationPlacement: .right, layout: .twoLines, datesBelongToTitle: true, locationBelongsToTitle: false))
        let tech = r(.organizational, .tech)
        #expect(tech == Resolved(
            order: .organizationFirst, title: .italic, organization: .bold, dates: .bold, location: .italic,
            locationPlacement: .right, layout: .twoLines, datesBelongToTitle: false, locationBelongsToTitle: true))
        let harvard = r(.experience, .harvard)
        #expect(harvard == Resolved(
            order: .organizationFirst, title: .bold, organization: .bold, dates: .regular, location: .regular,
            locationPlacement: .right, layout: .twoLines, datesBelongToTitle: true, locationBelongsToTitle: false))
        // Tech title-first sections (projects, or no organization) keep dates on the title line.
        for t in [r(.projects, .tech), r(.experience, .tech, org: false), r(.certifications, .tech)] {
            #expect(t.order == .titleFirst && t.datesBelongToTitle && !t.locationBelongsToTitle)
        }
        #expect(r(.education, .harvard).title == .regular)
        #expect(r(.education, .mit).title == .italic)
    }

    @Test func legacyEmphasisDecodes() throws {
        let style = try JSONDecoder().decode(SectionStyle.self, from: Data(#"{"dates":"bold","title":"italic"}"#.utf8))
        #expect(style.dates?.weight == .bold && style.dates?.italic == false)
        let odd = try JSONDecoder().decode(SectionStyle.self, from: Data(#"{"title":"zzz","dates":5,"layout":"oneLine"}"#.utf8))
        #expect(odd.title == .init(weight: .regular, italic: false) && odd.dates == nil && odd.layout == .oneLine)
        #expect(SectionStyle(title: SectionStyle.ElementLook()).isEmpty)
        #expect(style.title?.italic == true)
        let output = String(decoding: try JSONEncoder().encode(style), as: UTF8.self)
        #expect(!output.contains("\"dates\":\"bold\"") && output.contains("\"weight\""))
        #expect(try JSONDecoder().decode(SectionStyle.self, from: Data(output.utf8)) == style)
    }

    @Test func lookOverridesMergeFieldByField() {
        var style = SectionStyle()
        style.dates = .init(color: .gray)
        let resolved = SectionStyleResolver.resolve(kind: .experience, template: .classic, hasOrganization: true, style: style)
        #expect(resolved.dates == ResolvedLook(weight: .bold, italic: false, color: .gray))
    }

    @Test func separatorReplacesBothJoins() {
        func resolve(_ separator: SectionStyle.Separator?) -> Resolved {
            SectionStyleResolver.resolve(
                kind: .experience, template: .mit, hasOrganization: true, style: SectionStyle(separator: separator))
        }
        let plain = resolve(nil)
        #expect(plain.joinSeparator == ", " && plain.locationSeparator == " · ")
        let pipe = resolve(.pipe)
        #expect(pipe.joinSeparator == " | " && pipe.locationSeparator == " | ")
    }

    @Test func overridesWin() {
        let plain = SectionStyleResolver.resolve(kind: .experience, template: .mit, hasOrganization: true, style: nil)
        var style = SectionStyle()
        style.dates = .init(weight: .bold, italic: false)
        #expect(!style.isEmpty)
        var expected = plain
        expected.dates = .bold
        #expect(SectionStyleResolver.resolve(kind: .experience, template: .mit, hasOrganization: true, style: style) == expected)
        #expect(SectionStyle().isEmpty)
    }

    @Test func orderFlipKeepsOwnership() {
        let titleFirst = SectionStyle(order: .titleFirst)
        let mit = SectionStyleResolver.resolve(kind: .experience, template: .mit, hasOrganization: true, style: titleFirst)
        let tech = SectionStyleResolver.resolve(kind: .experience, template: .tech, hasOrganization: true, style: titleFirst)
        #expect(mit.order == .titleFirst && mit.datesBelongToTitle)
        #expect(!tech.datesBelongToTitle)
        #expect(tech.locationBelongsToTitle && !mit.locationBelongsToTitle)
        let techDefault = SectionStyleResolver.resolve(kind: .experience, template: .tech, hasOrganization: true, style: nil)
        #expect(techDefault.locationBelongsToTitle)
        #expect(!SectionStyleResolver.resolve(kind: .projects, template: .tech, hasOrganization: true, style: nil).locationBelongsToTitle)
        #expect(mit.locationPlacement == .right)
    }

    @Test func defaultSizesMatchToday() {
        var format = ResumeFormat()
        format.apply(.harvard)
        #expect(format.resolvedNameSize == 11)
        #expect(format.resolvedHeadingSize == 11 * 1.05)
        format.apply(.classic)
        #expect(format.resolvedNameSize == 20)
        #expect(format.resolvedHeadingSize == 11.0)
        format.apply(.mit)
        #expect(format.resolvedHeadingSize == 10.5)
        format.apply(.tech)
        #expect(abs(format.resolvedHeadingSize - 11.5) < 1e-9)
        format.nameSize = 24
        format.headingSize = 13
        #expect(format.resolvedNameSize == 24 && format.resolvedHeadingSize == 13)
    }

    @Test func clearingTheLastLookClearsTheStyle() {
        var style: SectionStyle? = nil
        style.edit { $0.dates = .init(weight: .bold) }
        #expect(style?.dates == .init(weight: .bold))
        style.edit { $0.dates = nil }
        #expect(style == nil)
    }

    @Test func chipTextDescribesTheLook() {
        func look(_ weight: SectionStyle.Weight, italic: Bool = false, gray: Bool = false) -> ResolvedLook {
            ResolvedLook(weight: weight, italic: italic, color: gray ? .gray : .black)
        }
        #expect(ElementLookChip.chipText(look(.bold)) == "Bold")
        #expect(ElementLookChip.chipText(look(.regular, italic: true)) == "Italic")
        #expect(ElementLookChip.chipText(look(.semibold, gray: true)) == "Semibold · Gray")
        #expect(ElementLookChip.chipText(look(.regular)) == "Regular")
        #expect(ElementLookChip.chipText(look(.regular, gray: true)) == "Regular · Gray")
        #expect(ElementLookChip.chipText(look(.semibold, italic: true, gray: true)) == "Semibold Italic · Gray")
    }
}
